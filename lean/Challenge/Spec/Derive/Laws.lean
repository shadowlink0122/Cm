import CmVerify.Spec.Derive.Laws

/-!
# `CmVerify.Spec.Derive.Laws` の定理の命題

`lean/CmVerify/Spec/Derive/Laws.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Derive

theorem ordBits_eq.stmt (s : Bool) (a b : BitVec w) : ordBits s a b = .eq ↔ a = b := sorry

theorem ordBits_swap.stmt (s : Bool) (a b : BitVec w) : ordBits s b a = (ordBits s a b).swap := sorry

theorem lexLt_irrefl.stmt (xs : List Nat) : Text.lexLt xs xs = false := sorry

theorem lexLt_asymm.stmt (xs ys : List Nat) : Text.lexLt xs ys = true → Text.lexLt ys xs = false := sorry

theorem lexLt_total.stmt (xs ys : List Nat) : Text.lexLt xs ys = false → Text.lexLt ys xs = false → xs = ys := sorry

theorem ordText_eq.stmt (a b : String) : ordText a b = .eq ↔ Text.eq a b = true := sorry

theorem ordText_swap.stmt (a b : String) : ordText b a = (ordText a b).swap := sorry

theorem ordReal_swap.stmt (f : Float.Format) (a b : Nat) : Float.cmp f b a = (Float.cmp f a b).map Ordering.swap := sorry

theorem eq_of_order.stmt (a b : Value) (h : eq a b = some p) (h' : order a b = some o) : p = (o == .eq) := sorry

theorem eqs_of_orders.stmt (xs ys : List Value) (h : eqs xs ys = some p) (h' : orders xs ys = some o) : p = (o == .eq) := sorry

theorem order_swap.stmt (a b : Value) : order b a = (order a b).map Ordering.swap := sorry

theorem orders_swap.stmt (xs ys : List Value) : orders ys xs = (orders xs ys).map Ordering.swap := sorry

theorem mix_of_eq.stmt (h : BitVec 32) (a b : Value) (e : eq a b = some true) : mixField h a = mixField h b := sorry

theorem mixes_of_eqs.stmt (h : BitVec 32) (xs ys : List Value) (e : eqs xs ys = some true) : mixFields h xs = mixFields h ys := sorry

theorem hash_of_eq.stmt (e : eq a b = some true) : hash a = hash b := sorry

theorem le_iff.stmt (o : order a b = some r) (e : eq a b = some p) : le a b = some (r == .lt || p) := sorry

theorem trichotomy.stmt (o : order a b = some r) (e : eq a b = some p) :
    [lt a b, some p, gt a b] ∈ [[some true, some false, some false], [some false, some true, some false], [some false, some false, some true]] := sorry

end CmVerify.Spec.Derive
