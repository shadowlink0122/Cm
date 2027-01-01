import CmVerify.Items.Cm.Builtin06.Places

/-!
# CM-BUILTIN-06 の、文書の例と、取り込み方

- `example_`: 文書に書かれた例と、そのうちの1つの値を変えて失敗させたもの
- `pass_import_`、`fail_import_`: 名前の取り込み方（1つずつ、まとめて、全て、モジュールの名前つき）
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Assert (Act)

/-- ソースの全体を書いた検査 -/
def sourceCase (name source : String) (acts : List Act) : ExecCase :=
  { name, whole := some source, expect := expected acts, ending := match ending acts with | .normal => .stop 0 | e => e }

def coreExample (sum : String) : String := text ["import std::debug::{assert, assert_eq, assert_ne, panic};", "", "int main() {", s!"    assert({sum} == 2, \"math is broken\");", "    assert_eq(2 + 3, 5);", "    assert_ne(\"abc\", \"abd\");", "    return 0;", "}", ""]

def moduleExample : String := text ["import std::debug::assert;", "", "int main() {", "    int x = 5;", "    assert(x == 5, \"x must be 5\");", "    return 0;", "}", ""]

def testExample (sum : String) : String := text ["import std::io::println;", "import std::debug::assert;", "", "int add(int a, int b) {", s!"    return {sum};", "}", "", "void test_add() {", "    assert(add(2, 3) == 5, \"2 + 3\");", "    assert(add(-1, -1) == -2, \"-1 + -1\");", "}", "", "int main() {", "    test_add();", "    println(\"passed\");", "    return 0;", "}", ""]

def panicExample : String := text ["import std::debug::panic;", "", "int main() {", "    panic(\"unreachable code\");", "    return 0;", "}", ""]

def exampleCases : List ExecCase := [
  sourceCase "example_core" (coreExample "1 + 1") [], sourceCase "example_core_broken" (coreExample "1 + 2") [.assert false "math is broken"], sourceCase "example_module" moduleExample [],
  sourceCase "example_test" (testExample "a + b") [.out "passed\n"], sourceCase "example_test_first" (testExample "a - b") [.assert false "2 + 3"], sourceCase "example_test_second" (testExample "a * a + 1") [.assert true "2 + 3", .assert false "-1 + -1"], sourceCase "example_panic" panicExample [.panic "unreachable code"] ]

/-- 取り込みの書き方と、`assert` と `panic` を呼ぶときの名前 -/
def importForms : List (String × List String × String × String) := [
  ("each", ["import std::debug::assert;", "import std::debug::panic;"], "assert", "panic"), ("list", ["import std::debug::{assert, panic};"], "assert", "panic"), ("all", ["import std::debug::*;"], "assert", "panic"), ("qualified", ["import std::debug;"], "debug::assert", "debug::panic"),
  ("module_alias", ["import std::debug as check;"], "check::assert", "check::panic"), ("alias", ["import std::debug::{assert as ensure, panic as halt};"], "ensure", "halt") ]

def importCases : List ExecCase := importForms.flatMap fun (tag, imports, check, halt) =>
  let source := fun (stmt : String) => text (["import std::io::println;"] ++ imports ++ ["", "int main() {", "    int n = 4;", s!"    {check}(n == 4, \"n\");", "    println(\"a\");", s!"    {stmt}", "    println(\"b\");", "    return 0;", "}", ""])
  [ sourceCase s!"pass_import_{tag}" (source s!"{check}(n < 5, \"less\");") [.out "a\n", .out "b\n"],
    sourceCase s!"fail_import_{tag}" (source s!"{check}(n > 5, \"greater\");") [.out "a\n", .assert false "greater", .out "b\n"],
    sourceCase s!"panic_import_{tag}" (source s!"{halt}(\"stop\");") [.out "a\n", .panic "stop", .out "b\n"] ]

def exampleBatches : List Batch := [{ name := "example", cases := exampleCases }, { name := "import", cases := importCases }]

end CmVerify.Items.Cm.Builtin06
