import CmVerify.Spec.NarrowAbi

/-!
# `CmVerify.Spec.NarrowAbi` の定理の命題

`lean/CmVerify/Spec/NarrowAbi.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.NarrowAbi

theorem read_passed.stmt (signed : Bool) (v : BitVec w) (narrow : w < 32) : (passed (extensionOf signed) v).toInt = valueOf signed v := sorry

theorem passed_eq_cast.stmt (signed : Bool) (v : BitVec w) (_ : w < 32) : passed (extensionOf signed) v = Spec.Int.cast signed 32 v := sorry

theorem wrong_extension.stmt : (passed .zero (0x9c#8)).toInt = 156 ∧ (passed .sign (0x9c#8)).toInt = -100 := sorry

end CmVerify.Spec.NarrowAbi
