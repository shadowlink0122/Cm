import CmVerify.Spec.Receiver

/-!
# `CmVerify.Spec.Receiver` の定理の命題

`lean/CmVerify/Spec/Receiver.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Receiver

theorem get_put_same.stmt (v x : Value) (p : Path) (h : (get v p).isSome) : get (put v p x) p = some x := sorry

theorem get_put_inside.stmt (m x : Value) (p q : Path) : get (put m (p ++ q) x) p = (get m p).map fun v => put v q x := sorry

theorem get_put_apart.stmt (m x : Value) (p q : Path) (h : apart p q = true) : get (put m p x) q = get m q := sorry

theorem apart_inside.stmt (p q r : Path) (h : apart p q = true) : apart (p ++ r) q = true := sorry

theorem step_here.stmt (m : Value) (self : Path) (s : Step) (v : Value) (h : get m self = some v) : get (step self m s) self = some (s.on v) := sorry

theorem call_here.stmt (m : Value) (self : Path) (body : List Step) (v : Value) (h : get m self = some v) :
    get (call m self body) self = some (run v body) := sorry

theorem call_apart.stmt (m : Value) (self q : Path) (body : List Step) (h : apart self q = true) : get (call m self body) q = get m q := sorry

theorem call_twice.stmt (m : Value) (self : Path) (a b : List Step) : call (call m self a) self b = call m self (a ++ b) := sorry

theorem call_on_copy.stmt (vs : List Value) (v : Value) (body : List Step) (i : Nat) (p : Path) (h : i < vs.length) :
    get (call (enter (.parts vs) v) [vs.length] body) (i :: p) = get (.parts vs) (i :: p) := sorry

end CmVerify.Spec.Receiver
