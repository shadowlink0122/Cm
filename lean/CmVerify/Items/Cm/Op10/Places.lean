import CmVerify.Items.Cm.Op10.Cases

/-!
# CM-OP-10 の、対象の置き場所ごとの検査

`++` と `--` の対象が、ローカル変数、仮引数、グローバル変数、構造体のフィールド、配列の要素、ポインタ越しのときに、同じ結果になることを確かめる。

- `<置き場所>_<前置か後置>_<向き>_<型>`: 置き場所ごとに、文の後の変数の値、式の値、式の後の変数の値を、少数の値で確かめる
- `neighbor_<置き場所>_<前置か後置>_<向き>_<型>`: 幅の狭い整数への演算が、前後に置いた値を書き換えないことを確かめる

対象の式には副作用を入れない（対象の式の評価の回数は、`CM-FLOW-07` が扱う）。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 置き場所ごとに、3種類の値を返す関数を、少数の値で確かめる検査 -/
def placeCase (pl : Place) (f : Fix) (d : Dir) (t : NumTy) : ExecCase :=
  let xs := placeValues t
  let n := xs.length
  { name := s!"{pl.lead}{f.name}_{d.name}_{t.name}"
    decls := dedup (Shape.all.flatMap fun sh => decls pl f d sh t)
    body :=
      [ s!"{t.storeTy}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
        s!"for (int i = 0; i < {n}; i++) \{" ] ++
      Shape.all.map (fun sh => s!"    println(\"\{{callExpr pl f d sh t "xs[i]"}}\");") ++
      ["}"]
    expect := xs.flatMap fun x => Shape.all.map fun sh => lineFn pl f d sh x }

/-- 型 `t` の、置き場所ごとの検査の全て（置き場所5種 × 前置と後置 × 2つの向き） -/
def placeCases (t : NumTy) : List ExecCase :=
  (Place.others t).flatMap fun pl => Fix.all.flatMap fun f => Dir.all.map fun d => placeCase pl f d t

/-- 前後に値を置く場所 -/
inductive Around where
  /-- 前後に宣言したグローバル変数 -/
  | global
  /-- グローバル変数の構造体の、前後のフィールド -/
  | globalField
  /-- ローカル変数の構造体の、前後のフィールド -/
  | field
  /-- 配列の、前後の要素 -/
  | elem
  deriving Repr, BEq, Inhabited

/-- 検査の名前に入れる語 -/
def Around.tag : Around → String
  | .global => "global"
  | .globalField => "global_field"
  | .field => "field"
  | .elem => "elem"

/-- 対象のフィールドの前後に `utiny` のフィールドを置いた構造体 -/
def rowStruct (t : IntTy) : String :=
  s!"struct StepRow_{t.name} \{ utiny lead; {t.name} level; utiny a; utiny b; }"

/--
幅の狭い整数への `++` と `--` が、前後に置いた値を書き換えないことを確かめる検査。
対象の値は `100` で、前後には `71`、`72`、`73` を置く。
`useValue` が真のときは、演算を式として使い、式の値も出力する。
-/
def neighborCase (ar : Around) (f : Fix) (d : Dir) (useValue : Bool) (t : IntTy) : ExecCase :=
  let tag := s!"{ar.tag}_{f.name}_{d.name}{if useValue then "_value" else ""}_{t.name}"
  let ty := t.name
  let x : Operand := .int t 100
  -- トップレベルの宣言、検査の初めの文、対象の式、前後の値を出力する文、前後の値の行
  let (tops, setup, target, printAround, around) : List String × List String × String × String × String :=
    match ar with
    | .global =>
      ( [s!"utiny gn_{tag}_lead = 71;", s!"{ty} gn_{tag}_level = 100;", s!"utiny gn_{tag}_a = 72;", s!"utiny gn_{tag}_b = 73;"],
        [], s!"gn_{tag}_level", s!"println(\"\{gn_{tag}_lead} \{gn_{tag}_a} \{gn_{tag}_b}\");", "71 72 73" )
    | .globalField =>
      ( [rowStruct t, s!"StepRow_{ty} gn_{tag} = StepRow_{ty} \{ lead: 71, level: 100, a: 72, b: 73 };"],
        [], s!"gn_{tag}.level", s!"println(\"\{gn_{tag}.lead} \{gn_{tag}.a} \{gn_{tag}.b}\");", "71 72 73" )
    | .field =>
      ( [rowStruct t], [s!"StepRow_{ty} row = StepRow_{ty} \{ lead: 71, level: 100, a: 72, b: 73 };"],
        "row.level", "println(\"{row.lead} {row.a} {row.b}\");", "71 72 73" )
    | .elem =>
      ( [], [s!"{ty}[3] cells = [71, 100, 72];"],
        "cells[1]", "println(\"{cells[0]} {cells[2]}\");", "71 72" )
  let e := Step.expr f d target
  let r := resultVar f
  let what := s!"{ty} の 100 への {Step.expr f d "x"}"
  let aroundLine := Line.exact around "前後に置いた値"
  if useValue then
    { name := s!"neighbor_{tag}"
      decls := tops
      body := setup ++ [s!"{ty} {r} = {e};", s!"println(\"\{{r}}\");", s!"println(\"\{{target}}\");", printAround]
      expect := [lineOf s!"{what} の式の値" (valued f d x), lineOf s!"{what} の後の値" (stored d x), aroundLine] }
  else
    { name := s!"neighbor_{tag}"
      decls := tops
      body := setup ++ [s!"{e};", s!"println(\"\{{target}}\");", printAround]
      expect := [lineOf s!"{what} の後の値" (stored d x), aroundLine] }

/--
前後に置いた値を書き換えないことを確かめる検査の全て。
グローバル変数を対象にした後置の演算は、文として書く（後置の式の値は、`CmVerify/Items/Cm/Op10/Counters.lean` で確かめる）。
-/
def neighborCases : List ExecCase := [
  neighborCase .global .post .inc false .short,
  neighborCase .global .pre .dec true .tiny,
  neighborCase .global .post .dec false .ushort,
  neighborCase .global .pre .inc false .utiny,
  neighborCase .globalField .pre .inc false .short,
  neighborCase .globalField .post .dec true .utiny,
  neighborCase .field .pre .inc true .tiny,
  neighborCase .field .post .dec false .ushort,
  neighborCase .elem .post .inc true .short,
  neighborCase .elem .pre .dec false .utiny ]

end CmVerify.Items.Cm.Op10
