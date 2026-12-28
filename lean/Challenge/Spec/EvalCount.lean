import CmVerify.Spec.EvalCount

/-!
# `CmVerify.Spec.EvalCount` の定理の命題

`lean/CmVerify/Spec/EvalCount.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.EvalCount

theorem foldl_times.stmt (es : Nat → Effect) (order : List Nat) (r : Run) (k : Nat) :
    (order.foldl (Run.eval es) r).times k = r.times k + order.count k := sorry

theorem foldl_got.stmt (es : Nat → Effect) (order : List Nat) (r : Run) (k : Nat) :
    (order.foldl (Run.eval es) r).got k = if order.count k = 0 then r.got k else (es k).value (r.times k + order.count k - 1) := sorry

theorem evalAll_times.stmt (es : Nat → Effect) (order : List Nat) (k : Nat) : (evalAll es order).times k = order.count k := sorry

theorem evalAll_perm.stmt (es : Nat → Effect) {o₁ o₂ : List Nat} (h : o₁.Perm o₂) : evalAll es o₁ = evalAll es o₂ := sorry

theorem once_eq.stmt (es : Nat → Effect) {n : Nat} {order : List Nat} (h : Once n order) : evalAll es order = evalOnce es n := sorry

theorem evalOnce_spec.stmt (es : Nat → Effect) {n k : Nat} (h : k < n) : (evalOnce es n).times k = 1 ∧ (evalOnce es n).got k = (es k).value 0 := sorry

theorem not_once.stmt (es : Nat → Effect) {n k : Nat} {order : List Nat} (h : k < n) (ht : (evalAll es order).times k ≠ 1) : ¬Once n order := sorry

end CmVerify.Spec.EvalCount
