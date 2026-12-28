import CmVerify.Spec.Move

/-!
# `CmVerify.Spec.Move` の定理の命題

`lean/CmVerify/Spec/Move.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Move

theorem read_some.stmt (r : Run) (mark : String) (h : r.value.isSome = true) : ∃ r', r.read mark = some r' ∧ r'.value = r.value ∧ r'.taken = r.taken := sorry

theorem finish_some.stmt (r : Run) (n : Nat) (h : 0 < n → r.value.isSome = true) : ∃ r', finish r n = some r' ∧ r'.value = r.value := sorry

theorem step_ok.stmt {fs : List Fault} {next s : State} (h : step fs next = .ok s) : fs = [] ∧ s = next := sorry

theorem broken_nil.stmt {b : Bool} {f : Fault} (h : broken b f = []) : b = false := sorry

theorem inBlock_some.stmt {s : State} {r r1 : Run} {n1 : Nat} {body : List Op} (h : runAll r 0 body = some (r1, n1)) (hf : Fits s r1 n1) :
    ∃ r2, inBlock r body = some r2 ∧ (s.moved = false → r2.value.isSome = true) := sorry

theorem fits_zero.stmt {s : State} {r : Run} (h : s.moved = false → r.value.isSome = true) : Fits s r 0 := sorry

theorem Op.sound.stmt (op : Op) (s s' : State) (h : op.check s = .ok s') :
    (s.pending = true → s'.pending = true ∧ s'.moved = s.moved) ∧ (s.looping = true → s'.looping = true ∧ s'.moved = s.moved) ∧
    (s'.moved = false → s.moved = false) ∧ ∀ r n, Fits s r n → ∃ r' n', op.run r n = some (r', n') ∧ Fits s' r' n' := sorry

theorem sound.stmt (ops : List Op) (s s' : State) (h : checkAll s ops = .ok s') :
    (s.pending = true → s'.pending = true ∧ s'.moved = s.moved) ∧ (s.looping = true → s'.looping = true ∧ s'.moved = s.moved) ∧
    (s'.moved = false → s.moved = false) ∧ ∀ r n, Fits s r n → ∃ r' n', runAll r n ops = some (r', n') ∧ Fits s' r' n' := sorry

theorem accepted_runs.stmt (taken : Bool) (body : List Op) (s : State) (h : checkAll {} body = .ok s) : (output taken body).isSome = true := sorry

section Take

open CmVerify.Spec.Drop
theorem lookup_store.stmt (vars : List (String × Slot)) (x : String) (slot : Slot) (h : (vars.lookup x).isSome = true) :
    (vars.map fun p => if p.1 == x then (p.1, slot) else p).lookup x = some slot := sorry

theorem put_some.stmt (v old new : Value) (p : Path) (h : v.at p = some old) : ∃ w, v.put p new = some w := sorry

theorem ownersAll_set.stmt (vs : List Value) (i : Nat) (old new : Value) (h : vs[i]? = some old) :
    ownersAll (vs.set i new) + old.owners = ownersAll vs + new.owners := sorry

theorem put_owners.stmt (v old new w : Value) (p : Path) (ha : v.at p = some old) (hp : v.put p new = some w) : w.owners + old.owners = v.owners + new.owners := sorry

theorem store_run.stmt (s : St) (x : String) (slot : Slot) : (store x slot).run s = some ((), stored s x slot) := sorry

theorem owned_run.stmt (s : St) (x : String) (v : Value) (h : s.vars.lookup x = some (.own v)) : (owned x).run s = some (v, s) := sorry

theorem owned_gone.stmt (s : St) (x : String) (h : s.vars.lookup x = some .gone) : (owned x).run s = none := sorry

theorem lift_run.stmt (s : St) (a : α) : (Drop.lift (some a)).run s = some (a, s) := sorry

theorem require_run.stmt (s : St) : (require true).run s = some ((), s) := sorry

theorem take_whole.stmt (s : St) (x : String) (v : Value) (hv : s.vars.lookup x = some (.own v)) (hp : s.pinned.contains x = false) :
    ∃ s', (take ⟨x, []⟩).run s = some (v, s') ∧ (owned x).run s' = none := sorry

theorem take_part.stmt (s : St) (x : String) (i : Nat) (rest : Path) (v part z : Value) (hv : s.vars.lookup x = some (.own v)) (hp : s.pinned.contains x = false)
    (ha : v.at (i :: rest) = some part) (hz : part.zero = some z) :
    ∃ s' w, (take ⟨x, i :: rest⟩).run s = some (part, s') ∧ (owned x).run s' = some (w, s') ∧ w.at (i :: rest) = some z ∧ w.owners = v.owners := sorry

end Take

end CmVerify.Spec.Move
