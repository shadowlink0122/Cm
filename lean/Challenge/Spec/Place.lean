import CmVerify.Spec.Place

/-!
# `CmVerify.Spec.Place` の定理の命題

`lean/CmVerify/Spec/Place.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Place

theorem lookup_setField_same.stmt (n : String) (v : β) : (fs : List (String × β)) → (fs.lookup n).isSome →
    (setField n v fs).lookup n = some v := sorry

theorem lookup_setField_other.stmt (n m : String) (v : β) (h : m ≠ n) : (fs : List (String × β)) →
    (setField n v fs).lookup m = fs.lookup m := sorry

theorem child_setChild_same.stmt (v c new : Val α) (s : Step) (h : child? v s = some c) :
    child? (setChild v s new) s = some new := sorry

theorem child_setChild_other.stmt (v new : Val α) (s t : Step) (h : s ≠ t) :
    child? (setChild v s new) t = child? v t := sorry

theorem get_set_same.stmt : (p : Path) → (v new w : Val α) → set? v p new = some w → get? w p = some new := sorry

theorem get_set_other.stmt : (p q : Path) → (v new w : Val α) → apart p q = true → set? v p new = some w →
    get? w q = get? v q := sorry

end CmVerify.Spec.Place
