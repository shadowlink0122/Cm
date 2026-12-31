import CmVerify.Spec.BitSlice

/-!
# `CmVerify.Spec.BitSlice` の定理の命題

`lean/CmVerify/Spec/BitSlice.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.BitSlice

theorem getLsbD_read.stmt (w r : Nat) (x : BitVec n) (lo : BitVec k) (i : Nat) :
    (read w r x lo).getLsbD i = (decide (i < r) && (decide (i < w) && x.getLsbD (lo.toNat + i))) := sorry

theorem getLsbD_mask.stmt (n w : Nat) (lo : BitVec k) (i : Nat) :
    (mask n w <<< lo).getLsbD i = (decide (i < n) && (decide (lo.toNat ≤ i) && decide (i < lo.toNat + w))) := sorry

theorem getLsbD_write.stmt (w : Nat) (s : Bool) (x : BitVec n) (lo : BitVec k) (v : BitVec m) (i : Nat)
    (h : lo.toNat + w ≤ n) :
    (write w s x lo v).getLsbD i =
      if lo.toNat ≤ i ∧ i < lo.toNat + w then (Int.cast s w v).getLsbD (i - lo.toNat) else x.getLsbD i := sorry

theorem read_write.stmt (w : Nat) (s : Bool) (x : BitVec n) (lo : BitVec k) (v : BitVec m) (h : lo.toNat + w ≤ n) :
    read w w (write w s x lo v) lo = Int.cast s w v := sorry

theorem write_read.stmt (w : Nat) (x : BitVec n) (lo : BitVec k) (h : lo.toNat + w ≤ n) :
    write w false x lo (read w w x lo) = x := sorry

theorem upInside_iff.stmt (n w : Nat) (base : BitVec k) (hw : w ≤ n) (hn : n < 2 ^ k) :
    upInside n w base = true ↔ base.toNat + w ≤ n := sorry

theorem downInside_iff.stmt (n w : Nat) (base : BitVec k) (hw : 0 < w) (hn : w ≤ n) (hk : n ≤ 2 ^ k) :
    downInside n w base = true ↔ w ≤ base.toNat + 1 ∧ base.toNat < n := sorry

theorem downLow_eq.stmt (n w : Nat) (base : BitVec k) (hw : 0 < w) (hn : w ≤ n) (hk : n ≤ 2 ^ k)
    (h : downInside n w base = true) : (downLow w base).toNat + w = base.toNat + 1 := sorry

end CmVerify.Spec.BitSlice
