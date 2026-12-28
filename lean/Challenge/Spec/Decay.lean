import CmVerify.Spec.Decay

/-!
# `CmVerify.Spec.Decay` の定理の命題

`lean/CmVerify/Spec/Decay.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Decay

theorem decay_eq_elemAddr.stmt : decay = elemAddr 0 := sorry

theorem same_decay.stmt : same decay decay = true := sorry

theorem same_decay_elemAddr.stmt (i : Nat) : same decay (elemAddr i) = (i == 0) := sorry

theorem deref_decay.stmt (array : List α) : deref array decay = array[0]? := sorry

theorem index_decay.stmt (array : List α) (i : Nat) : index array decay i = array[i]? := sorry

theorem storeAt_decay.stmt (array : List α) (i : Nat) (v : α) : storeAt array decay i v = write array i v := sorry

theorem store_decay.stmt (array : List α) (v : α) : store array decay v = write array 0 v := sorry

theorem index_storeAt_same.stmt (array : List α) (i : Nat) (v : α) (h : i < array.length) :
    index (storeAt array decay i v) decay i = some v := sorry

theorem index_storeAt_other.stmt (array : List α) (i j : Nat) (v : α) (h : i ≠ j) :
    index (storeAt array decay i v) decay j = index array decay j := sorry

theorem length_storeAt.stmt (array : List α) (p : Pointer) (i : Nat) (v : α) :
    (storeAt array p i v).length = array.length := sorry

theorem index_write_same.stmt (array : List α) (i : Nat) (v : α) (h : i < array.length) :
    index (write array i v) decay i = some v := sorry

theorem step_writePointer.stmt (array : List α) (i : Nat) (v : α) :
    step array (.writePointer i v) = step array (.writeArray i v) := sorry

theorem step_writeCopy.stmt (array : List α) (i : Nat) (v : α) : step array (.writeCopy i v) = array := sorry

theorem view_length.stmt (array : List α) : view array array.length = array.map some := sorry

end CmVerify.Spec.Decay
