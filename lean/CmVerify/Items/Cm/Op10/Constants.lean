import CmVerify.Items.Cm.Op10.Cases

/-!
# CM-OP-10 の、定数だけで決まる `++` と `--`

リテラルで初期化したローカル変数への `++` と `--` を確かめる（最適化で、コンパイル時の計算に置き換わる経路）。

- `lit_<前置か後置>_<向き>_<型>`: 文として書いた演算の後の、変数の値
- `lit_<前置か後置>_<向き>_value_<型>`: 式として使った演算の、式の値
- `lit_<前置か後置>_<向き>_after_<型>`: 式として使った演算の後の、変数の値

浮動小数のリテラルは、変数の型で正確に表せる10進の表記だけを使う。
値を1つ確かめるたびに出力するので、浮動小数のリテラルどうしの間には、出力の関数の呼び出しが入る。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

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

/-- 2進で正確に表せる10進のリテラル（分子と分母で値を渡す。`negZero` は `-0.0` のとき真にする） -/
def floatLitOf (t : FTy) (text : String) (num : Int) (den : Nat) (negZero : Bool := false) : Lit :=
  { text, value := .flt t (Spec.Float.ofRat t.fmt num den negZero) }

/--
リテラルで確かめる整数の値。

- `5`、`0`、`-1`
- 型の幅の半分で桁上がりと桁借りが起きる値
- 型の最大値と最小値と、その隣の値（最大値への `++` と最小値への `--` は、後置の式の値だけを規定する）
-/
def intLits (t : IntTy) : List Lit :=
  let h : Int := 2 ^ (t.width / 2)
  (dedup ([5, 0, -1, h - 1, h, t.maxVal - 1, t.maxVal, t.minVal + 1, t.minVal].map (wrap t))).map (intLitOf t)

/--
リテラルで確かめる浮動小数の値。

- `0.5`、`1.5`、`0.0`、`1.0`、`0.125`、`1024.0`
- `16777216.0`（`2^24`。単精度では、`1.0` を足しても値が変わらない）
- `9007199254740992.0`（`2^53`。倍精度でも、`1.0` を足しても値が変わらない）
- `-2.5` と `-0.0`（負の値を入れない型では使わない）
-/
def floatLits (t : FTy) : List Lit :=
  let common := [
    floatLitOf t "0.5" 1 2, floatLitOf t "1.5" 3 2, floatLitOf t "0.0" 0 1, floatLitOf t "1.0" 1 1,
    floatLitOf t "0.125" 1 8, floatLitOf t "1024.0" 1024 1,
    floatLitOf t "16777216.0" 16777216 1, floatLitOf t "9007199254740992.0" 9007199254740992 1 ]
  let negative := [floatLitOf t "-2.5" (-5) 2, floatLitOf t "-0.0" 0 1 true]
  if t.nonNeg then common else common ++ negative

/-- 型のリテラル -/
def litsOf (t : NumTy) : List Lit :=
  match t with
  | .int it => intLits it
  | .flt ft => floatLits ft

/-- 確かめる値の種類の説明 -/
def shapeLabel : Shape → String
  | .stmt => "文の後の変数の値"
  | .value => "式の値"
  | .after => "式の後の変数の値"

/-- 値ごとに、リテラルで初期化した変数を宣言し、演算を1回行って、結果を出力する検査 -/
def litCase (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) : ExecCase :=
  let lits := litsOf t
  let stmts := lits.zipIdx.flatMap fun (l, k) =>
    let a := s!"a{k}"
    let y := s!"y{k}"
    let e := Step.expr f d a
    let decl := s!"{t.name} {a} = {l.text};"
    match sh with
    | .stmt => [decl, s!"{e};", s!"println(\"\{{t.shown a}}\");"]
    | .value => [decl, s!"{t.name} {y} = {e};", s!"println(\"\{{t.shown y}}\");"]
    | .after => [decl, s!"{t.name} {y} = {e};", s!"println(\"\{{t.shown a}}\");"]
  { name := s!"lit_{f.name}_{d.name}{sh.mid}_{t.name}"
    decls := t.helpers
    body := stmts
    expect := lits.map fun l =>
      lineOf s!"{t.name} の {l.text} への {Step.expr f d "x"} の{shapeLabel sh}" (result f d sh l.value) }

/-- 型 `t` の、リテラルで初期化した変数の検査（前置と後置、2つの向き、3種類の値） -/
def litCases (t : NumTy) : List ExecCase :=
  Fix.all.flatMap fun f => Dir.all.flatMap fun d => Shape.all.map fun sh => litCase f d sh t

-- リテラルの表記と値が合っている（浮動小数は、表記を分数として読んだ値のビット列と同じ）
#guard (floatLits .double).map (·.text) ==
  ["0.5", "1.5", "0.0", "1.0", "0.125", "1024.0", "16777216.0", "9007199254740992.0", "-2.5", "-0.0"]
#guard ((floatLits .double).map (·.value)).contains (.flt .double 0x4340000000000000)
#guard ((floatLits .float).map (·.value)).contains (.flt .float 0x5A000000)
#guard ((floatLits .double).map (·.value)).contains (.flt .double 0x8000000000000000)
#guard (floatLits .udouble).length == 8
-- 整数のリテラルは、型の範囲に収まっている
#guard NumTy.intTypes.all fun t => (intLits t).all fun l =>
  match l.value with
  | .int _ v => t.minVal ≤ v && v ≤ t.maxVal && l.text == toString v
  | .flt _ _ => false

end CmVerify.Items.Cm.Op10
