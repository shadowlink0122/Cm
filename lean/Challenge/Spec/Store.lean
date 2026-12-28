import CmVerify.Spec.Store

/-!
# `CmVerify.Spec.Store` の定理の命題

`lean/CmVerify/Spec/Store.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Store

theorem read_write_same.stmt (xs : List α) (i : Nat) (v : α) (h : i < xs.length) : (xs.set i v)[i]? = some v := sorry

theorem read_write_other.stmt (xs : List α) (i j : Nat) (v : α) (h : i ≠ j) : (xs.set i v)[j]? = xs[j]? := sorry

theorem read_push_old.stmt (xs : List α) (i : Nat) (v : α) (h : i < xs.length) : (xs ++ [v])[i]? = xs[i]? := sorry

theorem read_push_new.stmt (xs : List α) (v : α) : (xs ++ [v])[xs.length]? = some v := sorry

theorem pop_push.stmt (xs : List α) (v : α) : step (xs ++ [v]) .pop = some (xs, [.value v]) := sorry

theorem len_write.stmt (xs : List α) (i : Nat) (v : α) : (xs.set i v).length = xs.length := sorry

theorem set_map.stmt (f : α → β) (xs : List α) (i : Nat) (v : α) : (xs.set i v).map f = (xs.map f).set i (f v) := sorry

end CmVerify.Spec.Store
