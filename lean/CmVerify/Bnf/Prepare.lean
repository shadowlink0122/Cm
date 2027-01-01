/-!
# 字句に分ける前の書き換え

実装は、ソースを字句に分ける前に、次の2つの書き換えをする（`src/internal/module/graph.cpp` の `visit`）。
構文の文法でソースを読む前に、同じ書き換えをする（文法の外の処理である）。

1. 条件付きコンパイル（`src/internal/preprocessor/conditional.cpp`）: `#ifdef`、`#ifndef`、`#else`、`#end`、`#endif` の行と、無効な枝の行を、空行にする（行の数は変わらない）
2. `import` の行のディレクトリの指定（`graph.cpp` の `rewrite_dir_wildcards`）: `/*` を、ブロックの注釈の始まりと区別するために、`/__cm_dir_wildcard__` に置き換える

定義されている名前は、決め打ちにしない。
ファイルの指示に出てくる名前の、定義されている、いないの組み合わせを作る（`combinations`）。
-/

namespace CmVerify.Bnf.Prepare

/-- 行の指示 -/
inductive Directive where
  | ifdef (name : String)
  | ifndef (name : String)
  | otherwise
  | close
  | define
  /-- 指示でない行 -/
  | none
  deriving Repr, BEq, Inhabited

/-- 英字かどうか -/
def isAlpha (b : UInt8) : Bool := (b ≥ 65 && b ≤ 90) || (b ≥ 97 && b ≤ 122)

/-- 名前に使える文字かどうか -/
def isNameByte (b : UInt8) : Bool := isAlpha b || (b ≥ 48 && b ≤ 57) || b == 95

/-- 空白かタブかどうか -/
def isBlank (b : UInt8) : Bool := b == 32 || b == 9

/-- `i` から、`keep` が成り立つ間だけ進んだ位置（`stop` を超えない） -/
def skipWhile (bytes : ByteArray) (keep : UInt8 → Bool) (stop : Nat) : Nat → Nat → Nat
  | 0, i => i
  | fuel + 1, i => if i < stop && keep bytes[i]! then skipWhile bytes keep stop fuel (i + 1) else i

/-- バイトの並びの一部を文字列にする（名前はASCIIだけなので、必ず読める） -/
def slice (bytes : ByteArray) (start stop : Nat) : String :=
  (String.fromUTF8? (bytes.extract start stop)).getD ""

/--
行（`start` から `stop` の手前まで。改行を含まない）の指示を読む。
行の先頭の空白とタブの後ろが `#` で、その直後の英字の並びが指示の名前のときだけ、指示になる。
-/
def directive (bytes : ByteArray) (start stop : Nat) : Directive :=
  let fuel := stop - start + 1
  let i := skipWhile bytes isBlank stop fuel start
  if i < stop && bytes[i]! == 35 then
    let nameStop := skipWhile bytes isAlpha stop fuel (i + 1)
    let symbol := fun (_ : Unit) =>
      let first := skipWhile bytes isBlank stop fuel nameStop
      slice bytes first (skipWhile bytes isNameByte stop fuel first)
    match slice bytes (i + 1) nameStop with
    | "ifdef" => .ifdef (symbol ())
    | "ifndef" => .ifndef (symbol ())
    | "else" => .otherwise
    | "end" => .close
    | "endif" => .close
    | "define" => .define
    | _ => .none
  else .none

/-- 行の範囲（始まりと、改行の手前）を、順に並べる（最後の改行の後ろが空なら、行にしない） -/
def lines (bytes : ByteArray) : Array (Nat × Nat) := Id.run do
  let mut out := #[]
  let mut start := 0
  for i in [0:bytes.size] do
    if bytes[i]! == 10 then
      out := out.push (start, i)
      start := i + 1
  if start < bytes.size then out := out.push (start, bytes.size)
  return out

/-- 条件のブロックの状態 -/
structure Frame where
  /-- 今の枝が有効かどうか -/
  active : Bool
  /-- 外側が有効かどうか -/
  parent : Bool
  /-- 有効な枝が、既にあったかどうか -/
  taken : Bool
  /-- 始まりの行（1から） -/
  line : Nat
  name : String

/-- 条件付きコンパイルの結果 -/
structure Applied where
  bytes : ByteArray
  /-- 実装が誤りにする形（対応の無い `#else` と `#end`、閉じていないブロック、`#define`） -/
  issues : List String
  deriving Inhabited

/-- 出力する行かどうか -/
def emitting : List Frame → Bool
  | [] => true
  | f :: _ => f.active && f.parent

/-- `defined` の名前が定義されているとして、条件付きコンパイルの行と無効な枝を、空行にする -/
def conditional (defined : String → Bool) (bytes : ByteArray) : Applied := Id.run do
  let mut out := ByteArray.emptyWithCapacity bytes.size
  let mut stack : List Frame := []
  let mut issues : List String := []
  let mut number := 0
  for (start, stop) in lines bytes do
    number := number + 1
    match directive bytes start stop with
    | .ifdef name =>
      let on := defined name
      stack := { active := on, parent := emitting stack, taken := on, line := number, name } :: stack
    | .ifndef name =>
      let on := !defined name
      stack := { active := on, parent := emitting stack, taken := on, line := number, name } :: stack
    | .otherwise =>
      match stack with
      | f :: rest => stack := { f with active := !f.taken, taken := true } :: rest
      | [] => issues := issues ++ [s!"{number} 行: 対応する `#ifdef` の無い `#else`"]
    | .close =>
      match stack with
      | _ :: rest => stack := rest
      | [] => issues := issues ++ [s!"{number} 行: 対応する `#ifdef` の無い `#end`"]
    | .define => issues := issues ++ [s!"{number} 行: `#define` は使えない"]
    | .none => if emitting stack then out := out ++ bytes.extract start stop
    out := out.push 10
  for f in stack.reverse do
    issues := issues ++ [s!"{f.line} 行: `{f.name}` の条件のブロックが、閉じていない"]
  -- 元のソースが改行で終わっていなければ、最後の改行を足さない
  if bytes.size > 0 && bytes[bytes.size - 1]! != 10 && out.size > 0 then
    out := out.extract 0 (out.size - 1)
  return { bytes := out, issues }

/-- `pos` の位置から、`text` が続いているかどうか -/
def hasAt (bytes : ByteArray) (pos : Nat) (text : ByteArray) : Bool :=
  pos + text.size ≤ bytes.size && (List.range text.size).all fun k => bytes[pos + k]! == text[k]!

/-- 置き換えた後の名前 -/
def wildcardName : String := "__cm_dir_wildcard__"

/--
`import` の行の `/*` を、`/__cm_dir_wildcard__` に置き換える。
行の先頭の空白とタブの後ろが `import ` か `export import ` の行だけを、書き換える。
-/
def wildcards (bytes : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity bytes.size
  let mut copied := 0
  for (start, stop) in lines bytes do
    let s := skipWhile bytes isBlank stop (stop - start + 1) start
    if hasAt bytes s "import ".toUTF8 || hasAt bytes s "export import ".toUTF8 then
      let mut i := s
      for _ in [0:stop - s] do
        if i + 1 ≥ stop then break
        if bytes[i]! == 47 && bytes[i + 1]! == 42 then
          out := (out ++ bytes.extract copied (i + 1)) ++ wildcardName.toUTF8
          copied := i + 2
          i := i + 2
        else i := i + 1
  return out ++ bytes.extract copied bytes.size

/-- 指示に出てくる名前（出てきた順。同じ名前は1回だけ） -/
def names (bytes : ByteArray) : List String :=
  (lines bytes).foldl (init := []) fun out (start, stop) =>
    match directive bytes start stop with
    | .ifdef name => if out.contains name then out else out ++ [name]
    | .ifndef name => if out.contains name then out else out ++ [name]
    | _ => out

/-- 一番外側の条件のブロックごとの、中の指示に出てくる名前 -/
def blocks (bytes : ByteArray) : List (List String) := Id.run do
  let mut out : List (List String) := []
  let mut depth := 0
  let mut current : List String := []
  for (start, stop) in lines bytes do
    match directive bytes start stop with
    | .ifdef name | .ifndef name =>
      depth := depth + 1
      if !current.contains name then current := current ++ [name]
    | .close =>
      if depth == 1 then
        out := out ++ [current]
        current := []
      depth := depth - 1
    | _ => pure ()
  if !current.isEmpty then out := out ++ [current]
  return out

/-- 名前の並びの、全ての部分（定義されている名前の集合の全て） -/
def subsets : List String → List (List String)
  | [] => [[]]
  | x :: rest =>
    let inner := subsets rest
    inner ++ inner.map (x :: ·)

/-- 全ての組み合わせを作る名前の数の上限 -/
def limit : Nat := 6

/-- 定義されている名前の集合を、同じものを1つにまとめて並べる -/
def distinct (sets : List (List String)) : List (List String) :=
  sets.foldl (init := []) fun out s =>
    if out.any fun t => t.length == s.length && s.all t.contains then out else out ++ [s]

/--
ファイルの指示に出てくる名前の、定義されている、いないの組み合わせ（それぞれ、定義されている名前の並び）。

- 名前が `limit` 個までなら、全ての組み合わせ
- それより多いときは、一番外側のブロックごとに、中の名前の全ての組み合わせを、外の名前が全て未定義のときと、全て定義されているときについて作る
  （全ての組み合わせは作れないので、別々のブロックの間の組み合わせは、この2通りだけになる）
- 1つのブロックの中の名前が `limit` 個を超えるときは、誤りにする
-/
def combinations (bytes : ByteArray) : Except String (List (List String)) :=
  let all := names bytes
  if all.length ≤ limit then .ok (subsets all)
  else
    match (blocks bytes).find? (·.length > limit) with
    | some block => .error s!"1つの条件のブロックの中に、名前が {block.length} 個ある（{limit} 個までしか、組み合わせを作れない）"
    | none =>
      .ok (distinct ((blocks bytes).flatMap fun block =>
        (subsets block).flatMap fun on => [on, on ++ all.filter (!block.contains ·)]))

/-- 定義されている名前を `defined` として、実装と同じ書き換えをする -/
def apply (defined : List String) (bytes : ByteArray) : Applied :=
  let r := conditional defined.contains bytes
  { r with bytes := wildcards r.bytes }

end CmVerify.Bnf.Prepare
