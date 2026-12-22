import CmVerify.Items.Cm.Op09.Cases

/-!
# CM-OP-09 の、ローカル変数でない左辺への複合代入

左辺が、グローバル変数、構造体のフィールド、配列の要素、ポインタ越しのときに、ローカル変数への複合代入と同じ結果になることを確かめる。

- `<左辺の形>_<左辺の型>_<右辺の型>`: 左辺の形と型の組ごとに、検査する全ての演算子を、少数の値の組で確かめる
- `neighbor_<左辺の形>_short_int`: `short` の左辺へ `int` の右辺を複合代入したときに、左辺の後ろに置いた値を書き換えないことを確かめる

左辺の式には副作用を入れない（左辺の評価の回数は、`CM-FLOW-07` が扱う）。
右辺の値は、左辺の型の範囲に収まる小さい値にする（型の組ごとの値の決まり方は、ローカル変数の検査と証明で確かめる）。
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- 名前の付いた浮動小数の値を引く -/
def special (t : FloatTy) (name : String) : Operand :=
  .flt t (((floatSpecials t.fmt).lookup name).getD 0)

/-- 左辺に使う値（4個） -/
def placeLeft (a : NumTy) : List Operand :=
  match a with
  | .int t => ([100, -7, t.maxVal, 1].map (wrap t)).map (Operand.int t)
  | .flt t => ["half", "p24", if t.nonNeg then "onehalf" else "ntwohalf", "tenth"].map (special t)

/--
右辺に使う値（4個）。

- 整数は、どの整数の型の範囲にも収まる値にする
- 浮動小数は、左辺が整数のときに、切り詰めても `0` にならない値にする
- 左辺も浮動小数のときは `0.1` を入れる（単精度の `0.1` と倍精度の `0.1` の積は、右辺を単精度へ丸めてから掛けた結果と、倍精度で掛けてから丸めた結果が違う）
-/
def placeRight (a b : NumTy) : List Operand :=
  match b with
  | .int t => [7, 3, 2, 5].map (Operand.int t)
  | .flt t =>
    let names := if a.isFloat then ["three", "tenth", "onehalf", "tenth"] else ["three", "twonine", "onehalf", "twonine"]
    names.map (special t)

/--
左辺の形ごとに確かめる型の組。

- 左右の型が同じ組、右辺の方が狭い組、整数と浮動小数の組、`float` と `double` の組
- 右辺の方が広い整数の組（`tiny` と `long`、`short` と `int`）は、グローバル変数では別の検査（`neighbor_*`）で確かめる
-/
def placePairs (pl : Place) : List (NumTy × NumTy) :=
  let i := fun (t : IntTy) => NumTy.int t
  let f := fun (t : FloatTy) => NumTy.flt t
  let common := [
    (i .int, i .int), (i .utiny, i .utiny), (i .long, i .int), (i .uint, i .tiny),
    (f .double, f .double), (f .float, f .double), (f .double, i .int), (i .int, f .double) ]
  let narrowing := [(i .tiny, i .long), (i .short, i .int)]
  if pl == .global then common else common ++ narrowing

/-- 左辺の形と型の組について、検査する全ての演算子を、少数の値の組で確かめる検査 -/
def placeCase (pl : Place) (a b : NumTy) : ExecCase :=
  let xs := placeLeft a
  let ys := placeRight a b
  let ops := opsOf a b
  let n := xs.length
  let body := [
    s!"{a.storeTy}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
    s!"{b.storeTy}[{n}] ys = [{", ".intercalate (ys.map (·.store))}];",
    s!"for (int i = 0; i < {n}; i++) \{" ] ++
    ops.map (fun op => s!"    println(\"\{{callExpr pl op a b "xs[i]" "ys[i]"}}\");") ++ ["}"]
  { name := s!"{pl.lead}{tag a b}"
    decls := dedup (ops.flatMap fun op => decls pl op a b)
    body
    expect := (xs.zip ys).flatMap fun (x, y) => ops.map fun op => lineFn pl op x y }

/-- ローカル変数でない左辺の検査の全て -/
def placeCases : List ExecCase :=
  Place.others.flatMap fun pl => (placePairs pl).map fun (a, b) => placeCase pl a b

/-- 後ろに値を2つ置いた構造体（`neighbor_*` の検査で使う） -/
def neighborStruct : String := "struct NeighborFlags { short level; utiny a; utiny b; }"

/-- `short` の `100` から `int` の `1` を引いた値の行（右辺は `int` のリテラルで、演算の結果は `short` へ折り返して書き込まれる。10.3節） -/
def neighborValue (what : String) : Line :=
  Line.exact (toString (Compound.intInt .sub .short .int 100 1).val) s!"{what}の 100 から int の 1 を引いた値"

/-- `short` のグローバル変数への複合代入が、後ろに宣言したグローバル変数を書き換えないことを確かめる検査 -/
def neighborGlobalCase : ExecCase :=
  { name := "neighbor_global_short_int"
    decls := ["short gn_level = 100;", "utiny gn_after_a = 101;", "utiny gn_after_b = 102;"]
    body := ["gn_level -= 1;", "println(\"{gn_level}\");", "println(\"{gn_after_a} {gn_after_b}\");"]
    expect := [neighborValue "short のグローバル変数", Line.exact "101 102" "後ろに宣言したグローバル変数の値"] }

/-- グローバル変数の構造体の `short` のフィールドへの複合代入が、後ろのフィールドを書き換えないことを確かめる検査 -/
def neighborGlobalFieldCase : ExecCase :=
  { name := "neighbor_global_field_short_int"
    decls := [neighborStruct, "NeighborFlags gn_flags = NeighborFlags { level: 100, a: 101, b: 102 };"]
    body := ["gn_flags.level -= 1;", "println(\"{gn_flags.level}\");", "println(\"{gn_flags.a} {gn_flags.b}\");"]
    expect := [neighborValue "グローバル変数の構造体の short のフィールド", Line.exact "101 102" "後ろのフィールドの値"] }

/-- ローカル変数の構造体の `short` のフィールドへの複合代入が、後ろのフィールドを書き換えないことを確かめる検査 -/
def neighborLocalFieldCase : ExecCase :=
  { name := "neighbor_local_field_short_int"
    decls := [neighborStruct]
    body := ["NeighborFlags flags = NeighborFlags { level: 100, a: 101, b: 102 };", "flags.level -= 1;",
      "println(\"{flags.level}\");", "println(\"{flags.a} {flags.b}\");"]
    expect := [neighborValue "ローカル変数の構造体の short のフィールド", Line.exact "101 102" "後ろのフィールドの値"] }

/-- `short` の配列の要素への複合代入が、後ろの要素を書き換えないことを確かめる検査 -/
def neighborElemCase : ExecCase :=
  { name := "neighbor_elem_short_int"
    body := ["short[3] cells = [100, 101, 102];", "cells[0] -= 1;",
      "println(\"{cells[0]}\");", "println(\"{cells[1]} {cells[2]}\");"]
    expect := [neighborValue "short の配列の要素", Line.exact "101 102" "後ろの要素の値"] }

/-- 左辺の後ろに置いた値を書き換えないことを確かめる検査の全て -/
def neighborCases : List ExecCase :=
  [neighborGlobalCase, neighborGlobalFieldCase, neighborLocalFieldCase, neighborElemCase]

end CmVerify.Items.Cm.Op09
