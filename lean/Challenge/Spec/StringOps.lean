import CmVerify.Spec.StringOps

/-!
# `CmVerify.Spec.StringOps` の定理の命題

`lean/CmVerify/Spec/StringOps.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.StringOps

open CmVerify.Spec.Text
theorem bound_le.stmt (n : Nat) (i : Int) : bound n i ≤ n := sorry

theorem bound_of_nat.stmt {n k : Nat} (h : k ≤ n) : bound n (k : Int) = k := sorry

theorem sub_whole.stmt (xs : List α) : sub xs 0 xs.length = xs := sorry

theorem sub_append.stmt (xs : List α) (k : Nat) (h : k ≤ xs.length) : sub xs 0 k ++ sub xs k xs.length = xs := sorry

theorem length_sub.stmt (xs : List α) (a b : Int) : (sub xs a b).length = bound xs.length b - bound xs.length a := sorry

theorem findAt_prefix.stmt [BEq α] [LawfulBEq α] (t xs : List α) (i : Nat) (h : findAt t xs = some i) : t <+: xs.drop i := sorry

theorem sub_findAt.stmt [BEq α] [LawfulBEq α] (t xs : List α) (i : Nat) (h : findAt t xs = some i) :
    sub xs i ((i + t.length : Nat) : Int) = t := sorry

theorem findAt_none.stmt [BEq α] (t xs : List α) : findAt t xs = none ↔ count t xs = 0 := sorry

theorem findAt_zero.stmt [BEq α] (t xs : List α) : findAt t xs = some 0 ↔ t.isPrefixOf xs = true := sorry

theorem strip_prefix.stmt (p : α → Bool) (xs : List α) : strip p xs <+: xs.dropWhile p := sorry

theorem strip_infix.stmt (p : α → Bool) (xs : List α) : strip p xs <:+: xs := sorry

theorem strip_first.stmt (p : α → Bool) (xs : List α) (x : α) (h : (strip p xs).head? = some x) : p x = false := sorry

theorem strip_last.stmt (p : α → Bool) (xs : List α) (x : α) (h : (strip p xs).getLast? = some x) : p x = false := sorry

end CmVerify.Spec.StringOps
