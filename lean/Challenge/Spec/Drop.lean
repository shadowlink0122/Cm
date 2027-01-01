import CmVerify.Spec.Drop

/-!
# `CmVerify.Spec.Drop` の定理の命題

`lean/CmVerify/Spec/Drop.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Drop

theorem endsAll_eq.stmt (vs : List Value) : endsAll vs = (vs.reverse.map Value.ends).flatten := sorry

theorem ends_length.stmt : (v : Value) → v.ends.length = v.owners := sorry

theorem endsAll_length.stmt : (vs : List Value) → (endsAll vs).length = ownersAll vs := sorry

theorem zero_owners.stmt : (v z : Value) → v.zero = some z → z.owners = v.owners := sorry

theorem zeroAll_owners.stmt : (vs zs : List Value) → zeroAll vs = some zs → ownersAll zs = ownersAll vs := sorry

theorem at_put.stmt (v new w : Value) (p : Path) (h : v.put p new = some w) : w.at p = some new := sorry

end CmVerify.Spec.Drop
