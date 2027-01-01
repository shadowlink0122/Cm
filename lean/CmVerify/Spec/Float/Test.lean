import CmVerify.Spec.Float

/-!
# 浮動小数の意味論の定義の確認

`Spec/Float.lean` の定義を、ビルドのときに2つの方法で確かめる。

- IEEE 754 の規則から手で決まる例（丸め、ゼロの符号、無限大、NaN）
- Leanを動かしている機械の浮動小数の演算との比較（疑似乱数のビット列の組）

機械の演算との比較は、定義の書き間違いを見つけるためのもので、定義の根拠にはしない。
-/

namespace CmVerify.Spec.Float.Test

open CmVerify.Spec.Float

-- 丸め（最も近い値、同じ近さなら偶数）
#guard add binary64 0x3FB999999999999A 0x3FC999999999999A == 0x3FD3333333333334  -- 0.1 + 0.2
#guard div binary64 0x3FF0000000000000 0x4008000000000000 == 0x3FD5555555555555  -- 1 / 3
#guard add binary64 0x4340000000000000 0x3FF0000000000000 == 0x4340000000000000  -- 2^53 + 1 は 2^53 へ
#guard add binary64 0x4340000000000001 0x3FF0000000000000 == 0x4340000000000002  -- 2^53 + 2 + 1 は 2^53 + 4 へ
#guard add binary32 0x3DCCCCCD 0x3E4CCCCD == 0x3E99999A                          -- 0.1 + 0.2
#guard div binary32 0x3F800000 0x40400000 == 0x3EAAAAAB                          -- 1 / 3

-- あふれと非正規化数
#guard mul binary64 0x7FEFFFFFFFFFFFFF 0x4000000000000000 == 0x7FF0000000000000  -- 最大の有限の値 × 2 は無限大
#guard div binary64 0x1 0x4000000000000000 == 0x0                                -- 最小の非正規化数 / 2 は 0
#guard div binary64 0x3 0x4000000000000000 == 0x2                                -- 最小の非正規化数の 1.5 倍は 2 倍へ
#guard add binary64 0x000FFFFFFFFFFFFF 0x1 == 0x0010000000000000                 -- 最大の非正規化数の次は最小の正規化数
#guard mul binary32 0x00800000 0x3F000000 == 0x00400000                          -- 最小の正規化数 / 2 は非正規化数

-- ゼロの符号
#guard add binary64 0x8000000000000000 0x8000000000000000 == 0x8000000000000000  -- (-0) + (-0) = -0
#guard add binary64 0x0 0x8000000000000000 == 0x0                                -- (+0) + (-0) = +0
#guard sub binary64 0x3FF0000000000000 0x3FF0000000000000 == 0x0                 -- 1 - 1 = +0
#guard sub binary64 0x8000000000000000 0x0 == 0x8000000000000000                 -- (-0) - (+0) = -0
#guard mul binary64 0x0 0xBFF0000000000000 == 0x8000000000000000                 -- 0 × (-1) = -0
#guard neg binary64 0x0 == 0x8000000000000000
#guard neg binary64 0x8000000000000000 == 0x0
#guard neg binary32 0x3F800000 == 0xBF800000

-- 無限大とNaN
#guard isNaN binary64 (sub binary64 0x7FF0000000000000 0x7FF0000000000000)       -- inf - inf
#guard isNaN binary64 (mul binary64 0x0 0x7FF0000000000000)                      -- 0 × inf
#guard isNaN binary64 (div binary64 0x0 0x8000000000000000)                      -- 0 / -0
#guard isNaN binary64 (div binary64 0x7FF0000000000000 0xFFF0000000000000)       -- inf / -inf
#guard isNaN binary64 (add binary64 0x7FF8000000000000 0x3FF0000000000000)       -- NaN + 1
#guard isNaN binary64 (neg binary64 0x7FF8000000000000)
#guard div binary64 0x3FF0000000000000 0x8000000000000000 == 0xFFF0000000000000  -- 1 / -0 = -inf
#guard div binary64 0x3FF0000000000000 0x7FF0000000000000 == 0x0                 -- 1 / inf = 0

-- 比較
#guard eq binary64 0x0 0x8000000000000000
#guard !lt binary64 0x8000000000000000 0x0
#guard le binary64 0x8000000000000000 0x0
#guard !eq binary64 0x7FF8000000000000 0x7FF8000000000000
#guard ne binary64 0x7FF8000000000000 0x7FF8000000000000
#guard !lt binary64 0x7FF8000000000000 0x3FF0000000000000
#guard !ge binary64 0x7FF8000000000000 0x7FF8000000000000
#guard lt binary64 0xFFF0000000000000 0xFFEFFFFFFFFFFFFF
#guard gt binary32 0x7F800000 0x7F7FFFFF

/-- 比較に使う疑似乱数（64ビットの線形合同法） -/
def next (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

/-- 定義の結果が、機械の結果と同じかどうか（NaNは、NaNであることだけを比べる） -/
def same64 (x : Nat) (y : Float) : Bool :=
  if y.isNaN then isNaN binary64 x else x == y.toBits.toNat

/-- `double` の演算と比較が、機械の結果と違った数 -/
def mismatches64 (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := s
    s := next s
    -- 指数の近い組と、非正規化数に近い組も作る（丸めと桁落ちに当たりやすくする）
    let b := if s % 4 == 0 then (a / 2 ^ 52) * 2 ^ 52 + s % 2 ^ 52 else if s % 4 == 1 then s % 2 ^ 53 else s
    let fa := Float.ofBits a.toUInt64
    let fb := Float.ofBits b.toUInt64
    if !same64 (add binary64 a b) (fa + fb) then bad := bad + 1
    if !same64 (sub binary64 a b) (fa - fb) then bad := bad + 1
    if !same64 (mul binary64 a b) (fa * fb) then bad := bad + 1
    if !same64 (div binary64 a b) (fa / fb) then bad := bad + 1
    if !same64 (neg binary64 a) (-fa) then bad := bad + 1
    if (eq binary64 a b) != (fa == fb) then bad := bad + 1
    if (ne binary64 a b) != (fa != fb) then bad := bad + 1
    if (lt binary64 a b) != decide (fa < fb) then bad := bad + 1
    if (le binary64 a b) != decide (fa ≤ fb) then bad := bad + 1
    if (gt binary64 a b) != decide (fa > fb) then bad := bad + 1
    if (ge binary64 a b) != decide (fa ≥ fb) then bad := bad + 1
  return bad

/-- 定義の結果が、機械の結果と同じかどうか（`float`） -/
def same32 (x : Nat) (y : Float32) : Bool :=
  if y.isNaN then isNaN binary32 x else x == y.toBits.toNat

/-- `float` の演算と比較が、機械の結果と違った数 -/
def mismatches32 (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := (s / 2 ^ 16) % 2 ^ 32
    s := next s
    let r := (s / 2 ^ 16) % 2 ^ 32
    let b := if s % 4 == 0 then (a / 2 ^ 23) * 2 ^ 23 + r % 2 ^ 23 else if s % 4 == 1 then r % 2 ^ 24 else r
    let fa := Float32.ofBits a.toUInt32
    let fb := Float32.ofBits b.toUInt32
    if !same32 (add binary32 a b) (fa + fb) then bad := bad + 1
    if !same32 (sub binary32 a b) (fa - fb) then bad := bad + 1
    if !same32 (mul binary32 a b) (fa * fb) then bad := bad + 1
    if !same32 (div binary32 a b) (fa / fb) then bad := bad + 1
    if !same32 (neg binary32 a) (-fa) then bad := bad + 1
    if (eq binary32 a b) != (fa == fb) then bad := bad + 1
    if (ne binary32 a b) != (fa != fb) then bad := bad + 1
    if (lt binary32 a b) != decide (fa < fb) then bad := bad + 1
    if (le binary32 a b) != decide (fa ≤ fb) then bad := bad + 1
    if (gt binary32 a b) != decide (fa > fb) then bad := bad + 1
    if (ge binary32 a b) != decide (fa ≥ fb) then bad := bad + 1
  return bad

#guard mismatches64 3000 1 == 0
#guard mismatches32 3000 3 == 0

-- 整数は、正確に表せる値だけをビット列にする（`16777217` は単精度では表せない）
#guard ofIntExact binary32 0 == some 0
#guard ofIntExact binary32 16777216 == some 0x4B800000
#guard ofIntExact binary32 16777217 == none
#guard ofIntExact binary32 16777218 == some 0x4B800001
#guard ofIntExact binary32 (-16777216) == some 0xCB800000
#guard ofIntExact binary64 16777217 == some 0x4170000010000000
#guard ofIntExact binary64 9007199254740992 == some 0x4340000000000000
#guard ofIntExact binary64 9007199254740993 == none
#guard ofIntExact binary64 (-1) == some 0xBFF0000000000000
#guard ofIntExact binary64 (-9223372036854775808) == some 0xC3E0000000000000
#guard ofIntExact binary64 9223372036854775807 == none
#guard ofIntExact binary64 18446744073709551615 == none
#guard ofIntExact binary64 18446744073709551616 == some 0x43F0000000000000

-- 単精度から倍精度へは、値を変えずに移せる
#guard widen 0x3F800000 == 0x3FF0000000000000  -- 1
#guard widen 0x3DCCCCCD == 0x3FB99999A0000000  -- 0.1 に最も近い単精度の値
#guard widen 0x80000000 == 0x8000000000000000  -- 負のゼロ
#guard widen 0x00000001 == 0x36A0000000000000  -- 最小の非正規化数
#guard widen 0x7F7FFFFF == 0x47EFFFFFE0000000  -- 最大の有限の値
#guard widen 0x7F800000 == 0x7FF0000000000000  -- 正の無限大
#guard widen 0xFF800000 == 0xFFF0000000000000  -- 負の無限大
#guard isNaN binary64 (widen 0x7FC00000)

/-- 値を変えない変換が、機械の変換と違う個数（単精度のビット列と、符号付き64ビットの整数を `n` 個ずつ試す） -/
def mismatchesExact (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := (s / 2 ^ 16) % 2 ^ 32
    if !same64 (widen a) (Float32.ofBits a.toUInt32).toFloat then bad := bad + 1
    s := next s
    -- 上位のビットを落として、正確に表せる値と表せない値の両方を作る
    let v : Int := Int.ofNat ((s / 2 ^ (s % 48)) % 2 ^ 63) * (if (s / 2 ^ 62) % 2 == 1 then -1 else 1)
    let host := Float.ofInt v
    -- 機械の変換は丸めるので、元の整数へ戻せるときだけ正確に表せている（2 の 63 乗へ丸められた値は、整数へ戻すと範囲の端に張り付くので除く）
    let exact := host < 9223372036854775808.0 && host.toInt64.toInt == v
    match ofIntExact binary64 v with
    | some bits => if !(exact && bits == host.toBits.toNat) then bad := bad + 1
    | none => if exact then bad := bad + 1
  return bad

#guard mismatchesExact 3000 5 == 0

end CmVerify.Spec.Float.Test
