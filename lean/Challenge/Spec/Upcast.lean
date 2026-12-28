import CmVerify.Spec.Upcast

/-!
# `CmVerify.Spec.Upcast` の定理の命題

`lean/CmVerify/Spec/Upcast.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Upcast

theorem length_update.stmt (cells : List α) (cell : Nat) (f : α → α) : (update cells cell f).length = cells.length := sorry

theorem getElem?_update_same.stmt (cells : List α) (cell : Nat) (f : α → α) :
    (update cells cell f)[cell]? = (cells[cell]?).map f := sorry

theorem getElem?_update_other.stmt (cells : List α) (cell other : Nat) (f : α → α) (h : cell ≠ other) :
    (update cells cell f)[other]? = cells[other]? := sorry

theorem view_upcastValue.stmt (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    view (upcastValue s cell t) s.values.length = some v := sorry

theorem length_upcastValue.stmt (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    (upcastValue s cell t).cells.length = s.cells.length + 1 := sorry

theorem call_upcastValue_keeps_source.stmt (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    (call (upcastValue s cell t) s.values.length f).cells[cell]? = some v := sorry

theorem view_call_upcastValue.stmt (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    view (call (upcastValue s cell t) s.values.length f) s.values.length = some (f v) := sorry

theorem view_write_upcastValue.stmt (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    view (write (upcastValue s cell t) cell f) s.values.length = some v := sorry

theorem cells_upcastPointer.stmt (s : State α) (cell : Nat) (t : Table) : (upcastPointer s cell t).cells = s.cells := sorry

theorem view_upcastPointer.stmt (s : State α) (cell : Nat) (t : Table) :
    view (upcastPointer s cell t) s.values.length = s.cells[cell]? := sorry

theorem call_upcastPointer_reaches_source.stmt (s : State α) (cell : Nat) (t : Table) (f : α → α) :
    (call (upcastPointer s cell t) s.values.length f).cells[cell]? = (s.cells[cell]?).map f := sorry

theorem view_write_upcastPointer.stmt (s : State α) (cell : Nat) (t : Table) (f : α → α) :
    view (write (upcastPointer s cell t) cell f) s.values.length = (s.cells[cell]?).map f := sorry

theorem getElem?_copy.stmt (s : State α) (value : Nat) (v : Value) (h : s.values[value]? = some v) :
    (copy s value).values[s.values.length]? = some v := sorry

theorem call_copy.stmt (s : State α) (value : Nat) (f : α → α) (v : Value) (h : s.values[value]? = some v) :
    call (copy s value) s.values.length f = call (copy s value) value f := sorry

theorem cells_copy.stmt (s : State α) (value : Nat) : (copy s value).cells = s.cells := sorry

theorem tableOf_upcastValue.stmt (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    tableOf (upcastValue s cell t) s.values.length = some t := sorry

theorem tableOf_upcastPointer.stmt (s : State α) (cell : Nat) (t : Table) :
    tableOf (upcastPointer s cell t) s.values.length = some t := sorry

theorem values_call.stmt (s : State α) (value : Nat) (f : α → α) : (call s value f).values = s.values := sorry

theorem values_write.stmt (s : State α) (cell : Nat) (f : α → α) : (write s cell f).values = s.values := sorry

end CmVerify.Spec.Upcast
