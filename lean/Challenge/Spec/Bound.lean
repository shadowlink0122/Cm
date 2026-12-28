import CmVerify.Spec.Bound

/-!
# `CmVerify.Spec.Bound` の定理の命題

`lean/CmVerify/Spec/Bound.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Bound

theorem provided_is_implemented.stmt (impls : List (Impl β)) (declares : String → String → Bool) (t m : String)
    (complete : ∀ x ∈ impls, declares x.iface m = true → (x.methods.lookup m).isSome = true) (b : Bound)
    (h : b.holds (implements impls t) = true) (p : b.provides declares m = true) : (select impls t m).isSome = true := sorry

theorem select_other.stmt (impls : List (Impl β)) (x : Impl β) (t m : String) (h : x.type ≠ t) : select (x :: impls) t m = select impls t m := sorry

end CmVerify.Spec.Bound
