import CmVerify.Spec.Assert

/-!
# `CmVerify.Spec.Assert` の定理の命題

`lean/CmVerify/Spec/Assert.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Assert

theorem run_step_done.stmt {x : Act} {s : String} (hx : x.step = (s, .done)) (xs : List Act) : run (x :: xs) = (s ++ (run xs).1, (run xs).2) := sorry

theorem run_step_stop.stmt {x : Act} {s : String} {e : End} (hx : x.step = (s, e)) (he : e ≠ .done) (xs : List Act) : run (x :: xs) = (s, e) := sorry

theorem run_append_done.stmt (a b : List Act) (h : (run a).2 = .done) : run (a ++ b) = ((run a).1 ++ (run b).1, (run b).2) := sorry

theorem run_append_stopped.stmt (a b : List Act) (h : (run a).2 ≠ .done) : run (a ++ b) = run a := sorry

theorem run_passing.stmt (msg : String) (as : List Act) : run (.assert true msg :: as) = run as := sorry

end CmVerify.Spec.Assert
