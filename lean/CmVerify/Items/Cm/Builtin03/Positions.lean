import CmVerify.Items.Cm.Builtin03.Script
import CmVerify.Spec.Index

/-!
# CM-BUILTIN-03 の、位置の整数の型と値

位置と回数を、10個の整数の型の仮引数で渡す検査を作る。
70000文字の文字列を使い、8ビットと16ビットの型の、最上位のビットの立った値も、文字列の中を指すようにする。

- `index_`: `codepoint_at`、`charAt`、`at`、`s[i]`、`byte_at`
- `low_`: 部分文字列の開始（負の値は、末尾からの位置）
- `high_`: 部分文字列の終端（0以上の値）
- `times_`: `repeat` の回数

64ビットの型では、下位の32ビットだけを使うと文字列の中を指す値（`4294967301` など）も渡す。
`ulong` と `usize` の、`long` の範囲を超える値は、位置として使う場面が無いので、検査にしない。
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec

/-- 長い文字列の長さ -/
def longSize : Nat := 70000

/-- 長い文字列の、`i` 番目の文字（`é` を5文字に1つ入れるか） -/
def longAt (wide : Bool) (i : Int) : Nat :=
  if i < 0 || i ≥ longSize then 0 else
  let i := i.toNat
  if wide && i % 5 == 3 then 233 else 33 + (i * 7 + i / 91) % 90

/-- 長い文字列を作る関数（500文字ずつつなぐ） -/
def longDecl : String :=
  "string long_text(bool wide) {\n    string r = \"\";\n    string block = \"\";\n    for (int i = 0; i < " ++ toString longSize ++ "; i++) {\n        char k = (33 + (i * 7 + i / 91) % 90) as char;\n        if (wide && i % 5 == 3) { block = block + \"é\"; } else { block = block + \"{k}\"; }\n        if (i % 500 == 499) { r = r + block; block = \"\"; }\n    }\n    return r + block;\n}"

/-- 位置に使う整数の型と、値 -/
def positions : List (String × List Int) := [
  ("tiny", [0, 3, 127, -1, -128]),
  ("utiny", [3, 127, 128, 203, 255]),
  ("short", [128, 32767, -1, -300, -32768]),
  ("ushort", [300, 32768, 40003, 65535]),
  ("int", [65536, 69999, 2147483647, -70000, -2147483648]),
  ("uint", [65536, 69998, 2147483648, 4294967295]),
  ("long", [69999, 4294967296, 4294967303, 9223372036854775807, -5, -4294967296, -9223372036854775808]),
  ("ulong", [69998, 4294967296, 4294967303, 9223372036854775807]),
  ("isize", [69999, 4294967303, -5, -4294967291]),
  ("usize", [69998, 4294967303, 9223372036854775807]) ]

/-- 型 `ty` の値の式 -/
def posText (ty : String) (v : Int) : String := if v == -9223372036854775808 then s!"((-9223372036854775807 - 1) as {ty})" else s!"({intText v} as {ty})"

def indexCase (ty : String) (vs : List Int) : ExecCase :=
  written s!"index_{ty}" [longDecl, s!"void index_{ty}(string s, string plain, {ty} i) \{ println(\"\{i}: \{s.codepoint_at(i)} \{s.charAt(i) as int} \{s.at(i) as int} \{s[i] as int} \{plain.byte_at(i)}\"); }"]
    (["string s = long_text(true);", "string plain = long_text(false);"] ++ vs.map fun v => s!"index_{ty}(s, plain, {posText ty v});")
    (vs.map fun v => let c := longAt true v; let a := if c < 128 then c else 0; s!"{v}: {c} {a} {a} {a} {longAt false v}")

/-- 部分文字列の長さと、先頭と末尾の文字 -/
def partText (a b : Int) : String :=
  let lo := StringOps.bound longSize a
  let hi := StringOps.bound longSize b
  if lo ≥ hi then "0 0 0" else s!"{hi - lo} {longAt true lo} {longAt true ((hi : Int) - 1)}"

/-- 部分文字列の、長さと、先頭と末尾の文字を1行にする関数 -/
def edgesDecl : String := "string edges_of(string s) {\n    if (s.len() == 0) { return \"0 0 0\"; }\n    return \"{s.len()} {s.codepoint_at(0)} {s.codepoint_at(s.len() - 1)}\";\n}"

def lowCase (ty : String) (vs : List Int) : ExecCase :=
  written s!"low_{ty}" [longDecl, edgesDecl, s!"void low_{ty}(string s, {ty} i) \{\n    println(\"\{i}: \{edges_of(s.substring(i, {longSize}))}\");\n    println(\"\{i}: \{edges_of(s.slice(i, 65540))}\");\n    println(\"\{i}: \{edges_of(s[i:])}\");\n}"]
    (["string s = long_text(true);"] ++ vs.map fun v => s!"low_{ty}(s, {posText ty v});")
    (vs.flatMap fun v => [s!"{v}: {partText v longSize}", s!"{v}: {partText v 65540}", s!"{v}: {partText v longSize}"])

def highCase (ty : String) (vs : List Int) : ExecCase :=
  let vs := vs.filter (· ≥ 0)
  written s!"high_{ty}" [longDecl, edgesDecl, s!"void high_{ty}(string s, {ty} i) \{\n    println(\"\{i}: \{edges_of(s.substring(2, i))}\");\n    println(\"\{i}: \{edges_of(s.slice(-69990, i))}\");\n    println(\"\{i}: \{edges_of(s[:i])}\");\n}"]
    (["string s = long_text(true);"] ++ vs.map fun v => s!"high_{ty}(s, {posText ty v});")
    (vs.flatMap fun v => [s!"{v}: {partText 2 v}", s!"{v}: {partText (-69990) v}", s!"{v}: {partText 0 v}"])

/-- `repeat` の回数 -/
def timesOf (ty : String) : List Int := [0, 1, match ty with | "tiny" => 127 | "utiny" => 200 | "short" => 30000 | _ => 40000]

def timesCase (ty : String) : ExecCase :=
  written s!"times_{ty}" [s!"void times_{ty}(string s, {ty} n) \{\n    string r = s.repeat(n);\n    println(\"\{n}: \{r.len()} \{r.byte_len()} \{r.endsWith(s)}\");\n}"]
    ((timesOf ty).map fun v => s!"times_{ty}(\"aé\", {posText ty v});")
    ((timesOf ty).map fun v => s!"{v}: {2 * v} {3 * v} {decide (v > 0)}")

def positionBatches : List Batch := [
  { name := "index", cases := positions.map fun (t, vs) => indexCase t vs },
  { name := "low", cases := positions.map fun (t, vs) => lowCase t vs },
  { name := "high", cases := positions.map fun (t, vs) => highCase t vs },
  { name := "times", cases := positions.map fun (t, _) => timesCase t }]

-- 値は、型の範囲に入っている
#guard positions.all fun (t, vs) => match Index.IndexTy.all.find? (·.name == t) with | some ty => (vs ++ timesOf t).all ty.holds | none => false

end CmVerify.Items.Cm.Builtin03
