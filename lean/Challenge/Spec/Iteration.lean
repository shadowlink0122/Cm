import CmVerify.Spec.Iteration

/-!
# `CmVerify.Spec.Iteration` の定理の命題

`lean/CmVerify/Spec/Iteration.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Iteration

variable {α : Type}
theorem run_declare.stmt (i : Nat) (first : Nat → α) (rest : List (Step α)) (a b : α) :
    run i (.declare first :: rest) a = run i (.declare first :: rest) b := sorry

theorem loop_declare.stmt (first : Nat → α) (rest : List (Step α)) (is : List Nat) (a b : α) :
    loop (.declare first :: rest) is a = is.flatMap fun i => (run i (.declare first :: rest) b).1 := sorry

theorem run_first.stmt (i : Nat) (first : Nat → α) (rest : List (Step α)) (a : α) :
    (run i (.declare first :: .read :: rest) a).1.head? = some (first i) := sorry

end CmVerify.Spec.Iteration
