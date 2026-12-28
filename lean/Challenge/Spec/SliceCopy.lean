import CmVerify.Spec.SliceCopy

/-!
# `CmVerify.Spec.SliceCopy` の定理の命題

`lean/CmVerify/Spec/SliceCopy.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.SliceCopy

theorem len_convert.stmt (array : List α) : len (convert array) = array.length := sorry

theorem get_convert.stmt (array : List α) (i : Nat) : (convert array)[i]? = array[i]? := sorry

theorem len_push.stmt (slice : List α) (v : α) : len (push slice v) = len slice + 1 := sorry

theorem len_write.stmt (xs : List α) (i : Nat) (v : α) : len (write xs i v) = len xs := sorry

theorem writeArray_slices.stmt (s : State α) (i : Nat) (v : α) : (step s (.writeArray i v)).slices = s.slices := sorry

theorem writeSlice_array.stmt (s : State α) (k i : Nat) (v : α) : (step s (.writeSlice k i v)).array = s.array := sorry

theorem pushSlice_array.stmt (s : State α) (k : Nat) (v : α) : (step s (.pushSlice k v)).array = s.array := sorry

theorem convert_array.stmt (s : State α) : (step s .convert).array = s.array := sorry

theorem onNth_other.stmt (f : β → β) (xs : List β) (k j : Nat) (h : j ≠ k) : (onNth k f xs)[j]? = xs[j]? := sorry

theorem writeSlice_other.stmt (s : State α) (k i j : Nat) (v : α) (h : j ≠ k) :
    (step s (.writeSlice k i v)).slices[j]? = s.slices[j]? := sorry

theorem pushSlice_other.stmt (s : State α) (k j : Nat) (v : α) (h : j ≠ k) :
    (step s (.pushSlice k v)).slices[j]? = s.slices[j]? := sorry

end CmVerify.Spec.SliceCopy
