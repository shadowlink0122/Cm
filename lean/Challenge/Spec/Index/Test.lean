import CmVerify.Spec.Index.Test

/-!
# `CmVerify.Spec.Index.Test` の定理の命題

`lean/CmVerify/Spec/Index/Test.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Index.Test

open CmVerify.Spec
open CmVerify.Spec.Decay (Pointer)
open CmVerify.Spec.Index
theorem elems_holds.stmt (t : IndexTy) (n : BitVec t.width) : t.holds (elems t.signed n) = true := sorry

theorem elems_ofInt.stmt (t : IndexTy) (v : Int) (h : t.holds v = true) : elems t.signed (BitVec.ofInt t.width v) = v := sorry

theorem readArray_writeArray_same.stmt (array : List α) (i : Int) (v : α) (after : List α)
    (h : writeArray array i v = some after) : readArray after i = some v := sorry

theorem readArray_writeArray_other.stmt (array : List α) (i j : Int) (v : α) (after : List α)
    (h : writeArray array i v = some after) (hij : i ≠ j) : readArray after j = readArray array j := sorry

theorem readSlice_negative.stmt (zero : α) (xs : List α) (i : Int) (h : i < 0) : readSlice zero xs i = zero := sorry

theorem readSlice_beyond.stmt (zero : α) (xs : List α) (i : Int) (h : (xs.length : Int) ≤ i) :
    readSlice zero xs i = zero := sorry

theorem writeSlice_outside.stmt (xs : List α) (i : Int) (v : α) (h : i < 0 ∨ (xs.length : Int) ≤ i) :
    writeSlice xs i v = xs := sorry

theorem length_writeSlice.stmt (xs : List α) (i : Int) (v : α) : (writeSlice xs i v).length = xs.length := sorry

theorem readRows_inside.stmt (zero : α) (rows : List (List α)) (i j : Int) (v : α) (h : readRow rows i j = some v) :
    readRows zero rows i j = v := sorry

theorem readRows_outside.stmt (zero : α) (rows : List (List α)) (i j : Int) (h : i < 0 ∨ (rows.length : Int) ≤ i) :
    readRows zero rows i j = zero := sorry

theorem writeRows_outside.stmt (rows : List (List α)) (i j : Int) (v : α) (h : i < 0 ∨ (rows.length : Int) ≤ i) :
    writeRows rows i j v = rows := sorry

theorem writeRows_beyond.stmt (rows : List (List α)) (i j : Int) (v : α)
    (h : j < 0 ∨ ((readSlice [] rows i).length : Int) ≤ j) : writeRows rows i j v = rows := sorry

theorem offset_plus.stmt {p q : Pointer} {n : Int} (h : plus p n = some q) : (q.offset : Int) = (p.offset : Int) + n := sorry

theorem minus_plus.stmt {p q : Pointer} {n : Int} (h : plus p n = some q) : minus q n = some p := sorry

theorem gap_plus.stmt {p q : Pointer} {n : Int} (h : plus p n = some q) : gap q p = n := sorry

theorem plus_gap.stmt (p q : Pointer) : plus p (gap q p) = some q := sorry

theorem load_eq_readArray.stmt (array : List α) (p : Pointer) (n : Int) :
    load array p n = readArray array ((p.offset : Int) + n) := sorry

theorem store_eq_writeArray.stmt (array : List α) (p : Pointer) (n : Int) (v : α) :
    store array p n v = writeArray array ((p.offset : Int) + n) v := sorry

theorem plus_natCast.stmt (p : Pointer) (n : Nat) : plus p (n : Int) = some (Decay.advance p n) := sorry

theorem ofInt_elems.stmt (s : Bool) (n : BitVec w) : BitVec.ofInt 64 (elems s n) = count s n := sorry

theorem ofInt_elems72.stmt (s : Bool) (n : BitVec w) : BitVec.ofInt 72 (elems s n) = count72 s n := sorry

theorem addressPlus_eq.stmt (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) :
    addressPlus size p s n = BitVec.ofInt 64 ((p.toNat : Int) + elems s n * size) := sorry

theorem addressMinus_eq.stmt (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) :
    addressMinus size p s n = BitVec.ofInt 64 ((p.toNat : Int) - elems s n * size) := sorry

theorem address_eq.stmt (base : BitVec 64) (size : Nat) (p : Pointer) :
    address base size p = BitVec.ofInt 64 ((base.toNat : Int) + (p.offset : Int) * size) := sorry

theorem address_plus.stmt {p q : Pointer} (base : BitVec 64) (size : Nat) (s : Bool) (n : BitVec w)
    (h : plus p (elems s n) = some q) :
    addressPlus size (address base size p) s n = address base size q := sorry

theorem address_minus.stmt {p q : Pointer} (base : BitVec 64) (size : Nat) (s : Bool) (n : BitVec w)
    (h : minus p (elems s n) = some q) :
    addressMinus size (address base size p) s n = address base size q := sorry

theorem elems_bounds.stmt (s : Bool) (n : BitVec w) (hw : w ≤ 64) :
    -(2 ^ 64 : Int) ≤ elems s n ∧ elems s n ≤ 2 ^ 64 := sorry

theorem scaled_bounds.stmt (s : Bool) (n : BitVec w) (size : Nat) (hw : w ≤ 64) (hs : size ≤ 64) :
    -(2 ^ 70 : Int) ≤ elems s n * size ∧ elems s n * size ≤ 2 ^ 70 := sorry

theorem upper_zero.stmt (v : Int) (h1 : -(2 ^ 71 : Int) ≤ v) (h2 : v < 2 ^ 71) :
    ((BitVec.ofInt 72 v).extractLsb' 64 8 != 0#8) = false ↔ 0 ≤ v ∧ v < 2 ^ 64 := sorry

theorem plusEscapes_iff.stmt (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) (hw : w ≤ 64) (hs : size ≤ 64) :
    plusEscapes size p s n = false ↔
      0 ≤ (p.toNat : Int) + elems s n * size ∧ (p.toNat : Int) + elems s n * size < 2 ^ 64 := sorry

theorem minusEscapes_iff.stmt (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) (hw : w ≤ 64) (hs : size ≤ 64) :
    minusEscapes size p s n = false ↔
      0 ≤ (p.toNat : Int) - elems s n * size ∧ (p.toNat : Int) - elems s n * size < 2 ^ 64 := sorry

theorem size_toInt.stmt (size : Nat) (hs : size ≤ 64) : (BitVec.ofNat 64 size).toInt = (size : Int) := sorry

theorem gapEscapes_iff.stmt (size : Nat) (k : BitVec 64) (hs : size ≤ 64) :
    gapEscapes size k = false ↔ -(2 ^ 63 : Int) ≤ k.toInt * size ∧ k.toInt * size < 2 ^ 63 := sorry

theorem gap_address.stmt (size : Nat) (p k : BitVec 64) (h0 : 0 < size) (hs : size ≤ 64) (h : gapEscapes size k = false) :
    (addressPlus size p true k - p).sdiv (BitVec.ofNat 64 size) = k := sorry

end CmVerify.Spec.Index.Test
