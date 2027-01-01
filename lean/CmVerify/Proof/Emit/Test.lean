import CmVerify.Proof.Emit
import CmVerify.Str

/-!
# 証明に使うIRを作るためのプログラムの確認

呼び出しを関数に分けても、全ての呼び出しが、元の順に1回ずつ残ることを確かめる。
-/

namespace CmVerify.Proof.Emit.Test

/-- `n` 個の呼び出し -/
def calls (n : Nat) : List String := (List.range n).map (s!"f{·}();")

/-- 分けた後の、行の先頭が `f` の文（字下げは除く） -/
def kept (n : Nat) : List String := ((callers (calls n)).map Str.trim).filter (·.startsWith "f")

#guard [0, 1, 24, 25, 26, 50, 51, 1560].all fun n => kept n == calls n
-- `main` は、分けた関数を順に呼ぶ
#guard (callers (calls 51)).drop 60 == ["int main() {", "    cmverify_calls_1();", "    cmverify_calls_2();", "    cmverify_calls_3();", "    return 0;", "}", ""]
-- 1つの関数に並べる呼び出しは、`callsPerFn` 個までである
#guard (callers (calls 51)).take 3 == ["void cmverify_calls_1() {", "    f0();", "    f1();"]
#guard ((callers (calls 51)).takeWhile (· != "}")).length == callsPerFn + 1
#guard callers [] == ["int main() {", "    return 0;", "}", ""]

end CmVerify.Proof.Emit.Test
