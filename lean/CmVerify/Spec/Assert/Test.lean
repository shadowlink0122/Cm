import CmVerify.Spec.Assert

/-! # `assert` と `panic` の意味論の確認 -/

namespace CmVerify.Spec.Assert

-- 成功する `assert` は、何も出力しない
#guard run [.assert true "math is broken", .out "ok\n"] == ("ok\n", .done)
-- 失敗すると、文面を出力して止まり、続きは実行されない
#guard run [.out "a\n", .assert false "2 + 3", .out "b\n"] == ("a\nassertion failed: 2 + 3\n", .failed)
#guard run [.out "a\n", .panic "unreachable code", .out "b\n"] == ("a\n", .panicked "panic: unreachable code")
-- 改行していない出力には、`assert` の文面が続く
#guard run [.out "partial", .assert false "x"] == ("partialassertion failed: x\n", .failed)
#guard run [.out "partial", .panic "x"] == ("partial", .panicked "panic: x")
#guard (run [.assert true "", .assert false "second", .panic "third"]).2.code == some 1
#guard (run [.assert true "", .panic "third", .assert false "second"]).2.code == none
#guard (run []).2.code == some 0
#guard rows "a\nb\n" == ["a", "b"] && rows "a\nb" == ["a", "b"] && rows "" == [] && rows "\n" == [""]

end CmVerify.Spec.Assert
