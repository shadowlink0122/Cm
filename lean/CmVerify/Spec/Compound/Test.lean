import CmVerify.Spec.Compound

/-!
# `Spec/Compound.lean` の定義の確認

仕様書（`docs/design/CANONICAL_SPEC.md`）に書かれた例と、規則から手で決まる例を、定義で計算して確かめる。
小さい幅では、全ての値の組について、次のことも確かめる。

- 左右の型が同じときは、`Spec/Int.lean` の二項演算と同じ結果になる
- `+=`、`-=`、`*=`、`&=`、`|=`、`^=` は、両方を広い方の幅へ拡張して演算してから左辺の型へ折り返したビット列と同じになる
- `/=` と `%=` は、右辺を左辺の型へ折り返した値で、数として割った結果になる
- `<<=` と `>>=` は、広い方の幅で、数としてシフトした結果を左辺の型へ折り返したビット列になる
-/

namespace CmVerify.Spec.Compound.Test

open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy binary32 binary64 ofRat)

/-- 値を規定していて、その値が `v` である -/
def gives [BEq α] (r : Res α) (v : α) : Bool := !r.panic && !r.unspec && r.val == v

/-- 値を規定していて、その値が `v` である（定義の無い演算子は偽にする） -/
def gives? [BEq α] (r : Option (Res α)) (v : α) : Bool :=
  match r with
  | some x => gives x v
  | none => false

/-- 実行時エラーで止まる -/
def stops (r : Res α) : Bool := r.panic

/-- 値を規定しない（実行時エラーにはしない） -/
def unspecified (r : Option (Res α)) : Bool :=
  match r with
  | some x => !x.panic && x.unspec
  | none => false

/-- 倍精度のビット列（分子と分母で値を渡す） -/
def d (num : Int) (den : Nat := 1) : Nat := ofRat binary64 num den false

/-- 単精度のビット列 -/
def f (num : Int) (den : Nat := 1) : Nat := ofRat binary32 num den false

-- 演算子の表記
#guard symbol .add == "+="
#guard symbol .shr == ">>="
#guard [BinOp.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr].map symbol ==
  ["+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]
-- 10.2節が挙げる演算子は5つ
#guard [BinOp.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr].filter aligns == [.add, .sub, .mul, .div, .mod]

-- チュートリアル: 左右の型が同じ複合代入は、同じ型の二項演算と同じ
#guard gives (intInt .add .int .int 10 5) 15
#guard gives (intInt .sub .int .int 15 3) 12
#guard gives (intInt .mul .int .int 12 2) 24
#guard gives (intInt .div .int .int 24 4) 6
#guard gives (intInt .mod .int .int 6 4) 2
#guard gives (intInt .band .int .int 255 15) 15
#guard gives (intInt .bor .int .int 15 48) 63
#guard gives (intInt .bxor .int .int 63 255) 192
#guard gives (intInt .shl .int .int 192 2) 768
#guard gives (intInt .shr .int .int 768 1) 384

-- 10.10節: ゼロ除算は実行時エラーで止まり、最小値を -1 で割ると、商は被除数、余りは 0 になる
#guard stops (intInt .div .int .int 7 0)
#guard stops (intInt .mod .ulong .ulong 7 0)
#guard gives (intInt .div .int .int (-2147483648) (-1)) (-2147483648)
#guard gives (intInt .mod .int .int (-2147483648) (-1)) 0
#guard gives (intInt .div .tiny .tiny (-128) (-1)) (-128)
#guard gives (intInt .mod .long .long (-9223372036854775808) (-1)) 0
-- 余りの符号は被除数に揃う
#guard gives (intInt .mod .int .int (-7) 2) (-1)
#guard gives (intInt .mod .int .int 7 (-2)) 1

-- 10.2節と10.3節: 右辺を左辺の型へ変換してから、左辺の型で演算する
-- 右辺が左辺より広い組は、右辺を2の補数で折り返す
#guard gives (intInt .div .int .long 100 4294967298) 50               -- 2^32 + 2 は 2 になる
#guard gives (intInt .mod .int .long 100 4294967303) 2                -- 2^32 + 7 は 7 になる
#guard gives (intInt .div .tiny .int 100 258) 50                      -- 258 は 2 になる
#guard gives (intInt .div .tiny .int (-128) 255) (-128)               -- 255 は -1 になり、最小値を -1 で割る
#guard gives (intInt .mod .utiny .int 200 263) 4                      -- 263 は 7 になる
#guard gives (intInt .add .tiny .long 1 4294967301) 6
#guard gives (intInt .mul .short .long 3 65538) 6
-- 折り返した右辺が 0 になるときは、ゼロ除算で止まる
#guard stops (intInt .div .int .long 7 4294967296)
#guard stops (intInt .mod .tiny .int 7 256)
#guard stops (intInt .div .ushort .ulong 7 65536)
#guard !stops (intInt .div .long .int 7 1)
-- 右辺が符号なしで、左辺が符号付きの組は、左辺の型の符号付きの演算になる
#guard gives (intInt .div .int .uint (-8) 2) (-4)
#guard gives (intInt .div .long .uint (-8) 2) (-4)
#guard gives (intInt .mod .long .utiny (-7) 2) (-1)
#guard gives (intInt .div .int .uint 8 4294967294) (-4)               -- 4294967294 は -2 になる
#guard gives (intInt .div .tiny .utiny (-128) 255) (-128)
-- 左辺が符号なしの組は、左辺の型の符号なしの演算になる
#guard gives (intInt .div .uint .int 4294967288 2) 2147483644
#guard gives (intInt .div .uint .int 4294967288 (-2)) 0                -- -2 は 4294967294 になる
#guard gives (intInt .div .ulong .int 16 (-2)) 0
#guard gives (intInt .div .utiny .int 200 (-2)) 0                      -- -2 は 254 になる
#guard gives (intInt .mod .ulong .tiny 16 (-1)) 16
-- 右辺が左辺より狭い組は、右辺の型の符号で拡張する
#guard gives (intInt .add .long .int 1000 (-7)) 993
#guard gives (intInt .add .long .uint 1000 4294967295) 4294968295
#guard gives (intInt .sub .uint .tiny 9 7) 2
#guard gives (intInt .div .long .int (-8) (-2)) 4
#guard gives (intInt .band .long .tiny 4294967295 (-1)) 4294967295
#guard gives (intInt .band .long .utiny 4294967295 255) 255
#guard gives (intInt .bor .int .utiny 256 255) 511
#guard gives (intInt .bxor .tiny .long (-1) 4294967296) (-1)          -- 2^32 は 0 になる
-- `+=`、`-=`、`*=` が左辺の型であふれるときは、規定しない
#guard (intInt .add .tiny .long 127 4294967297).unspec
#guard (intInt .add .utiny .int 1 (-1)).unspec
#guard (intInt .sub .uint .int 2 7).unspec
#guard (intInt .mul .short .long 300 300).unspec
#guard !(intInt .add .tiny .utiny 100 200).unspec                     -- 200 は -56 になる
#guard gives (intInt .add .tiny .utiny 100 200) 44

-- 10.1節: シフトの演算の幅は広い方の幅で、シフト量はその幅で割った余りを使う
#guard shiftWidth .utiny .int == 32
#guard shiftWidth .long .tiny == 64
#guard shiftWidth .int .uint == 32
#guard gives (intInt .shl .int .int 1 32) 1
#guard gives (intInt .shl .long .long 1 65) 2
#guard gives (intInt .shl .utiny .int 1 33) 2                         -- 32 で割った余りは 1
#guard gives (intInt .shl .utiny .int 255 9) 0                        -- 32ビットで 130560 になり、下位8ビットは 0
#guard gives (intInt .shl .tiny .long 1 9) 0
#guard gives (intInt .shl .tiny .long 1 68) 16                        -- 64 で割った余りは 4
#guard gives (intInt .shl .int .long 1 33) 0
#guard gives (intInt .shl .long .tiny 1 40) 1099511627776
#guard gives (intInt .shl .long .utiny 1 200) 256                     -- 64 で割った余りは 8
-- 10.1節: 右シフトは、どちらかが符号なしなら論理シフト、両方が符号付きなら算術シフト
#guard gives (intInt .shr .int .uint (-16) 2) 1073741820
#guard gives (intInt .shr .uint .int 4294967280 2) 1073741820
#guard gives (intInt .shr .int .int (-16) 2) (-4)
#guard gives (intInt .shr .int .long (-16) 2) (-4)
#guard gives (intInt .shr .tiny .long (-128) 9) (-1)
#guard gives (intInt .shr .tiny .ulong (-128) 9) (-1)                 -- 64ビットで論理シフトした結果の、下位8ビット
#guard gives (intInt .shr .tiny .ulong (-128) 60) 15
#guard gives (intInt .shr .long .uint (-16) 2) 4611686018427387900
#guard gives (intInt .shr .int .long 256 33) 0
#guard gives (intInt .shr .utiny .int 240 2) 60
-- 右辺の型が符号付きで値が負のシフト量は、規定しない
#guard (intInt .shl .int .tiny 1 (-1)).unspec
#guard (intInt .shr .long .int 1 (-1)).unspec
#guard !(intInt .shl .int .utiny 1 255).unspec
#guard !(intInt .shr .ulong .ulong 1 18446744073709551615).unspec

/-- 幅 `w` の全てのビット列 -/
def allBits (w : Nat) : List (BitVec w) := (List.range (2 ^ w)).map (BitVec.ofNat w)

/-- 符号の全ての組 -/
def signs : List (Bool × Bool) := [(true, true), (true, false), (false, true), (false, false)]

/-- 全ての演算子 -/
def ops : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]

/-- 2つの結果が同じ（止まるかどうか、規定しないかどうか、値） -/
def sameRes (x y : Res (BitVec w)) : Bool := x.panic == y.panic && x.unspec == y.unspec && x.val == y.val

/-- 幅の組で、全ての符号、全ての値について `p` が成り立つ -/
def forAll (wa wb : Nat) (p : Bool → Bool → BitVec wa → BitVec wb → Bool) : Bool :=
  signs.all fun (sa, sb) => (allBits wa).all fun a => (allBits wb).all fun b => p sa sb a b

-- 左右の型が同じときは、`Spec.Int.binop` と同じ結果になる
#guard ops.all fun op => [true, false].all fun s =>
  (allBits 4).all fun a => (allBits 4).all fun b => sameRes (intAssign op s s 4 a b) (Int.binop op s a b)

/-- 広い方の幅へ拡張して演算してから、左辺の幅へ折り返したビット列（`+`、`-`、`*`、`&`、`|`、`^`） -/
def wideThenWrap (op : BinOp) (sa sb : Bool) (w : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wa :=
  let x : BitVec w := ext sa w a
  let y : BitVec w := ext sb w b
  let r := match op with
    | .add => x + y
    | .sub => x - y
    | .mul => x * y
    | .band => x &&& y
    | .bor => x ||| y
    | _ => x ^^^ y
  BitVec.setWidth wa r

-- `+=`、`-=`、`*=`、`&=`、`|=`、`^=` は、広い方の幅で演算してから折り返したビット列と同じになる
#guard [BinOp.add, .sub, .mul, .band, .bor, .bxor].all fun op =>
  forAll 4 6 (fun sa sb a b => (intAssign op sa sb 6 a b).val == wideThenWrap op sa sb 6 a b) &&
  forAll 6 4 (fun sa sb a b => (intAssign op sa sb 6 a b).val == wideThenWrap op sa sb 6 a b) &&
  forAll 4 4 (fun sa sb a b => (intAssign op sa sb 4 a b).val == wideThenWrap op sa sb 4 a b)

/-- 数としての値を、幅 `w` の型の範囲へ折り返す -/
def wrapTo (s : Bool) (w : Nat) (v : Int) : Int := valueOf s (BitVec.ofInt w v)

/-- `/=` と `%=` を、数としての値で求める（右辺を左辺の型へ折り返してから割る） -/
def divByValue (op : BinOp) (sa sb : Bool) (a : BitVec wa) (b : BitVec wb) : Option Int :=
  let x := valueOf sa a
  let y := wrapTo sa wa (valueOf sb b)
  if y == 0 then none
  else if op == .div then some (wrapTo sa wa (x.tdiv y))
  else some (wrapTo sa wa (x.tmod y))

/-- `/=` と `%=` が、数としての値で求めた結果と同じになる -/
def divAgrees (op : BinOp) (sa sb : Bool) (w : Nat) (a : BitVec wa) (b : BitVec wb) : Bool :=
  let r := intAssign op sa sb w a b
  match divByValue op sa sb a b with
  | none => r.panic
  | some v => !r.panic && !r.unspec && valueOf sa r.val == v

-- `/=` と `%=` は、右辺を左辺の型へ折り返した値で、数として割った結果になる（最小値を -1 で割る場合も、折り返すと同じ値になる）
#guard [BinOp.div, .mod].all fun op =>
  forAll 4 6 (fun sa sb a b => divAgrees op sa sb 6 a b) &&
  forAll 6 4 (fun sa sb a b => divAgrees op sa sb 6 a b) &&
  forAll 4 4 (fun sa sb a b => divAgrees op sa sb 4 a b)

/-- シフトを、数としての値で求める（広い方の幅 `w` で行い、左辺の幅へ折り返す） -/
def shiftByValue (op : BinOp) (sa sb : Bool) (w : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wa :=
  let x := valueOf sa a
  -- シフト量は、右辺の値を演算の幅のビット列として読んだ数を、幅で割った余り
  let n := (BitVec.ofInt w (valueOf sb b)).toNat % w
  if op == .shl then BitVec.ofInt wa (x * 2 ^ n)
  else if sa && sb then BitVec.ofInt wa (x / 2 ^ n)
  else BitVec.ofNat wa ((BitVec.ofInt w x).toNat / 2 ^ n)

-- `<<=` と `>>=` は、広い方の幅で、数としてシフトした結果を左辺の型へ折り返したビット列になる
#guard [BinOp.shl, .shr].all fun op =>
  forAll 4 6 (fun sa sb a b => (intAssign op sa sb 6 a b).val == shiftByValue op sa sb 6 a b) &&
  forAll 6 4 (fun sa sb a b => (intAssign op sa sb 6 a b).val == shiftByValue op sa sb 6 a b) &&
  forAll 4 4 (fun sa sb a b => (intAssign op sa sb 4 a b).val == shiftByValue op sa sb 4 a b)

-- シフトとビット演算は止まらず、規定しないのは右辺が符号付きで負のシフト量だけである
#guard [BinOp.band, .bor, .bxor, .shl, .shr].all fun op =>
  forAll 4 6 fun sa sb a b =>
    let r := intAssign op sa sb 6 a b
    !r.panic && r.unspec == ((op == .shl || op == .shr) && sb && b.msb)

-- 10.2節: `int += double` は、右辺をfptosiで切り詰めてから、整数で演算する
#guard gives? (intFloat .add .int .double (-1) (d 1 2)) (-1)           -- 0.5 は 0 になる（-0.5 を切り詰めた 0 にはならない）
#guard gives? (intFloat .mul .int .double 3 (d 3 2)) 3                 -- 1.5 は 1 になる（4.5 を切り詰めた 4 にはならない）
#guard gives? (intFloat .div .int .double 10 (d 5 2)) 5                -- 2.5 は 2 になる
#guard gives? (intFloat .sub .int .double 10 (d 39 10)) 7              -- 3.9 は 3 になる
#guard gives? (intFloat .mod .int .double 10 (d 39 10)) 1
#guard gives? (intFloat .add .long .float 1 (f 29 10)) 3
#guard gives? (intFloat .mul .utiny .double 100 (d 29 10)) 200
#guard gives? (intFloat .add .utiny .double 100 (d (-1) 2)) 100        -- -0.5 は 0 になる
#guard gives? (intFloat .sub .int .double 7 (d (-5) 2)) 9              -- -2.5 は -2 になる
-- 切り詰めた右辺が 0 になるときは、ゼロ除算で止まる
#guard (intFloat .div .int .double 7 (d 1 2)).any stops
#guard (intFloat .mod .int .double 7 (d 1 2)).any stops
#guard (intFloat .div .long .float 7 (f 0)).any stops
#guard !((intFloat .div .int .double 7 (d 3 2)).any stops)
-- 変換の結果を規定しない値（NaN、無限大、範囲に収まらない値）を右辺にしたときは、規定しない
#guard unspecified (intFloat .add .int .double 1 (Float.nanBits binary64))
#guard unspecified (intFloat .add .int .double 1 (Float.infBits binary64 false))
#guard unspecified (intFloat .add .int .double 1 (d 2147483648))
#guard unspecified (intFloat .div .tiny .float 1 (f 128))
#guard unspecified (intFloat .add .uint .double 1 (d (-1)))
#guard gives? (intFloat .add .int .double 0 (d 2147483647)) 2147483647
#guard gives? (intFloat .sub .int .double (-1) (d 2147483647)) (-2147483648)
-- 変換の後の演算が左辺の型であふれるときも、規定しない
#guard unspecified (intFloat .add .int .double 1 (d 2147483647))
-- 10.2節が挙げていない演算子は、定義しない
#guard (intFloat .band .int .double 7 (d 2)).isNone
#guard (intFloat .shl .int .double 7 (d 2)).isNone

-- 10.2節: `double += int` は、右辺をsitofpで変換してから、浮動小数で演算する
#guard gives? (floatInt .add .double .int (d 1 2) 3) (d 7 2)
#guard gives? (floatInt .mul .double .int (d 3 2) 5) (d 15 2)
#guard gives? (floatInt .div .double .int (d 1) 0) (Float.infBits binary64 false)
#guard gives? (floatInt .sub .float .utiny (f 1 2) 200) (f (-399) 2)
-- 符号なしの型の値は、符号なしの値として変換する
#guard gives? (floatInt .add .double .uint (d 0) 4294967295) (d 4294967295)
#guard gives? (floatInt .add .double .ulong (d 0) 18446744073709551615) (d 18446744073709551616)
-- 右辺を左辺の形式へ丸めてから演算する（`16777217` は単精度で `16777216` になる）
#guard gives? (floatInt .add .float .long (f 1 2) 16777217) (f 16777216)
#guard gives? (floatInt .add .float .int (f 0) 16777219) (f 16777220)
#guard gives? (floatInt .add .double .long (d 1 2) 16777217) (d 33554435 2)
-- 浮動小数の `%=` と、ビット演算、シフトは定義しない
#guard (floatInt .mod .double .int (d 15 2) 2).isNone
#guard (floatInt .band .double .int (d 15 2) 2).isNone
#guard (floatFloat .mod .double .double (d 15 2) (d 2)).isNone
#guard (floatFloat .shl .float .float (f 15 2) (f 2)).isNone

-- 左右の型が同じ浮動小数の複合代入は、同じ型の四則と同じ
#guard gives? (floatFloat .add .double .double (d 10) (d 11 2)) (d 31 2)
#guard gives? (floatFloat .mul .double .double (d 31 2) (d 2)) (d 31)
#guard gives? (floatFloat .sub .float .float (f 1) (f 1 4)) (f 3 4)
#guard gives? (floatFloat .div .float .float (f 1) (f 3)) (Float.div binary32 (f 1) (f 3))
#guard [BinOp.add, .sub, .mul, .div].all fun op => [(d 1, d 3), (d 1 10, d 7), (d (-5) 2, d 1 3)].all fun (a, b) =>
  (floatFloat op .double .double a b).map (·.val) == (floatOp binary64 op).map fun g => g a b
-- 10.2節と10.3節: 型の違う浮動小数どうしは、右辺を左辺の型へ変換してから、左辺の型の形式で演算する
#guard gives? (floatFloat .add .double .float (d 1 10) (f 1)) (Float.add binary64 (d 1 10) (d 1))
#guard gives? (floatFloat .add .float .double (f 16777216) (d 1)) (f 16777216)      -- 単精度では `16777217` を表せない
#guard gives? (floatFloat .add .float .double (f 0) (d 16777217)) (f 16777216)      -- 右辺を単精度へ丸める
#guard gives? (floatFloat .mul .float .double (f 3) (d 1 10)) (Float.mul binary32 (f 3) (f 1 10))
#guard gives? (floatFloat .add .double .udouble (d (-1)) (d 3 2)) (d 1 2)
-- `ufloat` と `udouble` は、値が負になるときに規定しない
#guard unspecified (floatFloat .sub .ufloat .ufloat (f 1) (f 2))
#guard unspecified (floatFloat .add .udouble .double (d 1) (d (-1) 2))
#guard unspecified (floatInt .add .ufloat .int (f 1) (-1))
#guard unspecified (floatInt .sub .udouble .int (d 1) 2)
#guard !unspecified (floatInt .sub .udouble .int (d 3) 2)
#guard gives? (floatInt .sub .udouble .int (d 3) 2) (d 1)

end CmVerify.Spec.Compound.Test
