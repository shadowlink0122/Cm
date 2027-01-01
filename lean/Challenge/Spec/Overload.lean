import CmVerify.Spec.Overload

/-!
# `CmVerify.Spec.Overload` の定理の命題

`lean/CmVerify/Spec/Overload.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Overload

open CmVerify.Spec.Construct (Ty)
theorem distinct_of_faults.stmt (ds : List Def) (h : faults ds = []) : ds.Pairwise fun a b => a.arity ≠ b.arity := sorry

theorem select_iff_of_distinct.stmt (ds : List Def) (h : ds.Pairwise fun a b => a.arity ≠ b.arity) (n : Nat) (d : Def) :
    select ds n = some d ↔ d ∈ ds ∧ d.arity = n := sorry

theorem select_iff.stmt (ds : List Def) (h : faults ds = []) (n : Nat) (d : Def) : select ds n = some d ↔ d ∈ ds ∧ d.arity = n := sorry

theorem select_perm.stmt (ds es : List Def) (p : ds.Perm es) (h : faults ds = []) (n : Nat) : select ds n = select es n := sorry

end CmVerify.Spec.Overload
