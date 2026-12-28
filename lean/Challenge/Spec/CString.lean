import CmVerify.Spec.CString

/-!
# `CmVerify.Spec.CString` の定理の命題

`lean/CmVerify/Spec/CString.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.CString

theorem content_plain.stmt (s : String) (h : Plain s) : content s = s := sorry

theorem content_cut.stmt (a b : String) (h : Plain a) : content (a ++ "\x00" ++ b) = a := sorry

theorem plain_content.stmt (s : String) : Plain (content s) := sorry

theorem content_content.stmt (s : String) : content (content s) = content s := sorry

end CmVerify.Spec.CString
