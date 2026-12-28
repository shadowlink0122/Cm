import CmVerify.Spec.Print

/-!
# `CmVerify.Spec.Print` の定理の命題

`lean/CmVerify/Spec/Print.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Print

theorem run_append.stmt (a b : List Out) : run (a ++ b) = run a ++ run b := sorry

theorem text_line.stmt (a b : String) : run [.text a, .line b] = run [.line (a ++ b)] := sorry

theorem blank_line.stmt : run [.blank] = run [.line ""] := sorry

end CmVerify.Spec.Print
