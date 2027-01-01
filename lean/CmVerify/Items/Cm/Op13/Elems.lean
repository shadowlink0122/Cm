import CmVerify.Item
import CmVerify.Spec.Sequence

/-!
# CM-OP-13 の要素の型と値

配列とスライスの要素の型、検査に使う要素の値、値をCmのソースに書く形を置く。

- 要素の型は、整数の8つの型、`char`、`bool`、浮動小数の4つの型、`string`、整数のフィールドだけの構造体である
- 要素の値は、型ごとに6つ用意し、番号（`0` から `5`）で指す（`bool` は2つの値を繰り返す）
- 配列とスライスの値は、要素の番号の並びで書く（期待値は、番号の並びを値の並びにして `CmVerify/Spec/Sequence.lean` の定義で求める）
- 実行時の経路では、要素の値を関数の中の表（固定長の配列）から読む
  - 浮動小数の値は、ビット列を整数の表に入れ、ポインタの変換で読み替える（リテラルを並べて書かない）
  - `string` の値は、リテラルの表から読む作り方と、2つの部分を実行時に連結する作り方を使い分ける
- 定数の経路では、要素の値をリテラルで書く
  - 浮動小数のリテラルは、2進で正確に表せる値（`1.5`、`0.25` など）だけを使い、互いに先頭の桁から違う値にする
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- 浮動小数の型 -/
inductive FTy where
  | double
  | float
  | udouble
  | ufloat
  deriving Repr, BEq, DecidableEq, Inhabited

namespace FTy

/-- Cmのソースでの型の名前 -/
def name : FTy → String
  | .double => "double"
  | .float => "float"
  | .udouble => "udouble"
  | .ufloat => "ufloat"

/-- 値の形式 -/
def fmt : FTy → Sequence.Format
  | .double | .udouble => Sequence.binary64
  | .float | .ufloat => Sequence.binary32

/-- 負の値を入れない型（`ufloat` と `udouble`）かどうか -/
def nonNeg : FTy → Bool
  | .udouble | .ufloat => true
  | .double | .float => false

/-- ビット列を受け渡す整数の型 -/
def bitsTy (t : FTy) : String := if t.fmt.width == 64 then "ulong" else "uint"

/-- 全ての浮動小数の型 -/
def all : List FTy := [.double, .float, .udouble, .ufloat]

/-- ビット列を、この型の値として読む関数の名前 -/
def ofBits (t : FTy) : String := s!"{t.name}_of_bits"

/-- ビット列を、この型の値として読む関数（ポインタの変換で読み替える） -/
def helper (t : FTy) : String :=
  s!"{t.name} {t.ofBits}({t.bitsTy} b) \{ {t.name}* p = (&b) as {t.name}*; return *p; }"

end FTy

#guard FTy.double.helper == "double double_of_bits(ulong b) { double* p = (&b) as double*; return *p; }"
#guard FTy.ufloat.helper == "ufloat ufloat_of_bits(uint b) { ufloat* p = (&b) as ufloat*; return *p; }"

/-- `m × 2^e` のビット列（正規化数として正確に表せる値と、零だけに使う） -/
def dyadicBits (f : Sequence.Format) (neg : Bool) (m : Nat) (e : Int) : Nat :=
  let sign := if neg then 2 ^ (f.width - 1) else 0
  if m == 0 then sign
  else
    let p := Nat.log2 m
    let bias : Int := 2 ^ (f.expBits - 1) - 1
    let expo := ((p : Int) + e + bias).toNat
    sign + expo * 2 ^ f.fracBits + (m - 2 ^ p) * 2 ^ (f.fracBits - p)

/-- `m × 2^e` の10進の表記（小数点を必ず付ける。`e` が負のときは、`m × 5^(-e)` を `10^(-e)` で割った形にする） -/
def dyadicText (neg : Bool) (m : Nat) (e : Int) : String :=
  let sign := if neg then "-" else ""
  if e ≥ 0 then s!"{sign}{m * 2 ^ e.toNat}.0"
  else
    let k := (-e).toNat
    let digits := (toString (m * 5 ^ k)).toList
    let padded := List.replicate (k + 1 - digits.length) '0' ++ digits
    let whole := String.ofList (padded.take (padded.length - k))
    let part := String.ofList (padded.drop (padded.length - k))
    s!"{sign}{whole}.{part}"

#guard dyadicText false 3 (-1) == "1.5" && dyadicText true 5 (-1) == "-2.5" && dyadicText false 1 (-2) == "0.25"
#guard dyadicText false 0 0 == "0.0" && dyadicText false 5 15 == "163840.0" && dyadicText true 1 10 == "-1024.0"
#guard dyadicText false 1 (-4) == "0.0625" && dyadicText false 9 (-3) == "1.125"
-- ビット列は、Leanの `Float` と `Float32` が同じ値に付けるビット列と一致する
#guard dyadicBits Sequence.binary64 false 3 (-1) == (1.5 : Float).toBits.toNat
#guard dyadicBits Sequence.binary64 true 5 (-1) == (-2.5 : Float).toBits.toNat
#guard dyadicBits Sequence.binary64 false 1 (-2) == (0.25 : Float).toBits.toNat
#guard dyadicBits Sequence.binary64 false 5 15 == (163840.0 : Float).toBits.toNat
#guard dyadicBits Sequence.binary64 true 1 10 == (-1024.0 : Float).toBits.toNat
#guard dyadicBits Sequence.binary64 false 0 0 == 0 && dyadicBits Sequence.binary64 true 0 0 == 0x8000000000000000
#guard dyadicBits Sequence.binary32 false 3 (-1) == (1.5 : Float32).toBits.toNat
#guard dyadicBits Sequence.binary32 true 5 (-1) == (-2.5 : Float32).toBits.toNat
#guard dyadicBits Sequence.binary32 false 1 (-2) == (0.25 : Float32).toBits.toNat
#guard dyadicBits Sequence.binary32 false 5 15 == (163840.0 : Float32).toBits.toNat
#guard dyadicBits Sequence.binary32 true 1 10 == (-1024.0 : Float32).toBits.toNat
#guard dyadicBits Sequence.binary64 false 3 (-1) == 0x3FF8000000000000 && dyadicBits Sequence.binary32 false 3 (-1) == 0x3FC00000

/-- 構造体の型（整数のフィールドだけを持ち、`with Eq` を付ける） -/
inductive RecTy where
  /-- `int` のフィールドを2つ持つ、8バイトの構造体 -/
  | pair
  /-- `long` のフィールドを2つ持つ、16バイトの構造体 -/
  | wide
  deriving Repr, BEq, DecidableEq, Inhabited

namespace RecTy

/-- Cmのソースでの型の名前 -/
def name : RecTy → String
  | .pair => "Pair"
  | .wide => "Wide"

/-- フィールドの型 -/
def fieldTy : RecTy → IntTy
  | .pair => .int
  | .wide => .long

/-- フィールドの名前 -/
def fields : RecTy → List String
  | .pair => ["x", "y"]
  | .wide => ["a", "b"]

/-- 構造体の宣言 -/
def decl (r : RecTy) : String :=
  let fs := " ".intercalate (r.fields.map fun f => s!"{r.fieldTy.name} {f};")
  s!"struct {r.name} with Eq \{ {fs} }"

/-- 全ての構造体の型 -/
def all : List RecTy := [.pair, .wide]

end RecTy

#guard RecTy.pair.decl == "struct Pair with Eq { int x; int y; }"
#guard RecTy.wide.decl == "struct Wide with Eq { long a; long b; }"

/-- 要素の型 -/
inductive Elem where
  /-- 整数と `char` -/
  | int (t : IntTy)
  | bool
  | float (t : FTy)
  /-- `string` -/
  | text
  /-- 整数のフィールドだけの構造体 -/
  | record (r : RecTy)
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 要素の値 -/
inductive Atom where
  /-- 整数と `char` の値 -/
  | n (v : Int)
  | b (v : Bool)
  /-- 浮動小数の値（ビット列と、同じ値のリテラル） -/
  | f (bits : Nat) (lit : String)
  /-- 文字列の値 -/
  | s (v : String)
  /-- 構造体の値（フィールドの値の並び） -/
  | r (fields : List Int)
  deriving Repr, BEq, Inhabited

/-- 1文字を、Cmの文字列リテラルの中に書く形にする（全ての文字列リテラルが補間のテンプレートになるので、波括弧と `$` も逃がす） -/
def litChar (c : Char) : String :=
  let n := c.toNat
  if n == 0x5C then "\\\\"
  else if n == 0x22 then "\\\""
  else if n == 0x7B then "\\{"
  else if n == 0x7D then "\\}"
  else if n == 0x24 then "\\$"
  else String.singleton c

/-- 文字列の値を、Cmの文字列リテラルにする（制御文字を含まない値だけに使う） -/
def textLit (s : String) : String := "\"" ++ String.join (s.toList.map litChar) ++ "\""

#guard textLit "" == "\"\"" && textLit "ab" == "\"ab\"" && textLit "あい" == "\"あい\""
#guard textLit "a{b}$" == "\"a\\{b\\}\\$\"" && textLit "\\\"" == "\"\\\\\\\"\""

/-- `bool` の値を出力したときの表記 -/
def boolText (b : Bool) : String := if b then "true" else "false"

/-- 整数の型ごとの値（`0`、`1`、最大値、最小値か最上位のビットだけの値、最上位のバイトだけが `1` と違う値、全てのビットが1の値かその隣の値） -/
def intValues (t : IntTy) : List Int :=
  let w := t.width
  [0, 1, t.maxVal,
    if t.signed then t.minVal else 2 ^ (w - 1),
    if w > 8 then 1 + 2 ^ (w - 8) else 3,
    if t.signed then -1 else t.maxVal - 1]

/-- `char` の値（英数字のコード） -/
def charValues : List Int := [97, 98, 122, 65, 48, 57]

/-- 浮動小数の値（符号、`m`、`e` の組で、値は `m × 2^e`）。負の値を入れない型では、負の値の代わりに別の正の値を使う -/
def floatValues (t : FTy) : List (Bool × Nat × Int) :=
  [(false, 0, 0), (false, 3, -1), (false, 5, -1),
    if t.nonNeg then (false, 5, 15) else (true, 5, -1),
    (false, 1, -2),
    if t.nonNeg then (false, 1, 10) else (true, 1, 10)]

/-- `string` の値と、連結で作るときの2つの部分 -/
def textValues : List (String × String) := [("a", "b"), ("c", "d"), ("", ""), ("ab", "c"), ("あ", "い"), ("a", "B")]

/-- 構造体の値（片方のフィールドだけが違う組と、最大値と最小値を含める） -/
def recValues (r : RecTy) : List (List Int) :=
  [[1, 2], [3, 4], [1, 3], [2, 2], [r.fieldTy.maxVal, r.fieldTy.minVal], [-1, 0]]

namespace Elem

/-- Cmのソースでの型の名前（関数や変数の名前の一部にも使う） -/
def name : Elem → String
  | .int t => t.name
  | .bool => "bool"
  | .float t => t.name
  | .text => "string"
  | .record r => r.name

/-- 要素の値（`bool` は2つ、他の型は6つ） -/
def atoms : Elem → List Atom
  | .int .char => charValues.map .n
  | .int t => (intValues t).map .n
  | .bool => [.b false, .b true]
  | .float t => (floatValues t).map fun (neg, m, e) => .f (dyadicBits t.fmt neg m e) (dyadicText neg m e)
  | .text => textValues.map fun (h, t) => .s (h ++ t)
  | .record r => (recValues r).map .r

/-- 番号の指す値（値の数で割った余りの番号の値） -/
def atom (e : Elem) (i : Nat) : Atom := e.atoms.getD (i % e.atoms.length) default

/-- 要素どうしの `==` の結果 -/
def same (e : Elem) (x y : Atom) : Res Bool :=
  match e, x, y with
  | .int t, .n a, .n b => Sequence.intElem t.width a b
  | .bool, .b a, .b b => Sequence.boolElem a b
  | .float t, .f a _, .f b _ => Sequence.floatElem t.fmt a b
  | .text, .s a, .s b => Sequence.textElem a b
  | .record r, .r a, .r b => Sequence.recordElem r.fieldTy.width a b
  | _, _, _ => Sequence.undecided

/-- 値が、この型の値の形をしているかどうか -/
def fits (e : Elem) (x : Atom) : Bool :=
  match e, x with
  | .int t, .n v => t.minVal ≤ v && v ≤ t.maxVal
  | .bool, .b _ => true
  | .float t, .f bits _ => bits < 2 ^ t.fmt.width
  | .text, .s _ => true
  | .record r, .r vs => vs.length == r.fields.length && vs.all fun v => r.fieldTy.minVal ≤ v && v ≤ r.fieldTy.maxVal
  | _, _ => false

/-- 値を、Cmのリテラル（構造体は構造体リテラル）で書く -/
def lit (e : Elem) (x : Atom) : String :=
  match e, x with
  | .int .char, .n v => s!"'{Char.ofNat v.toNat}'"
  | _, .n v => toString v
  | _, .b v => boolText v
  | _, .f _ l => l
  | _, .s v => textLit v
  | .record r, .r vs => s!"{r.name}\{" ++ ", ".intercalate ((r.fields.zip vs).map fun (f, v) => s!"{f}: {v}") ++ "}"
  | _, .r vs => toString vs

/-- 値の説明（不一致の説明に使う） -/
def display (e : Elem) (x : Atom) : String :=
  match x with
  | .f bits l => if l.isEmpty then s!"bits({bits})" else l
  | _ => e.lit x

/-- 要素の番号の並びを、値の並びにする -/
def values (e : Elem) (idx : List Nat) : List Atom := idx.map e.atom

/-- 値の並びの説明 -/
def describe (e : Elem) (xs : List Atom) : String := "[" ++ ", ".intercalate (xs.map e.display) ++ "]"

/-- トップレベルに要る宣言（浮動小数の読み替えの関数、構造体の宣言） -/
def decls : Elem → List String
  | .float t => [t.helper]
  | .record r => [r.decl]
  | _ => []

/-- 整数、`char`、`bool` の型 -/
def ints : List Elem := IntTy.all.map .int ++ [.bool]

/-- 浮動小数の型 -/
def floats : List Elem := FTy.all.map .float

/-- 構造体の型 -/
def recs : List Elem := RecTy.all.map .record

/-- 全ての要素の型 -/
def all : List Elem := ints ++ floats ++ [.text] ++ recs

end Elem

-- 値は、型ごとに6つ（`bool` は2つ）あり、全て違う
#guard Elem.all.all fun e => e.atoms.length == (if e == .bool then 2 else 6)
#guard Elem.all.all fun e => e.atoms.all e.fits
#guard Elem.all.all fun e => e.atoms.all fun x => e.atoms.all fun y =>
  let r := e.same x y
  !r.unspec && r.val == (x == y)
#guard Elem.all.all fun e => (dedup e.atoms).length == e.atoms.length
-- 浮動小数のリテラルは、先頭の3文字までで互いに違う（近い値のリテラルを続けて書かない）
#guard Elem.floats.all fun e =>
  let heads := e.atoms.map fun x => String.ofList ((e.lit x).toList.take 3)
  (dedup heads).length == heads.length
-- 浮動小数の値は、`NaN` でも `-0.0` でもない
#guard FTy.all.all fun t => (Elem.float t).atoms.all fun x =>
  match x with
  | .f bits _ => Sequence.kind t.fmt bits != .nan && bits != 2 ^ (t.fmt.width - 1)
  | _ => false
-- 負の値を入れない型の値は、符号のビットが0である
#guard FTy.all.all fun t => !t.nonNeg || (Elem.float t).atoms.all fun x =>
  match x with
  | .f bits _ => bits < 2 ^ (t.fmt.width - 1)
  | _ => false
-- リテラルの形
#guard (Elem.int .int).atoms.map (Elem.int .int).lit == ["0", "1", "2147483647", "-2147483648", "16777217", "-1"]
#guard (Elem.int .utiny).atoms.map (Elem.int .utiny).lit == ["0", "1", "255", "128", "3", "254"]
#guard (Elem.int .ulong).atoms.map (Elem.int .ulong).lit ==
  ["0", "1", "18446744073709551615", "9223372036854775808", "72057594037927937", "18446744073709551614"]
#guard (Elem.int .char).atoms.map (Elem.int .char).lit == ["'a'", "'b'", "'z'", "'A'", "'0'", "'9'"]
#guard (Elem.float .double).atoms.map (Elem.float .double).lit == ["0.0", "1.5", "2.5", "-2.5", "0.25", "-1024.0"]
#guard (Elem.float .ufloat).atoms.map (Elem.float .ufloat).lit == ["0.0", "1.5", "2.5", "163840.0", "0.25", "1024.0"]
#guard Elem.text.atoms.map Elem.text.lit == ["\"ab\"", "\"cd\"", "\"\"", "\"abc\"", "\"あい\"", "\"aB\""]
#guard (Elem.record .pair).lit (.r [1, 2]) == "Pair{x: 1, y: 2}" && (Elem.record .wide).lit (.r [-1, 0]) == "Wide{a: -1, b: 0}"
-- 最上位のバイトだけが違う値の組がある（下位のバイトだけを比べる誤りを見つけるため）
#guard (Elem.int .int).atoms.contains (.n 1) && (Elem.int .int).atoms.contains (.n (1 + 2 ^ 24))
#guard (Elem.float .double).atoms.contains (.f 0x4004000000000000 "2.5") && (Elem.float .double).atoms.contains (.f 0xC004000000000000 "-2.5")
#guard (Elem.float .udouble).atoms.contains (.f 0x4104000000000000 "163840.0") && (Elem.float .ufloat).atoms.contains (.f 0x48200000 "163840.0")

/-- `==` か `!=` -/
inductive Rel where
  | eq
  | ne
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Rel

/-- Cmのソースでの演算子 -/
def symbol : Rel → String
  | .eq => "=="
  | .ne => "!="

/-- 名前（生成する関数と、検査の名前に使う） -/
def name : Rel → String
  | .eq => "eq"
  | .ne => "ne"

/-- 両方の演算子 -/
def all : List Rel := [.eq, .ne]

/-- 要素の並びどうしの比較の結果 -/
def eval (r : Rel) (e : Elem) (xs ys : List Atom) : Res Bool :=
  match r with
  | .eq => Sequence.eq e.same xs ys
  | .ne => Sequence.ne e.same xs ys

end Rel

/-- 結果を規定しない行が受け付ける表記（`n` 個の `true` か `false` を、空白で区切ったもの） -/
def anyBools (n : Nat) (s : String) : Bool :=
  let ws := s.splitOn " "
  ws.length == n && ws.all fun w => w == "true" || w == "false"

#guard anyBools 2 "true false" && anyBools 2 "false false" && anyBools 1 "true"
#guard !anyBools 2 "true" && !anyBools 2 "true 1" && !anyBools 1 "" && !anyBools 2 "true  false"

/-- 同じ比較を `n` 通りの書き方で求め、結果を1行に並べて出力したときの期待 -/
def resultLine (r : Res Bool) (n : Nat) (what : String) : Line :=
  if r.unspec then Line.unspec "true か false" (anyBools n) what
  else Line.exact (" ".intercalate (List.replicate n (boolText r.val))) what

#guard (resultLine (Sequence.decided true) 2 "x").text == "true true"
#guard (resultLine (Sequence.decided false) 1 "x").text == "false"
#guard (resultLine Sequence.undecided 2 "x").isUnspec && (resultLine Sequence.undecided 2 "x").accepts "false true"

/-- 比較の説明 -/
def explain (e : Elem) (rel : Rel) (xs ys : List Atom) : String :=
  s!"{e.name} の {e.describe xs} {rel.symbol} {e.describe ys}"

/-- 実行時の経路での、要素の値の作り方 -/
inductive Make where
  /-- 表から読む（`string` は、リテラルの表から読む） -/
  | plain
  /-- 別の関数に書いた、同じ内容のリテラルの表から読む（`string` だけに使う） -/
  | second
  /-- 2つの部分を、実行時に連結して作る（`string` だけに使う） -/
  | concat
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 関数の名前に付ける語 -/
def Make.suffix : Make → String
  | .plain => ""
  | .second => "_second"
  | .concat => "_concat"

/-- 要素の型と作り方から決まる、関数の名前の一部 -/
def tag (e : Elem) (m : Make) : String := e.name ++ m.suffix

/-- 実行時の経路で、要素の値を読む書き方 -/
structure Source where
  /-- 値の表（関数の本体の先頭に置く文） -/
  tables : List String
  /-- 番号の式 `i` の指す値の式 -/
  value : String → String
  deriving Inhabited

/-- 表に並べる6つの値（`bool` は2つの値を繰り返す） -/
def cells (e : Elem) : List Atom := (List.range 6).map e.atom

/-- 要素の型と作り方ごとの、値の読み方 -/
def source (e : Elem) (m : Make) : Source :=
  let row := fun (ty : String) (name : String) (xs : List String) => s!"{ty}[{xs.length}] {name} = [{", ".intercalate xs}];"
  match e with
  | .float t =>
    { tables := [row t.bitsTy "atoms" ((cells e).map fun x => match x with | .f bits _ => toString bits | _ => "0")]
      value := fun i => s!"{t.ofBits}(atoms[{i}])" }
  | .text =>
    match m with
    | .concat =>
      { tables := [row "string" "heads" (textValues.map fun (h, _) => textLit h), row "string" "tails" (textValues.map fun (_, t) => textLit t)]
        value := fun i => s!"heads[{i}] + tails[{i}]" }
    | _ =>
      { tables := [row "string" "atoms" ((cells e).map e.lit)]
        value := fun i => s!"atoms[{i}]" }
  | .record r =>
    let cols := r.fields.zipIdx.map fun (f, j) =>
      row r.fieldTy.name s!"col_{f}" ((cells e).map fun x => match x with | .r vs => toString (vs.getD j 0) | _ => "0")
    { tables := cols
      value := fun i => s!"{r.name}\{" ++ ", ".intercalate (r.fields.map fun f => s!"{f}: col_{f}[{i}]") ++ "}" }
  | _ =>
    { tables := [row e.name "atoms" ((cells e).map e.lit)]
      value := fun i => s!"atoms[{i}]" }

#guard (source (.int .tiny) .plain).tables == ["tiny[6] atoms = [0, 1, 127, -128, 3, -1];"]
#guard (source .bool .plain).tables == ["bool[6] atoms = [false, true, false, true, false, true];"]
#guard (source (.float .float) .plain).tables == ["uint[6] atoms = [0, 1069547520, 1075838976, 3223322624, 1048576000, 3296722944];"]
#guard (source (.float .float) .plain).value "c" == "float_of_bits(atoms[c])"
#guard (source .text .plain).tables == ["string[6] atoms = [\"ab\", \"cd\", \"\", \"abc\", \"あい\", \"aB\"];"]
#guard (source .text .concat).tables ==
  ["string[6] heads = [\"a\", \"c\", \"\", \"ab\", \"あ\", \"a\"];", "string[6] tails = [\"b\", \"d\", \"\", \"c\", \"い\", \"B\"];"]
#guard (source .text .concat).value "c" == "heads[c] + tails[c]"
#guard (source (.record .pair) .plain).tables ==
  ["int[6] col_x = [1, 3, 1, 2, 2147483647, -1];", "int[6] col_y = [2, 4, 3, 2, -2147483648, 0];"]
#guard (source (.record .pair) .plain).value "c" == "Pair{x: col_x[c], y: col_y[c]}"
-- 連結で作る文字列は、リテラルの表の文字列と同じ内容になる
#guard textValues.map (fun (h, t) => h ++ t) == Elem.text.atoms.map fun x => match x with | .s v => v | _ => "?"
-- 文字列の値は、英数字とひらがなだけでできている（制御文字と、逃がす文字を含まない）
#guard textValues.all fun (h, t) => (h ++ t).toList.all fun c => c.isAlphanum || (0x3041 ≤ c.toNat && c.toNat ≤ 0x3096)

/-- 番号の並びの集まりを、1本の並びにまとめる -/
def flatten (pool : List (List Nat)) : List Nat := pool.flatMap id

/-- まとめた並びの中での、それぞれの並びの始まりの位置 -/
def offsets (pool : List (List Nat)) : List Nat :=
  (pool.foldl (fun (acc, pos) xs => (acc ++ [pos], pos + xs.length)) (([] : List Nat), 0)).1

#guard offsets [[], [7], [1, 2, 3], []] == [0, 0, 1, 4] && flatten [[], [7], [1, 2, 3], []] == [7, 1, 2, 3]

/-- `int` の固定長の配列の宣言 -/
def intTable (name : String) (xs : List Nat) : String :=
  s!"int[{xs.length}] {name} = [{", ".intercalate (xs.map toString)}];"

/-- 字下げした文 -/
def indented (lines : List String) : List String := lines.map (s!"    {·}")

/-- 関数の宣言（複数の行） -/
def fnDecl (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ indented body ++ ["}"])

end CmVerify.Items.Cm.Op13
