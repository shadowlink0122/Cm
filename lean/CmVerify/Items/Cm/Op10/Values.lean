import CmVerify.Items.Cm.Op10.Types

/-!
# CM-OP-10 で使う値

整数の型ごとの値と、浮動小数の型ごとのビット列を並べる。
値は、境界の値と、種から作る疑似乱数の値である。

- 整数は、型の最大値と最小値、その隣の値、狭い型の最大値をまたぐ値（桁上がりと桁借りが、型の幅の全体に届くことを確かめる）
- 浮動小数は、`1.0` を足しても値が変わらない大きさの値、丸めが起きる値、ゼロ、無限大、NaN、非正規化数
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec

/-- 種から64ビットの疑似乱数を `n` 個作る -/
def rand64 (seed n : Nat) : List Nat :=
  let rs := (randoms seed (2 * n)).toArray
  (List.range n).map fun i => (rs[2 * i]! % 2 ^ 32) * 2 ^ 32 + rs[2 * i + 1]! % 2 ^ 32

/--
整数の型の、境界の値。

- `0`、`1`、`2`、`5`、`100` と、その符号を変えた値
- 型の最大値と最小値と、その隣の値（最大値への `++` と最小値への `--` は、値を規定しない）
- `2^7`、`2^8`、`2^15`、`2^16`、`2^31`、`2^32`、`2^63` と、その前後の値と、その符号を変えた値（型の範囲に収まるものだけ）
-/
def intBoundaries (t : IntTy) : List Int :=
  let small : List Int := [0, 1, 2, 5, 100, -1, -2, -100]
  let edges : List Int := [t.maxVal, t.maxVal - 1, t.minVal, t.minVal + 1]
  let powers : List Int := [7, 8, 15, 16, 31, 32, 63].flatMap fun k => [2 ^ k - 1, 2 ^ k, 2 ^ k + 1]
  let all := small ++ edges ++ powers ++ powers.map (- ·)
  dedup (all.filter fun v => t.minVal ≤ v && v ≤ t.maxVal)

/-- 整数の型の値（境界の値と、種から作る値） -/
def intValues (t : IntTy) (level : Level) (seed : Nat) : List Operand :=
  let n := match level with
    | .quick => 4
    | .full => 40
  let rnd := (rand64 (seed * 37 + t.width + (if t.signed then 1 else 0)) n).map fun r => wrap t (Int.ofNat r)
  (dedup (intBoundaries t ++ rnd)).map (Operand.int t)

/--
名前の付いた浮動小数の値（ビット列）。
`big` は、これ以上の大きさでは整数が1つおきにしか表せない値（倍精度は `2^53`、単精度は `2^24`）である。
-/
def floatSpecials (f : Spec.Float.Format) : List (String × Nat) :=
  let sign := Spec.Float.signBit f true
  let q := fun (num : Int) (den : Nat) => Spec.Float.ofRat f num den false
  let one := q 1 1
  let big : Int := 2 ^ (f.fw + 1)
  [ ("zero", 0), ("nzero", sign), ("one", one), ("none", sign + one), ("two", q 2 1), ("ntwo", q (-2) 1),
    ("half", q 1 2), ("nhalf", q (-1) 2), ("onehalf", q 3 2), ("ntwohalf", q (-5) 2),
    ("tenth", q 1 10), ("hundred", q 100 1),
    -- 1 と -1 の両隣の値
    ("oneup", one + 1), ("onedown", one - 1), ("noneup", sign + one + 1), ("nonedown", sign + one - 1),
    -- `1.0` を足した結果が、表せる2つの値のちょうど中間になる値（`big / 2 - 0.5` と `big + 2`）と、その前後の値
    ("belowhalfbig", q (big - 1) 2), ("halfbig", q (big / 2) 1), ("bigdown", q (big - 1) 1), ("big", q big 1),
    ("bigodd", q (big + 2) 1), ("bigeven", q (big + 4) 1), ("twobig", q (2 * big) 1),
    ("nbelowhalfbig", q (-(big - 1)) 2), ("nbigdown", q (-(big - 1)) 1), ("nbig", q (-big) 1), ("nbigodd", q (-(big + 2)) 1),
    -- 最大の有限の値
    ("max", Spec.Float.infBits f false - 1), ("nmax", Spec.Float.infBits f true - 1),
    -- 最小の非正規化数、最大の非正規化数、最小の正規化数
    ("tiny", 1), ("ntiny", sign + 1), ("submax", 2 ^ f.fw - 1), ("minnorm", 2 ^ f.fw),
    ("inf", Spec.Float.infBits f false), ("ninf", Spec.Float.infBits f true),
    -- NaN（ペイロードの違うもの、符号のビットが立ったもの、シグナルを出す種類のもの）
    ("nan", Spec.Float.nanBits f), ("nanpayload", Spec.Float.nanBits f + 1), ("nnan", sign + Spec.Float.nanBits f),
    ("snan", Spec.Float.infBits f false + 1) ]

/-- 名前の付いた浮動小数の値を引く -/
def special (t : FTy) (name : String) : Operand :=
  .flt t (((floatSpecials t.fmt).lookup name).getD 0)

/--
種から作る浮動小数の値。

- 指数が 1 に近く、仮数が疑似乱数の値
- 指数が `big` に近く、仮数が疑似乱数の値（`1.0` を足すと丸めが起きる）
- 全てのビットが疑似乱数の値
-/
def floatRandoms (f : Spec.Float.Format) (level : Level) (seed : Nat) : List Nat :=
  let (near, round, wide) := match level with
    | .quick => (5, 6, 0)
    | .full => (16, 24, 12)
  let rs := (rand64 (seed * 131 + f.width) (near + round + wide)).toArray
  let frac := fun (r : Nat) => r % 2 ^ f.fw
  let sign := fun (r : Nat) => if (r / 2 ^ 60) % 2 == 1 then Spec.Float.signBit f true else 0
  let nearVals := (List.range near).map fun i =>
    let r := rs[i]!
    sign r + (f.bias + i % 5 - 2) * 2 ^ f.fw + frac r
  let roundVals := (List.range round).map fun i =>
    let r := rs[near + i]!
    sign r + (f.bias + f.fw - 2 + i % 6) * 2 ^ f.fw + frac r
  let wideVals := (List.range wide).map fun i => rs[near + round + i]! % 2 ^ f.width
  nearVals ++ roundVals ++ wideVals

/-- 浮動小数の型の値（負の値を入れない型では、符号のビットが立った値を除く） -/
def floatValues (t : FTy) (level : Level) (seed : Nat) : List Operand :=
  let all := dedup ((floatSpecials t.fmt).map (·.2) ++ floatRandoms t.fmt level seed)
  (if t.nonNeg then all.filter (!Spec.Float.isNeg t.fmt ·) else all).map (Operand.flt t)

/-- 型の値 -/
def valuesOf (t : NumTy) (level : Level) (seed : Nat) : List Operand :=
  match t with
  | .int it => intValues it level seed
  | .flt ft => floatValues ft level seed

/--
対象の置き場所ごとの検査で使う、少数の値。

- 整数は、`7`、`-7`、最大値の1つ下、最小値の1つ上、型の幅の半分で桁上がりと桁借りが起きる値（どれも、`++` と `--` であふれない）
- 浮動小数は、`0.5`、`-2.5`、`-0.0`、`0.1`、`big - 1`（負の値を入れない型では、負の値の代わりに `1.5` と `100.0` を使う）
-/
def placeValues (t : NumTy) : List Operand :=
  match t with
  | .int it =>
    let h : Int := 2 ^ (it.width / 2)
    (dedup ([7, -7, it.maxVal - 1, it.minVal + 1, h - 1, h].map (wrap it))).map (Operand.int it)
  | .flt ft =>
    (if ft.nonNeg then ["half", "onehalf", "hundred", "tenth", "bigdown"]
     else ["half", "ntwohalf", "nzero", "tenth", "bigdown"]).map (special ft)

-- 境界の値は、型の範囲に収まる
#guard NumTy.intTypes.all fun t => (intBoundaries t).all fun v => t.minVal ≤ v && v ≤ t.maxVal
-- 狭い型の最大値をまたぐ値が入っている
#guard (intBoundaries .long).contains 4294967295 && (intBoundaries .long).contains (-4294967296)
#guard (intBoundaries .ulong).contains 9223372036854775807 && (intBoundaries .ulong).contains 9223372036854775808
#guard (intBoundaries .tiny).length == 12
-- 対象の置き場所ごとの検査の値は、`++` でも `--` でもあふれない
#guard NumTy.intTypes.all fun t => (placeValues (.int t)).all fun x =>
  !(stored .inc x).unspec && !(stored .dec x).unspec
-- 名前の付いた値は、全て見つかる（見つからない名前は `0` になるので、ゼロ以外は `0` でないことを確かめる）
#guard FTy.all.all fun t => (placeValues (.flt t)).all fun x =>
  match x with
  | .flt _ bits => bits != 0
  | .int _ _ => false
-- `big` は、倍精度では `2^53`、単精度では `2^24` である
#guard (floatSpecials Spec.Float.binary64).lookup "big" == some 0x4340000000000000
#guard (floatSpecials Spec.Float.binary32).lookup "big" == some 0x4B800000
-- 負の値を入れない型の値には、符号のビットが立った値が無い
#guard (floatValues .udouble .quick 1).all fun x =>
  match x with
  | .flt t bits => !Spec.Float.isNeg t.fmt bits
  | .int _ _ => false

end CmVerify.Items.Cm.Op10
