import CmVerify.Spec.Static

/-!
# `CmVerify.Spec.Static` の定理の命題

`lean/CmVerify/Spec/Static.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Static

theorem call_ignores_init.stmt (use : σ → α → σ × β) (s i j : σ) (a : α) :
    call (always i use) (some s) a = call (always j use) (some s) a := sorry

theorem call_skip.stmt (f : Fn σ α β) (cell : Cell σ) (a : α) (out : β) (h : f a = .skip out) : call f cell a = (cell, out) := sorry

theorem runAllFrom_independent.stmt (fs : Nat → Fn σ α β) (i : Nat) (calls : List (Nat × α)) (cells : Cells σ) :
    ((runAllFrom fs cells calls).filter (·.1 == i)).map (·.2) =
      runFrom (fs i) (cells i) ((calls.filter (·.1 == i)).map (·.2)) := sorry

end CmVerify.Spec.Static
