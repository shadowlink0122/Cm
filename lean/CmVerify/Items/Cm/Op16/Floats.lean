import CmVerify.Items.Cm.Op16.Places

/-!
# CM-OP-16 の、浮動小数の式

浮動小数の定数の式を、整数の式と同じ場所に書いて確かめる。

- 値は、分母が2のべきの数だけを使う（10進のリテラルで正確に書ける）
- 値は、ビット列にして出力して比べる
- 浮動小数の定数は、どれも有効数字が6桁以内のものにする（有効数字6桁まで同じで値の違う定数を続けて変換すると、`-O1` 以上で後の変換の結果が先の結果に置き換わる不具合があるので、その形を作らない）
- 宣言の型は、式の型と同じにする（整数の式で浮動小数のグローバル変数を初期化する形は、別の検査で確かめる）
- 結果がNaNになる演算と、負の値を入れない型（`ufloat`、`udouble`）に負の値が現れる演算は、入れない
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 浮動小数の値 `num / 2^k` -/
def fl (t : Float.FloatTy) (num : Int) (k : Nat := 0) : Expr := .flt t (dyadic t.fmt num k)

/-- 四則と単項の `-`（割り切れない割り算を含む） -/
def floatArithExprs (t : Float.FloatTy) : List Expr :=
  let a := fl t 3 1      -- 1.5
  let b := fl t (-9) 2   -- -2.25
  let c := fl t 3 2      -- 0.75
  let d := fl t 7 1      -- 3.5
  let e := fl t 6        -- 6.0
  let f := fl t 2001 1   -- 1000.5
  let g := fl t (-31) 2  -- -7.75
  [ .bin .add a b, .bin .sub a b, .bin .mul a b, .bin .div a b, .bin .div e a, .bin .div c e,
    .un .neg a, .un .neg b, .bin .add (.bin .mul a c) d, .bin .sub f (.bin .div e c), .bin .mul g g,
    .bin .div (.bin .add a d) (.un .neg c) ]

/-- 負の値を入れない型の四則（被演算子も結果も負にならないもの） -/
def floatUnsignedExprs (t : Float.FloatTy) : List Expr :=
  let a := fl t 3 1
  let c := fl t 3 2
  let d := fl t 7 1
  let e := fl t 6
  [ .bin .add d d, .bin .mul a c, .bin .div e a, .bin .sub d a, .bin .div a e, .bin .add (.bin .mul d c) e ]

/-- 浮動小数の比較 -/
def floatCmpExprs : List Expr :=
  let a := fl .double 3 1
  let b := fl .double (-9) 2
  let c := fl .double 3 2
  let x := fl .float 3 1
  let y := fl .float 3 2
  [ .cmp .lt a b, .cmp .gt a b, .cmp .le a a, .cmp .ge b a, .cmp .eq a a, .cmp .ne a b,
    .cmp .eq (.bin .add a c) (fl .double 9 2), .cmp .lt (.un .neg a) b,
    .cmp .lt y x, .cmp .ge y x, .cmp .eq (.bin .mul x y) (fl .float 9 3), .cmp .ne x x ]

/-- 整数と浮動小数の間の `as` と、浮動小数どうしの `as` -/
def floatCastEntries : List Entry :=
  let d := Ty.flt .double
  let f := Ty.flt .float
  [ { ty := d, expr := .cast d (n .int 7) },
    { ty := d, expr := .cast d (n .int (-5)) },
    { ty := d, expr := .cast d (n .int (hi .int)) },
    { ty := d, expr := .cast d (n .long (2 ^ 53 + 1)) },
    { ty := d, expr := .cast d (n .uint 4000000000) },
    { ty := d, expr := .cast d (n .ulong (hi .ulong)) },
    { ty := f, expr := .cast f (n .int 16777217) },
    { ty := f, expr := .cast f (n .int 7) },
    { ty := .int .int, expr := .cast (.int .int) (fl .double (-9) 2) },
    { ty := .int .int, expr := .cast (.int .int) (fl .double 7 1) },
    { ty := .int .long, expr := .cast (.int .long) (fl .double (-31) 2) },
    { ty := .int .uint, expr := .cast (.int .uint) (fl .double 2001 1) },
    { ty := .int .tiny, expr := .cast (.int .tiny) (fl .double (-9) 2) },
    { ty := .int .int, expr := .cast (.int .int) (fl .float 7 1) },
    { ty := f, expr := .cast f (fl .double (-9) 2) },
    { ty := f, expr := .cast f (fl .double 2001 1) },
    { ty := d, expr := .cast d (fl .float 3 2) },
    { ty := d, expr := .cast d (.bin .mul (.cast d (n .int 3)) (fl .double 3 1)) },
    { ty := .int .int, expr := .cast (.int .int) (.bin .mul (fl .double 7 1) (fl .double 3 1)) } ]

/-- 浮動小数のまとまり -/
def floatGroups : List Group :=
  [ groupOf "float_arith_double" (.flt .double) (floatArithExprs .double),
    groupOf "float_arith_float" (.flt .float) (floatArithExprs .float),
    groupOf "float_arith_udouble" (.flt .udouble) (floatUnsignedExprs .udouble),
    groupOf "float_arith_ufloat" (.flt .ufloat) (floatUnsignedExprs .ufloat),
    groupOf "float_compare" .bool floatCmpExprs,
    { name := "float_cast", entries := floatCastEntries } ]

-- 全ての式は、値が決まる（規定しない式は無い）
#guard floatGroups.all fun g => g.entries.all fun e => e.usable && !e.isUnspec
-- `1.5 + (-2.25)` は `-0.75`、`1.5 / (-2.25)` は割り切れないので丸める
#guard ((floatArithExprs .double).take 4).map (fun e => initValue [] (.flt .double) e) == [
  .val (.flt .double 0xBFE8000000000000), .val (.flt .double 0x400E000000000000),
  .val (.flt .double 0xC00B000000000000), .val (.flt .double 0xBFE5555555555555) ]
-- 整数から浮動小数への変換は、正確に表せない値を最も近い値（同じ近さなら偶数）へ丸める
#guard (floatCastEntries.map (·.value)).take 8 == [
  .val (.flt .double 0x401C000000000000), .val (.flt .double 0xC014000000000000), .val (.flt .double 0x41DFFFFFFFC00000),
  .val (.flt .double 0x4340000000000000), .val (.flt .double 0x41EDCD6500000000), .val (.flt .double 0x43F0000000000000),
  .val (.flt .float 0x4B800000), .val (.flt .float 0x40E00000) ]
-- 浮動小数から整数への変換は、ゼロの方向へ切り捨てる
#guard ((floatCastEntries.drop 8).take 6).map (·.value) == [
  .val (.num (.known .int) (bitsOf 32 (-2))), .val (.num (.known .int) 3), .val (.num (.known .long) (bitsOf 64 (-7))),
  .val (.num (.known .uint) 1000), .val (.num (.known .tiny) (bitsOf 8 (-2))), .val (.num (.known .int) 3) ]
-- 浮動小数の定数は、どれも有効数字が6桁以内である（値が違えば、有効数字6桁までのどこかが違う）
#guard floatGroups.all fun g => g.entries.all fun e => (leaves e.expr).all fun l =>
  match l with
  | .flt t bits =>
    let digits := ((floatText t.fmt bits).toList.filter (·.isDigit)).dropWhile (· == '0')
    (digits.reverse.dropWhile (· == '0')).length ≤ 6
  | _ => true

end CmVerify.Items.Cm.Op16
