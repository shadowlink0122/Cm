import CmVerify.Items.Cm.Op16.Floats
import CmVerify.Str

/-!
# CM-OP-16 の、整数と浮動小数の間の暗黙の変換

初期化子の値の種類（整数か浮動小数か）と、宣言の型の種類が違う宣言を確かめる。
初期化子の値は、宣言の型へ変換してから格納する（値は、`as` で変換した場合と同じである）。

- 10.3節が変換を入れると定める文脈（初期化、引数、`return`、構造体のフィールド）に書く
- 配列の要素には書かない（10.3節が、変換を入れる文脈に挙げていない）
- スカラのグローバル変数とグローバルの `const` で、今のコンパイラがコンパイルできない形は、1つの式だけの検査にする
- 浮動小数の定数は、どれも有効数字が6桁以内のものにする（`Floats.lean` と同じ理由）
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 整数の式を、浮動小数の宣言へ入れる -/
def kindIntToFloat : List Entry :=
  let d := Ty.flt .double
  let f := Ty.flt .float
  [ { ty := d, expr := n .int 7 },
    { ty := d, expr := .un .neg (n .int 7) },
    -- 整数の割り算の商（`3`）を変換する
    { ty := d, expr := bop .int .div 7 2 },
    { ty := d, expr := bop .int .add 3 4 },
    -- 符号なしの型の、最上位のビットが立った値
    { ty := d, expr := n .uint 4000000000 },
    { ty := d, expr := n .ulong (hi .ulong) },
    -- 正確に表せない値は、最も近い値へ丸める
    { ty := d, expr := n .long (2 ^ 53 + 1) },
    { ty := f, expr := n .int 7 },
    { ty := f, expr := n .int 16777217 },
    { ty := f, expr := bop .int .mul 5 5 } ]

/-- 浮動小数の値（1つのリテラルか、1つの `const` の参照）を、整数の宣言へ入れる -/
def kindFloatToInt : List Entry :=
  [ { ty := .int .int, expr := fl .double 5 1 },
    { ty := .int .int, expr := fl .double (-9) 2 },
    { ty := .int .uint, expr := fl .double 2001 1 },
    { ty := .int .long, expr := fl .double (-31) 2 },
    { ty := .int .tiny, expr := fl .double 7 1 },
    { ty := .int .int, expr := fl .float 7 1 } ]

/-- 演算を含む浮動小数の式を、整数の宣言へ入れる -/
def kindFloatExprToInt : List Entry :=
  [ { ty := .int .int, expr := .un .neg (fl .double 9 2) },
    { ty := .int .long, expr := .bin .mul (fl .double 7 1) (fl .double 3 1) },
    { ty := .int .tiny, expr := .bin .mul (fl .double (-31) 2) (fl .double 1) },
    { ty := .int .uint, expr := .bin .add (fl .double 2001 1) (fl .double 3 1) },
    { ty := .int .int, expr := .bin .div (fl .double 7 1) (fl .double 3 2) } ]

/-- 幅の違う浮動小数の宣言へ入れる -/
def kindWidth : List Entry :=
  [ { ty := .flt .float, expr := fl .double 3 2 },
    { ty := .flt .double, expr := fl .float 3 2 },
    -- `double` の商を `float` へ丸める
    { ty := .flt .float, expr := .bin .div (fl .double 1) (fl .double 3) },
    { ty := .flt .double, expr := .bin .div (fl .float 1) (fl .float 3) },
    { ty := .flt .float, expr := .un .neg (fl .double 2001 1) } ]

/-- 種類の違う宣言のまとまり -/
def kindGroups : List Group :=
  [ { name := "kind_int_to_float", entries := kindIntToFloat, scalarGlobal := false, arrayElem := false },
    { name := "kind_float_to_int", entries := kindFloatToInt, scalarGlobal := false, arrayElem := false },
    { name := "kind_float_expr_to_int", entries := kindFloatExprToInt, arrayElem := false },
    { name := "kind_width", entries := kindWidth, arrayElem := false } ]

/--
スカラのグローバル変数とグローバルの `const` に書く、1つの式だけの検査（経路と、式）。
今のコンパイラがコンパイルできない形なので、検査ごとに別のまとまりにする。
-/
def kindSingles : List (Route × Group) :=
  let d := Ty.flt .double
  let f := Ty.flt .float
  let one := fun (name : String) (e : Entry) => ({ name, entries := [e] } : Group)
  [ ({ place := .gvar, literal := true }, one "kind_double_int" { ty := d, expr := n .int 7 }),
    ({ place := .gconst, literal := true }, one "kind_double_int" { ty := d, expr := n .int 7 }),
    ({ place := .gvar, literal := true }, one "kind_float_int" { ty := f, expr := n .int 7 }),
    ({ place := .gvar, literal := true }, one "kind_double_negative" { ty := d, expr := .un .neg (n .int 7) }),
    ({ place := .gvar, literal := true }, one "kind_double_quotient" { ty := d, expr := bop .int .div 7 2 }),
    ({ place := .gvar }, one "kind_double_unsigned" { ty := d, expr := n .uint 4000000000 }),
    ({ place := .gvar, literal := true }, one "kind_int_double" { ty := .int .int, expr := fl .double 5 1 }) ]

/-- 1つの式だけの検査 -/
def kindSingleCases : List ExecCase := kindSingles.map fun (r, g) => caseOf r g

-- 全ての式は、値が決まる
#guard kindGroups.all fun g => g.entries.all fun e => e.usable && !e.isUnspec
#guard kindSingles.all fun (_, g) => g.entries.all fun e => e.usable && !e.isUnspec
-- 整数から浮動小数: `7.0`、`-7.0`、`3.0`、`7.0`、`4000000000.0`、`2^64`、`2^53`、`float` の `7.0`、`16777216.0`、`25.0`
#guard kindIntToFloat.map (·.value) == [
  .val (.flt .double 0x401C000000000000), .val (.flt .double 0xC01C000000000000), .val (.flt .double 0x4008000000000000),
  .val (.flt .double 0x401C000000000000), .val (.flt .double 0x41EDCD6500000000), .val (.flt .double 0x43F0000000000000),
  .val (.flt .double 0x4340000000000000), .val (.flt .float 0x40E00000), .val (.flt .float 0x4B800000),
  .val (.flt .float 0x41C80000) ]
-- 浮動小数から整数は、ゼロの方向へ切り捨てる
#guard kindFloatToInt.map (fun e => (lineOf e.ty "" e.value).text) == ["2", "-2", "1000", "-7", "3", "3"]
#guard kindFloatExprToInt.map (fun e => (lineOf e.ty "" e.value).text) == ["-2", "5", "-7", "1002", "4"]
-- 幅の違う浮動小数: `float` の `0.75`、`double` の `0.75`、`float` へ丸めた `1/3`、`float` の `1/3` を `double` にした値、`float` の `-1000.5`
#guard kindWidth.map (·.value) == [
  .val (.flt .float 0x3F400000), .val (.flt .double 0x3FE8000000000000), .val (.flt .float 0x3EAAAAAB),
  .val (.flt .double 0x3FD5555560000000), .val (.flt .float 0xC47A2000) ]
-- 浮動小数の定数は、どれも有効数字が6桁以内である
#guard (kindGroups ++ kindSingles.map (·.2)).all fun g => g.entries.all fun e => (leaves e.expr).all fun l =>
  match l with
  | .flt t bits =>
    let digits := ((floatText t.fmt bits).toList.filter (·.isDigit)).dropWhile (· == '0')
    (digits.reverse.dropWhile (· == '0')).length ≤ 6
  | _ => true
-- スカラのグローバルの初期化子と、配列の要素に書かないまとまり
#guard (casesOf { place := .gvar } kindGroups).map (·.name) == ["gvar_kind_float_expr_to_int", "gvar_kind_width"]
#guard (casesOf { place := .gelem } kindGroups).isEmpty
#guard (casesOf { place := .gfield } kindGroups).length == 4
-- 1つの式だけの検査の形
#guard kindSingleCases.map (·.name) == [
  "gvarlit_kind_double_int", "gconstlit_kind_double_int", "gvarlit_kind_float_int", "gvarlit_kind_double_negative",
  "gvarlit_kind_double_quotient", "gvar_kind_double_unsigned", "gvarlit_kind_int_double" ]
#guard kindSingleCases.map (fun c => c.decls.getLast?) == [
  some "double gvarlit_kind_double_int_0 = 7;", some "const double gconstlit_kind_double_int_0 = 7;",
  some "float gvarlit_kind_float_int_0 = 7;", some "double gvarlit_kind_double_negative_0 = -7;",
  some "double gvarlit_kind_double_quotient_0 = 7 / 2;", some "double gvar_kind_double_unsigned_0 = K_uint_4000000000;",
  some "int gvarlit_kind_int_double_0 = 2.5;" ]
-- 種類の違う宣言を、構造体のフィールド、ローカル変数、仮引数で計算する関数に書く形
#guard ((caseOf { place := .gfield } (kindGroups.headD default)).decls.drop 2).take 2 ==
  ["struct Box_double { double v; long tail; }", "Box_double gfield_kind_int_to_float_0 = Box_double { v: K_int_7, tail: 77 };"]
#guard ((caseOf { place := .localVar, literal := true } (kindGroups.headD default)).body.take 2) ==
  ["double locallit_kind_int_to_float_0 = 7;", "println(\"{bits_of_double(locallit_kind_int_to_float_0)}\");"]
#guard ((caseOf { place := .param } (kindGroups.headD default)).decls.filter (Str.hasSub · "param_kind_int_to_float_2")) ==
  ["double param_kind_int_to_float_2(int p0, int p1) { return p0 / p1; }"]

end CmVerify.Items.Cm.Op16
