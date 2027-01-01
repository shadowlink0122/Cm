import CmVerify.Item

/-!
# CM-FLOW-05 への追加: ブロックのアームを持つ `match` を、式の位置に書いた形

`docs/architecture/types/inference.md` は、ブロックのアームだけの `match` と、ブロックと式のアームが混ざった `match` の型を、`void` と定めている。

- `reject_void_<アーム>_<場所>`: 値を使う場所に書くと、コンパイルエラーになること
- `undecided_void_<場所>`: `void` の式を書ける場所（別の `match` のアーム、ラムダの本体など）に書くと、選ばれたアームの文が実行されるか、コンパイルエラーになること
- `accept_void_statement`: 文として書いた形と、ブロックの中に `match` の文を書いた形

アームの選び方は、文の形と値の形で共通である（`docs/design/CANONICAL_SPEC.md` の10.15節）。
元の `CM-FLOW-05` は、全てのアームが式の `match` だけを、値として使っている。
-/

namespace CmVerify.Items.Cm.Flow05Void

/-- アームの組（名前と、`match` の式） -/
def arms : List (String × String) := [
  ("block", "match (n) { 1 => { println(\"one\"); } _ => { println(\"two\"); } }"),
  ("value_first", "match (n) { 1 => 5, _ => { println(\"two\"); } }"),
  ("block_first", "match (n) { 1 => { println(\"one\"); } _ => 5, }") ]

/-- 値を使う場所（名前、トップレベルの宣言、本体。`@M` は `match` の式） -/
def valuePlaces : List (String × List String × List String) := [
  ("declare", [], ["int r = @M;", "println(\"{r}\");"]),
  ("declare_string", [], ["string r = @M;", "println(r);"]),
  ("assign", [], ["int r = 0;", "r = @M;", "println(\"{r}\");"]),
  ("compound", [], ["int r = 0;", "r += @M;", "println(\"{r}\");"]),
  ("argument", ["int take(int x) { return x; }"], ["println(\"{n}\");", "int r = take(@M);", "println(\"{r}\");"]),
  ("method", ["struct Pair { int n; int m; }", "impl Pair { int plus(int x) { return self.n + x; } }"], ["Pair p = Pair{n: 1, m: 2};", "int r = p.plus(@M);", "println(\"{r}\");"]),
  ("return", ["int run(int n) { return @M; }"], ["println(\"{run(n)}\");"]),
  ("left", [], ["int r = (@M) + 1;", "println(\"{r}\");"]),
  ("right", [], ["int r = 1 + @M;", "println(\"{r}\");"]),
  ("element", [], ["int[2] r = [1, @M];", "println(\"{r[1]}\");"]),
  ("element_slice", [], ["int[] r = [@M, 1];", "println(\"{r[0]}\");"]),
  ("subscript", [], ["int[3] a = [1, 2, 3];", "int r = a[@M];", "println(\"{r}\");"]),
  ("field", ["struct Pair { int n; int m; }"], ["Pair r = Pair{n: @M, m: 1};", "println(\"{r.n}\");"]),
  ("payload", [], ["Option<int> r = Option::Some(@M);", "println(\"{r.is_some()}\");"]),
  ("push", [], ["int[] r = [1];", "r.push(@M);", "println(\"{r.len()}\");"]),
  ("if", [], ["if (@M) { println(\"x\"); }"]),
  ("while", [], ["while (@M) { println(\"x\"); break; }"]),
  ("condition", [], ["int r = (@M) ? 1 : 2;", "println(\"{r}\");"]),
  ("branch", [], ["bool c = n == 1;", "int r = c ? @M : 3;", "println(\"{r}\");"]),
  ("println", [], ["println(@M);"]) ]

def refused : List ExecCase := arms.flatMap fun (a, m) => valuePlaces.map fun (p, ds, b) =>
  { name := s!"reject_void_{a}_{p}"
    decls := ds.map (·.replace "@M" m)
    body := ["int n = 1;"] ++ b.map (·.replace "@M" m)
    expect := [], ending := .reject ["error: ", " --> "] }

/-- `void` の式を書ける場所（名前、トップレベルの宣言、本体、受理したときの出力） -/
def voidPlaces : List (String × List String × List String × List String) := [
  ("arm", ["void show(int n, int k) {\n    match (k) {\n        1 => @M,\n        _ => println(\"other\"),\n    }\n}"], ["show(1, 1);", "show(2, 1);", "show(1, 2);"], ["one", "two", "other"]),
  ("lambda", [], ["int[] xs = [1, 2];", "xs.forEach((int n) => @M);", "println(\"end\");"], ["one", "two", "end"]),
  ("lambda_variable", [], ["auto f = (int n) => @M;", "f(2);", "f(1);", "println(\"end\");"], ["two", "one", "end"]),
  ("return", ["void show(int n) { return @M; }"], ["show(1);", "show(2);", "println(\"end\");"], ["one", "two", "end"]),
  ("auto", [], ["int n = 2;", "auto r = @M;", "println(\"end\");"], ["two", "end"]),
  ("branches", [], ["int n = 1;", "n == 1 ? @M : println(\"other\");", "println(\"end\");"], ["one", "end"]),
  ("for_step", [], ["for (int n = 1; n < 3; @M) { n++; }", "println(\"end\");"], ["two", "two", "end"]),
  ("defer", ["void run(int n) { defer @M; println(\"body\"); }"], ["run(1);"], ["body", "one"]) ]

def undecided : List ExecCase := voidPlaces.map fun (p, ds, b, want) =>
  let m := (arms[0]!).2
  { name := s!"undecided_void_{p}"
    decls := ds.map (·.replace "@M" m)
    body := b.map (·.replace "@M" m)
    expect := want.map fun w => .exact w s!"{p} に書いた match の、選ばれたアームの文"
    ending := .rejectOr ["error: "] }

def acceptCase : ExecCase :=
  { name := "accept_void_statement"
    decls := ["void show(int n, int k) {\n    match (k) {\n        1 => { match (n) { 1 => { println(\"one\"); } _ => { println(\"two\"); } } }\n        _ => println(\"other\"),\n    }\n}"]
    body := ["int n = 1;", "match (n) { 1 => { println(\"one\"); } _ => { println(\"two\"); } }", "show(1, 1);", "show(2, 1);", "show(1, 2);",
      "auto f = (int x) => { match (x) { 1 => { println(\"one\"); } _ => { println(\"two\"); } } };", "f(2);"]
    expect := ["one", "one", "two", "other", "two"].map fun w => .exact w "選ばれたアームの文" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "void-accept", cases := [acceptCase] },
  { name := "void-reject", cases := refused },
  { name := "void-undecided", cases := undecided } ]

def item : Item := { id := "CM-FLOW-05", minCases := 69, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Flow05Void
