import CmVerify.Spec.Layout.Union

/-!
# `CmVerify.Spec.Layout.Union` の定理の命題

`lean/CmVerify/Spec/Layout/Union.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Layout.Union

open CmVerify.Spec.Layout.Enum (Image)
theorem ty_eq_enum.stmt (vs : Variants) (h : Enum.payloads vs ≠ []) : ty vs = Enum.ty vs := sorry

theorem tag_image.stmt (vs : Variants) (i : Nat) (p : Image) : Enum.tagOf (image vs i p) = Enum.bytes tagSize i := sorry

theorem payload_image.stmt (vs : Variants) (i : Nat) (p : Image) : Enum.payloadOf p.length (image vs i p) = p := sorry

theorem le_maxPayload.stmt (ps : List Ty) (m r : Nat) (h : maxPayload ps m = some r) :
    m ≤ r ∧ ∀ t ∈ ps, ∀ n, sizeOf t = some n → n ≤ r := sorry

theorem fits.stmt (vs : Variants) (size n : Nat) (t : Ty) (hs : sizeOf (ty vs) = some size) (ht : t ∈ Enum.payloads vs)
    (hn : sizeOf t = some n) : tagSize + n ≤ size := sorry

end CmVerify.Spec.Layout.Union
