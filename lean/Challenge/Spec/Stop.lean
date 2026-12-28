import CmVerify.Spec.Stop

/-!
# `CmVerify.Spec.Stop` の定理の命題

`lean/CmVerify/Spec/Stop.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Stop

theorem run_append_done.stmt (a b : List Act) (h : (run a).2 = none) : run (a ++ b) = ((run a).1 ++ (run b).1, (run b).2) := sorry

theorem run_append_stopped.stmt (a b : List Act) {c : Cause} (h : (run a).2 = some c) : run (a ++ b) = run a := sorry

theorem run_outs.stmt (ss : List String) : (run (ss.map Act.out)).2 = none := sorry

theorem run_outs_stop.stmt (ss : List String) (c : Cause) (rest : List Act) : (run (ss.map Act.out ++ .stop c :: rest)).2 = some c := sorry

end CmVerify.Spec.Stop
