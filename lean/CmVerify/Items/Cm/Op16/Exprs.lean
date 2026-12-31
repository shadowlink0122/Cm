import CmVerify.Items.Cm.Op16.Types

/-!
# CM-OP-16 の、整数と `bool` と `char` の式

定数の式を、演算の種類と型ごとのまとまりに分けて並べる。
値は、型の境界（最大、最小、`0`、`-1`）と、その近くの値を使う。

- あふれる `+`、`-`、`*` と、符号付きの負のシフト量は、値を規定しない式として入れる（宣言の型の値の表記であることだけを確かめる）
- 最小値を `-1` で割る式（10.10節）、単項の `-` と `~`（10.11節）、型の幅以上のシフト量（10.1節）は、値が決まる式として入れる
- 符号なしの型の、最上位のビットが立った値の割り算、剰余、比較、右シフトを入れる（符号付きの64ビットで計算すると結果が変わる）
- 既知の不具合に当たる式は、当たらない式と別のまとまりにする（まとまりごとに1つの検査になるので、失敗する検査と成功する検査が分かれる）
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 型の最小値 -/
def lo (t : IntTy) : Int := t.minVal

/-- 型の最大値 -/
def hi (t : IntTy) : Int := t.maxVal

/-- 最上位のビットだけが立った値（符号付きの型では最小値） -/
def top (t : IntTy) : Int := if t.signed then t.minVal else 2 ^ (t.width - 1)

/-- 全てのビットが立った値（符号付きの型では `-1`） -/
def ones (t : IntTy) : Int := if t.signed then -1 else t.maxVal

/-- 1つおきにビットが立った値（`0x55…`） -/
def p55 (t : IntTy) : Int := (2 ^ t.width - 1) / 3

/-- `0x55…` のビットを反転した値（`0xAA…`） -/
def pAA (t : IntTy) : Int := if t.signed then -(p55 t) - 1 else 2 * p55 t

/-- 最上位のビットが立った、バイトごとに違う値 -/
def pat1 (t : IntTy) : Int :=
  let bits : Int := 0x8091A2B3C4D5E6F7 / 2 ^ (64 - t.width)
  if t.signed then bits - 2 ^ t.width else bits

/-- 最上位のビットが立っていない、バイトごとに違う値 -/
def pat2 (t : IntTy) : Int := 0x7FEDCBA987654321 / 2 ^ (64 - t.width)

#guard [IntTy.tiny, .utiny, .short, .uint, .long].map p55 == [85, 85, 21845, 1431655765, 6148914691236517205]
#guard [IntTy.tiny, .utiny, .int].map pAA == [-86, 170, -1431655766]
#guard [IntTy.tiny, .utiny, .short, .ushort, .int, .uint].map pat1 == [-128, 128, -32623, 32913, -2137939277, 2157028019]
#guard pat1 .long == -9182379272246532361 && pat1 .ulong == 9264364801463019255
#guard [IntTy.tiny, .ushort, .int, .ulong].map pat2 == [127, 32749, 2146290601, 9218247941278745377]
#guard IntTy.all.all fun t => lo t ≤ pat1 t && pat1 t ≤ hi t && lo t ≤ pat2 t && pat2 t ≤ hi t && lo t ≤ pAA t && pAA t ≤ hi t

/-- 同じ型どうしの二項演算 -/
def bop (t : IntTy) (op : BinOp) (x y : Int) : Expr := .bin op (n t x) (n t y)

/-- `+`、`-`、`*`（あふれる式を含む） -/
def arithExprs (t : IntTy) : List Expr :=
  let b := bop t
  if t.signed then [
    b .add (hi t - 1) 1, b .add (lo t + 1) (-1), b .add (-1) 1, b .add (hi t) 1, b .add (lo t) (-1),
    b .sub (lo t + 1) 1, b .sub (hi t) (hi t), b .sub (-1) (lo t), b .sub (lo t) 1, b .sub 0 (lo t),
    b .mul (hi t) 1, b .mul (lo t) 1, b .mul (-1) (-1), b .mul (hi t / 2) 2, b .mul (lo t / 2) 2,
    b .mul (lo t) (-1), b .mul (hi t) 2 ]
  else [
    b .add (hi t - 1) 1, b .add (hi t - 5) 5, b .add 0 (hi t), b .add (top t) (top t - 1), b .add (hi t) 1,
    b .sub (hi t) (hi t), b .sub (hi t) 1, b .sub 5 5, b .sub (top t) 1, b .sub 0 1,
    b .mul (hi t) 1, b .mul (hi t / 2) 2, b .mul 0 (hi t), b .mul (top t) 1, b .mul (hi t) 2 ]

/--
`/` と `%`。
符号付きの型は、最小値を `-1` で割る式を含む（`long` は、`wrap` が偽のときに除く）。
符号なしの型は、最上位のビットが立っていない値だけを使う。
-/
def divmodExprs (t : IntTy) (wrap : Bool := true) : List Expr :=
  let b := bop t
  if t.signed then
    (if wrap then [b .div (lo t) (-1), b .mod (lo t) (-1)] else []) ++ [
      b .div (lo t) 1, b .div (hi t) (-1), b .div (lo t + 1) (-1), b .div (hi t) (hi t), b .div (lo t) (hi t),
      b .div (-7) 2, b .div 7 (-2), b .div (lo t) 2,
      b .mod (-7) 3, b .mod 7 (-3), b .mod (hi t) 2, b .mod (lo t) 3, b .mod (lo t) (hi t) ]
  else [
    b .div (top t - 1) 1, b .div (top t - 1) 2, b .div (top t - 1) (top t - 1), b .div (top t - 2) (top t - 1), b .div 100 7,
    b .mod (top t - 1) 7, b .mod (top t - 1) (top t - 1), b .mod (top t - 2) (top t - 1), b .mod 100 7 ]

/-- 符号なしの型の、最上位のビットが立った値の `/` と `%` -/
def divmodTopExprs (t : IntTy) : List Expr :=
  let b := bop t
  [ b .div (hi t) 1, b .div (hi t) 2, b .div (hi t) (hi t), b .div (hi t - 1) (hi t), b .div (top t) 3, b .div (hi t) 7,
    b .div (top t + 5) (top t),
    b .mod (hi t) 7, b .mod (top t) 3, b .mod (hi t) (hi t), b .mod (hi t - 1) (hi t), b .mod (top t + 5) (top t) ]

/-- `&`、`|`、`^` -/
def bitsExprs (t : IntTy) : List Expr :=
  let b := bop t
  [ b .band (hi t) (top t), b .band (ones t) (p55 t), b .band (pAA t) (p55 t), b .band (pat1 t) (pat2 t),
    b .bor (top t) 1, b .bor (p55 t) (pAA t), b .bor 0 (hi t), b .bor (pat1 t) (pat2 t),
    b .bxor (hi t) (top t), b .bxor (ones t) (hi t), b .bxor (p55 t) (p55 t), b .bxor (pAA t) (p55 t), b .bxor (pat1 t) (pat2 t) ]

/-- `<<` と `>>`（型の幅以上のシフト量を含む。符号付きの型は、負のシフト量も含む） -/
def shiftExprs (t : IntTy) : List Expr :=
  let b := bop t
  let w : Int := t.width
  [ b .shl 1 0, b .shl 1 1, b .shl 1 (w - 1), b .shl 1 w, b .shl 1 (w + 1), b .shl 3 (2 * w + 2), b .shl (hi t) 1,
    b .shl (ones t) (w - 1), b .shl (pat2 t) 4,
    b .shr (top t) 1, b .shr (top t) (w - 1), b .shr (ones t) w, b .shr (hi t) (w + 1), b .shr (hi t) 1, b .shr (top t) 4,
    b .shr (ones t) (w - 1), b .shr (pat1 t) 3 ] ++
  (if t.signed then [b .shl 1 (-1), b .shr (lo t) (-1)] else [])

/-- 単項の `-` と `~` -/
def unaryExprs (t : IntTy) : List Expr :=
  let u := fun (op : UnOp) (x : Int) => Expr.un op (n t x)
  [ u .neg (top t), u .neg (hi t), u .neg 0, u .neg 1, u .neg 5, u .neg (pat1 t),
    u .bnot 0, u .bnot (hi t), u .bnot (top t), u .bnot 5, u .bnot (pat1 t) ] ++
  (if t.signed then [u .neg (-1), u .bnot (-1)] else [])

/-- 比較（符号なしの型と `char` は、最上位のビットが立った値を含む） -/
def cmpExprs (t : IntTy) : List Expr :=
  let c := fun (op : CmpOp) (x y : Int) => Expr.cmp op (n t x) (n t y)
  if t.signed then [
    c .lt (lo t) (hi t), c .gt (lo t) (hi t), c .le (hi t) (lo t), c .ge (hi t) (lo t), c .lt (-1) 0, c .ge (-1) 0,
    c .eq (lo t) (lo t), c .ne (lo t) (lo t), c .le (lo t) (lo t), c .gt 0 (-1), c .eq (-1) (hi t), c .ne (-1) (hi t) ]
  else [
    c .gt (top t) 1, c .lt (top t) 1, c .ge (hi t) 0, c .le (hi t) 0, c .lt 1 (top t), c .gt (top t) (top t - 1),
    c .le (top t) (top t - 1), c .eq (hi t) (hi t), c .ne (hi t) (hi t), c .eq (top t) 0, c .ne (top t) 0, c .ge (top t) (top t) ]

/-- `true` -/
def tt : Expr := .bool true

/-- `false` -/
def ff : Expr := .bool false

/-- `bool` どうしの `==` と `!=` -/
def cmpBoolExprs : List Expr :=
  [ .cmp .eq tt ff, .cmp .ne tt ff, .cmp .eq tt tt, .cmp .ne tt tt, .cmp .eq ff ff, .cmp .ne ff ff ]

/-- 整数と `char` の型 `s` から、`ds` の他の型への `as` -/
def castEntries (ds : List IntTy) (s : IntTy) : List Entry :=
  (ds.filter (· != s)).flatMap fun d =>
    [pat1 s, pat2 s].map fun v => { ty := .int d, expr := .cast (.int d) (n s v) }

/-- 整数と `char` の型 `s` から `bool` への `as`（下位の8ビットが `0` の値を含む） -/
def toBoolExprs (s : IntTy) : List Expr :=
  ([0, 1, pat1 s] ++ (if s.width > 8 then [256] else [])).map fun v => Expr.cast .bool (n s v)

/-- `bool` から整数の型 `d` への `as` -/
def fromBoolEntries (d : IntTy) : List Entry := [tt, ff].map fun b => { ty := .int d, expr := .cast (.int d) b }

/-- `&&`、`||`、`!` の、被演算子の値の全ての組 -/
def logicExprs : List Expr :=
  [ .land tt tt, .land tt ff, .land ff tt, .land ff ff,
    .lor tt tt, .lor tt ff, .lor ff tt, .lor ff ff,
    .lnot tt, .lnot ff, .lnot (.land tt ff), .lnot (.lor ff ff), .land (.lnot ff) (.lor ff tt) ]

/-- 比較を被演算子にした論理演算 -/
def logicCmpExprs : List Expr :=
  [ .land (.cmp .gt (n .uint 4000000000) (n .uint 3)) (.cmp .lt (n .int (lo .int)) (n .int (-1))),
    .lor (.cmp .lt (n .long 5) (n .long (-5))) (.cmp .eq (n .tiny (-1)) (n .tiny (-1))),
    .land (.lnot (.cmp .ge (n .ushort 60000) (n .ushort 7))) tt,
    .lor ff (.land tt (.cmp .ne (n .ulong (hi .ulong)) (n .ulong 0))),
    .cmp .eq (.land tt ff) (.lor ff ff),
    .lnot (.cmp .gt (n .char 200) (n .char 97)) ]

/-- 三項演算子が選ぶ2つの値 -/
def condPair (ty : Ty) : Expr × Expr :=
  match ty with
  | .int .char => (n .char 97, n .char 200)
  | .int t => (n t (hi t), n t (top t))
  | .bool => (tt, ff)
  | .flt t => (.flt t 0, .flt t 0)

/-- 条件が定数の三項演算子（条件は、リテラル、比較、`!`） -/
def condEntries (tys : List Ty) : List Entry :=
  tys.flatMap fun ty =>
    let (x, y) := condPair ty
    [ { ty, expr := .cond tt x y },
      { ty, expr := .cond (.cmp .lt (n .int 7) (n .int 3)) x y },
      { ty, expr := .cond (.lnot ff) y x },
      { ty, expr := .cond ff x (.cond (.cmp .ge (n .uint (top .uint)) (n .uint 1)) y x) } ]

/-- 型 `s` の値を、`ds` の他の型の宣言に入れる初期化子（暗黙の変換） -/
def storeEntries (ds : List IntTy) (s : IntTy) : List Entry :=
  (ds.filter (· != s)).flatMap fun d => [pat1 s, pat2 s].map fun v => { ty := .int d, expr := n s v }

/-- 最小値を `-1` で割った値（値は最小値。10.10節） -/
def wrapped (s : IntTy) : Expr := bop s .div (lo s) (-1)

/-- 最小値を `-1` で割った値を、より広い型の宣言へ入れる初期化子 -/
def storeDivEntries (s : IntTy) : List Entry :=
  (IntTy.arith.filter (·.width > s.width)).map fun d => { ty := .int d, expr := wrapped s }

/-- 最小値を `-1` で割った値に、さらに `/`、`%`、`>>` を行う式 -/
def wrapDivExprs (s : IntTy) : List Expr :=
  [ .bin .div (wrapped s) (n s 2), .bin .mod (wrapped s) (n s 3), .bin .shr (wrapped s) (n s 1) ]

/-- 最小値を `-1` で割った値に、さらに `+`、`-`、`~`、`&`、比較、`as` を行う式 -/
def wrapKeepEntries (s : IntTy) : List Entry :=
  [ { ty := .int s, expr := .bin .add (wrapped s) (n s 1) },
    { ty := .int s, expr := .un .neg (wrapped s) },
    { ty := .int s, expr := .un .bnot (wrapped s) },
    { ty := .int s, expr := .bin .band (wrapped s) (n s (hi s)) },
    { ty := .bool, expr := .cmp .lt (wrapped s) (n s 0) },
    { ty := .int .ulong, expr := .cast (.int .ulong) (wrapped s) } ]

/-- 演算を何段か重ねた、`int` の式 -/
def nestIntEntries : List Entry :=
  let i := n .int
  [ { ty := .int .int, expr := .bin .sub (.bin .mul (.bin .add (i 1000) (i 234)) (i 3)) (i 702) },
    { ty := .int .int, expr := .bin .bor (.bin .band (i 0x0FF0) (i 0x3C3C)) (.bin .bxor (i 5) (i 3)) },
    { ty := .int .int, expr := .bin .shr (.bin .shl (i (-9)) (i 3)) (i 1) },
    { ty := .int .int, expr := .un .neg (.bin .add (i 1000) (i 234)) },
    { ty := .int .int, expr := .un .bnot (.bin .bor (i 0x0FF0) (i 5)) },
    { ty := .int .int, expr := .bin .mod (.bin .div (.bin .mul (i 1000) (i 234)) (i (-7))) (i 100) },
    { ty := .int .int, expr := .cond (.cmp .gt (i 3) (i 1000)) (.bin .sub (i 3) (i 1000)) (.bin .sub (i 1000) (i 3)) },
    { ty := .int .long, expr := .bin .mul (.cast (.int .long) (i (hi .int))) (.cast (.int .long) (i 2)) },
    { ty := .int .tiny, expr := .cast (.int .tiny) (.bin .add (i 1000) (i 234)) },
    { ty := .bool, expr := .land (.cmp .lt (.bin .add (i 1000) (i 234)) (i 2000)) (.cmp .ne (.bin .mod (i 1000) (i 3)) (i 0)) },
    { ty := .int .int, expr := .bin .add (.bin .shl (i 1) (i 32)) (i 2) },
    { ty := .int .int, expr := .cond (.cmp .lt (.un .neg (i (lo .int))) (i 0)) (i 3) (i 5) } ]

/-- 演算を何段か重ねた、符号なしの型の式（最上位のビットが立った値を含む） -/
def nestUintEntries : List Entry :=
  let u := n .uint
  [ { ty := .int .uint, expr := .bin .add (.bin .shr (.bin .div (u 4000000000) (u 3)) (u 2)) (u 7) },
    { ty := .int .uint, expr := .bin .mul (.bin .mod (u 4000000000) (u 7)) (u 1000) },
    { ty := .int .uint, expr := .bin .band (.un .bnot (.bin .shr (u 4000000000) (u 4))) (u 0xFFFF) },
    { ty := .int .uint, expr := .bin .div (.un .neg (u 5)) (u 1000) },
    { ty := .bool, expr := .cmp .gt (.bin .div (u 4000000000) (u 2)) (u 1999999999) },
    { ty := .int .ulong, expr := .cast (.int .ulong) (.bin .div (u 4000000000) (u 3)) },
    { ty := .int .int, expr := .cond (.cmp .gt (.un .neg (u 1000000000)) (u 1000000000)) (n .int 3) (n .int 5) },
    { ty := .int .ushort, expr := .bin .shr (.bin .bor (n .ushort 0x8000) (n .ushort 0x00F0)) (n .ushort 4) },
    { ty := .int .utiny, expr := .bin .div (.un .bnot (n .utiny 0x0F)) (n .utiny 16) } ]

/-- 演算を何段か重ねた、`ulong` の式（最上位のビットが立った値の `/` と `%` を含む） -/
def nestUlongTopEntries : List Entry :=
  let u := n .ulong
  [ { ty := .int .ulong, expr := .bin .add (.bin .div (u 18000000000000000000) (u 7)) (u 1) },
    { ty := .int .ulong, expr := .bin .shr (.bin .mod (u 18000000000000000000) (u 1000000007)) (u 3) },
    { ty := .int .uint, expr := .cast (.int .uint) (.bin .div (u 18000000000000000000) (u 4500000000)) } ]

/-- 型の違う整数を混ぜたシフト（演算の幅は広い方。右シフトは、どちらかが符号なしなら論理シフト。10.1節） -/
def mixedShiftEntries : List Entry :=
  [ { ty := .int .uint, expr := .bin .shr (n .uint 4000000000) (n .int 4) },
    { ty := .int .int, expr := .bin .shl (n .utiny 200) (n .int 9) },
    { ty := .int .int, expr := .bin .shl (n .utiny 200) (n .int 33) },
    { ty := .int .uint, expr := .bin .shr (n .int (-16)) (n .uint 2) },
    { ty := .int .long, expr := .bin .shl (n .long 1) (n .int 40) },
    { ty := .int .long, expr := .bin .shr (n .long (lo .long)) (n .int 60) },
    { ty := .int .int, expr := .bin .shr (n .short (-32768)) (n .int 3) } ]

/-- 型の違う整数を混ぜた算術（結果の型は広い方。10.2節） -/
def mixedArithEntries : List Entry :=
  [ { ty := .int .int, expr := .bin .add (n .tiny (-128)) (n .int 100) },
    { ty := .int .int, expr := .bin .div (n .ushort 60000) (n .int 7) },
    { ty := .int .long, expr := .bin .add (n .long 5000000000) (n .int 1) },
    { ty := .int .long, expr := .bin .mul (n .int 3) (n .long 5000000000) },
    { ty := .int .uint, expr := .bin .add (n .uint 4000000000) (n .int 1) },
    { ty := .int .int, expr := .bin .mul (n .ushort 60000) (n .int 2) },
    { ty := .int .uint, expr := .bin .div (n .uint 3000000) (n .int 3) },
    { ty := .int .long, expr := .bin .sub (n .int (lo .int)) (n .long 1) },
    { ty := .int .uint, expr := .bin .div (n .uint 4000000000) (n .int 3) },
    { ty := .int .uint, expr := .bin .mod (n .int (-2)) (n .uint 10) } ]

/-- 型の違う整数どうしの比較 -/
def mixedCmpExprs : List Expr :=
  [ .cmp .gt (n .ushort 60000) (n .int 7), .cmp .lt (n .tiny (-128)) (n .int 0), .cmp .eq (n .long 5) (n .int 5),
    .cmp .le (n .int (-1)) (n .long (-1)), .cmp .lt (n .uint 3) (n .int 10), .cmp .gt (n .uint 4000000000) (n .int 1) ]

/-- 整数の型を、`Ty` にする -/
def intTys (ts : List IntTy) : List Ty := ts.map .int

/-- 最小値を `-1` で割る式が、コンパイラ自身の64ビットの割り算で未定義の動作になる型かどうか -/
def widest (t : IntTy) : Bool := t.signed && t.width == 64

/-- 型 `t` の、演算ごとのまとまり -/
def opGroupsOf (t : IntTy) : List Group :=
  [ groupOf s!"arith_{t.name}" (.int t) (arithExprs t),
    groupOf s!"divmod_{t.name}" (.int t) (divmodExprs t (!widest t)),
    groupOf s!"bits_{t.name}" (.int t) (bitsExprs t),
    groupOf s!"shift_{t.name}" (.int t) (shiftExprs t),
    groupOf s!"unary_{t.name}" (.int t) (unaryExprs t) ] ++
  (if t.signed then [] else [groupOf s!"divmod_{t.name}_top" (.int t) (divmodTopExprs t)]) ++
  (if widest t then
    [{ groupOf s!"divmod_{t.name}_wrap" (.int t) [bop t .div (lo t) (-1), bop t .mod (lo t) (-1)] with hostEvaluated := false }]
  else [])

/-- 演算ごとのまとまり（型ごと） -/
def opGroups : List Group := IntTy.arith.flatMap opGroupsOf

/-- 最小値を `-1` で割った値を使う式の、型 `s` のまとまり -/
def wrapGroupsOf (s : IntTy) : List Group :=
  [ { groupOf s!"wrap_div_{s.name}" (.int s) (wrapDivExprs s) with hostEvaluated := !widest s },
    { name := s!"wrap_keep_{s.name}", entries := wrapKeepEntries s, hostEvaluated := !widest s } ]

/-- 比較、変換、論理演算、三項演算子のまとまり -/
def convGroups : List Group :=
  IntTy.all.map (fun t => groupOf s!"cmp_{t.name}" .bool (cmpExprs t)) ++
  [ groupOf "cmp_bool" .bool cmpBoolExprs ] ++
  IntTy.all.map (fun s => ({ name := s!"cast_{s.name}", entries := castEntries IntTy.all s } : Group)) ++
  [ groupOf "cast_to_bool" .bool (IntTy.all.flatMap toBoolExprs),
    { name := "cast_from_bool", entries := IntTy.arith.flatMap fromBoolEntries } ] ++
  IntTy.arith.map (fun s => ({ name := s!"store_{s.name}", entries := storeEntries IntTy.arith s } : Group)) ++
  [ groupOf "logic_table" .bool logicExprs,
    groupOf "logic_compare" .bool logicCmpExprs,
    { name := "cond_signed", entries := condEntries (intTys [.tiny, .short, .int, .long]) },
    { name := "cond_unsigned", entries := condEntries (intTys [.utiny, .ushort, .uint, .ulong]) },
    { name := "cond_other", entries := condEntries [.int .char, .bool] } ]

/-- 演算を重ねた式と、型を混ぜた式のまとまり -/
def nestGroups : List Group :=
  [ { name := "nest_int", entries := nestIntEntries },
    { name := "nest_unsigned", entries := nestUintEntries },
    { name := "nest_ulong_top", entries := nestUlongTopEntries },
    { name := "mixed_shift", entries := mixedShiftEntries },
    { name := "mixed_arith", entries := mixedArithEntries },
    groupOf "mixed_compare" .bool mixedCmpExprs ] ++
  [IntTy.tiny, .short, .int].map (fun s => ({ name := s!"store_div_{s.name}", entries := storeDivEntries s } : Group)) ++
  [IntTy.tiny, .short, .int, .long].flatMap wrapGroupsOf

/-- `isize` と `usize` のまとまり（演算、比較、変換、三項演算子、最小値を `-1` で割った値） -/
def sizedGroups : List Group :=
  let ts := IntTy.sized
  ts.flatMap opGroupsOf ++
  ts.map (fun t => groupOf s!"cmp_{t.name}" .bool (cmpExprs t)) ++
  ts.map (fun s => ({ name := s!"cast_{s.name}", entries := castEntries (IntTy.all ++ ts) s } : Group)) ++
  ts.map (fun s => ({ name := s!"store_{s.name}", entries := storeEntries (IntTy.arith ++ ts) s } : Group)) ++
  [ { name := "cast_to_sized", entries := IntTy.all.flatMap (castEntries ts) },
    { name := "store_to_sized", entries := IntTy.arith.flatMap (storeEntries ts) },
    groupOf "cast_sized_to_bool" .bool (ts.flatMap toBoolExprs),
    { name := "cast_sized_from_bool", entries := ts.flatMap fromBoolEntries },
    { name := "cond_sized", entries := condEntries (intTys ts) } ] ++
  wrapGroupsOf .isize

-- 全ての式は、値が決まるか、規定しないかのどちらかである（実行時エラーになる式と、型の合わない式は無い）
#guard (opGroups ++ convGroups ++ nestGroups ++ sizedGroups).all fun g => g.entries.all (·.usable)
-- まとまりの名前は重ならない
#guard
  let names := (opGroups ++ convGroups ++ nestGroups ++ sizedGroups).map (·.name)
  (dedup names).length == names.length
-- 値を規定しない式は、あふれる `+`、`-`、`*`、負のシフト量、符号の有無が違う組の割り算と剰余と比較だけである
#guard ((opGroups ++ convGroups ++ nestGroups).filter fun g => g.entries.any (·.isUnspec)).map (·.name) ==
  ["arith_tiny", "shift_tiny", "arith_utiny", "arith_short", "shift_short", "arith_ushort", "arith_int", "shift_int",
   "arith_uint", "arith_long", "shift_long", "arith_ulong", "mixed_arith", "mixed_compare"]
#guard (sizedGroups.filter fun g => g.entries.any (·.isUnspec)).map (·.name) == ["arith_isize", "shift_isize", "arith_usize"]
-- 10.10節: 最小値を `-1` で割ると、商は被除数、余りは `0`
#guard (wrapKeepEntries .int).map (·.value) == [
  .val (.num (.known .int) (bitsOf 32 (-2147483647))), .val (.num (.known .int) (bitsOf 32 (-2147483648))),
  .val (.num (.known .int) 2147483647), .val (.num (.known .int) 0), .val (.bool true),
  .val (.num (.known .ulong) (bitsOf 64 (-2147483648))) ]
#guard (wrapDivExprs .int).map (fun e => initValue [] (.int .int) e) == [
  .val (.num (.known .int) (bitsOf 32 (-1073741824))), .val (.num (.known .int) (bitsOf 32 (-2))),
  .val (.num (.known .int) (bitsOf 32 (-1073741824))) ]
#guard (storeDivEntries .tiny).map (·.value) == [IntTy.short, .ushort, .int, .uint, .long, .ulong].map fun d =>
  Out.val (.num (.known d) (bitsOf d.width (-128)))
-- 符号なしの大きい値の割り算と剰余（符号付きの64ビットで計算すると、別の値になる）
#guard ((divmodTopExprs .ulong).take 3).map (fun e => initValue [] (.int .ulong) e) == [
  .val (.num (.known .ulong) 18446744073709551615), .val (.num (.known .ulong) 9223372036854775807), .val (.num (.known .ulong) 1) ]
-- 規定しない式の数
#guard ((arithExprs .int).filter fun e => initValue [] (.int .int) e == .unspec).length == 6
#guard ((arithExprs .uint).filter fun e => initValue [] (.int .uint) e == .unspec).length == 3
#guard ((shiftExprs .int).filter fun e => initValue [] (.int .int) e == .unspec).length == 2
#guard (mixedArithEntries.filter (·.isUnspec)).length == 2 && (mixedCmpExprs.filter fun e => eval [] e == .unspec).length == 1

end CmVerify.Items.Cm.Op16
