import CmVerify.Spec.Float.Cast
import CmVerify.Spec.Float.Test

/-!
# 整数と浮動小数の間の変換の定義の確認

`Spec/Float/Cast.lean` の定義を、ビルドのときに2つの方法で確かめる。

- 文書に書かれた例と、規則から手で決まる例（丸め、切り捨て、範囲の境目、あふれ、非正規化数、規定しない入力）
- Leanを動かしている機械の変換との比較（疑似乱数の値）

機械の変換との比較は、定義の書き間違いを見つけるためのもので、定義の根拠にはしない。
-/

namespace CmVerify.Spec.Float.Cast.Test

open CmVerify.Spec
open CmVerify.Spec.Float
open CmVerify.Spec.Float.Test (next same32)

/-- 値を規定していて、その値が `v` である -/
def gives [BEq α] (r : Res α) (v : α) : Bool := !r.panic && !r.unspec && r.val == v

/-- 値を規定しない（実行時エラーにはしない） -/
def unspecified (r : Res α) : Bool := !r.panic && r.unspec

-- 整数から浮動小数: 正確に表せる値は、そのまま表す
#guard ofInt binary32 0 == 0
#guard ofInt binary32 1 == 0x3F800000
#guard ofInt binary32 (-1) == 0xBF800000
#guard ofInt binary32 16777216 == 0x4B800000
#guard ofInt binary32 (-2147483648) == 0xCF000000
#guard ofInt binary64 16777217 == 0x4170000010000000
#guard ofInt binary64 (-9223372036854775808) == 0xC3E0000000000000
-- 正確に表せない値は、最も近い値へ丸め、同じ近さなら仮数が偶数の方へ丸める
#guard ofInt binary32 16777217 == 0x4B800000                       -- 2^24 + 1 は 2^24 と 2^24 + 2 の中点で、偶数の 2^24 へ
#guard ofInt binary32 16777218 == 0x4B800001
#guard ofInt binary32 16777219 == 0x4B800002                       -- 2^24 + 3 は中点で、偶数の 2^24 + 4 へ
#guard ofInt binary32 33554433 == 0x4C000000                       -- 2^25 + 1 は、中点より下なので 2^25 へ
#guard ofInt binary32 33554435 == 0x4C000001                       -- 2^25 + 3 は、中点より上なので 2^25 + 4 へ
#guard ofInt binary32 2147483647 == 0x4F000000                     -- 2^31 - 1 は 2^31 へ
#guard ofInt binary32 2147483583 == 0x4EFFFFFF                     -- 2^31 - 65 は、中点より下なので 2^31 - 128 へ
#guard ofInt binary32 4294967295 == 0x4F800000                     -- 2^32 - 1 は 2^32 へ
#guard ofInt binary32 18446744073709551615 == 0x5F800000           -- 2^64 - 1 は 2^64 へ
#guard ofInt binary64 9007199254740993 == 0x4340000000000000       -- 2^53 + 1 は中点で、偶数の 2^53 へ
#guard ofInt binary64 9007199254740995 == 0x4340000000000002       -- 2^53 + 3 は中点で、偶数の 2^53 + 4 へ
#guard ofInt binary64 9223372036854775807 == 0x43E0000000000000    -- 2^63 - 1 は 2^63 へ
#guard ofInt binary64 18446744073709551615 == 0x43F0000000000000   -- 2^64 - 1 は 2^64 へ
#guard ofInt binary64 18446744073709550591 == 0x43EFFFFFFFFFFFFF   -- 2^64 - 1025 は、中点より下なので 2^64 - 2048 へ
-- 整数は、変換先の形式へ1回で丸める（倍精度を経由して2回丸めると、中点ちょうどになって別の値になる）
#guard ofInt binary32 9007199791611905 == 0x5A000001               -- 2^53 + 2^29 + 1 は、中点より上なので 2^53 + 2^30 へ
#guard narrow (ofInt binary64 9007199791611905) == 0x5A000000
#guard ofInt binary32 (-9007199791611905) == 0xDA000001
#guard ofInt binary32 9223372586610589697 == 0x5F000001            -- 2^63 + 2^39 + 1 は、中点より上なので 2^63 + 2^40 へ
#guard narrow (ofInt binary64 9223372586610589697) == 0x5F000000
-- 正確に表せる値では、値を変えない変換と同じビット列になる
#guard [0, 1, -1, 7, -7, 255, 65535, 16777216, -16777216, 2147483647, 9007199254740992, -9223372036854775808].all
  fun (v : Int) => ofIntExact binary64 v == some (ofInt binary64 v)
#guard [0, 1, -1, 7, -7, 255, 65535, 16777216, -16777216, 16777218, 2147483648, -9223372036854775808].all
  fun (v : Int) => ofIntExact binary32 v == some (ofInt binary32 v)

-- 浮動小数から整数: 小数部をゼロの方向へ切り捨てる
#guard truncate binary64 (ofRat binary64 314159 100000 false) == some 3  -- チュートリアルの `pi as int`
#guard truncate binary64 0x4004000000000000 == some 2                    -- 2.5
#guard truncate binary64 0xC004000000000000 == some (-2)                 -- -2.5
#guard truncate binary64 0x3FEFFFFFFFFFFFFF == some 0                    -- 1 のすぐ下
#guard truncate binary64 0xBFEFFFFFFFFFFFFF == some 0                    -- -1 のすぐ上
#guard truncate binary64 0xBFE0000000000000 == some 0                    -- -0.5
#guard truncate binary64 0x8000000000000000 == some 0                    -- 負のゼロ
#guard truncate binary64 0x1 == some 0                                   -- 最小の非正規化数
#guard truncate binary64 0x43E0000000000000 == some 9223372036854775808  -- 2^63
#guard truncate binary64 0x7FEFFFFFFFFFFFFF == some (2 ^ 1024 - 2 ^ 971) -- 最大の有限の値
#guard truncate binary32 0x40200000 == some 2                            -- 2.5
#guard truncate binary32 0xC0200000 == some (-2)                         -- -2.5
#guard truncate binary32 0x4EFFFFFF == some 2147483520                   -- 2^31 のすぐ下
#guard truncate binary64 0x7FF0000000000000 == none
#guard truncate binary64 0xFFF0000000000000 == none
#guard truncate binary64 0x7FF8000000000000 == none
#guard truncate binary32 0x7FC00000 == none

-- 倍精度から単精度: 最も近い値へ丸め、同じ近さなら仮数が偶数の方へ丸める
#guard narrow 0x3FF0000000000000 == 0x3F800000  -- 1
#guard narrow 0x3FB999999999999A == 0x3DCCCCCD  -- 0.1 に最も近い倍精度の値
#guard narrow 0x3FF0000000000001 == 0x3F800000  -- 1 のすぐ上は 1 へ
#guard narrow 0x3FF0000010000000 == 0x3F800000  -- 1 + 2^-24 は中点で、偶数の 1 へ
#guard narrow 0x3FF0000010000001 == 0x3F800001  -- 中点のすぐ上は 1 + 2^-23 へ
#guard narrow 0x3FF0000030000000 == 0x3F800002  -- 1 + 3 × 2^-24 は中点で、偶数の 1 + 2^-22 へ
#guard narrow 0x4170000010000000 == 0x4B800000  -- 16777217 は 16777216 へ
#guard narrow 0xC170000010000000 == 0xCB800000
-- 単精度の最大の有限の値を超えて丸められる値は、無限大になる
#guard narrow 0x47EFFFFFE0000000 == 0x7F7FFFFF  -- 単精度の最大の有限の値
#guard narrow 0x47EFFFFFEFFFFFFF == 0x7F7FFFFF  -- 最大の有限の値と 2^128 の中点のすぐ下
#guard narrow 0x47EFFFFFF0000000 == 0x7F800000  -- 中点は、偶数の 2^128 へ丸められて無限大になる
#guard narrow 0x7FEFFFFFFFFFFFFF == 0x7F800000  -- 倍精度の最大の有限の値
#guard narrow 0xFFEFFFFFFFFFFFFF == 0xFF800000
-- 非正規化数へ丸め、最小の非正規化数の半分以下はゼロになる（符号は残る）
#guard narrow 0x36A0000000000000 == 0x00000001  -- 2^-149
#guard narrow 0x3690000000000000 == 0x00000000  -- 2^-150 は 0 と 2^-149 の中点で、偶数の 0 へ
#guard narrow 0x3690000000000001 == 0x00000001  -- 中点のすぐ上は 2^-149 へ
#guard narrow 0x36A8000000000000 == 0x00000002  -- 3 × 2^-150 は中点で、偶数の 2^-148 へ
#guard narrow 0xB690000000000000 == 0x80000000  -- -(2^-150) は負のゼロへ
#guard narrow 0x0000000000000001 == 0x00000000  -- 倍精度の最小の非正規化数
#guard narrow 0x3810000000000000 == 0x00800000  -- 単精度の最小の正規化数
#guard narrow 0x380FFFFFE0000000 == 0x00800000  -- 最大の非正規化数と最小の正規化数の中点は、偶数の正規化数へ
#guard narrow 0x8000000000000000 == 0x80000000
#guard narrow 0x7FF0000000000000 == 0x7F800000
#guard narrow 0xFFF0000000000000 == 0xFF800000
#guard isNaN binary32 (narrow 0x7FF8000000000000)
#guard isNaN binary32 (narrow 0xFFF0000000000001)

-- 整数から浮動小数への変換（10.2節と10.3節）
#guard gives (castFromInt .int .double 16777217) 0x4170000010000000
#guard gives (castFromInt .int .float 16777217) 0x4B800000
#guard gives (castFromInt .long .float 9007199791611905) 0x5A000001
#guard gives (castFromInt .tiny .float (-128)) 0xC3000000
#guard gives (castFromInt .utiny .double 200) 0x4069000000000000
-- 符号なしの型の値は、符号なしの値として変換する
#guard gives (castFromInt .uint .double 4294967295) 0x41EFFFFFFFE00000
#guard gives (castFromInt .ulong .float 9223372036854775808) 0x5F000000
#guard gives (castFromInt .ulong .udouble 18446744073709551615) 0x43F0000000000000
-- `ufloat` と `udouble` へは、負でない値だけを規定する
#guard gives (castFromInt .int .ufloat 0) 0
#guard gives (castFromInt .long .ufloat 9007199791611905) 0x5A000001
#guard gives (castFromInt .ushort .udouble 65535) 0x40EFFFE000000000
#guard unspecified (castFromInt .int .ufloat (-1))
#guard unspecified (castFromInt .long .udouble (-9223372036854775808))
#guard unspecified (castFromInt .char .double 65)

-- 浮動小数から整数への変換（10.2節のfptosi切り詰めと、チュートリアルの `pi as int`）
#guard gives (castToInt .double .int (ofRat binary64 314159 100000 false)) 3
#guard gives (castToInt .double .int 0xC004000000000000) (-2)
#guard gives (castToInt .float .long 0x40200000) 2
-- 切り捨てた値が型の範囲に収まれば、その値になる
#guard gives (castToInt .double .tiny 0x405FE00000000000) 127               -- 127.5
#guard unspecified (castToInt .double .tiny 0x4060000000000000)              -- 128
#guard gives (castToInt .double .tiny 0xC060000000000000) (-128)            -- -128
#guard gives (castToInt .double .tiny 0xC060100000000000) (-128)            -- -128.5
#guard unspecified (castToInt .double .tiny 0xC060200000000000)              -- -129
#guard gives (castToInt .double .utiny 0x406FF00000000000) 255              -- 255.5
#guard unspecified (castToInt .double .utiny 0x4070000000000000)             -- 256
#guard gives (castToInt .double .int 0x41DFFFFFFFE00000) 2147483647         -- 2147483647.5
#guard unspecified (castToInt .double .int 0x41E0000000000000)               -- 2^31
#guard gives (castToInt .double .int 0xC1E0000000100000) (-2147483648)      -- -2147483648.5
#guard unspecified (castToInt .double .int 0xC1E0000000200000)               -- -2147483649
#guard gives (castToInt .double .uint 0x41EFFFFFFFF00000) 4294967295        -- 4294967295.5
#guard unspecified (castToInt .double .uint 0x41F0000000000000)              -- 2^32
#guard gives (castToInt .double .long 0x43DFFFFFFFFFFFFF) 9223372036854774784
#guard unspecified (castToInt .double .long 0x43E0000000000000)              -- 2^63
#guard gives (castToInt .double .long 0xC3E0000000000000) (-9223372036854775808)
#guard unspecified (castToInt .double .long 0xC3E0000000000001)
#guard gives (castToInt .double .ulong 0x43E0000000000000) 9223372036854775808
#guard gives (castToInt .double .ulong 0x43EFFFFFFFFFFFFF) 18446744073709549568
#guard unspecified (castToInt .double .ulong 0x43F0000000000000)             -- 2^64
#guard gives (castToInt .float .int 0x4EFFFFFF) 2147483520
#guard unspecified (castToInt .float .int 0x4F000000)                        -- 2^31
#guard gives (castToInt .float .int 0xCF000000) (-2147483648)
#guard unspecified (castToInt .float .int 0xCF000001)
-- 負の値を符号なしの型へ変換する場合も、切り捨てた値が `0` なら範囲に収まる
#guard gives (castToInt .double .uint 0xBFE0000000000000) 0                 -- -0.5
#guard gives (castToInt .double .ulong 0xBFEFFFFFFFFFFFFF) 0                -- -1 のすぐ上
#guard gives (castToInt .float .utiny 0x80000000) 0                         -- 負のゼロ
#guard unspecified (castToInt .double .uint 0xBFF0000000000000)              -- -1
#guard unspecified (castToInt .float .ushort 0xC0200000)                     -- -2.5
-- NaNと無限大は規定しない
#guard unspecified (castToInt .double .int 0x7FF8000000000000)
#guard unspecified (castToInt .double .long 0x7FF0000000000000)
#guard unspecified (castToInt .float .ulong 0xFF800000)
#guard unspecified (castToInt .float .tiny 0x7FC00000)
-- `ufloat` と `udouble` は、負でない値だけを規定する
#guard gives (castToInt .ufloat .int 0x40200000) 2
#guard gives (castToInt .udouble .ulong 0x43E0000000000000) 9223372036854775808
#guard unspecified (castToInt .ufloat .int 0xC0200000)
#guard unspecified (castToInt .udouble .int 0x8000000000000000)
#guard unspecified (castToInt .double .char 0x4050400000000000)

-- 浮動小数どうしの変換（10.3節。単精度から倍精度へは値を保ち、倍精度から単精度へは丸める）
#guard gives (castFloat .float .double 0x3DCCCCCD) 0x3FB99999A0000000
#guard gives (castFloat .float .double 0x80000000) 0x8000000000000000
#guard gives (castFloat .double .float 0x4170000010000000) 0x4B800000
#guard gives (castFloat .double .float 0x3FB999999999999A) 0x3DCCCCCD
#guard gives (castFloat .double .float 0x7FEFFFFFFFFFFFFF) 0x7F800000
#guard gives (castFloat .double .float 0xB690000000000000) 0x80000000
-- 形式が同じ組は、ビット列を変えない
#guard gives (castFloat .float .ufloat 0x40200000) 0x40200000
#guard gives (castFloat .udouble .double 0x3FF0000000000001) 0x3FF0000000000001
-- `ufloat` と `udouble` を含む組も、形式の変換は同じである
#guard gives (castFloat .ufloat .udouble 0x3DCCCCCD) 0x3FB99999A0000000
#guard gives (castFloat .udouble .ufloat 0x4170000010000000) 0x4B800000
#guard gives (castFloat .double .ufloat 0x3FF0000010000001) 0x3F800001
#guard gives (castFloat .ufloat .double 0x7F800000) 0x7FF0000000000000
-- 負の値（負のゼロを含む）を `ufloat` と `udouble` へ変換する場合と、負の `ufloat` と `udouble` からの変換は規定しない
#guard unspecified (castFloat .float .ufloat 0xC0200000)
#guard unspecified (castFloat .double .udouble 0x8000000000000000)
#guard unspecified (castFloat .double .ufloat 0xFFF0000000000000)
#guard unspecified (castFloat .ufloat .double 0xBF800000)
#guard !(castFloat .float .double 0xC0200000).unspec
-- NaNは、符号のビットが立っていても負の値として扱わず、NaNになる
#guard !(castFloat .double .ufloat 0xFFF8000000000000).unspec
#guard isNaN binary32 (castFloat .double .ufloat 0xFFF8000000000000).val
#guard isNaN binary64 (castFloat .float .double 0x7FC00001).val
#guard isNaN binary32 (castFloat .float .ufloat 0xFFC00000).val

/-- 幅 `w` の符号付きの整数として読む -/
def signedOf (w : Nat) (n : Nat) : Int :=
  let u := n % 2 ^ w
  if u ≥ 2 ^ (w - 1) then (u : Int) - (2 ^ w : Int) else u

/--
整数から浮動小数への丸めが、機械の変換と違った数。
64ビットの疑似乱数の上位のビットを落とし、桁数の違う値を作る。
-/
def mismatchesOfInt (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let r := s
    s := next s
    let u := r / 2 ^ (s % 64)
    let v := signedOf 64 u
    if ofInt binary64 (u : Int) != u.toUInt64.toFloat.toBits.toNat then bad := bad + 1
    if ofInt binary32 (u : Int) != u.toUInt64.toFloat32.toBits.toNat then bad := bad + 1
    if ofInt binary64 v != (Int64.ofInt v).toFloat.toBits.toNat then bad := bad + 1
    if ofInt binary32 v != (Int64.ofInt v).toFloat32.toBits.toNat then bad := bad + 1
  return bad

#guard mismatchesOfInt 3000 11 == 0

/-- 倍精度から単精度への丸めが、機械の変換と違った数 -/
def mismatchesNarrow (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let r := s
    s := next s
    -- 単精度の指数の範囲、単精度の非正規化数の範囲、全ての範囲の値を作る
    let frac := r % 2 ^ 52
    let sign := (r / 2 ^ 63) * 2 ^ 63
    let a := match s % 4 with
      | 0 => sign + (1023 - 127 + (s / 4) % 256) * 2 ^ 52 + frac
      | 1 => sign + (1023 - 152 + (s / 4) % 28) * 2 ^ 52 + frac
      -- 下位のビットを落として、中点ちょうどの値にも当てる
      | 2 => sign + (1023 - 127 + (s / 4) % 256) * 2 ^ 52 + (frac / 2 ^ 28) * 2 ^ 28
      | _ => r
    if !same32 (narrow a) (Float.ofBits a.toUInt64).toFloat32 then bad := bad + 1
    -- 単精度の値を倍精度にしてから戻すと、元の値に戻る
    let b := r % 2 ^ 32
    if !isNaN binary32 b && narrow (widen b) != b then bad := bad + 1
  return bad

#guard mismatchesNarrow 3000 13 == 0

/-- 機械の値が、型の範囲に収まる整数へ切り捨てられるかどうか（`t` は64ビットより狭い型） -/
def hostFits (t : IntTy) (trunc : Int) (inLong : Bool) : Bool :=
  inLong && t.minVal ≤ trunc && trunc ≤ t.maxVal

/-- 64ビットより狭い整数の型 -/
def narrowInts : List IntTy := [.tiny, .utiny, .short, .ushort, .int, .uint]

/--
浮動小数から整数への変換が、機械の変換と違った数。
機械の変換は範囲外の値を型の端に張り付けるので、範囲に収まる値だけを比べ、範囲の判定は機械の比較で確かめる。
-/
def mismatchesToInt (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let r := s
    s := next s
    -- 指数が -3 から 66 までの値を作る（整数の型の範囲の内と外の両方に当てる）
    let k := (s / 4) % 70
    let a := (r / 2 ^ 63) * 2 ^ 63 + (1023 - 3 + k) * 2 ^ 52 + (if s % 4 == 0 then (r % 2 ^ 52 / 2 ^ 40) * 2 ^ 40 else r % 2 ^ 52)
    let x := Float.ofBits a.toUInt64
    let inLong := x ≥ -9223372036854775808.0 && x < 9223372036854775808.0
    let inULong := x > -1.0 && x < 18446744073709551616.0
    let t := x.toInt64.toInt
    if inLong && truncate binary64 a != some t then bad := bad + 1
    if (castToInt .double .long a).unspec != !inLong then bad := bad + 1
    if (castToInt .double .ulong a).unspec != !inULong then bad := bad + 1
    if inULong && !gives (castToInt .double .ulong a) x.toUInt64.toNat then bad := bad + 1
    for ty in narrowInts do
      let c := castToInt .double ty a
      if c.unspec != !hostFits ty t inLong then bad := bad + 1
      if !c.unspec && c.val != t then bad := bad + 1
    -- 単精度の値でも同じことを確かめる
    let b := (r / 2 ^ 63) * 2 ^ 31 + (127 - 3 + k) * 2 ^ 23 + (r / 2 ^ 20) % 2 ^ 23
    let y := Float32.ofBits b.toUInt32
    let inLong32 := y ≥ -9223372036854775808.0 && y < 9223372036854775808.0
    let inULong32 := y > -1.0 && y < 18446744073709551616.0
    let t32 := y.toInt64.toInt
    if inLong32 && truncate binary32 b != some t32 then bad := bad + 1
    if (castToInt .float .long b).unspec != !inLong32 then bad := bad + 1
    if (castToInt .float .ulong b).unspec != !inULong32 then bad := bad + 1
    if inULong32 && !gives (castToInt .float .ulong b) y.toUInt64.toNat then bad := bad + 1
    for ty in narrowInts do
      let c := castToInt .float ty b
      if c.unspec != !hostFits ty t32 inLong32 then bad := bad + 1
      if !c.unspec && c.val != t32 then bad := bad + 1
  return bad

#guard mismatchesToInt 3000 17 == 0

end CmVerify.Spec.Float.Cast.Test
