import CmVerify.Item

/-!
# CM-FLOW-04 への追加: `bool` でないガード

`docs/architecture/lowering/enums-and-match.md` は、`match` のガードの型の誤りを、診断 `match-guard-type-error` としている。
ガードの式が `bool` でなければ、コンパイルエラーになる。

- `reject_guard_<形>_<値>`: 文の形と値の形の `match` の、`bool` でないガード
- `accept_guard`: 同じ形の、`bool` のガード

元の `CM-FLOW-04` は、`bool` のガードだけを確かめている。
-/

namespace CmVerify.Items.Cm.Flow04Guard

/-- ガードに書く値（名前、宣言、式） -/
def guards : List (String × List String × String) :=
  (["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "isize", "usize"].map fun t => (t, [s!"{t} g = 1;"], "g")) ++
  (["float", "double", "ufloat", "udouble"].map fun t => (t, [s!"{t} g = 1.0;"], "g")) ++
  [ ("char", ["char g = 'a';"], "g"), ("string", ["string g = \"a\";"], "g"), ("pointer", ["int k = 1;", "int* g = &k;"], "g"), ("null", [], "null"),
    ("struct", ["Pair g = Pair{n: 1, m: 2};"], "g"), ("enum", ["Level g = Level::High;"], "g"), ("option", ["Option<int> g = Option::Some(1);"], "g"), ("union", ["Num g = 1;"], "g"),
    ("slice", ["int[] g = [1];"], "g"), ("array", ["int[2] g = [1, 2];"], "g"), ("function", ["int*(int) g = twice;"], "g"),
    ("literal", [], "1"), ("sum", [], "x + 1"), ("binding", [], "x"), ("call", [], "twice(x)"), ("void", [], "nothing()") ]

def decls : List String :=
  ["typedef Num = int | string;", "enum Level { Low = 1, High = 5 }", "struct Pair { int n; int m; }", "int twice(int x) { return x * 2; }", "void nothing() { }"]

def refused : List ExecCase := guards.flatMap fun (n, setup, e) => [
  { name := s!"reject_guard_stmt_{n}"
    decls := decls
    body := setup ++ ["int n = 3;", "match (n) {", s!"    x if {e} => \{ println(\"a\"); }", "    _ => { println(\"b\"); }", "}"]
    expect := [], ending := .reject ["error: ", " --> "] },
  { name := s!"reject_guard_value_{n}"
    decls := decls
    body := setup ++ ["int n = 3;", s!"int r = match (n) \{ x if {e} => 1, _ => 2, };", "println(\"{r}\");"]
    expect := [], ending := .reject ["error: ", " --> "] } ]

def acceptCase : ExecCase :=
  { name := "accept_guard"
    body := ["int n = 3;", "bool g = true;", "match (n) {", "    x if g && x > 5 => { println(\"a\"); }", "    x if !g => { println(\"b\"); }", "    _ => { println(\"c\"); }", "}", "int r = match (n) { x if g => x + 1, _ => 2, };", "println(\"{r}\");"]
    expect := [.exact "c" "文の形", .exact "4" "値の形"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "guard-accept", cases := [acceptCase] },
  { name := "guard-reject", cases := refused } ]

def item : Item := { id := "CM-FLOW-04", minCases := 61, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Flow04Guard
