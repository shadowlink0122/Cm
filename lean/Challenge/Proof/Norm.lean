import CmVerify.Proof.Norm

/-!
# `CmVerify.Proof.Norm` の定理の命題

`lean/CmVerify/Proof/Norm.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Proof

open Lean Meta Simp
theorem mul_eq_neg_mul_neg.stmt (x y : BitVec w) : x * y = -(x * -y) := sorry

end CmVerify.Proof
