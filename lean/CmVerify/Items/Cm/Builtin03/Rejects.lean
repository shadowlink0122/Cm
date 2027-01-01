import CmVerify.Item

/-!
# CM-BUILTIN-03 の、コンパイルエラーを期待する検査

文書は、`s[i]` を `charAt(i)` と同じ値を読む式としてだけ書いていて（`docs/tutorials/ja/stdlib/strings/length.md`）、文字列の1文字を書き換える方法を書いた文書は無い。
そこで、1文字への代入は、文字列を置いた場所によらず、コンパイルエラーになるとする。
-/

namespace CmVerify.Items.Cm.Builtin03

/-- 文字列の1文字へ代入する検査（場所ごと） -/
def rejectCases : List ExecCase :=
  let mk (place : String) (decls body : List String) : ExecCase := { name := s!"reject_assign_{place}", decls, body, expect := [], ending := .reject ["error: ", " --> "] }
  [ mk "variable" [] ["string s = \"Hello\";", "s[0] = 'J';"],
    mk "compound" [] ["string s = \"Hel\" + \"lo\";", "s[0] += 1 as char;"],
    mk "parameter" ["void set_first(string s) { s[0] = 'J'; }"] [],
    mk "global" ["string g_text = \"Hello\";"] ["g_text[0] = 'J';"],
    mk "field" ["struct Named { string text; }"] ["Named n = Named{text: \"Hello\"};", "n.text[0] = 'J';"],
    mk "array" [] ["string[4] words = [\"one\", \"two\", \"three\", \"four\"];", "words[0][2] = 'x';"],
    mk "slice" [] ["string[] words = [\"Hello\", \"World\"];", "words[1][0] = 'J';"] ]

end CmVerify.Items.Cm.Builtin03
