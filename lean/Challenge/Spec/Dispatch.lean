import CmVerify.Spec.Dispatch

/-!
# `CmVerify.Spec.Dispatch` の定理の命題

`lean/CmVerify/Spec/Dispatch.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Dispatch

open Upcast (Table State)
theorem slots_get.stmt (m : Impl σ α β) (i : Interface) (k : Nat) (name : String) (h : i.methods[k]? = some name) :
    (m.slots i)[k]? = some (m.method name) := sorry

theorem slots_full.stmt (m : Impl σ α β) (i : Interface) (h : m.conforms i = true) : (m.slots i).all Option.isSome = true := sorry

theorem lookup_perm.stmt {xs ys : List (String × γ)} (p : xs.Perm ys) (d : (xs.map (·.1)).Nodup) (name : String) :
    xs.lookup name = ys.lookup name := sorry

theorem slots_order.stmt (t : Table) (i : Interface) {xs ys : List (String × Method σ α β)} (p : xs.Perm ys) (d : (xs.map (·.1)).Nodup) :
    ({ table := t, methods := xs } : Impl σ α β).slots i = ({ table := t, methods := ys } : Impl σ α β).slots i := sorry

theorem invoke_upcastValue.stmt (impls : List (Impl σ α β)) (s : State σ) (cell : Nat) (t : Table) (v : σ) (m : Method σ α β) (name : String) (arg : α)
    (hv : s.cells[cell]? = some v) (hm : select impls t name = some m) :
    ∃ after, invoke impls (Upcast.upcastValue s cell t) s.values.length name arg = some ((m v arg).1, after) ∧ after.cells[cell]? = some v := sorry

theorem invoke_upcastPointer.stmt (impls : List (Impl σ α β)) (s : State σ) (cell : Nat) (t : Table) (v : σ) (m : Method σ α β) (name : String) (arg : α)
    (hv : s.cells[cell]? = some v) (hm : select impls t name = some m) :
    ∃ after, invoke impls (Upcast.upcastPointer s cell t) s.values.length name arg = some ((m v arg).1, after) ∧ after.cells[cell]? = some (m v arg).2 := sorry

theorem invoke_copy.stmt (impls : List (Impl σ α β)) (s : State σ) (value : Nat) (name : String) (arg : α) (v : Upcast.Value) (h : s.values[value]? = some v) :
    invoke impls (Upcast.copy s value) s.values.length name arg = invoke impls (Upcast.copy s value) value name arg := sorry

end CmVerify.Spec.Dispatch
