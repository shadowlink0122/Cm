import CmVerify.Items.Cm.Op09.Types

/-!
# CM-OP-09 で使う値

整数の型ごとの値と、浮動小数の型ごとのビット列を並べる。
値は、境界の値と、種から作る疑似乱数の値である。
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/--
左辺に使う整数の値。

- `0`、`1`、`2`、`-1`、`7`、`-7`、`40`、`100`、最大値、最小値
- 最上位のビットだけが立った値（符号なしの型で、符号付きと取り違えると負になる値）
-/
def intLeft (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let quick : List Int := [0, 1, 2, -1, 7, -7, 40, 100, t.maxVal, t.minVal, 2 ^ (t.width - 1)]
  let more : List Int :=
    [3, -100, t.maxVal - 1, t.minVal + 1,
      -- 0x55... と 0xAA... の並び
      (2 ^ t.width - 1) / 3, 2 * ((2 ^ t.width - 1) / 3)]
  let rnd : List Int := (randoms (seed * 41 + t.width + (if t.signed then 1 else 0)) 4).map Int.ofNat
  let all := match level with
    | .quick => quick
    | .full => quick ++ more ++ rnd
  dedup (all.map (wrap t))

/--
右辺に使う整数の値。

- `0`、`1`、`2`、`-1`、`7`、`-7`、最大値、最小値、最上位のビットだけが立った値
- 型の幅と、その間の値（`8`、`16`、`32`、`40`、`64`。シフト量を演算の幅で割った余りにすることを確かめる）
- 狭い型へ折り返すと `0` や `2` になる値（`256`、`258`、`65536`、`65538`、`4294967296`、`4294967298`。右辺を左辺の型へ変換してから演算することを確かめる）
-/
def intRight (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let w : Int := t.width
  let quick : List Int :=
    [0, 1, 2, -1, 7, -7, 8, 16, 32, 40, 64, t.maxVal, t.minVal, 2 ^ (t.width - 1),
      256, 258, 65536, 65538, 4294967296, 4294967298]
  let more : List Int := [3, w - 1, w + 1, 100, -100, t.maxVal - 1, t.minVal + 1, 255, 65535, 4294967295]
  let rnd : List Int := (randoms (seed * 43 + t.width + (if t.signed then 1 else 0)) 4).map Int.ofNat
  let all := match level with
    | .quick => quick
    | .full => quick ++ more ++ rnd
  dedup (all.map (wrap t))

/--
浮動小数を左辺にした組の右辺に使う整数の値。

- 単精度で正確に表せる上限の `16777216` と、その次の `16777217`（32ビット以上の型）
- 倍精度で正確に表せる上限の次の `9007199254740993` と、倍精度を経由して単精度へ丸めると別の値になる `9007199791611905`（64ビットの型）
-/
def intRightForFloat (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let extra : List Int :=
    (if t.width ≥ 32 then [16777216, 16777217] else []) ++
    (if t.width ≥ 64 then [9007199254740993, 9007199791611905] else [])
  dedup (intRight t level seed ++ extra.map (wrap t))

/-- 名前の付いた浮動小数の値（ビット列） -/
def floatSpecials (f : Spec.Float.Format) : List (String × Nat) :=
  let sign := Spec.Float.signBit f true
  let one := Spec.Float.ofRat f 1 1 false
  [ ("zero", 0), ("nzero", sign), ("one", one), ("none", sign + one),
    ("half", Spec.Float.ofRat f 1 2 false), ("onehalf", Spec.Float.ofRat f 3 2 false), ("ntwohalf", Spec.Float.ofRat f (-5) 2 false),
    ("three", Spec.Float.ofRat f 3 1 false), ("tenth", Spec.Float.ofRat f 1 10 false), ("twonine", Spec.Float.ofRat f 29 10 false),
    -- 1 のすぐ上の値（倍精度の値は、単精度へ丸めると 1 になる）
    ("oneup", one + 1),
    -- 単精度で正確に表せる整数の上限と、倍精度でだけ表せるその次の整数
    ("p24", Spec.Float.ofRat f 16777216 1 false), ("p24next", Spec.Float.ofRat f 16777217 1 false),
    -- 符号付きの32ビットと64ビットの範囲のすぐ外の値
    ("p31", Spec.Float.ofRat f (2 ^ 31) 1 false), ("p63", Spec.Float.ofRat f (2 ^ 63) 1 false),
    -- 最大の有限の値と、最小の非正規化数
    ("max", Spec.Float.infBits f false - 1), ("tiny", 1),
    ("inf", Spec.Float.infBits f false), ("ninf", Spec.Float.infBits f true), ("nan", Spec.Float.nanBits f) ]

/-- 種から64ビットの疑似乱数を `n` 個作る -/
def rand64 (seed n : Nat) : List Nat :=
  let rs := (randoms seed (2 * n)).toArray
  (List.range n).map fun i => (rs[2 * i]! % 2 ^ 32) * 2 ^ 32 + rs[2 * i + 1]! % 2 ^ 32

/-- 種から作る浮動小数の値（指数が `1` に近く、仮数が疑似乱数の値） -/
def floatRandoms (f : Spec.Float.Format) (level : Level) (seed : Nat) : List Nat :=
  let n := match level with
    | .quick => 2
    | .full => 8
  (rand64 (seed * 223 + f.width) n).zipIdx.map fun (r, i) =>
    (if (r / 2 ^ 60) % 2 == 1 then Spec.Float.signBit f true else 0) + (f.bias + i % 5 - 2) * 2 ^ f.fw + r % 2 ^ f.fw

/-- 浮動小数の型の値（負の値を入れない型では、符号のビットが立った値を除く） -/
def floatValues (t : FloatTy) (level : Level) (seed : Nat) : List Nat :=
  let all := dedup ((floatSpecials t.fmt).map (·.2) ++ floatRandoms t.fmt level seed)
  if t.nonNeg then all.filter (!Spec.Float.isNeg t.fmt ·) else all

/-- 左辺に使う値 -/
def leftValues (a : NumTy) (level : Level) (seed : Nat) : List Operand :=
  match a with
  | .int t => (intLeft t level seed).map (Operand.int t)
  | .flt t => (floatValues t level seed).map (Operand.flt t)

/-- 右辺に使う値（左辺が浮動小数の組では、丸めの境目の整数を足す） -/
def rightValues (a b : NumTy) (level : Level) (seed : Nat) : List Operand :=
  match b with
  | .int t =>
    let vs := if a.isFloat then intRightForFloat t level seed else intRight t level seed
    vs.map (Operand.int t)
  | .flt t => (floatValues t level seed).map (Operand.flt t)

end CmVerify.Items.Cm.Op09
