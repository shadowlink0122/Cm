import CmVerify.Spec.Conditional

/-!
# `CmVerify.Spec.Conditional` の定理の命題

`lean/CmVerify/Spec/Conditional.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Conditional

theorem run_lines.stmt (d : Doc) : ∀ (st : List Frame) (rest : List Src), run st (d.lines ++ rest) = d.kept (output st) ++ run st rest := sorry

theorem run_doc.stmt (d : Doc) : run [] d.lines = d.kept true := sorry

theorem kept_length.stmt (d : Doc) (on : Bool) : (d.kept on).length = d.lines.length := sorry

theorem kept_off.stmt (d : Doc) : ∀ x ∈ d.kept false, x = none := sorry

end CmVerify.Spec.Conditional
