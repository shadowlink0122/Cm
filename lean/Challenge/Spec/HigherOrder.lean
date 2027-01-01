import CmVerify.Spec.HigherOrder

/-!
# `CmVerify.Spec.HigherOrder` の定理の命題

`lean/CmVerify/Spec/HigherOrder.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.HigherOrder

theorem map_length.stmt (f : α → β) (xs : List α) : (map f xs).length = xs.length := sorry

theorem map_map.stmt (g : β → γ) (f : α → β) (xs : List α) : map g (map f xs) = map (g ∘ f) xs := sorry

theorem all_filter.stmt (p : α → Bool) (xs : List α) : all p (filter p xs) = true := sorry

theorem find_eq_head_filter.stmt (p : α → Bool) (xs : List α) : find p xs = (filter p xs).head? := sorry

theorem any_eq_findIndex.stmt (p : α → Bool) (xs : List α) : any p xs = (findIndex p xs != -1) := sorry

theorem all_eq_not_any.stmt (p : α → Bool) (xs : List α) : all p xs = !any (fun x => !p x) xs := sorry

theorem reduce_append.stmt (f : β → α → β) (init : β) (xs ys : List α) : reduce f init (xs ++ ys) = reduce f (reduce f init xs) ys := sorry

theorem sortBy_perm.stmt (cmp : α → α → Int) (xs : List α) : (sortBy cmp xs).Perm xs := sorry

end CmVerify.Spec.HigherOrder
