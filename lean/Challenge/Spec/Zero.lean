import CmVerify.Spec.Zero

/-!
# `CmVerify.Spec.Zero` の定理の命題

`lean/CmVerify/Spec/Zero.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Zero

theorem zeros_eq_map.stmt (ts : List Ty) : zeros ts = ts.map zero := sorry

theorem zero_struct.stmt (fs : List Ty) : zero (.struct fs) = .struct (fs.map zero) := sorry

theorem zero_array.stmt (n : Nat) (t : Ty) : ∀ v ∈ List.replicate n (zero t), v = zero t := sorry

end CmVerify.Spec.Zero
