import CmVerify.Spec.Bounds

/-!
# `CmVerify.Spec.Bounds` の定理の命題

`lean/CmVerify/Spec/Bounds.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Bounds

theorem update_out.stmt (xs : List α) (i : Int) (f : α → α) (h : inRange xs i = false) : update xs i f = xs := sorry

theorem remove_out.stmt (xs : List α) (i : Int) (h : inRange xs i = false) : remove xs i = xs := sorry

theorem length_update.stmt (xs : List α) (i : Int) (f : α → α) : (update xs i f).length = xs.length := sorry

theorem get_isSome.stmt (xs : List α) (i : Int) : (get xs i).isSome = inRange xs i := sorry

end CmVerify.Spec.Bounds
