import CmVerify.Spec.SliceOps

/-!
# `CmVerify.Spec.SliceOps` の定理の命題

`lean/CmVerify/Spec/SliceOps.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.SliceOps

theorem sort_perm.stmt (e : Elem α) (xs : List α) : (sort e xs).Perm xs := sorry

theorem sort_length.stmt (e : Elem α) (xs : List α) : (sort e xs).length = xs.length := sorry

theorem pop_push.stmt (e : Elem α) (xs : List α) (v : α) : step e (xs ++ [v]) .pop = some (xs, .value v) := sorry

theorem reverse_twice.stmt (xs : List α) : xs.reverse.reverse = xs := sorry

end CmVerify.Spec.SliceOps
