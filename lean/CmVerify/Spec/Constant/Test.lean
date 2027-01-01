import CmVerify.Spec.Constant

/-!
# `Spec/Constant.lean` の定義の確認

`Spec/Constant.lean` の定義を、ビルドのときに次の方法で確かめる。

- 仕様書（`docs/design/CANONICAL_SPEC.md` の10.1節、10.3節、10.10節、10.11節、10.12節、10.19節）に書かれた例
- チュートリアル（`docs/tutorials/ja/advanced/const.md`）に書かれた例
- 演算ごとの定義（`Spec/Int.lean`、`Spec/Mixed.lean`）と同じ値になること
- 規則から手で決まる例（宣言の型への変換、`const` を何段か経由する式、符号の扱いが決まらない値）
-/

namespace CmVerify.Spec.Constant.Test

open CmVerify.Spec
open CmVerify.Spec.Constant

/-- `int` の値 -/
def i (v : Int) : Expr := .num .int v
/-- `uint` の値 -/
def u (v : Int) : Expr := .num .uint v
/-- `long` の値 -/
def l (v : Int) : Expr := .num .long v
/-- `ulong` の値 -/
def ul (v : Int) : Expr := .num .ulong v
/-- `tiny` の値 -/
def t (v : Int) : Expr := .num .tiny v

/-- 型 `ty` の値 `v` に決まること -/
def is (o : Out) (ty : IntTy) (v : Int) : Bool := o == .val (.num (.known ty) (bitsOf ty.width v))

/-- `bool` の値 `b` に決まること -/
def isBool (o : Out) (b : Bool) : Bool := o == .val (.bool b)

/-- 型 `ty` の宣言の初期化子に書いたときの値 -/
def init (ty : IntTy) (e : Expr) : Out := initValue [] (.int ty) e

-- 10.1節: `const int K = 1 << 32;` は `1`（シフト量は演算の幅で割った余り）
#guard is (init .int (.bin .shl (i 1) (i 32))) .int 1
-- 10.1節: `long` の `<< 65` は `<< 1` と同じ
#guard is (eval [] (.bin .shl (l 1) (l 65))) .long 2
-- 10.1節: `utiny` の値を `int` の値でシフトするときは、32で割った余りを使う（結果の型は広い方の `int`）
#guard is (eval [] (.bin .shl (.num .utiny 200) (i 33))) .int 400
-- 10.1節: `int` の `-16` を `uint` の `2` で右シフトすると `1073741820`（どちらかが符号なしなら論理シフト）
#guard init .uint (.bin .shr (i (-16)) (u 2)) == .val (.num (.known .uint) 1073741820)

-- 10.10節: 最小値を `-1` で割ると、商は被除数、余りは `0`
#guard is (eval [] (.bin .div (i (-2147483648)) (i (-1)))) .int (-2147483648)
#guard is (eval [] (.bin .mod (i (-2147483648)) (i (-1)))) .int 0
#guard is (eval [] (.bin .div (l (-9223372036854775808)) (l (-1)))) .long (-9223372036854775808)
-- 10.10節: 最小値以外の `-1` での除算は、符号の反転
#guard is (eval [] (.bin .div (i 7) (i (-1)))) .int (-7)
-- 10.10節: ゼロ除算は実行時エラー
#guard eval [] (.bin .div (i 1) (i 0)) == .panic
#guard eval [] (.bin .mod (u 1) (u 0)) == .panic

-- 10.11節: 単項の `-` と `~` は、型の幅で折り返す
#guard is (eval [] (.un .neg (i (-2147483648)))) .int (-2147483648)
#guard is (eval [] (.un .neg (u 5))) .uint 4294967291
#guard is (eval [] (.un .bnot (u 5))) .uint 4294967290
#guard is (eval [] (.un .bnot (u 0))) .uint 4294967295
#guard is (eval [] (.un .bnot (l 5000000000))) .long (-5000000001)

-- 10.12節: `x as bool` は `x != 0`、`bool` から数値へは `false` が `0`、`true` が `1`
#guard isBool (eval [] (.cast .bool (i 256))) true
#guard isBool (eval [] (.cast .bool (l 4294967296))) true
#guard isBool (eval [] (.cast .bool (i 0))) false
#guard is (eval [] (.cast (.int .int) (.cast .bool (i 5)))) .int 1

-- 初期化子の値は、宣言の型の幅と符号へ変換してから格納する（10.19節が宣言順に評価する初期化子に定める規則を、定数だけで決まる初期化子にも当てはめる）
-- `(-2147483647 - 1) / -1` は `int` の式なので、`long` の宣言へ入れても `int` の最小値になる
#guard is (init .long (.bin .div (.bin .sub (i (-2147483647)) (i 1)) (i (-1)))) .long (-2147483648)
-- `int` の幅であふれる加算は、値を規定しない（10.19節が例に挙げる `long g = 2147483647 + 1;`）
#guard init .long (.bin .add (i 2147483647) (i 1)) == .unspec
#guard init .long (.bin .mul (i 65536) (i 65536)) == .unspec
-- 宣言の型より広い値は、2の補数で切り詰める
#guard is (init .short (i 70000)) .short 4464
#guard is (init .uint (i (-1))) .uint 4294967295
#guard is (init .tiny (i 300)) .tiny 44
#guard is (init .int (l 4294967301)) .int 5

-- チュートリアルの「定数式」: `const int A = 10; const int B = 20;`
def tutorial : List Decl := [
  { name := "A", ty := .int .int, init := i 10 },
  { name := "B", ty := .int .int, init := i 20 },
  { name := "SUM", ty := .int .int, init := .bin .add (.ref "A") (.ref "B") },
  { name := "PRODUCT", ty := .int .int, init := .bin .mul (.ref "A") (.ref "B") },
  { name := "SHIFTED", ty := .int .int, init := .bin .shl (.ref "A") (i 2) },
  { name := "MAX", ty := .int .int, init := .cond (.cmp .gt (.ref "A") (.ref "B")) (.ref "A") (.ref "B") } ]

#guard (declare [] tutorial).map (·.2) == [10, 20, 30, 200, 40, 20].map fun v => Out.val (.num (.known .int) v)
-- チュートリアルの「定数式」: `int[SUM] data;` は `int[30]`
#guard arraySize tutorial (.ref "SUM") == some 30
-- チュートリアルの「配列サイズにconstを使用」: `const int SIZE = 10; const int DOUBLE_SIZE = SIZE * 2;` の `int[DOUBLE_SIZE]` は `int[20]`
#guard arraySize [{ name := "SIZE", ty := .int .int, init := i 10 }] (.bin .mul (.ref "SIZE") (i 2)) == some 20

-- 配列の大きさは、式の値である（10.1節の `1 << 32` は `1` なので、`(1 << 32) + 2` は `3`）
#guard arraySize [] (.bin .add (.bin .shl (i 1) (i 32)) (i 2)) == some 3
-- 10.11節の `-INT_MIN == INT_MIN` から、`-IMIN < 0 ? 3 : 5` は `3`
#guard arraySize [] (.cond (.cmp .lt (.un .neg (i (-2147483648))) (i 0)) (i 3) (i 5)) == some 3
-- 正でない値と、整数でない値は、大きさにならない
#guard arraySize [] (i 0) == none
#guard arraySize [] (i (-3)) == none
#guard arraySize [] (.bool true) == none

-- `const` を何段か経由する式（値は、初期化子の値を宣言の型へ変換したものを引き継ぐ）
def chain : List Decl := [
  { name := "IMIN", ty := .int .int, init := .bin .sub (i (-2147483647)) (i 1) },
  { name := "Q", ty := .int .int, init := .bin .div (.ref "IMIN") (i (-1)) },
  { name := "W", ty := .int .long, init := .ref "Q" },
  { name := "H", ty := .int .long, init := .bin .div (.ref "W") (l 2) },
  { name := "N", ty := .int .tiny, init := .cast (.int .tiny) (.ref "H") } ]

#guard (declare [] chain).map (·.2) == [
  .val (.num (.known .int) (bitsOf 32 (-2147483648))),
  .val (.num (.known .int) (bitsOf 32 (-2147483648))),
  .val (.num (.known .long) (bitsOf 64 (-2147483648))),
  .val (.num (.known .long) (bitsOf 64 (-1073741824))),
  .val (.num (.known .tiny) 0) ]
-- 値が決まらなかった `const` を参照する式は、型の合わない式として扱う（参照できる名前に無い）
#guard (declare [] [{ name := "X", ty := .int .int, init := .bin .add (i 2147483647) (i 1) },
  { name := "Y", ty := .int .int, init := .ref "X" }]).map (·.2) == [.unspec, .invalid]

-- 同じ型どうしの二項演算は、`Spec.Int.binop` と同じ値になる
def sameAsInt (ty : IntTy) (op : BinOp) (a b : Int) : Bool :=
  let r := Spec.Int.binop op ty.signed (BitVec.ofInt ty.width a) (BitVec.ofInt ty.width b)
  let o := eval [] (.bin op (.num ty a) (.num ty b))
  if r.panic then o == .panic
  else if r.unspec then o == .unspec
  else o == .val (.num (.known ty) r.val.toNat)

#guard IntTy.arith.all fun ty =>
  [BinOp.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr].all fun op =>
    [(ty.minVal, -1), (ty.maxVal, 1), (ty.minVal, ty.maxVal), (7, 0), (1, ty.width), (ty.maxVal, 3), (5, 2)].all fun (a, b) =>
      sameAsInt ty op (if a < ty.minVal then 0 else a) (if b < ty.minVal then ty.maxVal else b)

-- 同じ型どうしの比較は、`Spec.Int.cmp` と同じ値になる
#guard IntTy.all.all fun ty =>
  [CmpOp.eq, .ne, .lt, .le, .gt, .ge].all fun op =>
    [(ty.minVal, ty.maxVal), (ty.maxVal, ty.minVal), (ty.maxVal, ty.maxVal), (0, 1)].all fun (a, b) =>
      eval [] (.cmp op (.num ty a) (.num ty b)) ==
        .val (.bool (Spec.Int.cmp op ty.signed (BitVec.ofInt ty.width a) (BitVec.ofInt ty.width b)))

-- 型の違う組の決まり方は、`Mixed.intRule` と同じである
#guard IntTy.all.all fun ta => IntTy.all.all fun tb =>
  let r := Mixed.intRule ta tb
  r.width == max ta.width tb.width &&
    r.result == resultSign ta.width tb.width ta.signed tb.signed && r.eval == evalSign ta.signed tb.signed

-- 幅が違う組の結果の型は、広い方の型である（10.2節）
#guard is (eval [] (.bin .add (t 100) (i 100))) .int 200
#guard is (eval [] (.bin .mul (i 3) (l 5000000000))) .long 15000000000
#guard is (eval [] (.bin .div (.num .ushort 60000) (i 7))) .int 8571

-- 幅が同じで符号の有無だけが違う組の結果は、符号が決まらない値になる
#guard eval [] (.bin .shr (u 4000000000) (i 4)) == .val (.num (.loose 32) 250000000)
#guard eval [] (.bin .add (u 4000000000) (i 1)) == .val (.num (.loose 32) 4000000001)
-- 同じ幅の宣言へは、ビット列のまま入る
#guard init .uint (.bin .add (u 4000000000) (i 1)) == .val (.num (.known .uint) 4000000001)
-- 広い宣言へは、最上位のビットが立っていないときだけ入る（符号付きとして広げた値と、符号なしとして広げた値が同じ）
#guard is (init .long (.bin .shr (u 4000000000) (i 4))) .long 250000000
#guard init .long (.bin .add (u 4000000000) (i 1)) == .unspec
-- 符号の有無が違う組の除算と比較は、どちらかの最上位のビットが立っていれば規定しない（`Spec/Mixed.lean`）
#guard eval [] (.bin .div (i (-2)) (u 10)) == .unspec
#guard eval [] (.cmp .lt (i (-2)) (u 10)) == .unspec
#guard eval [] (.bin .div (i 100) (u 10)) == .val (.num (.loose 32) 10)
#guard isBool (eval [] (.cmp .lt (i 3) (u 10))) true
-- 符号が決まらない値を次の演算に使うときは、どちらの符号でも同じ結果になるときだけ規定する
#guard eval [] (.bin .div (.bin .add (u 4000000000) (i 1)) (u 3)) == .unspec
#guard eval [] (.bin .div (.bin .shr (u 4000000000) (i 4)) (u 3)) == .val (.num (.loose 32) 83333333)
#guard eval [] (.bin .band (.bin .add (u 4000000000) (i 1)) (u 255)) == .val (.num (.loose 32) 1)

-- 符号なしの大きい値の割り算、剰余、比較、右シフトは、符号なしで行う
#guard is (eval [] (.bin .div (ul 18000000000000000000) (ul 7))) .ulong 2571428571428571428
#guard is (eval [] (.bin .mod (ul 18000000000000000000) (ul 7))) .ulong 4
#guard isBool (eval [] (.cmp .gt (ul 18000000000000000000) (ul 7))) true
#guard is (eval [] (.bin .shr (ul 18000000000000000000) (ul 60))) .ulong 15
#guard is (eval [] (.bin .div (u 4000000000) (u 3))) .uint 1333333333

-- `as` による整数どうしの変換（10.3節、10.8節）
#guard is (eval [] (.cast (.int .tiny) (i 300))) .tiny 44
#guard is (eval [] (.cast (.int .utiny) (i (-1)))) .utiny 255
#guard is (eval [] (.cast (.int .long) (u 4000000000))) .long 4000000000
#guard is (eval [] (.cast (.int .long) (i (-5)))) .long (-5)
#guard is (eval [] (.cast (.int .int) (.cast (.int .char) (i 128)))) .int 128
#guard is (eval [] (.cast (.int .char) (i 322))) .char 66

-- 論理演算と三項演算子
#guard isBool (eval [] (.land (.cmp .gt (u 4000000000) (u 3)) (.lnot (.bool false)))) true
#guard isBool (eval [] (.lor (.bool false) (.cmp .lt (i 1) (i 0)))) false
#guard is (eval [] (.cond (.bool false) (i 10) (i 20))) .int 20
-- 枝の型が違う三項演算子と、`bool` でない被演算子は扱わない
#guard eval [] (.cond (.bool true) (i 10) (l 20)) == .invalid
#guard eval [] (.land (i 1) (.bool true)) == .invalid
#guard eval [] (.lnot (i 1)) == .invalid
-- `char` は算術ができない。比較は符号なしである（10.8節）
#guard eval [] (.bin .add (.num .char 97) (.num .char 1)) == .invalid
#guard eval [] (.un .neg (.num .char 97)) == .invalid
#guard isBool (eval [] (.cmp .lt (.num .char 200) (.num .char 97))) false
-- `bool` と整数、`char` と整数の間は、`as` が要る（10.3節）
#guard initValue [] (.int .int) (.bool true) == .invalid
#guard initValue [] .bool (i 1) == .invalid
#guard initValue [] (.int .int) (.num .char 65) == .invalid
#guard initValue [] (.int .char) (i 65) == .invalid
#guard initValue [] (.int .char) (.num .char 65) == .val (.num (.known .char) 65)

-- 浮動小数（`1.5` は `0x3FF8000000000000`、`-2.25` は `0xC002000000000000`）
def d (bits : Nat) : Expr := .flt .double bits

#guard eval [] (.bin .add (d 0x3FF8000000000000) (d 0xC002000000000000)) == .val (.flt .double 0xBFE8000000000000)
#guard eval [] (.bin .mul (d 0x3FF8000000000000) (d 0xC002000000000000)) == .val (.flt .double 0xC00B000000000000)
#guard eval [] (.un .neg (d 0x3FF8000000000000)) == .val (.flt .double 0xBFF8000000000000)
#guard isBool (eval [] (.cmp .lt (d 0xC002000000000000) (d 0x3FF8000000000000))) true
-- 整数と浮動小数の間の変換は、`Spec/Float/Cast.lean` に従う（`7` は `7.0`、`-2.25` は `-2`）
#guard eval [] (.cast (.flt .double) (i 7)) == .val (.flt .double 0x401C000000000000)
#guard is (eval [] (.cast (.int .int) (d 0xC002000000000000))) .int (-2)
#guard eval [] (.cast (.flt .float) (d 0xC002000000000000)) == .val (.flt .float 0xC0100000)
-- 結果がNaNになる演算と、負の値を入れない型に負の値が現れる演算は、規定しない
#guard eval [] (.bin .div (d 0) (d 0)) == .unspec
#guard eval [] (.un .neg (.flt .udouble 0x3FF8000000000000)) == .unspec
-- 浮動小数のビット演算と、型の違う浮動小数どうしの演算は扱わない
#guard eval [] (.bin .band (d 0) (d 0)) == .invalid
#guard eval [] (.bin .add (d 0) (.flt .float 0)) == .invalid

-- 参照できる名前に無い `const` は、型の合わない式として扱う
#guard eval [] (.ref "K") == .invalid

end CmVerify.Spec.Constant.Test
