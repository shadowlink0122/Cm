import CmVerify.Item

/-! # CM-DIAG-01 の宣言していない名前の検査で、式を書く場所 -/

namespace CmVerify.Items.Cm.Diag01Undefined

/-- 宣言していない名前を使う、整数の式 -/
def wrongs : List (String × String) := [
  ("variable", "nope"), ("function", "nope()"), ("function_argument", "one_more(nope)"), ("field", "g_pin.nope"), ("method", "g_pin.nope()"), ("static_method", "Pin::nope()"),
  ("variant", "(Hue::Nope as int)"), ("type", "Nope::zero()"), ("variant_type", "(Nope::Red as int)"), ("space", "nope::one()")]

/-- 式 `#E` を書く場所。`#N` は検査ごとに違う名前の部分 -/
structure Place where
  name : String
  decls : List String := []
  body : List String := []
  /-- 正しい形（`#E` が `1` になる）が、終わりの行の前と後に出力する行 -/
  out : List String := []
  after : List String := []

def places : List Place :=
  let tool := "struct Tool_#N { int k; }"
  [ { name := "local", body := ["int r = #E;"] },
    { name := "auto", body := ["auto r = #E;"] },
    { name := "const", body := ["const int r = #E;"] },
    { name := "static", body := ["static int r = #E;"] },
    { name := "global", decls := ["int g_#N = #E;"] },
    { name := "global_const", decls := ["const int G_#N = #E;"] },
    { name := "assign", body := ["int r = 0;", "r = #E;"] },
    { name := "add_assign", body := ["int r = 0;", "r += #E;"] },
    { name := "field_assign", body := ["Pin p = Pin{n: 1};", "p.n = #E;"] },
    { name := "element_assign", body := ["int[2] a = [1, 2];", "a[0] = #E;"] },
    { name := "index", body := ["int[2] a = [1, 2];", "int r = a[#E - #E];"] },
    { name := "index_assign", body := ["int[2] a = [1, 2];", "a[#E - #E] = 5;"] },
    { name := "slice_bound", body := ["int[] a = [1, 2];", "int[] b = a[0:#E];"] },
    { name := "argument", body := ["int r = one_more(#E);"] },
    { name := "second_argument", body := ["int r = sum(1, #E);"] },
    { name := "method_argument", body := ["int r = g_pin.add(#E);"] },
    { name := "static_argument", body := ["int r = Pin::keep(#E);"] },
    { name := "constructor_argument", decls := [tool, "impl Tool_#N { self(int k) { self.k = k; } }"], body := ["Tool_#N t(#E);"] },
    { name := "pointer_argument", body := ["int*(int) f = one_more;", "int r = f(#E);"] },
    { name := "generic_argument", body := ["int r = same(#E);"] },
    { name := "default", decls := ["int fn_#N(int k = #E) { return k; }"], body := ["int r = fn_#N();"] },
    { name := "default_unused", decls := ["int fn_#N(int k = #E) { return k; }"] },
    { name := "method_default", decls := [tool, "impl Tool_#N { int get(int k = #E) { return k; } }"], body := ["Tool_#N t;", "int r = t.get();"] },
    { name := "static_default", decls := [tool, "impl Tool_#N { static int get(int k = #E) { return k; } }"], body := ["int r = Tool_#N::get(2);"] },
    { name := "constructor_default", decls := [tool, "impl Tool_#N { self(int k = #E) { self.k = k; } }"], body := ["Tool_#N t(2);"] },
    { name := "return", decls := ["int fn_#N() { return #E; }"], body := ["int r = fn_#N();"] },
    { name := "return_unused", decls := ["int fn_#N() { return #E; }"] },
    { name := "method_body", decls := [tool, "impl Tool_#N { int get() { return #E; } }"] },
    { name := "static_body", decls := [tool, "impl Tool_#N { static int get() { return #E; } }"] },
    { name := "private_body", decls := [tool, "impl Tool_#N { private int get() { return #E; } }"] },
    { name := "constructor_body", decls := [tool, "impl Tool_#N { self() { self.k = #E; } }"] },
    { name := "destructor_body", decls := [tool, "impl Tool_#N { ~self() { self.k = #E; } }"] },
    { name := "operator_body", decls := [tool, "impl Tool_#N for Add { operator Tool_#N +(Tool_#N o) { return Tool_#N{k: #E}; } }"] },
    { name := "interface_body", decls := ["interface Face_#N { int id(); }", tool, "impl Tool_#N for Face_#N { int id() { return #E; } }"] },
    { name := "generic_body", decls := ["<T> int fn_#N(T a) { return #E; }"], body := ["int r = fn_#N(1);"] },
    { name := "generic_body_unused", decls := ["<T> int fn_#N(T a) { return #E; }"] },
    { name := "generic_method_body", decls := ["struct Jar_#N<T> { T v; }", "impl<T> Jar_#N<T> { int get() { return #E; } }"] },
    { name := "if", body := ["if (#E == 1) { println(\"a\"); }"], out := ["a"] },
    { name := "else_if", body := ["if (g_pin.n == 9) { println(\"a\"); } else if (#E == 9) { println(\"b\"); }"] },
    { name := "dead_branch", body := ["if (false) { int r = #E; }"] },
    { name := "while", body := ["while (#E == 9) { println(\"a\"); }"] },
    { name := "for_init", body := ["for (int i = #E; i < 0; i++) { println(\"a\"); }"] },
    { name := "for_condition", body := ["for (int i = 9; i < #E; i++) { println(\"a\"); }"] },
    { name := "for_step", body := ["for (int i = 0; i < 1; i += #E) { }"] },
    { name := "for_body", body := ["for (int i = 0; i < 1; i++) { int r = #E; }"] },
    { name := "for_in", body := ["for (k in [#E]) { }"] },
    { name := "for_in_body", body := ["for (k in [1]) { int r = #E; }"] },
    { name := "switch", body := ["switch (#E) {", "case(9) { println(\"a\"); }", "else { }", "}"] },
    { name := "switch_body", body := ["switch (g_pin.n) {", "case(9) { int r = #E; }", "else { }", "}"] },
    { name := "match", body := ["match (#E) { 9 => println(\"a\"), _ => { } }"] },
    { name := "match_guard", body := ["match (g_pin.n) { k if k == #E + 9 => println(\"a\"), _ => { } }"] },
    { name := "match_arm", body := ["int r = match (g_pin.n) { 9 => #E, _ => 0 };"] },
    { name := "match_arm_block", body := ["match (g_pin.n) { 9 => { int r = #E; }, _ => { } }"] },
    { name := "ternary_condition", body := ["int r = #E == 1 ? 1 : 2;"] },
    { name := "ternary_then", body := ["int r = g_pin.n == 9 ? #E : 2;"] },
    { name := "ternary_else", body := ["int r = g_pin.n == 3 ? 1 : #E;"] },
    { name := "sum_left", body := ["int r = #E + 1;"] },
    { name := "sum_right", body := ["int r = 1 + #E;"] },
    { name := "and_right", body := ["bool r = g_pin.n == 9 && #E == 1;"] },
    { name := "or_right", body := ["bool r = g_pin.n == 3 || #E == 1;"] },
    { name := "negative", body := ["int r = -#E;"] },
    { name := "cast", body := ["long r = #E as long;"] },
    { name := "shown", body := ["println(#E);"], out := ["1"] },
    { name := "interpolation", body := ["println(\"{#E}\");"], out := ["1"] },
    { name := "interpolation_string", body := ["string s = \"a {#E} b\";"] },
    { name := "text_sum", body := ["string s = \"a\" + #E;"] },
    { name := "literal_field", body := ["Pin p = Pin{n: #E};"] },
    { name := "literal_bare", body := ["Pin p = {n: #E};"] },
    { name := "literal_element", body := ["int[2] a = [1, #E];"] },
    { name := "literal_slice", body := ["int[] a = [1, #E];"] },
    { name := "literal_nested", body := ["Pin[2] a = [Pin{n: 1}, Pin{n: #E}];"] },
    { name := "push", body := ["int[] a = [1];", "a.push(#E);"] },
    { name := "payload", body := ["Opt o = Opt::Some(#E);"] },
    { name := "option_payload", body := ["Option<int> o = Option::Some(#E);"] },
    { name := "lambda", body := ["int*(int) f = (int a) => a + #E;"] },
    { name := "lambda_block", body := ["int*(int) f = (int a) => { return a + #E; };"] },
    { name := "lambda_argument", body := ["int[] a = [1, 2];", "int[] b = a.map((int k) => k + #E);"] },
    { name := "defer", body := ["defer println(\"{#E}\");"], after := ["1"] },
    { name := "defer_block", body := ["defer { int r = #E; }"] },
    { name := "sizeof", body := ["ulong r = sizeof(#E);"] },
    { name := "typeof", body := ["typeof(#E) r = 1;"] },
    { name := "macro", decls := ["macro int K_#N = #E;"], body := ["int r = K_#N;"] },
    { name := "macro_unused", decls := ["macro int K_#N = #E;"] },
    { name := "namespace_body", decls := ["namespace space_#N { int get() { return #E; } }"] },
    { name := "statement", body := ["one_more(#E);"] } ]

end CmVerify.Items.Cm.Diag01Undefined
