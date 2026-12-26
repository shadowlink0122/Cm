import CmVerify.Spec.Print

/-!
# `Print` の定義の確認
-/

namespace CmVerify.Spec.Print

#guard run [.line "Hello, World!", .text "no newline"] == "Hello, World!\nno newline"
#guard run [.text "a", .text "", .text "b", .line "c", .blank, .line ""] == "abc\n\n\n"
#guard bytes [.text "A\x00é", .blank] == [65, 0, 195, 169, 10]
#guard rows [.line "a", .blank, .text "b"] == ["a", "", "b"] && rows [.line "a", .line "b\nc"] == ["a", "b", "c"] && rows [] == [] && rows [.blank] == [""]

end CmVerify.Spec.Print
