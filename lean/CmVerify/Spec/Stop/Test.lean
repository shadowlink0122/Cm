import CmVerify.Spec.Stop

/-! # 回復できない実行時エラーの規則の確認 -/

namespace CmVerify.Spec.Stop

-- 止まる前の出力は残り、続きは実行されない
#guard run [.out "a\n", .out "b", .stop .divZero, .out "c\n", .stop (.panic "x")] == ("a\nb", some .divZero)
#guard run [.out "a\n", .out "b\n"] == ("a\nb\n", none) && run [] == ("", none)
-- 文面は、文書に書かれた形になる
#guard (Cause.panic "unreachable code").text == ("panic: unreachable code", true)
#guard (Cause.expect "must divide").text == ("panic: must divide", true)
#guard (Cause.assertion "value out of range").text == ("assertion failed: value out of range", true)
#guard Cause.divZero.text == ("integer division by zero", true)
#guard Cause.checkedDiv.text.1 == "panic: runtime error: division by zero" && Cause.checkedMod.text.1.startsWith "panic: runtime error: "
#guard (Cause.checkedIndex 4 4).text == ("error: index out of bounds: index 4, length 4", true) && exitCode == Bounds.trapCode
-- `panic` の系統だけが、標準エラー出力へ書く
#guard ([.panic "", .expect "", .unwrapNone, .unwrapErr, .unwrapOk, .checkedDiv, .checkedMod, .checkedNull] : List Cause).all fun c => c.toStderr && c.text.1.startsWith "panic: "
#guard ([.assertion "", .divZero, .unionCast, .checkedIndex 3 3] : List Cause).all fun c => !c.toStderr && !c.text.1.startsWith "panic: "
#guard rows "a\nb\n" == ["a", "b"] && rows "a\nb" == ["a", "b"] && rows "" == [] && rows "\n" == [""]

end CmVerify.Spec.Stop
