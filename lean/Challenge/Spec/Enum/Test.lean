import CmVerify.Spec.Enum.Test

/-!
# `CmVerify.Spec.Enum.Test` の定理の命題

`lean/CmVerify/Spec/Enum/Test.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Enum.Test

open CmVerify.Spec
theorem toInt_int.stmt (vals : List (BitVec 32)) (x : BitVec 32) : (toInt vals 32 x).val = x := sorry

theorem ofInt_int.stmt (vals : List (BitVec 32)) (x : BitVec 32) : (ofInt vals true x).val = x := sorry

theorem round_enum.stmt (vals : List (BitVec 32)) (x : BitVec 32) :
    (ofInt vals true (toInt vals 32 x).val).val = x ∧
    (ofInt vals true (toInt vals 32 x).val).unspec = (toInt vals 32 x).unspec := sorry

theorem no_panic.stmt (vals : List (BitVec 32)) (wd : Nat) (x : BitVec 32) (s : Bool) (a : BitVec ws) :
    (toInt vals wd x).panic = false ∧ (ofInt vals s a).panic = false := sorry

theorem same_refl.stmt (x : BitVec 32) : same true x x = true := sorry

theorem known_of_mem.stmt (vals : List (BitVec 32)) (x : BitVec 32) (h : x ∈ vals) : known true vals x = true := sorry

theorem toInt_specified.stmt (vals : List (BitVec 32)) (wd : Nat) (x : BitVec 32) (h : x ∈ vals) :
    (toInt vals wd x).unspec = false := sorry

end CmVerify.Spec.Enum.Test
