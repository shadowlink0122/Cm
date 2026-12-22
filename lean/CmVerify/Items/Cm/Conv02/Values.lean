import CmVerify.Items.Cm.Conv02.Types

/-!
# CM-CONV-02 で使う値

- 実行時に変換する検査は、型の境界の値と、種から作る疑似乱数の値を使う
- 定数を変換する検査は、境界の値のうち、リテラルで正確に書けて、結果が決まるものを使う
- 倍精度へ丸めてから単精度へ丸めると結果が変わる値は、定数を変換する検査では別の組み合わせに分ける
-/

namespace CmVerify.Items.Cm.Conv02

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float

/-- 種から64ビットの疑似乱数を `n` 個作る -/
def rand64 (seed n : Nat) : List Nat :=
  let rs := (randoms seed (2 * n)).toArray
  (List.range n).map fun i => (rs[2 * i]! % 2 ^ 32) * 2 ^ 32 + rs[2 * i + 1]! % 2 ^ 32

/-- 型の範囲に収める（2の補数で折り返す） -/
def wrap (t : IntTy) (x : Int) : Int :=
  let m : Int := 2 ^ t.width
  let u := x % m
  if t.signed && u > t.maxVal then u - m else u

/--
整数の型の境界の値（型の範囲に収まるものだけを残す）。

- 小さい値と、型の端の値、最上位のビットだけが立った値とその両隣
- 単精度で正確に表せる整数の上限（`2^24`）の前後の値と、単精度の隣の値の中点になる値
- 倍精度で正確に表せる整数の上限（`2^53`）の前後の値と、倍精度の隣の値の中点になる値
- 倍精度へ丸めてから単精度へ丸めると、1回で丸めた結果と違う値
- 丸めると型の最大値を超える値
-/
def intEdges (t : IntTy) : List Int :=
  let w := t.width
  let small : List Int := [0, 1, 2, 7, 100, -1, -2, -7, -100]
  let ends : List Int := [t.minVal, t.minVal + 1, t.maxVal - 1, t.maxVal, 2 ^ (w - 1) - 1, 2 ^ (w - 1), 2 ^ (w - 1) + 1]
  let single : List Int := [2 ^ 24 - 1, 2 ^ 24, 2 ^ 24 + 1, 2 ^ 24 + 2, 2 ^ 24 + 3, 2 ^ 25 + 1, 2 ^ 25 + 3]
  let near32 : List Int := [2 ^ 31 - 65, 2 ^ 31 - 64, 2 ^ 31 + 128, 2 ^ 31 + 129, 2 ^ 32 - 129, 2 ^ 32 - 128]
  let double : List Int := [2 ^ 53 - 1, 2 ^ 53, 2 ^ 53 + 1, 2 ^ 53 + 2, 2 ^ 53 + 3]
  let twice : List Int := [2 ^ 53 + 2 ^ 29 + 1, 2 ^ 53 + 3 * 2 ^ 29 - 1, 2 ^ 62 + 2 ^ 38 + 1, 2 ^ 62 + 3 * 2 ^ 38 - 1,
    2 ^ 63 + 2 ^ 39 + 1, 2 ^ 63 + 3 * 2 ^ 39 - 1]
  let near64 : List Int := [2 ^ 63 - 513, 2 ^ 63 - 512, 2 ^ 63 + 1024, 2 ^ 63 + 1025, 2 ^ 64 - 1025, 2 ^ 64 - 1024]
  let pos := single ++ near32 ++ double ++ twice ++ near64
  dedup ((small ++ ends ++ pos ++ pos.map (-·)).filter fun v => t.minVal ≤ v && v ≤ t.maxVal)

/-- 種から作る整数の値（上位のビットを落として、桁数の違う値にする） -/
def intRandoms (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let n := match level with
    | .quick => 6
    | .full => 40
  (rand64 (seed * 53 + t.width + (if t.signed then 1 else 0)) n).zipIdx.map fun (r, i) =>
    wrap t ((r / 2 ^ ((i * 7) % t.width) : Nat) : Int)

/-- `m × 2^e` を、分子と分母にする -/
def scaled (m : Nat) (e : Int) : Int × Nat :=
  if e ≥ 0 then (((m * 2 ^ e.toNat : Nat) : Int), 1) else ((m : Int), 2 ^ (-e).toNat)

/-- 小さい値（`1/2`、`1`、`3/2`、`5/2`、`7/2`、`31/4`、`100`、単精度で `1` のすぐ下の値） -/
def fracSmall : List (Int × Nat) :=
  [(1, 2), (1, 1), (3, 2), (5, 2), (7, 2), (31, 4), (100, 1), (2 ^ 24 - 1, 2 ^ 24)]

/--
`2^k` の前後の値（分子と分母）。

- `2^k - 1`、`2^k - 1/2`、`2^k`、`2^k + 1/2`、`2^k + 1`
- 単精度と倍精度のそれぞれで、`2^k` のすぐ下の値
-/
def aroundPow (k : Nat) : List (Int × Nat) :=
  let b : Int := 2 ^ k
  [(b - 1, 1), (2 * b - 1, 2), (b, 1), (2 * b + 1, 2), (b + 1, 1),
    scaled (2 ^ 24 - 1) ((k : Int) - 24), scaled (2 ^ 53 - 1) ((k : Int) - 53)]

/-- 単精度へ丸めるときの境界の値（分子と分母） -/
def narrowEdges : List (Int × Nat) := [
  (1, 1), (3, 2),
  -- 単精度で `0.1` に最も近い値と、倍精度で `0.1` に最も近い値
  (13421773, 2 ^ 27), (3602879701896397, 2 ^ 55),
  -- `1` の前後で、単精度の隣の値の中点になる値（`1 + 2^-24`、`1 + 3 × 2^-24`、`1 - 2^-25`）と、単精度で表せる値（`1 + 2^-23`、`1 - 2^-24`）
  (2 ^ 24 + 1, 2 ^ 24), (2 ^ 24 + 3, 2 ^ 24), (2 ^ 25 - 1, 2 ^ 25), (2 ^ 23 + 1, 2 ^ 23), (2 ^ 24 - 1, 2 ^ 24),
  -- 中点に届かない値（`1 + 2^-29`）と、倍精度で `1` の両隣の値
  (2 ^ 29 + 1, 2 ^ 29), (2 ^ 53 - 1, 2 ^ 53), (2 ^ 52 + 1, 2 ^ 52),
  -- 単精度で正確に表せる整数の上限の先で、隣の値の中点になる値と、中点に届かない値、中点を超える値
  (16777217, 1), (16777219, 1), (33554433, 1), (33554435, 1),
  -- 単精度の最大の有限の値、無限大との境目になる中点のすぐ下の値、中点、`2^128`、`2^130`
  (2 ^ 128 - 2 ^ 104, 1), (2 ^ 128 - 2 ^ 103 - 2 ^ 75, 1), (2 ^ 128 - 2 ^ 103, 1), (2 ^ 128, 1), (2 ^ 130, 1) ]

/-- 単精度の非正規化数の近くの値（分子と分母） -/
def tinyEdges : List (Int × Nat) := [
  -- 最小の正規化数、最大の非正規化数、その2つの中点
  (1, 2 ^ 126), (2 ^ 23 - 1, 2 ^ 149), (2 ^ 24 - 1, 2 ^ 150),
  -- 最小の非正規化数、その半分（ゼロとの中点）、中点のすぐ上の値、`3/2` 倍（隣の値との中点）、`1/4`
  (1, 2 ^ 149), (1, 2 ^ 150), (2 ^ 52 + 1, 2 ^ 202), (3, 2 ^ 150), (1, 2 ^ 151) ]

/-- 変換先の型に関係する境界の値 -/
def edgesTo : NumTy → List (Int × Nat)
  | .int d => fracSmall ++ aroundPow (d.width - 1) ++ aroundPow d.width
  | .flt _ => narrowEdges ++ tinyEdges

/-- 変換の並びに関係する境界の値（正の値） -/
def edgesFor (r : Route) : List (Int × Nat) := dedup (r.steps.flatMap edgesTo)

/-- 正の値に、符号を反転した値を足す -/
def withNeg (xs : List (Int × Nat)) : List (Int × Nat) := xs ++ xs.map fun (n, d) => (-n, d)

/-- 値を形式 `f` で正確に表せるなら、そのビット列 -/
def exactBits (f : Format) (v : Int × Nat) : Option Nat :=
  let b := ofRat f v.1 v.2 false
  match decode f b with
  | .fin s m e =>
    let (p, q) := toRat s m e
    if p * (v.2 : Int) == v.1 * (q : Int) then some b else none
  | _ => none

#guard exactBits binary64 (5, 2) == some 0x4004000000000000
#guard exactBits binary32 (-5, 2) == some 0xC0200000
#guard exactBits binary64 (16777217, 1) == some 0x4170000010000000
#guard exactBits binary32 (16777217, 1) == none
#guard exactBits binary32 (2 ^ 128, 1) == none
#guard exactBits binary32 (1, 2 ^ 149) == some 1
#guard exactBits binary32 (1, 2 ^ 150) == none

/-- 負の値を入れない型では、符号のビットが立った値を除く -/
def keepSign (t : FloatTy) (xs : List Nat) : List Nat :=
  if t.nonNeg then xs.filter (!isNeg t.fmt ·) else xs

/--
種から作る浮動小数の値。

- 指数が `-3` から `66` までの値（整数の型の範囲の内と外にまたがる）
- 指数が `0` に近く、仮数が疑似乱数の値
- 全てのビットが疑似乱数の値
- 指数が `0` に近く、仮数の下位29ビットが `0x10000000` の値（倍精度では、単精度の隣の値の中点になる）
-/
def floatRandoms (f : Format) (level : Level) (seed : Nat) : List Nat :=
  let n := match level with
    | .quick => 12
    | .full => 60
  (rand64 (seed * 149 + f.width) n).zipIdx.map fun (r, i) =>
    let sign := if (r / 2 ^ 63) % 2 == 1 then signBit f true else 0
    let frac := r % 2 ^ f.fw
    let pick := (r / 2 ^ 53) % 512
    -- 単精度では、下位29ビットを持たないので、仮数をそのまま使う
    let tie := if f.fw > 29 then (frac / 2 ^ 29) * 2 ^ 29 + 2 ^ 28 else frac
    match i % 5 with
    | 0 | 1 => sign + (f.bias - 3 + pick % 70) * 2 ^ f.fw + frac
    | 2 => sign + (f.bias - 2 + pick % 5) * 2 ^ f.fw + frac
    | 3 => r % 2 ^ f.width
    | _ => sign + (f.bias - 2 + pick % 5) * 2 ^ f.fw + tie

/--
浮動小数の型の値（実行時に変換する検査で使う。ビット列）。

- 整数の型の端（`2^7`、`2^8`、`2^15`、`2^16`、`2^31`、`2^32`、`2^63`、`2^64`）の前後の値を、この形式へ丸めた値と、その両隣の値
- 単精度へ丸めるときの境界の値と、単精度の非正規化数の近くの値
- ゼロ、最小の非正規化数、最大の非正規化数、最小の正規化数、最大の有限の値、無限大、NaN（静かなNaNを2つと、シグナルを出すNaN）
- 上の全ての値の符号を反転した値
- 種から作る値
-/
def floatBits (t : FloatTy) (level : Level) (seed : Nat) : List Nat :=
  let f := t.fmt
  let ks := [7, 8, 15, 16, 31, 32, 63, 64]
  let edges := dedup (fracSmall ++ ks.flatMap aroundPow ++ narrowEdges ++ tinyEdges ++ [(2 ^ 70, 1)])
  let pos := edges.map fun (n, d) => ofRat f n d false
  let near := (0 :: ks).flatMap fun k =>
    let b := ofRat f (2 ^ k) 1 false
    [b - 1, b + 1]
  let specials := [0, 1, 2 ^ f.fw - 1, 2 ^ f.fw, infBits f false - 1, infBits f false, nanBits f, nanBits f + 1, infBits f false + 1]
  let half := pos ++ near ++ specials
  keepSign t (dedup (half ++ half.map (signBit f true + ·) ++ floatRandoms f level seed))

/-- 浮動小数の型の値のうち、定数の実引数で使う値（変換の並びに関係する境界の値を、この形式へ丸めた値と、特別な値） -/
def floatArgs (t : FloatTy) (r : Route) : List Nat :=
  let f := t.fmt
  let rounded := (edgesFor r).map fun (n, d) => ofRat f n d false
  let specials := [0, 1, infBits f false - 1, infBits f false, nanBits f, infBits f false + 1]
  let half := rounded ++ specials
  keepSign t (dedup (half ++ half.map (signBit f true + ·)))

/-- 浮動小数の型の値のうち、リテラルで書く値（変換の並びに関係する境界の値のうち、この形式で正確に表せるものと、ゼロ） -/
def floatConsts (t : FloatTy) (r : Route) : List Nat :=
  let f := t.fmt
  keepSign t (dedup ([zeroBits f false, zeroBits f true] ++ (withNeg (edgesFor r)).filterMap (exactBits f)))

/-- 倍精度へ丸めてから単精度へ丸めると、1回で丸めた結果と違う変換かどうか -/
def roundsTwice (x : Num) (to : NumTy) : Bool :=
  match x, to with
  | .int _ v, .flt d => d.fmt == binary32 && ofInt binary32 v != narrow (ofInt binary64 v)
  | _, _ => false

-- `2^53 + 2^29 + 1` は、倍精度へ丸めると単精度の隣の値の中点になり、1回で丸めた結果と違う値になる
#guard roundsTwice (.int .long 9007199791611905) (.flt .float)
#guard roundsTwice (.int .ulong 9223372586610589697) (.flt .ufloat)
#guard !roundsTwice (.int .long 9007199791611905) (.flt .double)
#guard !roundsTwice (.int .long 9007199791611904) (.flt .float)
#guard !roundsTwice (.int .int 16777217) (.flt .float)

/-- 最初の変換が、倍精度を経由すると結果の変わる変換かどうか -/
def Route.twice (r : Route) (x : Num) : Bool :=
  match r.steps with
  | t :: _ => roundsTwice x t
  | [] => false

/-- 実行時に変換する検査で使う値 -/
def runtimeValues (t : NumTy) (level : Level) (seed : Nat) : List Num :=
  match t with
  | .int it => (dedup (intEdges it ++ intRandoms it level seed)).map (Num.int it)
  | .flt ft => (floatBits ft level seed).map (Num.flt ft)

/-- 定数の実引数で使う値（結果を規定しない値も含める） -/
def argValues (r : Route) : List Num :=
  let all := match r.src with
    | .int it => (intEdges it).map (Num.int it)
    | .flt ft => (floatArgs ft r).map (Num.flt ft)
  all.filter (!r.twice ·)

/-- 定数を変換する式で使う値（リテラルで書けて、結果が決まるもの） -/
def constValues (r : Route) : List Num :=
  let all := match r.src with
    | .int it => (intEdges it).map (Num.int it)
    | .flt ft => (floatConsts ft r).map (Num.flt ft)
  all.filter fun x => !r.twice x && r.specified x && x.writable

/-- 倍精度を経由すると結果が変わる値（1回だけ変換する並びで、結果が決まるもの） -/
def onceValues (r : Route) : List Num :=
  match r.src, r.steps with
  | .int it, [_] => ((intEdges it).map (Num.int it)).filter fun x => r.twice x && r.specified x
  | _, _ => []

end CmVerify.Items.Cm.Conv02
