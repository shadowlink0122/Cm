import CmVerify.Item
import CmVerify.Spec.Equal

/-!
# CM-OP-14 で使う値の種類と、値をCmのソースに書く形

構造体のフィールドと、enumのペイロードに置く値の種類（`Kind`）を置く。

- 値の種類ごとに、6つの値を用意し、番号（`0` から `5`）で指す
  - 意味論の値（`CmVerify/Spec/Equal.lean` の `Value`）と、Cmのソースで値を作る式の両方を持つ
- 実行時の経路では、値を、関数の中の表（固定長の配列）から読む
  - 浮動小数の値は、ビット列を整数の表に入れ、ポインタの変換で読み替える（リテラルを並べて書かない）
  - `string` を含む値は、リテラルの表から読む作り方と、2つの部分を実行時に連結する作り方の両方を持つ
- 比較の結果は、同じ比較を幾つかの書き方で求めて、1行に並べて出力する
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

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

/-- 2つの値の比較の結果 -/
def eval (r : Rel) (x y : Equal.Value) : Res Bool :=
  match r with
  | .eq => Equal.eq x y
  | .ne => Equal.ne x y

/-- enumの値と、タグが `tag` のバリアントの名前との比較の結果 -/
def evalTag (r : Rel) (x : Equal.Value) (tag : Nat) : Res Bool :=
  match r with
  | .eq => Equal.tagIs x tag
  | .ne => Equal.tagIsNot x tag

end Rel

/-- `bool` の値を出力したときの表記 -/
def boolText (b : Bool) : String := if b then "true" else "false"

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

/-- 1行に並べて出力する比較の1つ（Cmの式と、その値） -/
structure Cell where
  expr : String
  result : Res Bool

/-- 比較を1行に並べて出力する文 -/
def printCells (cells : List Cell) : String :=
  "println(\"" ++ " ".intercalate (cells.map fun c => "{" ++ c.expr ++ "}") ++ "\");"

/-- 出力された1行が、比較の結果の並びに合うかどうか（結果を規定しない比較は、`true` でも `false` でもよい） -/
def acceptsCells (rs : List (Res Bool)) (s : String) : Bool :=
  let ws := s.splitOn " "
  ws.length == rs.length && (ws.zip rs).all fun (w, r) =>
    if r.unspec then w == "true" || w == "false" else w == boolText r.val

/-- 比較の結果の並びを出力したときの期待（結果を規定しない比較があれば、その位置だけ形を確かめる） -/
def lineOf (rs : List (Res Bool)) (what : String) : Line :=
  if rs.any (·.unspec) then
    let shape := " ".intercalate (rs.map fun r => if r.unspec then "(true か false)" else boolText r.val)
    Line.unspec shape (acceptsCells rs) what
  else Line.exact (" ".intercalate (rs.map fun r => boolText r.val)) what

/-- 比較を1行に並べて出力したときの期待 -/
def cellsLine (cells : List Cell) (what : String) : Line := lineOf (cells.map (·.result)) what

/-- 同じ比較を `n` 通りの書き方で求め、結果を1行に並べて出力したときの期待 -/
def resultLine (r : Res Bool) (n : Nat) (what : String) : Line := lineOf (List.replicate n r) what

#guard printCells [{ expr := "f(x, y)", result := Equal.decided true }, { expr := "x == y", result := Equal.decided true }] ==
  "println(\"{f(x, y)} {x == y}\");"
#guard (resultLine (Equal.decided true) 3 "x").text == "true true true"
#guard (resultLine (Equal.decided false) 1 "x").text == "false"
#guard (resultLine Equal.undecided 2 "x").isUnspec && (resultLine Equal.undecided 2 "x").accepts "false true"
#guard !(resultLine Equal.undecided 2 "x").accepts "false" && !(resultLine Equal.undecided 2 "x").accepts "false 1"
#guard (lineOf [Equal.decided true, Equal.undecided] "x").accepts "true false"
#guard !(lineOf [Equal.decided true, Equal.undecided] "x").accepts "false false"
#guard !(lineOf [Equal.decided true, Equal.undecided] "x").accepts "true  false"

/-- 固定長の配列の宣言（要素は、ソースに書く形の並び） -/
def table (ty name : String) (xs : List String) : String :=
  s!"{ty}[{xs.length}] {name} = [{", ".intercalate xs}];"

/-- `int` の固定長の配列の宣言 -/
def intTable (name : String) (xs : List Nat) : String := table "int" name (xs.map toString)

/-- 字下げした文 -/
def indented (lines : List String) : List String := lines.map (s!"    {·}")

/-- 関数の宣言（複数の行） -/
def fnDecl (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ indented body ++ ["}"])

/-- 番号の並びの集まりを、1本の並びにまとめる -/
def flatten (pool : List (List Nat)) : List Nat := pool.flatMap id

/-- まとめた並びの中での、それぞれの並びの始まりの位置 -/
def offsets (pool : List (List Nat)) : List Nat :=
  (pool.foldl (fun (acc, pos) xs => (acc ++ [pos], pos + xs.length)) (([] : List Nat), 0)).1

#guard offsets [[], [7], [1, 2, 3], []] == [0, 0, 1, 4] && flatten [[], [7], [1, 2, 3], []] == [7, 1, 2, 3]

/-- 値の集まりの全ての組（番号の組） -/
def allPairs (n : Nat) : List (Nat × Nat) :=
  (List.range n).flatMap fun i => (List.range n).map fun j => (i, j)

#guard allPairs 2 == [(0, 0), (0, 1), (1, 0), (1, 1)] && (allPairs 7).length == 49

/--
値の組を順に作って比べる、検査の本体。

- `makeL` と `makeR` は、番号から型 `ty` の値を作る関数の名前（左の値と右の値は、別々の呼び出しで作る）
- `fn` は、2つの値を仮引数で受け取って比べる関数の名前
- 1つの組につき、仮引数で受け取って比べた結果、ローカル変数どうしを比べた結果、配列の要素に入れてから比べた結果を、1行に並べて出力する
-/
def pairBody (ty makeL makeR fn : String) (rel : Rel) (ps : List (Nat × Nat)) : List String := [
  intTable "ls" (ps.map (·.1)),
  intTable "rs" (ps.map (·.2)),
  s!"for (int p = 0; p < {ps.length}; p++) \{",
  s!"    {ty} x = {makeL}(ls[p]);",
  s!"    {ty} y = {makeR}(rs[p]);",
  s!"    {ty}[2] box = [x, y];",
  "    println(\"{" ++ s!"{fn}(x, y)" ++ "} {" ++ s!"x {rel.symbol} y" ++ "} {" ++ s!"box[0] {rel.symbol} box[1]" ++ "}\");",
  "}" ]

#guard pairBody "T" "mk" "mk_joined" "eq_T" .eq [(0, 1)] == [
  "int[1] ls = [0];",
  "int[1] rs = [1];",
  "for (int p = 0; p < 1; p++) {",
  "    T x = mk(ls[p]);",
  "    T y = mk_joined(rs[p]);",
  "    T[2] box = [x, y];",
  "    println(\"{eq_T(x, y)} {x == y} {box[0] == box[1]}\");",
  "}" ]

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
def fmt : FTy → Equal.Format
  | .double | .udouble => Equal.binary64
  | .float | .ufloat => Equal.binary32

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
def dyadicBits (f : Equal.Format) (neg : Bool) (m : Nat) (e : Int) : Nat :=
  let sign := if neg then 2 ^ (f.width - 1) else 0
  if m == 0 then sign
  else
    let p := Nat.log2 m
    let bias : Int := 2 ^ (f.expBits - 1) - 1
    let expo := ((p : Int) + e + bias).toNat
    sign + expo * 2 ^ f.fracBits + (m - 2 ^ p) * 2 ^ (f.fracBits - p)

-- ビット列は、Leanの `Float` と `Float32` が同じ値に付けるビット列と一致する
#guard dyadicBits Equal.binary64 false 3 (-1) == (1.5 : Float).toBits.toNat
#guard dyadicBits Equal.binary64 true 5 (-1) == (-2.5 : Float).toBits.toNat
#guard dyadicBits Equal.binary64 false 1 (-2) == (0.25 : Float).toBits.toNat
#guard dyadicBits Equal.binary64 false 5 15 == (163840.0 : Float).toBits.toNat
#guard dyadicBits Equal.binary64 true 1 10 == (-1024.0 : Float).toBits.toNat
#guard dyadicBits Equal.binary64 false 0 0 == 0 && dyadicBits Equal.binary64 true 0 0 == 0x8000000000000000
#guard dyadicBits Equal.binary32 false 3 (-1) == (1.5 : Float32).toBits.toNat
#guard dyadicBits Equal.binary32 true 5 (-1) == (-2.5 : Float32).toBits.toNat
#guard dyadicBits Equal.binary32 false 1 (-2) == (0.25 : Float32).toBits.toNat
#guard dyadicBits Equal.binary32 false 5 15 == (163840.0 : Float32).toBits.toNat
#guard dyadicBits Equal.binary32 true 1 10 == (-1024.0 : Float32).toBits.toNat

/-- 実行時の経路で、値を読む書き方 -/
structure Source where
  /-- 値の表（関数の本体の先頭に置く文） -/
  tables : List String
  /-- 番号の式 `i` の指す値の式 -/
  value : String → String
  deriving Inhabited

/-- 構造体のフィールドやenumのペイロードに置く値の種類 -/
structure Kind where
  /-- 名前（生成する型と関数の名前の一部に使う） -/
  name : String
  /-- Cmのソースでの型 -/
  ty : String
  /-- トップレベルに要る宣言（構造体、enum、読み替えの関数、スライスを作る関数） -/
  decls : List String := []
  /-- 6つの値（意味論の値） -/
  atoms : List Equal.Value
  /-- 6つの値の説明（不一致の説明に使う） -/
  labels : List String
  /-- 値の読み方 -/
  src : Source
  /-- 同じ値の、別の作り方（`string` を含む値だけが持つ。文字列を実行時の連結で作る） -/
  alt : Option Source := none
  deriving Inhabited

namespace Kind

/-- 番号の指す値 -/
def atom (k : Kind) (i : Nat) : Equal.Value := k.atoms.getD i default

/-- 番号の指す値の説明 -/
def label (k : Kind) (i : Nat) : String := k.labels.getD i "?"

/-- 番号の並びの指す値の説明 -/
def describe (k : Kind) (idx : List Nat) : String := "(" ++ ", ".intercalate (idx.map k.label) ++ ")"

/-- 左右で違う作り方を使うときの、右の作り方（別の作り方が無ければ、同じ作り方） -/
def altOr (k : Kind) : Source := k.alt.getD k.src

end Kind

/-- 整数の型ごとの値（`0`、`1`、最大値、最小値か最上位のビットだけの値、最上位のバイトだけが `1` と違う値、全てのビットが1の値かその隣の値） -/
def intValues (t : IntTy) : List Int :=
  let w := t.width
  [0, 1, t.maxVal,
    if t.signed then t.minVal else 2 ^ (w - 1),
    if w > 8 then 1 + 2 ^ (w - 8) else 3,
    if t.signed then -1 else t.maxVal - 1]

/-- `char` の値（英数字のコード） -/
def charValues : List Int := [97, 98, 122, 65, 48, 57]

/-- 整数と `char` の値を、Cmのリテラルで書く -/
def intLit (t : IntTy) (v : Int) : String :=
  if t == .char then s!"'{Char.ofNat v.toNat}'" else toString v

/-- 整数の型と `char` の値 -/
def intKind (t : IntTy) : Kind :=
  let vals := if t == .char then charValues else intValues t
  let lits := vals.map (intLit t)
  { name := t.name
    ty := t.name
    atoms := vals.map (Equal.Value.int t.width)
    labels := lits
    src := { tables := [table t.name "atoms" lits], value := fun i => s!"atoms[{i}]" } }

/-- `bool` の値（2つの値を繰り返す） -/
def boolKind : Kind :=
  let vals := [false, true, false, true, false, true]
  { name := "bool"
    ty := "bool"
    atoms := vals.map Equal.Value.bool
    labels := vals.map boolText
    src := { tables := [table "bool" "atoms" (vals.map boolText)], value := fun i => s!"atoms[{i}]" } }

/-- 浮動小数の値（符号、`m`、`e` の組で、値は `m × 2^e`）。負の値を入れない型では、負の値の代わりに別の正の値を使う -/
def floatValues (t : FTy) : List (Bool × Nat × Int) :=
  [(false, 0, 0), (false, 3, -1), (false, 5, -1),
    if t.nonNeg then (false, 5, 15) else (true, 5, -1),
    (false, 1, -2),
    if t.nonNeg then (false, 1, 10) else (true, 1, 10)]

/-- 浮動小数の値を、ビット列の表から読む種類（`bits` は6つのビット列、`labels` はその説明） -/
def bitsKind (t : FTy) (name : String) (bits : List Nat) (labels : List String) : Kind :=
  { name
    ty := t.name
    decls := [t.helper]
    atoms := bits.map (Equal.Value.float t.fmt)
    labels
    src := { tables := [table t.bitsTy "atoms" (bits.map toString)], value := fun i => s!"{t.ofBits}(atoms[{i}])" } }

/-- 浮動小数の、普通の値（`NaN` でも `-0.0` でもない値） -/
def floatKind (t : FTy) : Kind :=
  let vals := floatValues t
  bitsKind t t.name (vals.map fun (neg, m, e) => dyadicBits t.fmt neg m e)
    (vals.map fun (neg, m, e) => s!"{if neg then "-" else ""}{m}*2^{e}")

/-- 浮動小数の特別な値のビット列（`1.5`、`0.0`、`-0.0`、`NaN`、別のビット列の `NaN`、正の無限大） -/
def specialBits (t : FTy) : List Nat :=
  let f := t.fmt
  let top := 2 ^ (f.width - 1)
  let inf := (2 ^ f.expBits - 1) * 2 ^ f.fracBits
  let quiet := inf + 2 ^ (f.fracBits - 1)
  [dyadicBits f false 3 (-1), 0, top, quiet, quiet + 1, inf]

/-- 浮動小数の特別な値の説明 -/
def specialLabels : List String := ["1.5", "0.0", "-0.0", "NaN", "NaN'", "inf"]

/-- 浮動小数の、特別な値（`double` と `float` だけに使う） -/
def specialKind (t : FTy) : Kind := bitsKind t s!"{t.name}_special" (specialBits t) specialLabels

#guard specialBits .double == [0x3FF8000000000000, 0, 0x8000000000000000, 0x7FF8000000000000, 0x7FF8000000000001, 0x7FF0000000000000]
#guard specialBits .float == [0x3FC00000, 0, 0x80000000, 0x7FC00000, 0x7FC00001, 0x7F800000]
#guard (specialBits .double).map (Equal.floatKind Equal.binary64) == [.other, .zero, .zero, .nan, .nan, .other]
#guard (specialBits .float).map (Equal.floatKind Equal.binary32) == [.other, .zero, .zero, .nan, .nan, .other]

/-- `string` の値と、連結で作るときの2つの部分 -/
def textValues : List (String × String) := [("a", "b"), ("c", "d"), ("", ""), ("ab", "c"), ("あ", "い"), ("a", "B")]

/-- `string` の値の内容 -/
def textWhole : List String := textValues.map fun (h, t) => h ++ t

/-- `string` の表（リテラルの表と、連結で作るときの2つの部分の表） -/
def textTables : List String := [table "string" "texts" (textWhole.map textLit)]
def textParts : List String :=
  [table "string" "heads" (textValues.map fun (h, _) => textLit h), table "string" "tails" (textValues.map fun (_, t) => textLit t)]

/-- `string` の値（リテラルの表から読む作り方と、実行時の連結で作る作り方） -/
def textKind : Kind :=
  { name := "string"
    ty := "string"
    atoms := textWhole.map Equal.Value.text
    labels := textWhole.map textLit
    src := { tables := textTables, value := fun i => s!"texts[{i}]" }
    alt := some { tables := textParts, value := fun i => s!"heads[{i}] + tails[{i}]" } }

-- 文字列の値は、英数字とひらがなだけでできている（制御文字と、逃がす文字を含まない）
#guard textWhole.all fun s => s.toList.all fun c => c.isAlphanum || (0x3041 ≤ c.toNat && c.toNat ≤ 0x3096)
#guard textWhole == ["ab", "cd", "", "abc", "あい", "aB"]

/-- 2つの整数のフィールドの値の組（片方のフィールドだけが違う組と、最大値と最小値を含める） -/
def pairValues (a b : IntTy) : List (Int × Int) :=
  [(1, 2), (3, 4), (1, 3), (2, 2), (a.maxVal, b.minVal), (-1, 0)]

/-- 2つの整数のフィールドを持つ構造体の値（`how` は `==` の決まり方、`decl` は型の宣言、`fa` と `fb` はフィールドの名前、`ta` と `tb` はフィールドの型） -/
def pairKind (name : String) (how : Equal.How) (decl : String) (fa fb : String) (ta tb : IntTy) (vals : List (Int × Int)) : Kind :=
  { name
    ty := name
    decls := [decl]
    atoms := vals.map fun (x, y) => Equal.Value.record how [.int ta.width x, .int tb.width y]
    labels := vals.map fun (x, y) => s!"{name}\{{fa}: {x}, {fb}: {y}}"
    src :=
      { tables := [table ta.name s!"col_{fa}" (vals.map fun (x, _) => toString x), table tb.name s!"col_{fb}" (vals.map fun (_, y) => toString y)]
        value := fun i => s!"{name}\{{fa}: col_{fa}[{i}], {fb}: col_{fb}[{i}]}" } }

/-- `Eq` を導出した入れ子の構造体（`int` と `long` のフィールド） -/
def innerKind : Kind :=
  pairKind "Inner" .derived "struct Inner with Eq { int x; long y; }" "x" "y" .int .long (pairValues .int .long)

/-- `Eq` を実装していない入れ子の構造体（`int` と `long` のフィールド。フィールドの間に詰め物がある） -/
def plainKind : Kind :=
  pairKind "Plain" .plain "struct Plain { int x; long y; }" "x" "y" .int .long (pairValues .int .long)

/-- `Eq` を実装していない構造体（`int` のフィールド2つ。enumのペイロードで、複数の値を持たせるのに使う） -/
def rectKind : Kind :=
  pairKind "Rect" .plain "struct Rect { int w; int h; }" "w" "h" .int .int (pairValues .int .int)

/-- 鍵（`key`）だけを比べる `operator ==` の宣言 -/
def keyedDecl : String := "\n".intercalate [
  "struct Keyed { int key; int note; }",
  "impl Keyed for Eq {",
  "    operator bool ==(Keyed other) { return self.key == other.key; }",
  "}" ]

/-- 鍵と、鍵でないフィールドの値の組（番号0と3、番号1と4は、鍵が同じで、鍵でないフィールドが違う） -/
def keyedValues : List (Int × Int) := [(1, 10), (2, 20), (3, 30), (1, 99), (2, 77), (4, 40)]

/-- 利用者が `operator ==` を書いた構造体（鍵のフィールドだけを比べる） -/
def keyedKind : Kind :=
  pairKind "Keyed" (.custom [0]) keyedDecl "key" "note" .int .int keyedValues

-- 鍵だけを比べる構造体の値には、鍵が同じで、他のフィールドが違う組がある
#guard (Equal.eq (keyedKind.atom 0) (keyedKind.atom 3)).val && (Equal.eq (keyedKind.atom 1) (keyedKind.atom 4)).val
#guard !(Equal.eq (keyedKind.atom 0) (keyedKind.atom 1)).val && !(Equal.eq (keyedKind.atom 2) (keyedKind.atom 5)).val

/-- `string` と `int` のフィールドを持つ、`Eq` を実装していない構造体の、`int` のフィールドの値 -/
def labelNums : List Int := [1, 1, 2, 1, 3, 1]

/-- `string` と `int` のフィールドを持つ、`Eq` を実装していない構造体 -/
def labelKind : Kind :=
  let nums := table "int" "nums" (labelNums.map toString)
  { name := "Label"
    ty := "Label"
    decls := ["struct Label { string s; int n; }"]
    atoms := (textWhole.zip labelNums).map fun (s, n) => Equal.Value.record .plain [.text s, .int 32 n]
    labels := (textWhole.zip labelNums).map fun (s, n) => s!"Label\{s: {textLit s}, n: {n}}"
    src := { tables := textTables ++ [nums], value := fun i => s!"Label\{s: texts[{i}], n: nums[{i}]}" }
    alt := some { tables := textParts ++ [nums], value := fun i => s!"Label\{s: heads[{i}] + tails[{i}], n: nums[{i}]}" } }

/--
種類 `e` の値1つと `int` の値1つをフィールドに持つ構造体（`derived` が真なら `Eq` を導出し、偽なら `Eq` を実装しない）。
`int` のフィールドの値は、番号ごとに `nums` で決める。
-/
def boxKind (name : String) (derived : Bool) (e : Kind) (nums : List Int) : Kind :=
  let table := table "int" "nums" (nums.map toString)
  let how : Equal.How := if derived then .derived else .plain
  let wrap : Source → Source := fun src =>
    { tables := src.tables ++ [table], value := fun i => s!"{name}\{v: {src.value i}, n: nums[{i}]}" }
  { name
    ty := name
    decls := e.decls ++ [s!"struct {name}{if derived then " with Eq" else ""} \{ {e.ty} v; int n; }"]
    atoms := (e.atoms.zip nums).map fun (v, n) => Equal.Value.record how [v, .int 32 n]
    labels := (e.labels.zip nums).map fun (v, n) => s!"{name}\{v: {v}, n: {n}}"
    src := wrap e.src
    alt := e.alt.map wrap }

/-- `double` と `int` のフィールドを持つ、`Eq` を実装していない構造体（浮動小数は普通の値だけ） -/
def readingKind : Kind := boxKind "Reading" false (floatKind .double) labelNums

/-- 詰め物のある構造体の値（`tiny`、`long`、`tiny` の順のフィールド） -/
def gapValues : List (Int × Int × Int) :=
  [(1, 2, 3), (1, 2, 4), (0, 2, 3), (1, -1, 3), (127, -9223372036854775808, -128), (-1, 72340172838076673, -1)]

/-- 詰め物のある、`Eq` を実装していない構造体 -/
def gapKind : Kind :=
  { name := "Gap"
    ty := "Gap"
    decls := ["struct Gap { tiny head; long body; tiny tail; }"]
    atoms := gapValues.map fun (h, b, t) => Equal.Value.record .plain [.int 8 h, .int 64 b, .int 8 t]
    labels := gapValues.map fun (h, b, t) => s!"Gap\{head: {h}, body: {b}, tail: {t}}"
    src :=
      { tables := [
          table "tiny" "col_head" (gapValues.map fun (h, _, _) => toString h),
          table "long" "col_body" (gapValues.map fun (_, b, _) => toString b),
          table "tiny" "col_tail" (gapValues.map fun (_, _, t) => toString t) ]
        value := fun i => s!"Gap\{head: col_head[{i}], body: col_body[{i}], tail: col_tail[{i}]}" } }

/-- 値を明示した、値だけのenumのバリアント -/
def toneNames : List String := ["Low", "Mid", "High", "Top", "Deep", "Far"]

/-- 値を明示した、値だけのenum -/
def toneDecl : String := "enum Tone { Low = 1, Mid = 2, High = 4, Top = 8, Deep = 16, Far = 32 }"

/-- 値だけのenumの値（タグは、バリアントの番号） -/
def toneKind : Kind :=
  { name := "Tone"
    ty := "Tone"
    decls := [toneDecl]
    atoms := (List.range 6).map fun i => Equal.Value.variant i none
    labels := toneNames.map (s!"Tone::{·}")
    src := { tables := [table "Tone" "atoms" (toneNames.map (s!"Tone::{·}"))], value := fun i => s!"atoms[{i}]" } }

/-- ペイロード付きのenum（入れ子のペイロードに使う）の値 -/
def optValues : List (Option Int) := [some 5, some 6, none, some 0, some (-1), some 2147483647]

/-- ペイロード付きのenum（`None` のタグは `0`、`Some` のタグは `1`） -/
def optKind : Kind :=
  let lit := fun (v : Option Int) => match v with
    | some n => s!"Opt::Some({n})"
    | none => "Opt::None"
  { name := "Opt"
    ty := "Opt"
    decls := ["enum Opt { None, Some(int) }"]
    atoms := optValues.map fun v => match v with
      | some n => Equal.Value.variant 1 (some (.int 32 n))
      | none => Equal.Value.variant 0 none
    labels := optValues.map lit
    src := { tables := [table "Opt" "atoms" (optValues.map lit)], value := fun i => s!"atoms[{i}]" } }

/-- 配列の値の集まり（要素の番号の並び。長さ3と長さ2） -/
def arrayParts (n : Nat) : List (List Nat) :=
  if n == 2 then [[0, 1], [3, 1], [0, 3], [1, 0], [4, 5], [5, 4]]
  else [[0, 1, 2], [3, 1, 2], [0, 1, 3], [1, 2, 0], [4, 5, 4], [5, 4, 5]]

/-- 要素の値の読み方 `src` から、長さ `n` の配列の値の読み方を作る（`parts` は、配列ごとの要素の番号の並び） -/
def arraySource (src : Source) (n : Nat) (parts : List (List Nat)) : Source :=
  { tables := src.tables ++ [intTable "parts" (flatten parts)]
    value := fun i => "[" ++ ", ".intercalate ((List.range n).map fun j => src.value s!"parts[{i} * {n} + {j}]") ++ "]" }

/-- 要素の種類 `e` の、長さ `n` の固定長の配列（`parts` は、6つの配列の要素の番号の並び） -/
def arrayKindWith (e : Kind) (n : Nat) (parts : List (List Nat)) : Kind :=
  { name := s!"{e.name}_x{n}"
    ty := s!"{e.ty}[{n}]"
    decls := e.decls
    atoms := parts.map fun idx => Equal.Value.seq (idx.map e.atom)
    labels := parts.map fun idx => "[" ++ ", ".intercalate (idx.map e.label) ++ "]"
    src := arraySource e.src n parts
    alt := e.alt.map (arraySource · n parts) }

/-- 要素の種類 `e` の、長さ `n`（2か3）の固定長の配列 -/
def arrayKind (e : Kind) (n : Nat) : Kind := arrayKindWith e n (arrayParts n)

/-- 番号0の値と、番号 `i` の値を並べた、長さ2の並びの集まり（浮動小数の特別な値を、配列とスライスの要素に置くのに使う） -/
def wrapParts : List (List Nat) := (List.range 6).map fun i => [0, i]

/-- スライスの値の集まり（要素の番号の並び。基準、基準の先頭の部分、末尾だけが違う並び、空、基準を先頭に持つ長い並び、先頭だけが違う並び） -/
def sliceParts : List (List Nat) := [[0, 1, 2], [0, 1], [0, 1, 3], [], [0, 1, 2, 0], [3, 1, 2]]

/-- 番号 `k` のスライスを作る関数（空のスライスへ、表の値を1つずつ `push` する。`parts` は、スライスごとの要素の番号の並び） -/
def sliceMaker (fn ty : String) (src : Source) (parts : List (List Nat)) : String :=
  fnDecl s!"{ty}[] {fn}(int k)" (
    src.tables ++ [
      intTable "starts" (offsets parts),
      intTable "lens" (parts.map (·.length)),
      intTable "items" (flatten parts),
      s!"{ty}[] r = [];",
      "for (int i = 0; i < lens[k]; i++) {",
      "    int c = items[starts[k] + i];",
      s!"    r.push({src.value "c"});",
      "}",
      "return r;" ])

/-- 要素の種類 `e` のスライス（`ty` は、スライスの型の書き方。enumのペイロードでは、型の別名を渡す） -/
def sliceKindAs (e : Kind) (name ty : String) (extra : List String) (parts : List (List Nat)) : Kind :=
  let fn := s!"slice_{e.name}"
  { name
    ty
    decls := e.decls ++ extra ++ [sliceMaker fn e.ty e.src parts] ++
      (match e.alt with
       | some a => [sliceMaker s!"{fn}_joined" e.ty a parts]
       | none => [])
    atoms := parts.map fun idx => Equal.Value.seq (idx.map e.atom)
    labels := parts.map fun idx => "[" ++ ", ".intercalate (idx.map e.label) ++ "]"
    src := { tables := [], value := fun i => s!"{fn}({i})" }
    alt := e.alt.map fun _ => { tables := [], value := fun i => s!"{fn}_joined({i})" } }

/-- 要素の種類 `e` のスライス -/
def sliceKind (e : Kind) : Kind := sliceKindAs e s!"{e.name}_slice" s!"{e.ty}[]" [] sliceParts

/-- 番号0の値と、番号 `i` の値を並べた、長さ2のスライス（浮動小数の特別な値に使う） -/
def sliceWrapKind (e : Kind) : Kind := sliceKindAs e s!"{e.name}_slice" s!"{e.ty}[]" [] wrapParts

/-- `int` のスライスを、型の別名で書いたもの（enumのペイロードには、スライスの型を直接書けない） -/
def intListKind : Kind := sliceKindAs (intKind .int) "IntList" "IntList" ["typedef IntList = int[];"] sliceParts

/-- 番号 `n` の値を作る関数の名前（`joined` は、文字列を実行時の連結で作る作り方） -/
def atomMaker (k : Kind) (joined : Bool) : String := s!"make_{k.name}{if joined then "_joined" else ""}"

/-- 番号 `n` の値を作る関数 -/
def atomMakerDecl (k : Kind) (joined : Bool) : String :=
  let src := if joined then k.altOr else k.src
  fnDecl s!"{k.ty} {atomMaker k joined}(int n)" (src.tables ++ [s!"{k.ty} r = {src.value "n"};", "return r;"])

/-- 種類 `k` の値を仮引数で受け取って比べる関数の名前 -/
def atomFn (k : Kind) (rel : Rel) : String := s!"{rel.name}_{k.name}"

/-- 種類 `k` の値を仮引数で受け取って比べる関数 -/
def atomFnDecl (k : Kind) (rel : Rel) : String :=
  s!"bool {atomFn k rel}({k.ty} x, {k.ty} y) \{ return x {rel.symbol} y; }"

/--
種類 `k` の値どうしを、直接 `==` か `!=` で比べる検査（6つの値の全ての組）。

- `pre` は、検査の名前の先頭に付ける語
- `mixed` が真のときは、左の値をリテラルから、右の値を実行時の連結から作る（`string` を含む種類だけ）
-/
def directCase (pre : String) (k : Kind) (rel : Rel) (mixed : Bool) : ExecCase :=
  let ps := allPairs k.atoms.length
  { name := s!"{pre}_{rel.name}_{k.name}{if mixed then "_mixed" else ""}"
    decls := k.decls ++ dedup [atomMakerDecl k false, atomMakerDecl k mixed] ++ [atomFnDecl k rel]
    body := pairBody k.ty (atomMaker k false) (atomMaker k mixed) (atomFn k rel) rel ps
    expect := ps.map fun (i, j) =>
      resultLine (rel.eval (k.atom i) (k.atom j)) 3 s!"{k.label i} {rel.symbol} {k.label j}" }

/-- 種類 `k` の値どうしを直接比べる検査（両方の演算子。別の作り方を持つ種類は、作り方を混ぜた検査も足す） -/
def directCases (pre : String) (k : Kind) : List ExecCase :=
  Rel.all.flatMap fun rel => [directCase pre k rel false] ++ (if k.alt.isSome then [directCase pre k rel true] else [])

-- 値は、種類ごとに6つあり、説明も6つある
#guard ((IntTy.all.map intKind) ++ [boolKind, textKind, innerKind, plainKind, rectKind, keyedKind, labelKind, readingKind, gapKind, toneKind, optKind,
    intListKind, arrayKind (intKind .int) 3, arrayKind textKind 2, sliceKind textKind] ++ FTy.all.map floatKind ++ [specialKind .double, specialKind .float]).all
  fun k => k.atoms.length == 6 && k.labels.length == 6
-- 表の形
#guard (intKind .tiny).src.tables == ["tiny[6] atoms = [0, 1, 127, -128, 3, -1];"]
#guard (intKind .ulong).src.tables == ["ulong[6] atoms = [0, 1, 18446744073709551615, 9223372036854775808, 72057594037927937, 18446744073709551614];"]
#guard (intKind .char).src.tables == ["char[6] atoms = ['a', 'b', 'z', 'A', '0', '9'];"]
#guard boolKind.src.tables == ["bool[6] atoms = [false, true, false, true, false, true];"]
#guard (floatKind .float).src.tables == ["uint[6] atoms = [0, 1069547520, 1075838976, 3223322624, 1048576000, 3296722944];"]
#guard (floatKind .float).src.value "c" == "float_of_bits(atoms[c])"
#guard textKind.src.tables == ["string[6] texts = [\"ab\", \"cd\", \"\", \"abc\", \"あい\", \"aB\"];"]
#guard (textKind.altOr).tables ==
  ["string[6] heads = [\"a\", \"c\", \"\", \"ab\", \"あ\", \"a\"];", "string[6] tails = [\"b\", \"d\", \"\", \"c\", \"い\", \"B\"];"]
#guard (textKind.altOr).value "c" == "heads[c] + tails[c]"
#guard innerKind.src.tables == ["int[6] col_x = [1, 3, 1, 2, 2147483647, -1];", "long[6] col_y = [2, 4, 3, 2, -9223372036854775808, 0];"]
#guard innerKind.src.value "c" == "Inner{x: col_x[c], y: col_y[c]}"
#guard labelKind.altOr.value "c" == "Label{s: heads[c] + tails[c], n: nums[c]}"
#guard toneKind.src.tables == ["Tone[6] atoms = [Tone::Low, Tone::Mid, Tone::High, Tone::Top, Tone::Deep, Tone::Far];"]
#guard optKind.src.tables == ["Opt[6] atoms = [Opt::Some(5), Opt::Some(6), Opt::None, Opt::Some(0), Opt::Some(-1), Opt::Some(2147483647)];"]
#guard (arrayKind (intKind .int) 3).ty == "int[3]" && (arrayKind (intKind .int) 3).name == "int_x3"
#guard (arrayKind (intKind .int) 3).src.value "c" == "[atoms[parts[c * 3 + 0]], atoms[parts[c * 3 + 1]], atoms[parts[c * 3 + 2]]]"
#guard (arrayKind textKind 2).altOr.value "c" == "[heads[parts[c * 2 + 0]] + tails[parts[c * 2 + 0]], heads[parts[c * 2 + 1]] + tails[parts[c * 2 + 1]]]"
#guard (sliceKind (intKind .int)).ty == "int[]" && (sliceKind (intKind .int)).src.value "c" == "slice_int(c)"
#guard (sliceKind textKind).altOr.value "c" == "slice_string_joined(c)"
#guard intListKind.ty == "IntList" && intListKind.decls.head? == some "typedef IntList = int[];"
#guard readingKind.decls.getLast? == some "struct Reading { double v; int n; }"
#guard readingKind.src.value "c" == "Reading{v: double_of_bits(atoms[c]), n: nums[c]}"
#guard (boxKind "Meter" true (specialKind .double) [1, 1, 1, 1, 1, 1]).decls.getLast? == some "struct Meter with Eq { double v; int n; }"
#guard (arrayKindWith (specialKind .double) 2 wrapParts).src.value "c" ==
  "[double_of_bits(atoms[parts[c * 2 + 0]]), double_of_bits(atoms[parts[c * 2 + 1]])]"
#guard (sliceWrapKind (specialKind .float)).name == "float_special_slice"
#guard sliceMaker "slice_int" "int" (intKind .int).src sliceParts == "\n".intercalate [
  "int[] slice_int(int k) {",
  "    int[6] atoms = [0, 1, 2147483647, -2147483648, 16777217, -1];",
  "    int[6] starts = [0, 3, 5, 8, 8, 12];",
  "    int[6] lens = [3, 2, 3, 0, 4, 3];",
  "    int[15] items = [0, 1, 2, 0, 1, 0, 1, 3, 0, 1, 2, 0, 3, 1, 2];",
  "    int[] r = [];",
  "    for (int i = 0; i < lens[k]; i++) {",
  "        int c = items[starts[k] + i];",
  "        r.push(atoms[c]);",
  "    }",
  "    return r;",
  "}" ]

end CmVerify.Items.Cm.Op14
