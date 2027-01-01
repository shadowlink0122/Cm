import CmVerify.Spec.Reassign

/-!
# `CmVerify.Spec.Reassign` の定理の命題

`lean/CmVerify/Spec/Reassign.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Reassign

theorem value_put.stmt (s : State α) (x : Nat) (vs : List α) (g : Nat) (h : x < s.length) : value (put s x vs g) x = some vs := sorry

theorem value_assign.stmt (s t : State α) (x : Nat) (r : Rhs α) (vs : List α) (y : Option Nat) (h : x < s.length)
    (hr : eval s r = some (vs, y)) (ht : assign s x r = some t) : value t x = some vs := sorry

theorem length_assign.stmt (s t : State α) (x : Nat) (r : Rhs α) (vs : List α) (y : Option Nat) (h : x < s.length)
    (hr : eval s r = some (vs, y)) (ht : assign s x r = some t) : (value t x).map List.length = some vs.length := sorry

theorem value_put_other.stmt (s : State α) (x z : Nat) (vs : List α) (g : Nat) (hne : x ≠ z) (hz : z < s.length)
    (hg : groupOf s z ≠ groupOf s x) : value (put s x vs g) z = value s z := sorry

theorem assign_other.stmt (s t : State α) (x z : Nat) (vs : List α) (hne : x ≠ z) (hz : z < s.length)
    (hg : groupOf s z ≠ groupOf s x) (ht : assign s x (.fresh vs) = some t) : value t z = value s z := sorry

theorem push_assign.stmt (s t u : State α) (x : Nat) (vs : List α) (v : α) (h : x < s.length)
    (ht : assign s x (.fresh vs) = some t) (hu : change t x (.push v) = some u) : value u x = some (vs ++ [v]) := sorry

end CmVerify.Spec.Reassign
