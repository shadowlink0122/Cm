import CmVerify.Spec.FnPtr

/-!
# `CmVerify.Spec.FnPtr` の定理の命題

`lean/CmVerify/Spec/FnPtr.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.FnPtr

theorem write_same.stmt (s : Store) (p : Nat) (v : Value) : write s p v p = v := sorry

theorem write_other.stmt (s : Store) (p q : Nat) (v : Value) (h : q ≠ p) : write s p v q = s q := sorry

theorem call_after_assign.stmt (input round p n : Nat) (s : State) :
    (exec input round (.seq (.assign p (.name n)) (.call p)) s).map (·.calls) = some (s.calls ++ [n]) := sorry

theorem assign_twice.stmt (input round p : Nat) (n : Nat) (v : Source) (s : State) :
    exec input round (.seq (.assign p v) (.assign p (.name n))) s = exec input round (.assign p (.name n)) s := sorry

theorem copy_is_independent.stmt (input round p q : Nat) (v : Source) (s : State) (h : q ≠ p) :
    ((exec input round (.seq (.assign q (.place p)) (.assign p v)) s).map (·.store q)) = some (s.store p) := sorry

theorem choose_runs_one.stmt (input round : Nat) (c : Cond) (yes no : Stmt) (s : State) :
    exec input round (.choose c yes no) s = exec input round (if c.holds input round then yes else no) s := sorry

theorem loop_succ.stmt (input round n : Nat) (body : Stmt) (s : State) :
    exec input round (.loop (n + 1) body) s = (exec input round (.loop n body) s).bind (exec input n body) := sorry

theorem call_before_assign.stmt (input round p : Nat) (v : Source) (s : State) :
    (exec input round (.seq (.call p) (.assign p v)) s).map (·.calls) = (exec input round (.call p) s).map (·.calls) := sorry

theorem call_null.stmt (input round p : Nat) (s : State) (h : s.store p = none) : exec input round (.call p) s = none := sorry

theorem apply_null.stmt (fs : Nat → α → β) (x : α) : apply fs none x = none := sorry

theorem chain_append.stmt (fs : Nat → α → α) (a b : List Nat) (x : α) : chain fs (a ++ b) x = chain fs b (chain fs a x) := sorry

end CmVerify.Spec.FnPtr
