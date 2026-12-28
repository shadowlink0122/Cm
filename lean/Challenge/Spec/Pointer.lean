import CmVerify.Spec.Pointer

/-!
# `CmVerify.Spec.Pointer` の定理の命題

`lean/CmVerify/Spec/Pointer.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Pointer

theorem sub_add.stmt (p : Ptr) (n : Int) : sub (add p n) n = p := sorry

theorem add_add.stmt (p : Ptr) (a b : Int) : add (add p a) b = add p (a + b) := sorry

theorem add_neg.stmt (p : Ptr) (n : Int) : add p (-n) = sub p n := sorry

theorem diff_add.stmt (p : Ptr) (n : Int) : diff (add p n) p = some n := sorry

theorem index_zero.stmt (m : Memory α) (p : Ptr) : index m p 0 = load m p := sorry

theorem load_store_same.stmt (m m' : Memory α) (p : Ptr) (v : α) (h : store m p v = some m') : load m' p = some v := sorry

theorem load_store_other.stmt (m m' : Memory α) (p q : Ptr) (v : α) (hne : p.at' ≠ q.at') (hq : 0 ≤ q.at')
    (h : store m p v = some m') : load m' q = load m q := sorry

end CmVerify.Spec.Pointer
