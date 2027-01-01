import CmVerify.Item
import CmVerify.Spec.Mixed

/-!
# CM-OP-07 で使う値

整数の型ごとの値と、浮動小数の形式ごとのビット列を並べる。
値は、境界の値と、種から作る疑似乱数の値である。
-/

namespace CmVerify.Items.Cm.Op07

open CmVerify.Gen
open CmVerify.Spec

/-- 算術とビット演算ができる整数の型（`char` は比較だけができるので、含まない） -/
def numbers : List IntTy := IntTy.arith ++ IntTy.sized

/-- 型の範囲に収める（2の補数で折り返す） -/
def wrap (t : IntTy) (x : Int) : Int :=
  let m : Int := 2 ^ t.width
  let u := x % m
  if t.signed && u > t.maxVal then u - m else u

/-- 値をCmのソースに書く（`char` は整数からの `as` で書く） -/
def intLit (t : IntTy) (v : Int) : String :=
  if t == .char then s!"{v} as char" else toString v

/-- 値を型の幅のビット列にする -/
def bitsOf (t : IntTy) (v : Int) : BitVec t.width := BitVec.ofInt t.width v

/-- 型の値の表記かどうか -/
def acceptsInt (t : IntTy) (s : String) : Bool :=
  match s.toInt? with
  | some v => t.minVal ≤ v && v ≤ t.maxVal
  | none => false

/-- `bool` の表記かどうか -/
def acceptsBool (s : String) : Bool := s == "true" || s == "false"

/--
整数の型の値。

- `0`、`1`、`2`、`-1`、`7`、`-7`、最大値、最小値
- 他の型の幅と、その間の値（`8`、`16`、`32`、`40`、`64`。シフト量を演算の幅で割った余りにすることを確かめる）
- 最上位のビットだけが立った値（符号なしの型で、符号付きと取り違えると負になる値）
-/
def intValues (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let w : Int := t.width
  let quick : List Int := [0, 1, 2, -1, 7, -7, 8, 16, 32, 40, 64, t.maxVal, t.minVal, 2 ^ (t.width - 1)]
  let more : List Int :=
    [3, w - 1, w + 1, 100, -100, t.maxVal - 1, t.minVal + 1,
      -- 0x55... と 0xAA... の並び
      (2 ^ t.width - 1) / 3, 2 * ((2 ^ t.width - 1) / 3)]
  let rnd : List Int := (randoms (seed * 37 + t.width + (if t.signed then 1 else 0)) 4).map Int.ofNat
  let all := match level with
    | .quick => quick
    | .full => quick ++ more ++ rnd
  dedup (all.map (wrap t))

/-- 浮動小数との組で使う整数の値（単精度で正確に表せる上限の `16777216` と、その次の値を足す） -/
def intValuesForFloat (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let extra : List Int := if t.width ≥ 32 then [16777216, 16777217] else []
  dedup (intValues t level seed ++ extra.map (wrap t))

/-- 名前の付いた浮動小数の値（ビット列） -/
def floatSpecials (f : Spec.Float.Format) : List (String × Nat) :=
  let sign := Spec.Float.signBit f true
  let one := Spec.Float.ofRat f 1 1 false
  -- これより上では、整数が1つおきにしか表せない
  let big := 2 ^ (f.fw + 1)
  [ ("zero", 0), ("nzero", sign), ("one", one), ("none", sign + one),
    ("half", Spec.Float.ofRat f 1 2 false), ("onehalf", Spec.Float.ofRat f 3 2 false), ("ntwohalf", Spec.Float.ofRat f (-5) 2 false),
    ("three", Spec.Float.ofRat f 3 1 false), ("tenth", Spec.Float.ofRat f 1 10 false),
    -- 1 の両隣の値（倍精度の値は、単精度へ丸めると 1 になる）
    ("oneup", one + 1), ("onedown", one - 1),
    -- 単精度で正確に表せる整数の上限と、倍精度でだけ表せるその次の整数
    ("p24", Spec.Float.ofRat f 16777216 1 false), ("p24next", Spec.Float.ofRat f 16777217 1 false),
    ("big", Spec.Float.ofRat f big 1 false),
    -- 符号付きの32ビットと64ビットの範囲のすぐ外の値
    ("p31", Spec.Float.ofRat f (2 ^ 31) 1 false), ("p63", Spec.Float.ofRat f (2 ^ 63) 1 false),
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
  (rand64 (seed * 211 + f.width) n).zipIdx.map fun (r, i) =>
    (if (r / 2 ^ 60) % 2 == 1 then Spec.Float.signBit f true else 0) + (f.bias + i % 5 - 2) * 2 ^ f.fw + r % 2 ^ f.fw

/-- 浮動小数の型の値（負の値を入れない型では、符号のビットが立った値を除く） -/
def floatValues (t : Mixed.FloatTy) (level : Level) (seed : Nat) : List Nat :=
  let all := dedup ((floatSpecials t.fmt).map (·.2) ++ floatRandoms t.fmt level seed)
  if t.nonNeg then all.filter (!Spec.Float.isNeg t.fmt ·) else all

/-- ビット列の16進の表記（説明に使う） -/
def hex (f : Spec.Float.Format) (b : Nat) : String :=
  let ds := Nat.toDigits 16 b
  "0x" ++ String.ofList (List.replicate (f.width / 4 - ds.length) '0' ++ ds)

end CmVerify.Items.Cm.Op07
