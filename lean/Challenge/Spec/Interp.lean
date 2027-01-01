import CmVerify.Spec.Interp

/-!
# `CmVerify.Spec.Interp` の定理の命題

`lean/CmVerify/Spec/Interp.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Interp

theorem split_doubled.stmt (s : List Char) (h : ∀ c ∈ s, c ≠ '\\' ∧ c ≠ '$') (n : Nat) (hn : s.length ≤ n) :
    splitWith n (doubled s) = some (s.map .char) := sorry

end CmVerify.Spec.Interp
