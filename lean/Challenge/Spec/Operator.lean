import CmVerify.Spec.Operator

/-!
# `CmVerify.Spec.Operator` の定理の命題

`lean/CmVerify/Spec/Operator.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Operator

open CmVerify.Spec (BinOp CmpOp)
theorem ne_eq_not.stmt (d : Defs α) (a b : α) : compare d .ne a b = (compare d .eq a b).map (!·) := sorry

theorem gt_eq_swap.stmt (d : Defs α) (a b : α) : compare d .gt a b = compare d .lt b a := sorry

theorem le_eq_not_gt.stmt (d : Defs α) (a b : α) : compare d .le a b = (compare d .gt a b).map (!·) := sorry

theorem ge_eq_not_lt.stmt (d : Defs α) (a b : α) : compare d .ge a b = (compare d .lt a b).map (!·) := sorry

theorem le_eq_lt_or_eq.stmt (d : Defs α) (lt eq : α → α → Bool) (hl : d.lt = some lt)
    (a b : α) (total : lt b a = !(lt a b || eq a b)) :
    compare d .le a b = some (lt a b || eq a b) := sorry

end CmVerify.Spec.Operator
