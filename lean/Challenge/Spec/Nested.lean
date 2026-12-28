import CmVerify.Spec.Nested

/-!
# `CmVerify.Spec.Nested` の定理の命題

`lean/CmVerify/Spec/Nested.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Nested

theorem get_modify_same.stmt (f : Tree α → Option (Tree α)) (p : List Nat) :
    ∀ (t u : Tree α), modify f t p = some u → get u p = (get t p).bind f := sorry

theorem get_modify_apart.stmt (f : Tree α → Option (Tree α)) (p : List Nat) :
    ∀ (q : List Nat) (t u : Tree α), apart p q = true → modify f t p = some u → get u q = get t q := sorry

theorem look_update_other.stmt (e e' : Env α) (p q : Place) (f : Tree α → Option (Tree α)) (hv : p.var ≠ q.var)
    (h : update e p f = some e') : look e' q = look e q := sorry

end CmVerify.Spec.Nested
