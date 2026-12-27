import CmVerify.Items.Cm.Call06.Base

/-!
# CM-CALL-06 の、コンパイルエラーになる書き方と、文書の例の検査

- `reject_` — 文書が、コンパイルエラーになると定めている書き方
- `accept_` — `reject_` と同じ宣言で、受理される書き方（対照）
- `example_` — 文書の例
- `order_` — インターフェースの宣言を、使う場所より後に書く
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-! ## 実装の照合 -/

/-- `impl` だけを変える検査（`diags` は、診断に含まれる文字列） -/
def conformCase (name iface impl : String) (diags : List String) (ok : String) : List ExecCase :=
  let decls := fun (impl : String) => [iface, s!"struct Part \{ int n; }", impl]
  [ { name := "reject_" ++ name, decls := decls impl, body := ["println(\"not reached\");"], expect := [], ending := .reject (["error: "] ++ diags) },
    { name := "accept_" ++ name, decls := decls ok, body := ["Part s = Part{n: 3};", "Iface f = s;", say "{f.bar(4)}"], expect := lines ["7"] } ]

def mismatch (expected found : String) : List String := [s!"Method 'bar' of type 'Part' does not match the signature declared in interface 'Iface': expected '{expected}', found '{found}'"]

def conformCases : List ExecCase :=
  let iface := "interface Iface { int bar(int x); }"
  let body := "return self.n + x;"
  let impl := fun (m : String) => block "impl Part for Iface" [m]
  let ok := impl (block "int bar(int x)" [body])
  let other := "int other() { return 5; }"
  conformCase "missing" "interface Iface { int bar(int x); int other(); }" ok ["Type 'Part' does not implement method 'other' required by interface 'Iface'"] (block "impl Part for Iface" [other, block "int bar(int x)" [body]]) ++
  conformCase "result" iface (impl (block "double bar(int x)" ["return 1.0;"])) (mismatch "int bar(int)" "double bar(int)") ok ++
  conformCase "wider_result" iface (impl (block "long bar(int x)" ["return 1 as long;"])) (mismatch "int bar(int)" "long bar(int)") ok ++
  conformCase "parameter" iface (impl (block "int bar(string x)" ["return 1;"])) (mismatch "int bar(int)" "int bar(string)") ok ++
  conformCase "wider_parameter" iface (impl (block "int bar(long x)" ["return 1;"])) (mismatch "int bar(int)" "int bar(long)") ok ++
  conformCase "count" iface (impl (block "int bar(int x, int y)" [body])) (mismatch "int bar(int)" "int bar(int, int)") ok

/-! ## 呼び出し -/

/-- `reject_` の検査で使う宣言 -/
def callDecls : List String := [
  "interface Iface { int bar(int x); }", "struct Part { int n; }", "struct Alone { int n; }",
  block "impl Part for Iface" [block "private int hidden(int x)" ["return x * 2;"], block "int extra()" ["return self.hidden(self.n);"], block "int bar(int x)" ["return self.n + x;"]]]

/-- 本体の文だけを変える検査 -/
def callReject (name : String) (stmts : List String) (diags : List String) : ExecCase :=
  { name := "reject_" ++ name, decls := callDecls, body := ["Part s = Part{n: 3};", "Part t = Part{n: 4};", "Iface f = s;", "Iface g = t;", "Iface* p = &s;"] ++ stmts, expect := []
    ending := .reject (["error: "] ++ if diags.isEmpty then [" --> "] else diags) }

def compared (op : String) : List String := [s!"Cannot compare values of interface type 'Iface' with '{op}': interface values have no built-in equality or ordering (compare values obtained through the interface's methods instead)"]
def reached (ty op : String) : List String := [s!"Cannot compare values of type '{ty}' with '{op}': the comparison reaches a value of interface type 'Iface', which has no built-in equality"]

def callRejects : List ExecCase := [
  -- 文書は、次の9つの診断の文面を定めている
  callReject "equal" ["bool r = f == g;"] (compared "=="), callReject "not_equal" ["bool r = f != g;"] (compared "!="), callReject "less" ["bool r = f < g;"] (compared "<"), callReject "greater_equal" ["bool r = f >= g;"] (compared ">="),
  callReject "equal_array" ["Iface[2] a = [s, t];", "Iface[2] b = [s, t];", "bool r = a == b;"] (reached "Iface[2]" "=="),
  callReject "equal_slice" ["Iface[] a;", "a.push(s);", "Iface[] b;", "b.push(s);", "bool r = a == b;"] (reached "Iface[]" "=="),
  callReject "equal_option" ["Option<Iface> a = Option::Some(f);", "Option<Iface> b = Option::Some(g);", "bool r = a == b;"] (reached "Option<Iface>" "=="),
  callReject "not_equal_option" ["Option<Iface> a = Option::Some(f);", "Option<Iface> b = Option::Some(g);", "bool r = a != b;"] (reached "Option<Iface>" "!="),
  { callReject "equal_generic" ["bool r = same_value(f, g);"] ["Cannot use 'Iface' as type parameter 'T' of 'same_value': "] with decls := callDecls ++ ["<T> bool same_value(T x, T y) { return x == y; }"] },
  -- 文書は、次の書き方の診断の文面を定めていない
  callReject "private" ["int r = s.hidden(1);"] [], callReject "private_through" ["int r = f.hidden(1);"] [], callReject "private_pointer" ["int r = p->hidden(1);"] [],
  callReject "not_declared" ["int r = f.extra();"] [], callReject "not_declared_pointer" ["int r = p->extra();"] [], callReject "field" ["int r = f.n;"] [],
  callReject "not_implemented" ["Alone o = Alone{n: 5};", "Iface r = o;"] [], callReject "not_implemented_pointer" ["Alone o = Alone{n: 5};", "Iface* r = &o;"] []]

/-- `callReject` と同じ宣言で、受理される書き方 -/
def callAccept : ExecCase :=
  { name := "accept_calls", decls := callDecls
    body := ["Part s = Part{n: 3};", "Part t = Part{n: 4};", "Iface f = s;", "Iface g = t;", "Iface* p = &s;", say "{f.bar(1) == g.bar(0)} {f.bar(1) < g.bar(1)} {f.bar(1) != p->bar(1)}", say "{s.extra()} {f.bar(5)} {p->bar(6)}",
      "Option<Iface> a = Option::Some(f);", "Option<Iface> b = Option::None;", say "{a == Option::None} {b == Option::None}"]
    expect := lines ["true true false", "6 8 9", "false true"] }

/-! ## 文書の例 -/

/-- チュートリアルの `Circle` と `Square` -/
def circleDecls : List String := [
  "interface Drawable { void draw(); }", "interface Printable { void print(); }", "struct Circle { int radius; }", "struct Square { int side; }",
  block "impl Circle for Drawable" [block "void draw()" [say "Drawing circle with radius {self.radius}"]], block "impl Square for Drawable" [block "void draw()" [say "Drawing square with side {self.side}"]],
  block "impl Circle for Printable" [block "void print()" [say "Circle(radius={self.radius})"]]]

def exampleCases : List ExecCase := [
  { name := "example_methods", decls := circleDecls, body := ["Circle c;", "c.radius = 10;", "c.draw();", "Square s;", "s.side = 5;", "s.draw();", "c.print();"]
    expect := lines ["Drawing circle with radius 10", "Drawing square with side 5", "Circle(radius=10)"] },
  { name := "example_dynamic", decls := circleDecls
    body := ["Circle c;", "c.radius = 10;", "Square s;", "s.side = 5;", "Drawable[2] ds = [c, s];", "for (d in ds) { d.draw(); }", "Printable p = c;", "p.print();"]
    expect := lines ["Drawing circle with radius 10", "Drawing square with side 5", "Circle(radius=10)"] },
  { name := "example_private"
    decls := ["interface Calculator { int calculate(int x); }", "struct MyCalc { int base; }",
      block "impl MyCalc for Calculator" [block "private int helper(int n)" ["return n * 2;"], block "int calculate(int x)" ["return self.helper(x) + self.base;"]]]
    body := ["MyCalc c;", "c.base = 10;", "int result = c.calculate(5);", say "{result}", "Calculator v = c;", say "{v.calculate(6)}"], expect := lines ["20", "22"] },
  { name := "example_compare"
    decls := ["interface Counter { void inc(); int get(); }", "struct Tally { int n; }", block "impl Tally for Counter" [block "void inc()" ["self.n = self.n + 1;"], block "int get()" ["return self.n;"]]]
    body := ["Tally t = Tally{n: 3};", "Counter a = t;", "Counter b = t;", "if (a.get() == b.get()) { println(\"same count\"); }", "a.inc();", "if (a.get() != b.get()) { println(\"different count\"); }"]
    expect := lines ["same count", "different count"] } ]

/-! ## 宣言の並び -/

/-- 構造体、インターフェース、実装、インターフェースの仮引数を持つ関数の宣言を、`order` の並びで書く検査 -/
def orderCase (name : String) (order : List Nat) : ExecCase :=
  let parts := ["struct Dog { int age; }", "interface Aged { int years(); }", block "impl Dog for Aged" [block "int years()" ["return self.age * 7;"]], "int years_of(Aged a) { return a.years(); }"]
  { name := "order_" ++ name, decls := order.map fun i => parts.getD i "", body := ["Dog d = Dog{age: 3};", "Aged a = d;", say "{d.years()} {a.years()} {years_of(d)}"], expect := lines ["21 21 21"] }

/-- 文書は、宣言の並びを限っていないので、関数や構造体と同じく、後で宣言してもよい規則にする -/
def orderCases : List ExecCase := [orderCase "function_first" [3, 1, 2, 0], orderCase "impl_first" [0, 2, 1, 3]]

end CmVerify.Items.Cm.Call06
