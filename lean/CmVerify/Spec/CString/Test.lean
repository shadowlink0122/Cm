import CmVerify.Spec.CString

/-! # Cの関数との間で受け渡す文字列の内容の、値の確認 -/

namespace CmVerify.Spec.CString.Test

#guard content "" == ""
#guard content "abc" == "abc"
#guard content "ab\x00cd" == "ab"
#guard content "\x00abc" == ""
#guard content "あ\x00い" == "あ"
#guard content "abc\x00" == "abc"
#guard content "a\x00\x00b" == "a"

end CmVerify.Spec.CString.Test
