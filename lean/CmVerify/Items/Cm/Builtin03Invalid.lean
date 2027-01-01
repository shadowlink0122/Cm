import CmVerify.Item

/-!
# CM-BUILTIN-03 への追加: 正しくないUTF-8のバイト列を含む文字列

`docs/architecture/strings/utf8.md` は、次のように定めている。

- `len()` は、継続バイト（`0b10xxxxxx`）を除いたバイトの数である
- `codepoint_at(i)` は、`i` 番目の、継続バイトでないバイトから復号し、正しくない並びと範囲の外では `0` を返す
- `charAt(i)` は、ASCIIの文字だけを返し、ほかは `'\0'` を返す
- `chars()` の添字も、コードポイントの単位である（`codepoint_at(i)` と同じ値になる）
- `byte_len()` と `byte_at(i)` は、バイトをそのまま数えて返す

`std::strings::from_bytes` で作った文字列で、これらの結果と、文字列をつないだ結果を確かめる。

| 名前の始まり | 形 |
|---|---|
| `invalid_read_` | `len`、`byte_len`、`codepoint_at`、`charAt`、`first`、`last` |
| `invalid_chars_` | `chars` の全ての要素（`stray` が付くものは、どの文字の一部でもない継続バイトの後ろに、ほかの文字がある） |
| `invalid_bytes_` | `byte_at` と、正しい文字列とつないだ結果 |

バイト列は、種類（ASCII、継続バイト、2バイトから4バイトの文字の先頭、使われないバイト）の、長さ3までの全ての並びと、長さ4の一部である。
復号した値が、短い書き方や代用の範囲になる並びは使わない（結果を定めた文書が無い）。
-/

namespace CmVerify.Items.Cm.Builtin03Invalid

/-- バイトの種類（名前、その位置に置く値） -/
def kinds : List (Char × (Nat → Nat)) := [
  ('a', fun i => 65 + i), ('c', fun i => [0x9f, 0xa9, 0xb8, 0x97][i % 4]!), ('2', fun _ => 0xc3), ('3', fun _ => 0xe3), ('4', fun _ => 0xf0), ('x', fun i => if i % 2 == 0 then 0xff else 0xf8) ]

/-- 種類の並び（名前と、バイト列） -/
def words : Nat → List (List (Char × (Nat → Nat)))
  | 0 => [[]]
  | n + 1 => (words n).flatMap fun w => kinds.map fun k => w ++ [k]

def bytesOf (w : List (Char × (Nat → Nat))) : List Nat := w.zipIdx.map fun ((_, v), i) => v i

/-- 調べるバイト列（長さ1から3の全てと、4バイトの文字の先頭で始まる、長さ4の並び） -/
def inputs : List (List Nat) :=
  ((words 1 ++ words 2 ++ words 3).map bytesOf) ++ ((words 4).filter fun w => (w.head?.map (·.1)) == some '4').map bytesOf

#guard inputs.length == 6 + 36 + 216 + 216

def isTail (b : Nat) : Bool := b / 64 == 2

/-- 位置 `p` から復号した値（正しくない並びは `0`） -/
def decode (bs : List Nat) (p : Nat) : Nat :=
  let at' := fun (k : Nat) => bs.getD (p + k) 0
  let tails := fun (n : Nat) => (List.range n).all fun k => isTail (at' (k + 1))
  let low := fun (k : Nat) => at' k % 64
  let b := at' 0
  if b < 128 then b
  else if b / 32 == 6 && tails 1 then b % 32 * 64 + low 1
  else if b / 16 == 14 && tails 2 then (b % 16 * 64 + low 1) * 64 + low 2
  else if b / 8 == 30 && tails 3 then ((b % 8 * 64 + low 1) * 64 + low 2) * 64 + low 3
  else 0

-- `é`、`㟩`、`🩸` の並び
#guard (decode [0xc3, 0xa9] 0, decode [0xe3, 0x9f, 0xa9] 0, decode [0xf0, 0x9f, 0xa9, 0xb8] 0) == (0xe9, 0x37e9, 0x1fa78)
#guard (decode [0xe3, 0x9f] 0, decode [0xff, 65] 0, decode [0x9f] 0, decode [65] 1) == (0, 0, 0, 0)

/-- 継続バイトでないバイトの位置 -/
def starts (bs : List Nat) : List Nat := bs.zipIdx.filterMap fun (b, i) => if isTail b then none else some i

/-- コードポイントの並び -/
def points (bs : List Nat) : List Nat := (starts bs).map (decode bs)

/-- どの文字の一部でもない継続バイトの後ろに、文字の先頭のバイトがあるかどうか -/
def stray (bs : List Nat) : Bool :=
  let taken := (starts bs).flatMap fun p => if decode bs p < 128 then [p] else (List.range (if decode bs p < 0x800 then 2 else if decode bs p < 0x10000 then 3 else 4)).map (p + ·)
  bs.zipIdx.any fun (b, i) => isTail b && !taken.contains i && (starts bs).any (i < ·)

#guard (stray [0x9f, 65], stray [0xc3, 0xa9, 65], stray [0xc3, 0xa9, 0xb8, 65], stray [0xe3, 0x9f], stray [0xe3, 0x9f, 65], stray [0xe3, 65]) == (true, false, true, false, true, false)

def shown (ns : List Nat) : String := String.join (ns.map fun n => s!" {n}")

def literal (bs : List Nat) : String := "[" ++ ", ".intercalate (bs.map toString) ++ "]"

def readLine (bs : List Nat) : String :=
  let ps := points bs
  let ascii := fun (n : Nat) => if n < 128 then n else 0
  s!"{ps.length} {bs.length}{shown (ps ++ [0, 0])} /{shown (ps.map ascii)} / {ascii (ps.headD 0)} {ascii (ps.getLastD 0)}"

def readProbe : String := "\n".intercalate [
  "void invalid_read(utiny[] raw) {", "    string s = from_bytes(raw);", "    string line = \"{s.len()} {s.byte_len()}\";", "    int n = s.len() as int;",
  "    for (int i = 0; i < n; i++) { uint v = s.codepoint_at(i); line = line + \" {v}\"; }", "    uint past = s.codepoint_at(n);", "    uint before = s.codepoint_at(-1);", "    line = line + \" {past} {before} /\";",
  "    for (int i = 0; i < n; i++) { int v = s.charAt(i) as int; line = line + \" {v}\"; }", "    int head = s.first() as int;", "    int tail = s.last() as int;", "    println(line + \" / {head} {tail}\");", "}" ]

def charsProbe : String := "\n".intercalate [
  "void invalid_chars(utiny[] raw) {", "    string s = from_bytes(raw);", "    uint[] all = s.chars();", "    string line = \"{all.len()}\";", "    for (uint v in all) { line = line + \" {v}\"; }", "    println(line);", "}" ]

def bytesProbe : String := "\n".intercalate [
  "void invalid_bytes(utiny[] raw) {", "    string s = \"<é\" + from_bytes(raw) + \">\";", "    string line = \"{s.byte_len()}\";", "    for (int i = 0; i < s.byte_len() as int; i++) { int v = s.byte_at(i); line = line + \" {v}\"; }", "    println(line);", "}" ]

/-- つないだ後のバイト列 -/
def joined (bs : List Nat) : List Nat := [0x3c, 0xc3, 0xa9] ++ bs ++ [0x3e]

def chunks (n : Nat) (bs : List (List Nat)) : List (List (List Nat)) := (List.range ((bs.length + n - 1) / n)).map fun i => (bs.drop (i * n)).take n

/-- 1つの検査で調べるバイト列の数 -/
def perCase : Nat := 24

def mk (kind probe : String) (line : List Nat → String) (bs : List (List Nat)) : List ExecCase :=
  (chunks perCase bs).zipIdx.map fun (group, i) =>
    { name := s!"invalid_{kind}_{i}", imports := ["std::strings::from_bytes"], decls := [probe], body := group.map fun b => s!"invalid_{(kind.splitOn "_").headD kind}({literal b});"
      expect := group.map fun b => .exact (line b) s!"{literal b} の結果" }

def cases : List ExecCase :=
  mk "read" readProbe readLine inputs ++
  mk "chars" charsProbe (fun b => s!"{(points b).length}{shown (points b)}") (inputs.filter fun b => !stray b) ++
  mk "chars_stray" charsProbe (fun b => s!"{(points b).length}{shown (points b)}") (inputs.filter stray) ++
  mk "bytes" bytesProbe (fun b => s!"{(joined b).length}{shown (joined b)}") inputs

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "invalid", cases }]

def item : Item := { id := "CM-BUILTIN-03", minCases := 60, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Builtin03Invalid
