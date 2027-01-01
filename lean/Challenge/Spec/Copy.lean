import CmVerify.Spec.Copy

/-!
# `CmVerify.Spec.Copy` の定理の命題

`lean/CmVerify/Spec/Copy.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Copy

theorem get_set_same.stmt {α : Type} (xs : List α) (i : Nat) (x d : α) (h : i < xs.length) : (set xs i x).getD i d = x := sorry

theorem get_set_other.stmt {α : Type} (xs : List α) (i j : Nat) (x d : α) (h : i ≠ j) : (set xs i x).getD j d = xs.getD j d := sorry

theorem write_other.stmt (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) :
    (step s (.write to path v)).vars.getD other default = s.vars.getD other default := sorry

theorem resolve_plain.stmt (depth : Nat) (stores : List (List Value)) (v : Value) (h : plain v = true) : resolve depth stores v = v := sorry

theorem resolveAll_plain.stmt (depth : Nat) (stores : List (List Value)) (vs : List Value) (h : plainAll vs = true) : resolveAll depth stores vs = vs := sorry

theorem push_other.stmt (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) :
    (step s (.push to path v)).vars.getD other default = s.vars.getD other default := sorry

theorem copy_same.stmt (s : State) (src : Nat) : read (step s (.copy src)) s.vars.length = read s src := sorry

theorem write_independent.stmt (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) (p : plain (s.vars.getD other default) = true) :
    read (step s (.write to path v)) other = read s other := sorry

end CmVerify.Spec.Copy
