import CmVerify.Items.Cm.Op09.Cases

/-!
# CM-OP-09 の、定数だけで決まる複合代入

両辺の値がコンパイル時に分かる複合代入を確かめる（最適化で、コンパイル時の計算に置き換わる経路）。

- `lit_<演算>_<左辺の型>_<右辺の型>`: リテラルで初期化した変数どうしの複合代入
- `const_<演算>_<左辺の型>_<右辺の型>`: 右辺を `const` の変数にした複合代入
- `direct_<演算>_<左辺の型>_<リテラルの型>`: 右辺にリテラルを直接書いた複合代入（リテラルの型は `int`、`long`、`double`）

浮動小数のリテラルは、変数の型で正確に表せる10進の表記だけを使う。
値の組の1つ分の文の中では、有効数字6桁まで同じで値の違う浮動小数の定数を使わない（値の組と値の組の間には、出力の関数の呼び出しが入る）。
`long` と `ulong` を `float` へ変換する組では、倍精度を経由すると丸めが2回になる値を使わない。
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- リテラルで書く値 -/
structure Lit where
  /-- Cmのソースでの表記 -/
  text : String
  value : Operand
  deriving Inhabited

/-- 整数のリテラル（型の範囲に収めてから書く） -/
def intLitOf (t : IntTy) (v : Int) : Lit :=
  let x := wrap t v
  { text := toString x, value := .int t x }

/-- 2進で正確に表せる10進のリテラル（分子と分母で値を渡す） -/
def floatLitOf (t : FloatTy) (text : String) (num : Int) (den : Nat) : Lit :=
  { text, value := .flt t (Spec.Float.ofRat t.fmt num den false) }

/-- 浮動小数のリテラルの候補（表記、分子、分母） -/
abbrev FloatText := String × Int × Nat

/-- 型に合うリテラルにする（負の値を入れない型では、負の値の代わりに `alt` を使う） -/
def litOf (t : NumTy) (i : Int) (f : FloatText) (alt : FloatText) : Lit :=
  match t with
  | .int it => intLitOf it i
  | .flt ft =>
    let (text, num, den) := if ft.nonNeg && f.2.1 < 0 then alt else f
    floatLitOf ft text num den

/-- 64ビットの浮動小数の型かどうか -/
def isWideFloat : NumTy → Bool
  | .int _ => false
  | .flt t => t.fmt.width == 64

/--
リテラルで確かめる値の組。

- 整数どうしの組
  - 最大値、最小値と `-1`、右辺の最大値を含める
  - 右辺の方が広い組では、左辺の型へ折り返すと `2` になる右辺（左辺の型の幅より上のビットが1つ立った値）を含める
- 浮動小数を含む組
  - 整数の側と浮動小数の側の値を両方持たせ、型に合う方を使う
  - 左辺が整数のときに、切り詰めで値が変わる `1.5` と `-2.5` を含める
  - 右辺が64ビットの浮動小数の型のときは、単精度で表せない `33554434.0` を含める（単精度の `1.0` に足すと、右辺を単精度へ丸めてから足した結果と、倍精度で足してから丸めた結果が違う）
-/
def litPairs (a b : NumTy) : List (Lit × Lit) :=
  match a, b with
  | .int ta, .int tb =>
    let raw : List (Int × Int) :=
      [(7, 2), (-7, 2), (ta.maxVal, 1), (1, tb.maxVal), (ta.minVal, -1), (-100, 33)] ++
      (if tb.width > ta.width then [(7, 2 ^ ta.width + 2)] else [])
    (dedup (raw.map fun (x, y) => (wrap ta x, wrap tb y))).map fun (x, y) => (intLitOf ta x, intLitOf tb y)
  | _, _ =>
    let raw : List ((Int × FloatText) × (Int × FloatText)) := [
      ((7, ("16777216.0", 16777216, 1)), (1, ("1.0", 1, 1))),
      ((-7, ("0.5", 1, 2)), (3, ("3.0", 3, 1))),
      ((100, ("-2.5", -5, 2)), (2, ("1.5", 3, 2))),
      ((9, ("3.0", 3, 1)), (-7, ("-2.5", -5, 2))),
      ((40, ("1.5", 3, 2)), (5, ("0.5", 1, 2))) ] ++
      (if isWideFloat b then [((7, ("1.0", 1, 1)), (0, ("33554434.0", 33554434, 1)))] else [])
    raw.map fun ((ia, fa), (ib, fb)) => (litOf a ia fa ("1.5", 3, 2), litOf b ib fb ("2.5", 5, 2))

/-- 定数の渡し方 -/
inductive Route where
  /-- 両辺を、リテラルで初期化した変数にする -/
  | lit
  /-- 右辺を `const` の変数にする -/
  | const
  /-- 右辺にリテラルを直接書く -/
  | direct
  deriving Repr, BEq, Inhabited

/-- 検査の名前の先頭の語 -/
def Route.lead : Route → String
  | .lit => "lit"
  | .const => "const"
  | .direct => "direct"

/--
値の組ごとに、変数を宣言し、複合代入を1回行って、結果を出力する検査。
ゼロ除算で止まる組と、止まるかどうかが決まらない組は使わない。
-/
def constCase (r : Route) (op : BinOp) (a b : NumTy) (pairs : List (Lit × Lit)) : ExecCase :=
  let uses := (pairs.filter fun (_, y) => usableRhs op a y.value).zipIdx
  let sym := Compound.symbol op
  let stmts := uses.flatMap fun ((x, y), k) =>
    let lhs := s!"{a.name} a{k} = {x.text};"
    let body := match r with
      | .lit => [lhs, s!"{b.name} b{k} = {y.text};", s!"a{k} {sym} b{k};"]
      | .const => [s!"const {b.name} k{k} = {y.text};", lhs, s!"a{k} {sym} k{k};"]
      | .direct => [lhs, s!"a{k} {sym} {y.text};"]
    body ++ [s!"println(\"\{{a.shown s!"a{k}"}}\");"]
  { name := s!"{r.lead}_{op.name}_{tag a b}"
    decls := a.helpers
    body := stmts
    expect := uses.map fun ((x, y), _) =>
      lineOf s!"{a.name} の {x.text} {sym} {b.name} の {y.text}" x.value (assign op x.value y.value) }

/-- リテラルで初期化した変数どうしの検査と、右辺を `const` にした検査（左辺の型が `a` の全ての組） -/
def litCases (a : NumTy) : List ExecCase :=
  NumTy.all.flatMap fun b =>
    (opsOf a b).flatMap fun op => [constCase .lit op a b (litPairs a b), constCase .const op a b (litPairs a b)]

/--
右辺に直接書くリテラル。

- 整数のリテラルの型は、`int` に収まれば `int`、収まらなければ `long` として扱う
- 浮動小数のリテラルの型は `double` として扱う（どの値も単精度で正確に表せるので、リテラルを左辺の型に合わせて読んでも、結果は変わらない）
- `int` のリテラルの `33` は、シフト量にしたときに、リテラルの型を `int` としても左辺の型としても、演算の幅で割った余りが同じになる
- `int` のリテラルの `65538` は、16ビット以下の型へ折り返すと `2` になる
- `long` のリテラルの `4294967298` は、32ビット以下の型へ折り返すと `2` になる
-/
def directLits : List (NumTy × List Lit) :=
  let d := FloatTy.double
  [ (.int .int, [2, 7, 33, -1, 65538].map (intLitOf .int)),
    (.int .long, [4294967298, 4294967303, 9223372036854775807, -4294967289].map (intLitOf .long)),
    (.flt d, [floatLitOf d "2.5" 5 2, floatLitOf d "1.5" 3 2, floatLitOf d "3.0" 3 1, floatLitOf d "0.5" 1 2]) ]

/-- 右辺にリテラルを直接書く検査で、左辺に使う値 -/
def directLeft (a : NumTy) : List Lit :=
  match a with
  | .int t => [100, -7, t.maxVal, t.minVal].map (intLitOf t)
  | .flt t =>
    [floatLitOf t "16777216.0" 16777216 1, floatLitOf t "0.5" 1 2,
      if t.nonNeg then floatLitOf t "3.0" 3 1 else floatLitOf t "-2.5" (-5) 2, floatLitOf t "1.0" 1 1]

/-- 右辺にリテラルを直接書く検査（左辺の型が `a` の、リテラルの型と演算子ごと） -/
def directCases (a : NumTy) : List ExecCase :=
  directLits.flatMap fun (b, ys) =>
    -- 左辺の値と右辺のリテラルを、順にずらして組にする
    let xs := directLeft a
    let pairs := ys.zipIdx.flatMap fun (y, j) =>
      [((xs.drop (j % xs.length)).headD default, y), ((xs.drop ((j + 1) % xs.length)).headD default, y)]
    (opsOf a b).map fun op => constCase .direct op a b pairs

end CmVerify.Items.Cm.Op09
