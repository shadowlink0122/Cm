import CmVerify.Items.Cm.Conv06.Types

/-!
# CM-CONV-06 で使う値

変換元の型と変換先の型の組ごとに、変換で値が変わる入力を必ず入れる。

- 負の値を符号なしの型へ、幅に収まらない値を狭い型へ
- 小数部のある値を整数へ、`float` で表せない整数を `float` へ
- 最上位のビットが立った符号なしの値を浮動小数へ（符号付きとして変換する誤りを見つける）
- 浮動小数から整数への、範囲の外の値とNaNと無限大（結果は規定しない）

実行時に変換する検査は、この値の全てを使う。
定数を変換する検査は、リテラルで正確に書けて、結果が決まる値から、少数を選ぶ。
-/

namespace CmVerify.Items.Cm.Conv06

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

#guard wrap .tiny 200 == -56
#guard wrap .utiny (-3) == 253
#guard wrap .long (2 ^ 63) == -(2 ^ 63)

/-- 種から作る値の数 -/
def randomCount : Level → Nat
  | .quick => 2
  | .full => 12

/--
整数の型の値（変換元の型の範囲に収まるものだけを残す）。

- 小さい値と、変換元の型の端の値（符号なしの型の最大値は、全てのビットが立った値である）
- 変換先が整数のとき: 変換先の型の端の前後の値（収まらない値は折り返す）
- 変換先が浮動小数のとき: 正確に表せる整数の上限（単精度は `2^24`、倍精度は `2^53`）の前後の値と、隣の値の中点になる値
- 倍精度へ丸めてから単精度へ丸めると、1回で丸めた結果と違う値（`2^53 + 2^29 + 1`）
- 種から作る値
-/
def intValues (s : IntTy) (d : NumTy) (level : Level) (seed : Nat) : List Int :=
  let small : List Int := [0, 1, -1, -3, 100, -100]
  let ends : List Int := [s.minVal, s.minVal + 1, s.maxVal - 1, s.maxVal, 2 ^ (s.width - 1), 2 ^ (s.width - 1) + 5]
  let edges : List Int :=
    match d with
    | .int t =>
      let w := t.width
      [2 ^ (w - 1) - 1, 2 ^ (w - 1), 2 ^ (w - 1) + 1, 2 ^ w - 1, 2 ^ w, 2 ^ w + 1, 2 ^ w + 2 ^ (w - 1) + 3,
        -(2 ^ (w - 1)), -(2 ^ (w - 1)) - 1, -(2 ^ w) - 3, 5 * 2 ^ w + 44]
    | .flt t =>
      let single : List Int := [2 ^ 24 - 1, 2 ^ 24, 2 ^ 24 + 1, 2 ^ 24 + 2, 2 ^ 24 + 3, 2 ^ 31 - 65, 2 ^ 31 - 64, 2 ^ 32 - 129,
        2 ^ 53 + 2 ^ 29 + 1, 2 ^ 63 + 2 ^ 39 + 1]
      let double : List Int := [2 ^ 53 - 1, 2 ^ 53, 2 ^ 53 + 1, 2 ^ 53 + 2, 2 ^ 53 + 3, 2 ^ 63 - 513, 2 ^ 63 + 1024, 2 ^ 63 + 1025,
        2 ^ 64 - 1025]
      let pos := if t.fmt.width == 32 then single ++ double.take 3 else double ++ single.take 3
      pos ++ pos.map (-·)
  let rs := (rand64 (seed * 53 + s.width * 7 + (if s.signed then 1 else 0)) (randomCount level)).zipIdx.map fun (r, i) =>
    wrap s ((r / 2 ^ ((i * 11) % s.width) : Nat) : Int)
  dedup ((small ++ ends ++ edges).filter (fun v => s.minVal ≤ v && v ≤ s.maxVal) ++ rs)

-- 変換で値が変わる入力が入っている
#guard (intValues .int (.int .long) .quick 1).contains (-3)
#guard (intValues .uint (.int .long) .quick 1).contains 4294967295
#guard (intValues .long (.int .short) .quick 1).contains 65536
#guard (intValues .int (.int .utiny) .quick 1).contains (-1)
#guard (intValues .int (.flt .float) .quick 1).contains 16777217
#guard (intValues .long (.flt .double) .quick 1).contains 9007199254740993
#guard (intValues .ulong (.flt .double) .quick 1).contains 18446744073709551615
#guard (intValues .tiny (.int .long) .quick 1).all fun v => -128 ≤ v && v ≤ 127

/-- `m × 2^e` を、分子と分母にする -/
def scaled (m : Nat) (e : Int) : Int × Nat :=
  if e ≥ 0 then (((m * 2 ^ e.toNat : Nat) : Int), 1) else ((m : Int), 2 ^ (-e).toNat)

/-- 小さい値（`1/2`、`1`、`3/2`、`11/4`、`31/4`、`100`、単精度で `1` のすぐ下の値） -/
def fracSmall : List (Int × Nat) :=
  [(1, 2), (1, 1), (3, 2), (11, 4), (31, 4), (100, 1), (2 ^ 24 - 1, 2 ^ 24)]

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
  (1, 1), (5, 2),
  -- 単精度で `0.1` に最も近い値と、倍精度で `0.1` に最も近い値
  (13421773, 2 ^ 27), (3602879701896397, 2 ^ 55),
  -- `1` の前後で、単精度の隣の値の中点になる値（`1 + 2^-24`、`1 + 3 × 2^-24`）と、中点に届かない値（`1 + 2^-29`）
  (2 ^ 24 + 1, 2 ^ 24), (2 ^ 24 + 3, 2 ^ 24), (2 ^ 29 + 1, 2 ^ 29),
  -- 単精度で正確に表せる整数の上限の先で、隣の値の中点になる値
  (16777217, 1), (16777219, 1),
  -- 単精度の最大の有限の値、無限大との境目になる中点のすぐ下の値、中点、`2^128`
  (2 ^ 128 - 2 ^ 104, 1), (2 ^ 128 - 2 ^ 103 - 2 ^ 75, 1), (2 ^ 128 - 2 ^ 103, 1), (2 ^ 128, 1),
  -- 単精度の最小の正規化数、最小の非正規化数、その半分（ゼロとの中点）、中点のすぐ上の値
  (1, 2 ^ 126), (1, 2 ^ 149), (1, 2 ^ 150), (2 ^ 52 + 1, 2 ^ 202) ]

/-- 値を形式 `f` で正確に表せるなら、そのビット列 -/
def exactBits (f : Format) (v : Int × Nat) : Option Nat :=
  let b := ofRat f v.1 v.2 false
  match decode f b with
  | .fin s m e =>
    let (p, q) := toRat s m e
    if p * (v.2 : Int) == v.1 * (q : Int) then some b else none
  | _ => none

#guard exactBits binary64 (5, 2) == some 0x4004000000000000
#guard exactBits binary32 (16777217, 1) == none
#guard exactBits binary32 (1, 2 ^ 150) == none

/-- 負の値を入れない型では、符号のビットが立った値を除く -/
def keepSign (t : FloatTy) (xs : List Nat) : List Nat :=
  if t.nonNeg then xs.filter (!isNeg t.fmt ·) else xs

/--
浮動小数の型の値（ビット列）。

- 変換先が整数のとき: 小数部のある値と、変換先の型の端（`2^(w-1)` と `2^w`）の前後の値を、変換元の形式へ丸めた値
- 変換先が浮動小数のとき: 単精度へ丸めるときの境界の値を、変換元の形式へ丸めた値
- ゼロ、最小の非正規化数、最大の有限の値、無限大、NaN（静かなNaNと、シグナルを出すNaN）
- 上の全ての値の符号を反転した値（負の値を入れない型では除く）
- 種から作る値（指数が `-3` から `66` までの値）
-/
def floatValues (s : FloatTy) (d : NumTy) (level : Level) (seed : Nat) : List Nat :=
  let f := s.fmt
  let edges : List (Int × Nat) :=
    match d with
    | .int t => fracSmall ++ aroundPow (t.width - 1) ++ aroundPow t.width ++ [(2 ^ 70, 1)]
    | .flt _ => narrowEdges
  let pos := edges.map fun (n, q) => ofRat f n q false
  let specials := [0, 1, infBits f false - 1, infBits f false, nanBits f, infBits f false + 1]
  let half := pos ++ specials
  let rs := (rand64 (seed * 149 + f.width) (randomCount level)).map fun r =>
    let sign := if (r / 2 ^ 63) % 2 == 1 then signBit f true else 0
    sign + (f.bias - 3 + ((r / 2 ^ 53) % 512) % 70) * 2 ^ f.fw + r % 2 ^ f.fw
  keepSign s (dedup (half ++ half.map (signBit f true + ·) ++ rs))

-- 小数部のある値、範囲の外の値、NaNが入っている
#guard (floatValues .double (.int .int) .quick 1).contains 0x4006000000000000
#guard (floatValues .double (.int .int) .quick 1).contains 0xC006000000000000
#guard (floatValues .double (.int .int) .quick 1).contains 0x41E0000000000000
#guard (floatValues .double (.int .int) .quick 1).contains 0x7FF8000000000000
#guard (floatValues .double (.flt .float) .quick 1).contains 0x3FB999999999999A
#guard (floatValues .double (.flt .float) .quick 1).contains 0x4170000010000000
#guard (floatValues .udouble (.int .int) .quick 1).all (!isNeg binary64 ·)

/-- 実行時に変換する検査で使う値 -/
def runtimeValues (s d : NumTy) (level : Level) (seed : Nat) : List Num :=
  match s with
  | .int it => (intValues it d level seed).map (Num.int it)
  | .flt ft => (floatValues ft d level seed).map (Num.flt ft)

/-- 倍精度へ丸めてから単精度へ丸めると、1回で丸めた結果と違う変換かどうか -/
def roundsTwice (x : Num) (to : NumTy) : Bool :=
  match x, to with
  | .int _ v, .flt d => d.fmt == binary32 && ofInt binary32 v != narrow (ofInt binary64 v)
  | _, _ => false

#guard roundsTwice (.int .long 9007199791611905) (.flt .float)
#guard !roundsTwice (.int .long 9007199791611905) (.flt .double)
#guard !roundsTwice (.int .int 16777217) (.flt .float)

/-- 変換で値が変わるかどうか（定数の値を選ぶのに使う） -/
def changes (x : Num) (d : NumTy) : Bool :=
  match x, convert x d with
  | .int _ v, .val (.int _ r) => v != r
  | .int _ v, .val (.flt t bits) =>
    match decode t.fmt bits with
    | .fin sg m e =>
      let (p, q) := toRat sg m e
      p != v * (q : Int)
    | _ => true
  | .flt t bits, .val (.int _ r) =>
    match decode t.fmt bits with
    | .fin sg m e =>
      let (p, q) := toRat sg m e
      p != r * (q : Int)
    | _ => true
  | .flt t bits, .val (.flt td r) =>
    match decode t.fmt bits, decode td.fmt r with
    | .fin sg m e, .fin sg' m' e' =>
      let (p, q) := toRat sg m e
      let (p', q') := toRat sg' m' e'
      p * (q' : Int) != p' * (q : Int)
    | _, _ => true
  | _, .unspec _ => true

#guard changes (.int .int (-3)) (.int .uint)
#guard !changes (.int .int (-3)) (.int .long)
#guard changes (.int .int 16777217) (.flt .float)
#guard !changes (.int .int 16777216) (.flt .float)
#guard changes (.flt .double 0x4006000000000000) (.int .int)
#guard !changes (.flt .float 0x3DCCCCCD) (.flt .double)
#guard changes (.flt .double 0x3FB999999999999A) (.flt .float)

/--
定数を変換する検査で使う値。

- リテラルで正確に書けて、結果が決まる値だけを使う
- 倍精度を経由すると結果が変わる値は使わない（`CM-CONV-02` が確かめている）
- 変換で値が変わるものを3つまでと、変わらないものを2つまで選ぶ（`0` と `1` より、負の値と大きい値を先に選ぶ）
-/
def constValues (s d : NumTy) : List Num :=
  let all := (runtimeValues s d .quick 0).filter fun x => specified x d && x.writable && !roundsTwice x d
  -- 種から作った値は除く（種によって検査の内容が変わらないようにする）
  let fixed := all.take (all.length - randomCount .quick)
  let dull := fun (x : Num) =>
    match x with
    | .int _ v => v == 0 || v == 1
    | .flt t bits => bits == 0 || bits == ofInt t.fmt 1
  let ordered := fixed.filter (!dull ·) ++ fixed.filter dull
  let changed := ordered.filter (changes · d)
  let kept := ordered.filter (!changes · d)
  changed.take 3 ++ kept.take 2

#guard (constValues (.int .int) (.int .long)).length == 2
#guard (constValues (.int .int) (.int .short)).length == 5
#guard (constValues (.int .int) (.int .uint)).contains (.int .int (-1))
#guard (constValues (.flt .double) (.int .int)).all fun x => specified x (.int .int)
#guard NumTy.all.all fun s => NumTy.all.all fun d => !(constValues s d).isEmpty

end CmVerify.Items.Cm.Conv06
