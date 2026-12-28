import CmVerify.Spec.Layout.Enum

/-!
# `CmVerify.Spec.Layout.Enum` の定理の命題

`lean/CmVerify/Spec/Layout/Enum.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Layout.Enum

theorem length_bytes.stmt (n v : Nat) : (bytes n v).length = n := sorry

theorem tag_encode.stmt (size tag : Nat) (p : Image) : tagOf (encode size tag p) = bytes tagSize tag := sorry

theorem payload_encode.stmt (size tag : Nat) (p : Image) : payloadOf p.length (encode size tag p) = p := sorry

theorem length_encode.stmt (size tag : Nat) (p : Image) (h : tagSize + p.length ≤ size) :
    (encode size tag p).length = size := sorry

end CmVerify.Spec.Layout.Enum
