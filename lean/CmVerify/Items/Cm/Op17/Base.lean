import CmVerify.Item
import CmVerify.Gen.Case
import CmVerify.Spec.BitSlice

/-!
# CM-OP-17 で使う型、選ぶ範囲、値

- 部分ビットを持つ変数の型は、`char` を除く整数の型の全てである（`docs/tutorials/ja/basics/operators.md` の「ビットスライス」）
- 選ぶ範囲の書き方は、`x[hi:lo]`、`x[base +: w]`、`x[base -: w]` の3つである
- 期待値は `CmVerify/Spec/BitSlice.lean` の定義で求める
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen
open CmVerify.Spec

/-- 部分ビットを持つ変数の型 -/
def types : List IntTy := IntTy.arith ++ IntTy.sized

/-- 選ぶ範囲の書き方 -/
inductive Sel where
  /-- `x[hi:lo]` -/
  | range (hi lo : Nat)
  /-- `x[base +: w]` -/
  | up (w : Nat)
  /-- `x[base -: w]` -/
  | down (w : Nat)
  deriving Repr, BEq, Inhabited

namespace Sel

/-- 選ぶビットの数 -/
def width : Sel → Nat
  | .range hi lo => hi - lo + 1
  | .up w | .down w => w

/-- 検査の名前に使う表記 -/
def tag : Sel → String
  | .range hi lo => s!"{hi}_{lo}"
  | .up w => s!"up{w}"
  | .down w => s!"down{w}"

/-- 部分ビットの式（`x` は対象の式、`base` は基点の式） -/
def text (sel : Sel) (x base : String) : String :=
  match sel with
  | .range hi lo => s!"{x}[{hi}:{lo}]"
  | .up w => s!"{x}[{base} +: {w}]"
  | .down w => s!"{x}[{base} -: {w}]"

/-- 選ぶ範囲の、一番下のビットの位置 -/
def low (sel : Sel) (base : BitVec k) : BitVec k :=
  match sel with
  | .range _ lo => BitVec.ofNat k lo
  | .up _ => base
  | .down w => BitSlice.downLow w base

/-- 選ぶ範囲が、幅 `n` の値に収まるかどうか -/
def inside (sel : Sel) (n : Nat) (base : BitVec k) : Bool :=
  match sel with
  | .range hi lo => decide (lo ≤ hi) && decide (hi < n)
  | .up w => BitSlice.upInside n w base
  | .down w => BitSlice.downInside n w base

/-- 幅 `n` の値に収まる基点の全て（`x[hi:lo]` は基点を使わない） -/
def bases (sel : Sel) (n : Nat) : List Nat := (List.range n).filter fun b => sel.inside n (BitVec.ofNat 32 b)

end Sel

/-- 型 `t` の変数に使う、定数の範囲（両端、上と下の半分、最上位の1ビット、両端を除いた範囲、全体、途中の4ビット） -/
def ranges (t : IntTy) : List Sel :=
  let n := t.width
  let mid := if n > 32 then [(39, 28)] else []
  (dedup ([(0, 0), (n / 2 - 1, 0), (n - 1, n / 2), (n - 1, n - 1), (n - 2, 1), (n - 1, 0), (7, 4)] ++ mid)).map
    fun (hi, lo) => .range hi lo

/-- 型 `t` の変数に使う、基点から選ぶ幅（1ビット、4ビット、半分、全体） -/
def widths (t : IntTy) : List Nat := dedup [1, 4, t.width / 2, t.width]

/-- 型の範囲に収める -/
def wrap (t : IntTy) (x : Int) : Int := normalize (.int t) x

/-- 数としての値を、型の幅のビット列にする -/
def bitsOf (t : IntTy) (x : Int) : BitVec t.width := BitVec.ofInt t.width x

/-- ビット列を、型の値として読む -/
def valueOf (t : IntTy) (b : BitVec t.width) : Int := if t.signed then b.toInt else b.toNat

/-- 型 `t` の値 `x` の部分ビットを、型 `r` で受け取った値 -/
def getValue (t r : IntTy) (sel : Sel) (x : Int) (base : Nat) : Int :=
  valueOf r (BitSlice.read sel.width r.width (bitsOf t x) (sel.low (BitVec.ofNat 32 base)))

/-- 型 `t` の値 `x` の部分ビットへ、型 `s` の値 `v` を書いた後の値 -/
def setValue (t s : IntTy) (sel : Sel) (x : Int) (base : Nat) (v : Int) : Int :=
  valueOf t (BitSlice.write sel.width s.signed (bitsOf t x) (sel.low (BitVec.ofNat 32 base)) (bitsOf s v))

/--
部分ビットを読む値と、書いた後に残る値に使う整数。

- `0`、`1`、`-1`、最大値、最小値
- 上下の半分が違う値（`0xA5C3...`）と、その全てのビットを反転した値
- 1ビットおきの値（`0x55...`）
-/
def values (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let pattern : Int := 0xA5C396F00F1E2D4B % 2 ^ t.width
  let quick : List Int := [0, 1, -1, t.maxVal, t.minVal, pattern, -1 - pattern, (2 ^ t.width - 1) / 3]
  let more : List Int := (randoms (seed * 47 + t.width + (if t.signed then 1 else 0)) 8).map Int.ofNat
  dedup ((match level with | .quick => quick | .full => quick ++ more).map (wrap t))

/-- 部分ビットへ書く値（選んだ幅より上のビットが立った値を含む） -/
def written (t : IntTy) (level : Level) (seed : Nat) : List Int :=
  let quick : List Int := [0, -1, 0x35, 0x1A6C93D2E57B480F % 2 ^ t.width]
  let more : List Int := (randoms (seed * 53 + t.width + (if t.signed then 1 else 0)) 4).map Int.ofNat
  dedup ((match level with | .quick => quick | .full => quick ++ more).map (wrap t))

/-- 検査に使う基点（両端と、その間から選ぶ） -/
def someBases (sel : Sel) (n : Nat) (level : Level) : List Nat :=
  let all := sel.bases n
  match level with
  | .full => all
  | .quick => dedup (all.take 2 ++ (all[all.length / 2]?).toList ++ all.drop (all.length - 2))

/-- 値の行 -/
def line (x : Int) (what : String := "") : Line := .exact (toString x) what

/-- 配列のリテラル -/
def array (xs : List Int) : String := "[" ++ ", ".intercalate (xs.map toString) ++ "]"

#guard types.length == 10
#guard ranges .tiny == [.range 0 0, .range 3 0, .range 7 4, .range 7 7, .range 6 1, .range 7 0]
#guard ranges .ulong == [.range 0 0, .range 31 0, .range 63 32, .range 63 63, .range 62 1, .range 63 0, .range 7 4, .range 39 28]
#guard widths .utiny == [1, 4, 8] && widths .long == [1, 4, 32, 64]
#guard (Sel.up 4).bases 8 == [0, 1, 2, 3, 4] && (Sel.down 4).bases 8 == [3, 4, 5, 6, 7] && (Sel.up 8).bases 8 == [0] && (Sel.down 8).bases 8 == [7]
#guard (types.flatMap ranges).all fun s => s.width ≤ 64
#guard getValue .int .long (.range 31 0) (-1) 0 == 4294967295 && getValue .int .int (.range 31 0) (-1) 0 == -1
#guard getValue .uint .uint (.down 4) 0xABCD 7 == 12 && setValue .uint .tiny (.range 7 4) 0 0 (-1) == 240
#guard someBases (.up 4) 32 .quick == [0, 1, 14, 27, 28] && someBases (.up 32) 32 .quick == [0]

end CmVerify.Items.Cm.Op17
