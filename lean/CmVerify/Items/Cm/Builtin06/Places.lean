import CmVerify.Items.Cm.Builtin06.Script

/-!
# CM-BUILTIN-06 の、止まる場所の検査

`assert` と `panic` を、いろいろな場所に置く。
場所ごとに、次の3つの検査を作る。

- `pass_at_`: 成功する `assert` を置く（最後まで実行される）
- `fail_at_`: 失敗する `assert` を置く
- `panic_at_`: 条件が真のときだけ `panic` を呼ぶ文を置く

止まる前の出力が残ることと、止まった後の文が実行されないことを、前後の出力で確かめる。
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Assert (Act)

/-- 止まる条件から、文を作る関数 -/
abbrev Stop := String → String

/-- 文を置く場所（名前、宣言、本体、止まる前の出力、続けて実行した場合の後の出力） -/
structure Place where
  tag : String
  decls : Stop → List String := fun _ => []
  body : Stop → List String
  before : List String
  after : List String

def places : List Place := [
  { tag := "main", body := fun stop => ["println(\"a\");", stop "true", "println(\"b\");"], before := ["a\n"], after := ["b\n"] },
  { tag := "open", body := fun stop => ["println(\"a\");", "print(\"partial \");", stop "true", "println(\"b\");"], before := ["a\n", "partial "], after := ["b\n"] },
  { tag := "function", decls := fun stop => [fnOf "void inner(int n)" ["print(\"in \");", stop "n == 2", "println(\"out\");"]], body := fun _ => ["inner(1);", "inner(2);", "println(\"end\");"], before := ["in ", "out\n", "in "], after := ["out\n", "end\n"] },
  { tag := "value", decls := fun stop => [fnOf "int checked(int n)" [stop "n > 5", "return n * 2;"], fnOf "int twice(int n)" ["int r = checked(n) + checked(n + 1);", "print(\"r \");", "return r;"]], body := fun _ => ["println(twice(3));", "println(twice(5));"], before := ["r ", "14\n"], after := ["r ", "22\n"] },
  { tag := "argument", decls := fun stop => [fnOf "int passed(int n)" ["print(n);", stop "n == 4", "return n;"], "int add(int a, int b) { return a + b; }"], body := fun _ => ["println(add(passed(1), 2));", "println(add(passed(4), 2));"], before := ["1", "3\n", "4"], after := ["6\n"] },
  { tag := "recursion", decls := fun stop => [fnOf "int down(int n)" ["print(n);", "if (n == 0) {", "    return 0;", "}", stop "n == 2", "return down(n - 1) + 1;"]], body := fun _ => ["println(down(5));"], before := ["5", "4", "3", "2"], after := ["1", "0", "5\n"] },
  { tag := "deep", decls := fun stop => [fnOf "int depth(int n)" ["if (n == 0) {", s!"    {stop "true"}", "    return 0;", "}", "int r = depth(n - 1);", "return r + 1;"]], body := fun _ => ["println(\"start\");", "println(depth(2000));"], before := ["start\n"], after := ["2000\n"] },
  { tag := "for", body := fun stop => ["for (int i = 0; i < 5; i++) {", "    print(i);", s!"    {stop "i == 3"}", "    print(\",\");", "}", "println(\"\");"], before := ["0", ",", "1", ",", "2", ",", "3"], after := [",", "4", ",", "\n"] },
  { tag := "while", body := fun stop => ["int k = 10;", "while (k > 0) {", "    println(k);", s!"    {stop "k < 5"}", "    k = k - 3;", "}", "println(\"end\");"], before := ["10\n", "7\n", "4\n"], after := ["1\n", "end\n"] },
  { tag := "nested", body := fun stop => ["for (int i = 0; i < 3; i++) {", "    for (int j = 0; j < 3; j++) {", s!"        {stop "i == 1 && j == 2"}", "        print(i * 3 + j);", "    }", "}", "println(\"\");"], before := ["0", "1", "2", "3", "4"], after := ["5", "6", "7", "8", "\n"] },
  { tag := "for_in", body := fun stop => ["int[] xs = [5, 8, 6];", "for (int v in xs) {", s!"    {stop "v > 7"}", "    println(v);", "}"], before := ["5\n"], after := ["8\n", "6\n"] },
  { tag := "branch", decls := fun stop => [fnOf "void pick(int n)" ["if (n > 3) {", "    print(\"big \");", s!"    {stop "n > 8"}", "} else {", "    print(\"small \");", "}", "println(n);"]], body := fun _ => ["pick(1);", "pick(5);", "pick(9);"], before := ["small ", "1\n", "big ", "5\n", "big "], after := ["9\n"] },
  { tag := "switch", decls := fun stop => [fnOf "void choose(int n)" ["switch (n) {", "    case(1) {", "        println(\"one\");", "    }", "    case(2) {", "        print(\"two\");", s!"        {stop "true"}", "        println(\".\");", "    }", "    else {", "        println(\"other\");", "    }", "}"]], body := fun _ => ["choose(1);", "choose(7);", "choose(2);"], before := ["one\n", "other\n", "two"], after := [".\n"] },
  { tag := "match", decls := fun stop => ["enum Shape { Circle(int), Dot }", fnOf "void draw(Shape s)" ["match (s) {", "    Shape::Circle(r) => {", "        print(r);", s!"        {stop "r > 5"}", "        println(\" circle\");", "    }", "    Shape::Dot => {", "        println(\"dot\");", "    }", "}"]], body := fun _ => ["draw(Shape::Dot);", "draw(Shape::Circle(4));", "draw(Shape::Circle(6));"], before := ["dot\n", "4", " circle\n", "6"], after := [" circle\n"] },
  { tag := "method", decls := fun stop => ["struct Tank { int level; }", "impl Tank {\n    void pour(int n) {\n        self.level = self.level + n;\n        print(self.level);\n        " ++ stop "self.level > 10" ++ "\n        println(\" ok\");\n    }\n}"], body := fun _ => ["Tank t = Tank{level: 0};", "t.pour(4);", "t.pour(5);", "t.pour(6);"], before := ["4", " ok\n", "9", " ok\n", "15"], after := [" ok\n"] },
  { tag := "static_method", decls := fun stop => ["struct Gauge { int top; }", "impl Gauge {\n    static int limit(int n) {\n        print(\"limit \");\n        " ++ stop "n > 100" ++ "\n        return n;\n    }\n}"], body := fun _ => ["println(Gauge::limit(7));", "println(Gauge::limit(101));"], before := ["limit ", "7\n", "limit "], after := ["101\n"] },
  { tag := "interface", decls := fun stop => ["interface Speak { int speak(int n); }", "struct Dog { int age; }", "struct Cat { int age; }", "impl Dog for Speak {\n    int speak(int n) {\n        print(\"dog \");\n        return self.age + n;\n    }\n}", "impl Cat for Speak {\n    int speak(int n) {\n        print(\"cat \");\n        " ++ stop "self.age > n" ++ "\n        return self.age;\n    }\n}", fnOf "void hear(Speak v, int n)" ["println(v.speak(n));"]],
    body := fun _ => ["Dog d = Dog{age: 3};", "Cat c = Cat{age: 5};", "hear(d, 1);", "hear(c, 9);", "hear(c, 4);"], before := ["dog ", "4\n", "cat ", "5\n", "cat "], after := ["5\n"] },
  { tag := "constructor", decls := fun stop => ["struct Port { int n; }", "impl Port {\n    self(int n) {\n        print(\"open \");\n        " ++ stop "n < 0" ++ "\n        self.n = n;\n    }\n}"], body := fun _ => ["Port a(80);", "println(a.n);", "Port b(-1);", "println(b.n);"], before := ["open ", "80\n", "open "], after := ["-1\n"] },
  { tag := "destructor", decls := fun stop => ["struct Res { int id; }", "impl Res {\n    self(int id) { self.id = id; }\n    ~self() {\n        print(self.id);\n        " ++ stop "self.id == 2" ++ "\n        println(\" closed\");\n    }\n}"], body := fun _ => ["{", "    Res a(1);", "    println(\"use\");", "}", "{", "    Res b(2);", "}", "println(\"end\");"], before := ["use\n", "1", " closed\n", "2"], after := [" closed\n", "end\n"] },
  { tag := "operator", decls := fun stop => ["struct Len { int n; }", "impl Len {\n    operator Len +(Len other) {\n        print(\"add \");\n        " ++ stop "other.n > 9" ++ "\n        return Len{n: self.n + other.n};\n    }\n}"], body := fun _ => ["Len a = Len{n: 3};", "Len b = Len{n: 10};", "Len c = a + a;", "println(c.n);", "Len e = a + b;", "println(e.n);"], before := ["add ", "6\n", "add "], after := ["13\n"] },
  { tag := "defer", body := fun stop => ["{", "    defer {", "        print(\"later \");", s!"        {stop "true"}", "        println(\"done\");", "    }", "    println(\"body\");", "}", "println(\"end\");"], before := ["body\n", "later "], after := ["done\n", "end\n"] },
  { tag := "generic", decls := fun stop => [fnOf "<T> T keep(T v, bool bad)" ["print(\"keep \");", stop "bad", "return v;"]], body := fun _ => ["println(keep(5, false));", "string s = keep(\"ab\", false);", "println(s);", "string t = keep(\"cd\", true);", "println(t);"], before := ["keep ", "5\n", "keep ", "ab\n", "keep "], after := ["cd\n"] },
  { tag := "generic_method", decls := fun stop => ["struct Cell<T> { T v; int uses; }", "impl<T> Cell<T> {\n    int spend(int top) {\n        self.uses = self.uses + 1;\n        print(self.uses);\n        " ++ stop "self.uses > top" ++ "\n        println(\";\");\n        return self.uses;\n    }\n}"], body := fun _ => ["Cell<string> c;", "c.v = \"x\";", "c.uses = 0;", "c.spend(2);", "c.spend(2);", "c.spend(2);", "println(c.uses);"], before := ["1", ";\n", "2", ";\n", "3"], after := [";\n", "3\n"] },
  { tag := "namespace", decls := fun stop => ["namespace gate {\n    void pass(int n) {\n        print(\"gate \");\n        " ++ stop "n == 0" ++ "\n        println(n);\n    }\n}"], body := fun _ => ["gate::pass(1);", "gate::pass(0);", "println(\"end\");"], before := ["gate ", "1\n", "gate "], after := ["0\n", "end\n"] },
  { tag := "pointer_call", decls := fun stop => [fnOf "int guarded(int n)" ["print(\"g\");", stop "n > 3", "return n + 1;"]], body := fun _ => ["int*(int) f = guarded;", "println(f(3));", "println(f(4));"], before := ["g", "4\n", "g"], after := ["5\n"] },
  { tag := "short_circuit", decls := fun stop => [fnOf "bool risky(int n)" ["print(\"risky \");", stop "n > 1", "return true;"]], body := fun _ => ["bool off = 1 > 2;", "println(off && risky(9));", "println(!off || risky(9));", "println(off || risky(1));", "println(!off && risky(2));"], before := ["false\n", "true\n", "risky ", "true\n", "risky "], after := ["true\n"] },
  { tag := "many_lines", body := fun stop => ["for (int i = 0; i < 3000; i++) {", "    println(i);", "}", stop "true", "println(\"end\");"], before := (List.range 3000).map fun (i : Nat) => s!"{i}\n", after := ["end\n"] },
  { tag := "allocations", body := fun stop => ["int[] xs = [];", "string all = \"\";", "for (int i = 0; i < 200; i++) {", "    xs.push(i);", "    all = all + \"x\";", "}", "println(xs.len());", stop "all.len() == 200", "println(all.len());"], before := ["200\n"], after := ["200\n"] } ]

def Place.cases (p : Place) : List ExecCase :=
  let make := fun (kind : String) (stop : Stop) (act : Act) => script s!"{kind}_at_{p.tag}" (p.decls stop) (p.body stop) (outs p.before ++ [act] ++ outs p.after)
  [ make "pass" (fun c => s!"assert({c} || true, \"at {p.tag}\");") (.assert true ""),
    make "fail" (fun c => s!"assert(!({c}), \"at {p.tag}\");") (.assert false s!"at {p.tag}"),
    make "panic" (fun c => s!"if ({c}) \{ panic(\"at {p.tag}\"); }") (.panic s!"at {p.tag}") ]

def placeCases : List ExecCase := places.flatMap Place.cases

/-- ラムダの中の `assert` -/
def lambdaCase : ExecCase :=
  script "fail_at_lambda" [] ["auto f = (int v) => {", "    assert(v != 2, \"in lambda\");", "    return v * 2;", "};", "println(f(1));", "println(f(2));", "println(\"end\");"] [.out "2\n", .assert false "in lambda", .out "end\n"]

/-- `main` に直接書いたプログラム -/
def wholeCase (name : String) (body : List String) (acts : List Act) : ExecCase :=
  { name, whole := some (text (["import std::io::println;", "import std::io::print;", "import std::debug::{assert, assert_eq, assert_ne, panic};", "", fnOf "int main()" body, ""])), expect := expected acts
    ending := match ending acts with | .normal => .stop 0 | e => e }

def wholeCases : List ExecCase := [
  wholeCase "pass_whole" ["int n = 5;", "assert(n == 5, \"n\");", "assert_eq(n, 5);", "assert_ne(n, 6);", "return 0;"] [.assert true ""],
  wholeCase "pass_whole_output" ["assert(true, \"\");", "println(\"ok\");", "assert(1 < 2, \"less\");", "return 0;"] [.assert true "", .out "ok\n", .assert true ""],
  wholeCase "pass_whole_no_return" ["assert(true, \"\");", "println(\"ok\");"] [.assert true "", .out "ok\n"],
  wholeCase "fail_whole_first" ["assert(1 > 2, \"first\");", "println(\"never\");", "return 0;"] [.assert false "first", .out "never\n"],
  wholeCase "fail_whole_last" ["println(\"a\");", "assert(1 > 2, \"last\");", "return 0;"] [.out "a\n", .assert false "last"],
  wholeCase "fail_whole_code" ["assert(true, \"x\");", "assert(false, \"code\");", "return 7;"] [.assert true "x", .assert false "code"],
  wholeCase "panic_whole_first" ["panic(\"first\");", "println(\"never\");", "return 0;"] [.panic "first", .out "never\n"],
  wholeCase "panic_whole_last" ["print(\"a\");", "panic(\"last\");", "return 0;"] [.out "a", .panic "last"] ]

def placeBatches : List Batch := [{ name := "place", cases := lambdaCase :: placeCases }, { name := "whole", cases := wholeCases }]

end CmVerify.Items.Cm.Builtin06
