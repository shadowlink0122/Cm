import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# 整数の部分ビットの意味論

整数の部分ビットの読み書き（`x[hi:lo]`、`x[base +: w]`、`x[base -: w]`）で得られる値を書く。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/operators.md` の「ビットスライス」: 整数の部分ビットを、範囲で読み書きできる
- `docs/tutorials/ja/compiler/sv/data.md` の「ビットスライス」
  - 範囲は降順で、両端を含む
  - `x[base -: w]` は、基点から下位方向へ `[base : base-w+1]` を選択する（`x[base +: w]` は、基点から上へ `w` ビットを選択する）
  - 幅は最大64ビットで、結果の型は `bit[w]` であり、整数と相互に代入できる
  - 実行系のバックエンドでは、シフトとマスクに変換され、全てのバックエンドで同じ結果になる
- `docs/tutorials/ja/compiler/sv/types.md`: `bit[w]` は、SVの `logic [w-1:0]`（符号なしの `w` ビット）になる
- `docs/design/CANONICAL_SPEC.md` の10.3節: 整数どうしの幅の違う代入は、2の補数で広げるか折り返す

規則は次のとおりである。

1. 選ぶ範囲は、第 `lo` ビットから上へ `w` ビットである（`x[hi:lo]` では `w = hi - lo + 1`、`x[base -: w]` では `lo = base - w + 1`）
2. 読んだ値の第 `i` ビットは、もとの値の第 `lo + i` ビットである
3. 読んだ値は、符号なしの `w` ビットの数として、受け取る型へ広げるか折り返す（もとの変数が符号付きでも、符号拡張しない）
4. 書くと、選んだ範囲のビットだけが、書いた値の下位の `w` ビットに変わる

選んだ範囲が、もとの値の幅をはみ出すときの値は、文書に規則が無いので規定しない（`upInside` と `downInside` が偽になる）。
-/

namespace CmVerify.Spec.BitSlice

/-- 下位の `w` ビットが `1` の、幅 `n` の値 -/
@[cm_spec] def mask (n w : Nat) : BitVec n := (BitVec.allOnes w).setWidth n

/-- `x` の第 `lo` ビットから上へ `w` ビットを読み、幅 `r` の型で受け取った値 -/
@[cm_spec] def read (w r : Nat) (x : BitVec n) (lo : BitVec k) : BitVec r :=
  ((x >>> lo).setWidth w).setWidth r

/--
`x` の第 `lo` ビットから上の `w` ビットを、`v` で置き換えた値。
`v` は、もとの型の符号 `s` で、`w` ビットへ広げるか折り返す（10.3節）。
-/
@[cm_spec] def write (w : Nat) (s : Bool) (x : BitVec n) (lo : BitVec k) (v : BitVec m) : BitVec n :=
  (x &&& ~~~(mask n w <<< lo)) ||| ((Int.cast s w v).setWidth n <<< lo)

/-- `x[base +: w]` の範囲が、幅 `n` の値に収まるかどうか（負の基点は、符号なしで読むと大きな数になるので、収まらない） -/
@[cm_spec] def upInside (n w : Nat) (base : BitVec k) : Bool := base.ule (BitVec.ofNat k (n - w))

/-- `x[base -: w]` の範囲が、幅 `n` の値に収まるかどうか -/
@[cm_spec] def downInside (n w : Nat) (base : BitVec k) : Bool :=
  (BitVec.ofNat k (w - 1)).ule base && base.ule (BitVec.ofNat k (n - 1))

/-- `x[base -: w]` が選ぶ範囲の、一番下のビットの位置 -/
@[cm_spec] def downLow (w : Nat) (base : BitVec k) : BitVec k := base - BitVec.ofNat k (w - 1)

/-- 読んだ値の第 `i` ビットは、`i` が選んだ幅と受け取る型の幅に収まるとき、もとの値の第 `lo + i` ビットである（収まらなければ `0`） -/
theorem getLsbD_read (w r : Nat) (x : BitVec n) (lo : BitVec k) (i : Nat) :
    (read w r x lo).getLsbD i = (decide (i < r) && (decide (i < w) && x.getLsbD (lo.toNat + i))) := by
  simp [read]

/-- 選んだ範囲のビットだけが `1` の値 -/
theorem getLsbD_mask (n w : Nat) (lo : BitVec k) (i : Nat) :
    (mask n w <<< lo).getLsbD i = (decide (i < n) && (decide (lo.toNat ≤ i) && decide (i < lo.toNat + w))) := by
  simp only [mask, BitVec.shiftLeft_eq', BitVec.getLsbD_shiftLeft, BitVec.getLsbD_setWidth, BitVec.getLsbD_allOnes]
  by_cases h1 : i < n
  · by_cases h2 : lo.toNat ≤ i
    · have h3 : ¬ i < lo.toNat := by omega
      have h4 : i - lo.toNat < n := by omega
      have h5 : i - lo.toNat < w ↔ i < lo.toNat + w := by omega
      simp [h1, h2, h3, h4, h5]
    · have h3 : i < lo.toNat := by omega
      simp [h1, h2, h3]
  · simp [h1]

/-- 書いた後の値の第 `i` ビットは、選んだ範囲の中では書いた値のビット、外ではもとの値のビットである -/
theorem getLsbD_write (w : Nat) (s : Bool) (x : BitVec n) (lo : BitVec k) (v : BitVec m) (i : Nat)
    (h : lo.toNat + w ≤ n) :
    (write w s x lo v).getLsbD i =
      if lo.toNat ≤ i ∧ i < lo.toNat + w then (Int.cast s w v).getLsbD (i - lo.toNat) else x.getLsbD i := by
  simp only [write, BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not, getLsbD_mask]
  simp only [BitVec.shiftLeft_eq', BitVec.getLsbD_shiftLeft, BitVec.getLsbD_setWidth]
  by_cases h1 : i < n
  · by_cases h2 : lo.toNat ≤ i
    · have h4 : i - lo.toNat < n := by omega
      have h5 : ¬ i < lo.toNat := by omega
      by_cases h3 : i < lo.toNat + w
      · simp [h1, h2, h3, h4, h5]
      · have h6 : (Int.cast s w v).getLsbD (i - lo.toNat) = false := BitVec.getLsbD_of_ge _ _ (by omega)
        simp [h1, h2, h3, h5, h6]
    · have h5 : i < lo.toNat := by omega
      simp [h1, h2, h5]
  · have h7 : x.getLsbD i = false := BitVec.getLsbD_of_ge _ _ (by omega)
    have h8 : ¬ (lo.toNat ≤ i ∧ i < lo.toNat + w) := by omega
    simp [h1, h7, h8]

witness getLsbD_write (w := 4) (s := false) (x := 0xABCD#16) (lo := 4#32) (v := 0xF#8) 5 (by decide)

/-- 書いた範囲を読み返すと、書いた値になる -/
theorem read_write (w : Nat) (s : Bool) (x : BitVec n) (lo : BitVec k) (v : BitVec m) (h : lo.toNat + w ≤ n) :
    read w w (write w s x lo v) lo = Int.cast s w v := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  rw [getLsbD_read, getLsbD_write w s x lo v _ h]
  have h1 : lo.toNat ≤ lo.toNat + i ∧ lo.toNat + i < lo.toNat + w := by omega
  have h2 : lo.toNat + i - lo.toNat = i := by omega
  simp [hi, h1, h2]

witness read_write (w := 4) (s := true) (x := 0xABCD#16) (lo := 4#32) (v := 0xF#8) (by decide)

/-- 読んだ値を同じ範囲へ書き戻しても、値は変わらない -/
theorem write_read (w : Nat) (x : BitVec n) (lo : BitVec k) (h : lo.toNat + w ≤ n) :
    write w false x lo (read w w x lo) = x := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  rw [getLsbD_write w false x lo _ i h]
  by_cases h1 : lo.toNat ≤ i ∧ i < lo.toNat + w
  · have h2 : i - lo.toNat < w := by omega
    have h3 : lo.toNat + (i - lo.toNat) = i := by omega
    have h4 : Int.cast false w (read w w x lo) = read w w x lo := by simp [Int.cast]
    rw [ite_eq_left h1, h4, getLsbD_read, h3]
    simp [h2]
  · simp [h1]

witness write_read (w := 4) (x := 0xABCD#16) (lo := 4#32) (by decide)

/-- `x[base +: w]` の範囲が収まるのは、基点と幅の和が、もとの値の幅を超えないときである -/
theorem upInside_iff (n w : Nat) (base : BitVec k) (hw : w ≤ n) (hn : n < 2 ^ k) :
    upInside n w base = true ↔ base.toNat + w ≤ n := by
  have h : (n - w) % 2 ^ k = n - w := Nat.mod_eq_of_lt (by omega)
  simp only [upInside, BitVec.ule, BitVec.toNat_ofNat, h, decide_eq_true_eq]
  omega

witness upInside_iff 32 4 (28#8) (by decide) (by decide)

/-- `x[base -: w]` の範囲が収まるのは、`w - 1` 以上で、もとの値の幅より小さい基点のときである -/
theorem downInside_iff (n w : Nat) (base : BitVec k) (hw : 0 < w) (hn : w ≤ n) (hk : n ≤ 2 ^ k) :
    downInside n w base = true ↔ w ≤ base.toNat + 1 ∧ base.toNat < n := by
  have h1 : (w - 1) % 2 ^ k = w - 1 := Nat.mod_eq_of_lt (by omega)
  have h2 : (n - 1) % 2 ^ k = n - 1 := Nat.mod_eq_of_lt (by omega)
  simp only [downInside, BitVec.ule, BitVec.toNat_ofNat, h1, h2, Bool.and_eq_true, decide_eq_true_eq]
  omega

witness downInside_iff 32 4 (31#8) (by decide) (by decide) (by decide)

/-- `x[base -: w]` が選ぶのは、`[base : base-w+1]` の範囲である -/
theorem downLow_eq (n w : Nat) (base : BitVec k) (hw : 0 < w) (hn : w ≤ n) (hk : n ≤ 2 ^ k)
    (h : downInside n w base = true) : (downLow w base).toNat + w = base.toNat + 1 := by
  rw [downInside_iff n w base hw hn hk] at h
  have h1 : (w - 1) % 2 ^ k = w - 1 := Nat.mod_eq_of_lt (by omega)
  have h2 : base.toNat < 2 ^ k := base.isLt
  simp only [downLow, BitVec.toNat_sub, BitVec.toNat_ofNat, h1]
  have h3 : 2 ^ k - (w - 1) + base.toNat = 2 ^ k + (base.toNat - (w - 1)) := by omega
  rw [h3, Nat.add_mod_left, Nat.mod_eq_of_lt (by omega)]
  omega

witness downLow_eq 32 4 (31#8) (by decide) (by decide) (by decide) (by decide)

end CmVerify.Spec.BitSlice
