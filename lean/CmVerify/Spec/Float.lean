/-!
# Cmの浮動小数の意味論

`float` と `ufloat`（IEEE 754 の binary32）、`double` と `udouble`（binary64）の四則、符号の反転、比較を、ビット列の上の計算として書く。

- 根拠は、型の表（`docs/tutorials/ja/basics/variables.md` の「IEEE 754単精度」「IEEE 754倍精度」）と、比較の規則（`docs/tutorials/ja/basics/operators.md` の「浮動小数の `!=` はIEEE 754のunordered比較」）である
- `docs/design/CANONICAL_SPEC.md` には、浮動小数の演算の結果を定める節が無い
- 値は、ビット列を表す自然数で受け渡す
- 丸めは、最も近い値を選び、同じ近さなら仮数が偶数の方を選ぶ（IEEE 754 の既定の roundTiesToEven）
- 結果がNaNのとき、符号とペイロードは規定しない（`nanBits` は代表の1つを返すだけなので、比べるときは `isNaN` を使う）
- 値を変えない変換（整数から浮動小数への正確な変換 `ofIntExact`、単精度から倍精度への変換 `widen`）も置く（値を丸める変換は、ここには置かない）
-/

namespace CmVerify.Spec.Float

/-- 浮動小数の形式（指数部と小数部のビット数） -/
structure Format where
  /-- 指数部のビット数 -/
  ew : Nat
  /-- 小数部のビット数 -/
  fw : Nat
  deriving Repr, BEq, Inhabited

/-- `float` と `ufloat` の形式 -/
def binary32 : Format := { ew := 8, fw := 23 }

/-- `double` と `udouble` の形式 -/
def binary64 : Format := { ew := 11, fw := 52 }

namespace Format

/-- 全体のビット数 -/
def width (f : Format) : Nat := 1 + f.ew + f.fw

/-- 指数の偏り -/
def bias (f : Format) : Nat := 2 ^ (f.ew - 1) - 1

/-- 無限大とNaNを表す指数部（全てのビットが1） -/
def expAll (f : Format) : Nat := 2 ^ f.ew - 1

end Format

/-- ビット列の表す値 -/
inductive Val where
  | nan
  | inf (neg : Bool)
  /-- 有限の値 `±m × 2^e`（`m = 0` ならゼロ） -/
  | fin (neg : Bool) (m : Nat) (e : Int)
  deriving Repr, BEq, Inhabited

/-- ビット列を値にする -/
def decode (f : Format) (bits : Nat) : Val :=
  let frac := bits % 2 ^ f.fw
  let exp := (bits / 2 ^ f.fw) % 2 ^ f.ew
  let neg := (bits / 2 ^ (f.ew + f.fw)) % 2 == 1
  if exp == f.expAll then (if frac == 0 then .inf neg else .nan)
  -- 指数部が0のものは、非正規化数（とゼロ）
  else if exp == 0 then .fin neg frac (1 - (f.bias : Int) - (f.fw : Int))
  else .fin neg (frac + 2 ^ f.fw) ((exp : Int) - (f.bias : Int) - (f.fw : Int))

/-- 符号のビット -/
def signBit (f : Format) (neg : Bool) : Nat := if neg then 2 ^ (f.ew + f.fw) else 0

/-- 無限大のビット列 -/
def infBits (f : Format) (neg : Bool) : Nat := signBit f neg + f.expAll * 2 ^ f.fw

/-- ゼロのビット列 -/
def zeroBits (f : Format) (neg : Bool) : Nat := signBit f neg

/-- NaNの代表のビット列（正の静かなNaN。符号とペイロードは規定しない） -/
def nanBits (f : Format) : Nat := f.expAll * 2 ^ f.fw + 2 ^ (f.fw - 1)

/-- NaNかどうか -/
def isNaN (f : Format) (bits : Nat) : Bool := decode f bits == .nan

/-- 符号のビットが立っているかどうか -/
def isNeg (f : Format) (bits : Nat) : Bool := (bits / 2 ^ (f.ew + f.fw)) % 2 == 1

/-- `num / den < 2^e` かどうか -/
def below (num den : Nat) (e : Int) : Bool :=
  if e ≥ 0 then num < den * 2 ^ e.toNat else num * 2 ^ (-e).toNat < den

/--
正の有理数 `num / den` を丸めたビット列（`num > 0`、`den > 0`）。

1. `2^e ≤ num / den < 2^(e+1)` となる `e` を求める（最小の指数より小さければ、最小の指数にして非正規化数として丸める）
2. 仮数の最下位の重み `2^(e - fw)` で割った商を、最も近い整数（同じ近さなら偶数）に丸める
3. 丸めで仮数が1桁増えたら、指数を1つ上げる
4. 指数が最大を超えたら無限大にする
-/
def roundPos (f : Format) (neg : Bool) (num den : Nat) : Nat :=
  let e0 : Int := (Nat.log2 num : Int) - (Nat.log2 den : Int)
  let e1 : Int := if below num den e0 then e0 - 1 else e0
  let emin : Int := 1 - (f.bias : Int)
  let e2 : Int := if e1 < emin then emin else e1
  let q : Int := e2 - (f.fw : Int)
  let n := if q ≥ 0 then num else num * 2 ^ (-q).toNat
  let d := if q ≥ 0 then den * 2 ^ q.toNat else den
  let m0 := n / d
  let r := n % d
  let m1 := if 2 * r > d || (2 * r == d && m0 % 2 == 1) then m0 + 1 else m0
  let carry := m1 == 2 ^ (f.fw + 1)
  let m := if carry then 2 ^ f.fw else m1
  let e : Int := if carry then e2 + 1 else e2
  if e > (f.bias : Int) then infBits f neg
  else if m < 2 ^ f.fw then signBit f neg + m
  else signBit f neg + (e + (f.bias : Int)).toNat * 2 ^ f.fw + (m - 2 ^ f.fw)

/-- 有理数 `num / den`（`den > 0`）を丸めたビット列。ちょうどゼロのときの符号は `zeroNeg` で決める -/
def ofRat (f : Format) (num : Int) (den : Nat) (zeroNeg : Bool) : Nat :=
  if num == 0 then zeroBits f zeroNeg else roundPos f (num < 0) num.natAbs den

/-- 有限の値 `±m × 2^e` を、符号付きの分子と分母にする -/
def toRat (neg : Bool) (m : Nat) (e : Int) : Int × Nat :=
  let s : Int := if neg then -1 else 1
  if e ≥ 0 then (s * ((m * 2 ^ e.toNat : Nat) : Int), 1) else (s * (m : Int), 2 ^ (-e).toNat)

/-- 単項の `-`（符号のビットを反転する。ゼロとNaNでも同じ） -/
def neg (f : Format) (a : Nat) : Nat :=
  let s := 2 ^ (f.ew + f.fw)
  if isNeg f a then a - s else a + s

/-- `+` -/
def add (f : Format) (a b : Nat) : Nat :=
  match decode f a, decode f b with
  | .nan, _ => nanBits f
  | _, .nan => nanBits f
  -- 符号の違う無限大の和はNaN
  | .inf s, .inf t => if s == t then infBits f s else nanBits f
  | .inf s, .fin _ _ _ => infBits f s
  | .fin _ _ _, .inf t => infBits f t
  | .fin s m e, .fin t n k =>
    let (p, d1) := toRat s m e
    let (q, d2) := toRat t n k
    -- 和がちょうどゼロのときは、両方が負のゼロのときだけ負のゼロになる
    ofRat f (p * (d2 : Int) + q * (d1 : Int)) (d1 * d2) (s && t)

/-- `-`（`a + (-b)`） -/
def sub (f : Format) (a b : Nat) : Nat := add f a (neg f b)

/-- `*` -/
def mul (f : Format) (a b : Nat) : Nat :=
  match decode f a, decode f b with
  | .nan, _ => nanBits f
  | _, .nan => nanBits f
  | .inf s, .inf t => infBits f (s != t)
  -- ゼロと無限大の積はNaN
  | .inf s, .fin t n _ => if n == 0 then nanBits f else infBits f (s != t)
  | .fin s m _, .inf t => if m == 0 then nanBits f else infBits f (s != t)
  | .fin s m e, .fin t n k =>
    let (p, d1) := toRat false m e
    let (q, d2) := toRat false n k
    ofRat f (if s != t then -(p * q) else p * q) (d1 * d2) (s != t)

/-- `/`（ゼロで割っても実行時エラーにならない） -/
def div (f : Format) (a b : Nat) : Nat :=
  match decode f a, decode f b with
  | .nan, _ => nanBits f
  | _, .nan => nanBits f
  | .inf _, .inf _ => nanBits f
  | .inf s, .fin t _ _ => infBits f (s != t)
  | .fin s _ _, .inf t => zeroBits f (s != t)
  | .fin s m e, .fin t n k =>
    if n == 0 then
      -- ゼロをゼロで割るとNaN、それ以外をゼロで割ると無限大
      if m == 0 then nanBits f else infBits f (s != t)
    else
      let (p, d1) := toRat false m e
      let (q, d2) := toRat false n k
      -- (p / d1) / (q / d2) = (p * d2) / (q * d1)
      let num := p * (d2 : Int)
      ofRat f (if s != t then -num else num) (q.natAbs * d1) (s != t)

/-- 順序（どちらかがNaNなら `none`。正のゼロと負のゼロは等しい） -/
def cmp (f : Format) (a b : Nat) : Option Ordering :=
  match decode f a, decode f b with
  | .nan, _ => none
  | _, .nan => none
  | .inf s, .inf t => some (if s == t then .eq else if s then .lt else .gt)
  | .inf s, .fin _ _ _ => some (if s then .lt else .gt)
  | .fin _ _ _, .inf t => some (if t then .gt else .lt)
  | .fin s m e, .fin t n k =>
    let (p, d1) := toRat s m e
    let (q, d2) := toRat t n k
    some (compare (p * (d2 : Int)) (q * (d1 : Int)))

/-- `==`（どちらかがNaNなら偽） -/
def eq (f : Format) (a b : Nat) : Bool := cmp f a b == some .eq

/-- `!=`（どちらかがNaNなら真） -/
def ne (f : Format) (a b : Nat) : Bool := !eq f a b

/-- `<`（どちらかがNaNなら偽） -/
def lt (f : Format) (a b : Nat) : Bool := cmp f a b == some .lt

/-- `<=`（どちらかがNaNなら偽） -/
def le (f : Format) (a b : Nat) : Bool := cmp f a b == some .lt || cmp f a b == some .eq

/-- `>`（どちらかがNaNなら偽） -/
def gt (f : Format) (a b : Nat) : Bool := cmp f a b == some .gt

/-- `>=`（どちらかがNaNなら偽） -/
def ge (f : Format) (a b : Nat) : Bool := cmp f a b == some .gt || cmp f a b == some .eq

/--
整数の値を、形式 `f` で正確に表したビット列。
正確に表せない値は `none` にする（丸めた値は返さない）。
-/
def ofIntExact (f : Format) (v : Int) : Option Nat :=
  let bits := ofRat f v 1 false
  match decode f bits with
  | .fin s m e =>
    let (p, d) := toRat s m e
    if p == v * (d : Int) then some bits else none
  | _ => none

/--
単精度のビット列を、同じ値を表す倍精度のビット列にする。
単精度の値は、全て倍精度で正確に表せる（負のゼロは負のゼロ、無限大は同じ符号の無限大になる）。
NaNは代表のビット列にする。
-/
def widen (bits : Nat) : Nat :=
  match decode binary32 bits with
  | .nan => nanBits binary64
  | .inf s => infBits binary64 s
  | .fin s m e =>
    let (p, d) := toRat s m e
    ofRat binary64 p d s

end CmVerify.Spec.Float
