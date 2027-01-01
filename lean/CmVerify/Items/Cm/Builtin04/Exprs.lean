import CmVerify.Items.Cm.Builtin04.Script

/-!
# CM-BUILTIN-04 の、プレースホルダに書く式

- `expr_`: プレースホルダに書ける式の形を、`println` の引数と、変数の初期化子のリテラルに埋め込む
- `once_`: 埋め込んだ式の副作用が、評価する回数だけ起きる（評価の順序は文書に無いので、順序で変わる値は使わない）
- `many_`: 1つのリテラルに書くプレースホルダの個数と、大きい幅と精度、長い値
- `pointer_`: ポインタの表記（「16進表示」の、数字の並びだけを確かめる）

- `name_`: 書式の指定と同じ文字の名前など、変数の名前の形
- `mark_`: 区切りに使う文字（`:`、`}` など）の、文字リテラルを含む式

数字、`[`、引用符で始まる式だけのリテラルは、`Places.lean` で別に確かめる。
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 式が使う宣言 -/
def exprDecls : List String := [
  "struct Spot { int x; int y; }", "struct Path { Spot a; Spot b; }", "struct Bag { int[] items; string name; }", "enum Hue { RED, GREEN = 5, BLUE }", "typedef Either = int | string;",
  "interface Shown { string brief(); }", "impl Spot for Shown {\n    string brief() { return \"<{self.x},{self.y}|{self.sum()}>\"; }\n}", "impl int for Shown {\n    string brief() { return \"int {self} {self:4} {self + 1}\"; }\n}", "impl double for Shown {\n    string brief() { return \"double {self} {self:.2}\"; }\n}",
  "impl Spot {\n    int sum() { return self.x + self.y; }\n    int scaled(int k) { return (self.x + self.y) * k; }\n    static Spot made(int v) { return Spot{x: v, y: v}; }\n}",
  "const int LIMIT = 77;", "int total = 31;", "namespace shop {\n    const int RATE = 12;\n    int price(int v) { return v * 100; }\n}",
  "int twice(int v) { return v * 2; }", "int add3(int a, int b, int c) { return a + b + c; }", "bool large(int v) { return v > 8; }", "string glue(string a, string b) { return a + b; }",
  "Spot flip(Spot p) { return Spot{x: p.y, y: p.x}; }", "<T> T keep(T v) { return v; }" ]

/-- 式が使う変数（名前と、宣言の文） -/
def exprVars : List (String × List String) := [
  ("n", ["int n = 4;"]), ("m", ["int m = -3;"]), ("far", ["long far = 5000000000;"]), ("ok", ["bool ok = true;"]), ("d", ["double d = 2.5;"]), ("s", ["string s = \"ab\";"]), ("t", ["string t = \"cd\";"]), ("c", ["char c = 'x';"]),
  ("xs", ["int[3] xs = [7, 8, 9];"]), ("ys", ["int[] ys = [1, 2, 3, 4];"]), ("words", ["string[] words = [\"p\", \"qr\"];"]), ("grid", ["int[3][2] grid = [[1, 2, 3], [4, 5, 6]];"]),
  ("p", ["Spot p = Spot{x: 3, y: -4};"]), ("path", ["Path path = Path{a: Spot{x: 1, y: 2}, b: Spot{x: 5, y: 6}};"]), ("ends", ["Spot[2] ends = [Spot{x: 10, y: 20}, Spot{x: 30, y: 40}];"]), ("bag", ["Bag bag = Bag{items: [21, 22, 23], name: \"sack\"};"]),
  ("r", ["int target = 11;", "int* r = &target;"]), ("q", ["Spot home = Spot{x: 13, y: 14};", "Spot* q = &home;"]), ("o", ["Option<int> o = Option::Some(5);"]), ("hue", ["Hue hue = Hue::BLUE;"]), ("e", ["Either e = 9 as Either;"]) ]

/-- プレースホルダに書く式 -/
structure Expr where
  tag : String
  text : String
  /-- 使う変数 -/
  uses : List String
  value : String
  spec : Format.Spec := {}
  deriving Inhabited

private def int32 (s : Format.Spec) (v : Int) : String := Format.int s 32 v

def exprs : List Expr := [
  -- 変数と、値の取り出し
  ⟨"var", "n", ["n"], "4", {}⟩, ⟨"field", "p.x", ["p"], "3", {}⟩, ⟨"field_two", "path.b.y", ["path"], "6", {}⟩, ⟨"arrow", "q->y", ["q"], "14", {}⟩, ⟨"deref", "*r", ["r"], "11", {}⟩, ⟨"deref_field", "(*q).x", ["q"], "13", {}⟩,
  ⟨"index", "xs[1]", ["xs"], "8", {}⟩, ⟨"index_computed", "xs[n - 2]", ["xs", "n"], "9", {}⟩, ⟨"index_slice", "ys[2]", ["ys"], "3", {}⟩, ⟨"index_text", "words[1]", ["words"], "qr", {}⟩, ⟨"index_two", "grid[1][0]", ["grid"], "4", {}⟩,
  ⟨"index_field", "ends[1].x", ["ends"], "30", {}⟩, ⟨"field_index", "bag.items[2]", ["bag"], "23", {}⟩, ⟨"field_text", "bag.name", ["bag"], "sack", {}⟩, ⟨"const", "LIMIT", [], "77", {}⟩, ⟨"global", "total", [], "31", {}⟩, ⟨"namespace", "shop::RATE", [], "12", {}⟩,
  -- 演算子
  ⟨"add", "n + 1", ["n"], "5", {}⟩, ⟨"chain", "n * 2 + m", ["n", "m"], "5", {}⟩, ⟨"sub", "n - m", ["n", "m"], "7", {}⟩, ⟨"div", "n / 3", ["n"], "1", {}⟩, ⟨"rem", "n % 3", ["n"], "1", {}⟩, ⟨"minus", "-n", ["n"], "-4", {}⟩, ⟨"group", "(n + 1) * 2", ["n"], "10", {}⟩,
  ⟨"shift", "n << 2", ["n"], "16", {}⟩, ⟨"bits", "n & 6 | 1", ["n"], "5", {}⟩, ⟨"xor", "n ^ 5", ["n"], "1", {}⟩, ⟨"invert", "~n", ["n"], "-5", {}⟩, ⟨"greater", "n > m", ["n", "m"], "true", {}⟩, ⟨"equal", "n == 5", ["n"], "false", {}⟩, ⟨"unequal", "n != 5", ["n"], "true", {}⟩,
  ⟨"at_most", "n <= 3", ["n"], "false", {}⟩, ⟨"both", "ok && n > 5", ["ok", "n"], "false", {}⟩, ⟨"either", "n > 5 || ok", ["ok", "n"], "true", {}⟩, ⟨"not", "!ok", ["ok"], "false", {}⟩, ⟨"same_text", "s == t", ["s", "t"], "false", {}⟩, ⟨"concat", "s + t", ["s", "t"], "abcd", {}⟩,
  ⟨"ternary", "ok ? n : m", ["ok", "n", "m"], "4", {}⟩, ⟨"ternary_text", "n > 5 ? s : t", ["s", "t", "n"], "cd", {}⟩, ⟨"long", "far + 1", ["far"], "5000000001", {}⟩, ⟨"double", "d / 4.0", ["d"], "0.625", {}⟩, ⟨"cast", "n as double / 8.0", ["n"], "0.5", {}⟩, ⟨"cast_int", "d as int", ["d"], "2", {}⟩,
  ⟨"plain_less", "n<m", ["n", "m"], "false", {}⟩, ⟨"shift_right", "total >> 2", [], "7", {}⟩, ⟨"ternary_literal", "xs.len() > 2 ? \\\"many\\\" : \\\"few\\\"", ["xs"], "many", {}⟩, ⟨"ternary_nested", "n > 5 ? 1 : m > 0 ? 2 : 3", ["n", "m"], "3", {}⟩, ⟨"address", "*&n", ["n"], "4", {}⟩, ⟨"address_group", "(*&n)", ["n"], "4", {}⟩, ⟨"address_second", "m + *&n", ["n", "m"], "1", {}⟩, ⟨"address_equal", "&target == r", ["r"], "true", {}⟩, ⟨"cast_char", "(n + 65) as char", ["n"], "E", {}⟩,
  ⟨"slice_text", "s[0:1]", ["s"], "a", {}⟩, ⟨"slice_text_open", "s[1:]", ["s"], "b", {}⟩, ⟨"slice_text_ternary", "ok ? s[0:1] : t[1:2]", ["ok", "s", "t"], "a", {}⟩, ⟨"index_char", "s[1]", ["s"], "b", {}⟩, ⟨"equal_literal", "s == \\\"ab\\\"", ["s"], "true", {}⟩, ⟨"equal_char", "c == 'x'", ["c"], "true", {}⟩, ⟨"ternary_char", "ok ? '+' : '-'", ["ok"], "+", {}⟩,
  ⟨"cast_enum", "Hue::BLUE as int", [], "6", {}⟩, ⟨"is", "e is int", ["e"], "true", {}⟩, ⟨"union", "e", ["e"], "9", {}⟩,
  -- 呼び出し
  ⟨"call", "twice(n)", ["n"], "8", {}⟩, ⟨"call_three", "add3(n, 20, -1)", ["n"], "23", {}⟩, ⟨"call_nested", "twice(twice(n))", ["n"], "16", {}⟩, ⟨"call_mixed", "add3(twice(1), xs[0], p.x)", ["xs", "p"], "12", {}⟩, ⟨"call_text", "glue(s, t)", ["s", "t"], "abcd", {}⟩, ⟨"call_bool", "large(n)", ["n"], "false", {}⟩,
  ⟨"call_struct", "flip(p).x", ["p"], "-4", {}⟩, ⟨"call_space", "shop::price(n)", ["n"], "400", {}⟩, ⟨"generic", "keep(n)", ["n"], "4", {}⟩, ⟨"generic_given", "keep<string>(s)", ["s"], "ab", {}⟩, ⟨"static", "Spot::made(6).sum()", [], "12", {}⟩,
  ⟨"method", "p.sum()", ["p"], "-1", {}⟩, ⟨"method_argument", "p.scaled(n + 1)", ["p", "n"], "-5", {}⟩, ⟨"method_arrow", "q->sum()", ["q"], "27", {}⟩, ⟨"length", "s.len()", ["s"], "2", {}⟩, ⟨"length_slice", "ys.len()", ["ys"], "4", {}⟩, ⟨"length_array", "xs.len()", ["xs"], "3", {}⟩, ⟨"method_chain", "s.toUpperCase().len()", ["s"], "2", {}⟩,
  ⟨"method_text", "s.toUpperCase()", ["s"], "AB", {}⟩, ⟨"function_argument", "xs.some(large)", ["xs"], "true", {}⟩, ⟨"option", "o.unwrap_or(-1)", ["o"], "5", {}⟩,
  ⟨"call_literal", "flip(Spot{x: 1, y: 2}).x", [], "2", {}⟩, ⟨"method_replace", "s.replace(\\\"a\\\", \\\"b\\\")", ["s"], "bb", {}⟩, ⟨"lambda", "ys.map((int v) => v * 3).len()", ["ys"], "4", {}⟩, ⟨"lambda_reduce", "ys.reduce((int acc, int v) => acc + v, 0)", ["ys"], "10", {}⟩, ⟨"interface_method", "p.brief()", ["p"], "<3,-4|-1>", {}⟩,
  ⟨"self_int", "n.brief()", ["n"], "int 4    4 5", {}⟩, ⟨"self_double", "d.brief()", ["d"], "double 2.5 2.50", {}⟩,
  -- リテラル
  ⟨"literal_int", "42", [], "42", {}⟩, ⟨"literal_hex", "0x1F", [], "31", {}⟩, ⟨"literal_double", "2.5", [], "2.5", {}⟩, ⟨"literal_bool", "true", [], "true", {}⟩, ⟨"literal_char", "'A'", [], "A", {}⟩, ⟨"literal_text", "\\\"abc\\\"", [], "abc", {}⟩, ⟨"literal_negative", "-5", [], "-5", {}⟩,
  ⟨"literal_first", "2 * n", ["n"], "8", {}⟩, ⟨"literal_array", "[1, 2, 3].len()", [], "3", {}⟩, ⟨"literal_struct", "Spot{x: 1, y: 2}.y", [], "2", {}⟩, ⟨"fold_int", "2 + 3 * 4", [], "14", {}⟩, ⟨"fold_double", "7.0 / 2.0", [], "3.5", {}⟩, ⟨"fold_const", "LIMIT * 2 + 1", [], "155", {}⟩, ⟨"fold_bool", "true && 2 > 1", [], "true", {}⟩, ⟨"fold_text", "\\\"a\\\" + \\\"b\\\"", [], "ab", {}⟩, ⟨"text_argument", "glue(\\\"<\\\", s)", ["s"], "<ab", {}⟩, ⟨"text_marks", "glue(s, \\\"}{:?()\\\")", ["s"], "ab}{:?()", {}⟩, ⟨"text_ternary", "ok ? \\\"a:b\\\" : \\\"c?\\\"", ["ok"], "a:b", {}⟩, ⟨"text_nested", "glue(\\\"<{n}>\\\", s)", ["n", "s"], "<4>ab", {}⟩,
  ⟨"literal_array_index", "[10, 20, 30][1]", [], "20", {}⟩, ⟨"literal_text_index", "\\\"abc\\\"[1]", [], "b", {}⟩, ⟨"literal_text_length", "\\\"abc\\\".len()", [], "3", {}⟩,
  -- 書式の指定を付けた式
  ⟨"spec_add", "n + 1", ["n"], int32 { width := 4 } 5, { width := 4 }⟩, ⟨"spec_index", "xs[1]", ["xs"], int32 { width := 3, zero := true } 8, { width := 3, zero := true }⟩, ⟨"spec_field", "p.y", ["p"], int32 { width := 5, align := some (' ', .left) } (-4), { width := 5, align := some (' ', .left) }⟩,
  ⟨"spec_call", "twice(total)", [], int32 { kind := some .hex } 62, { kind := some .hex }⟩, ⟨"spec_double", "d * 2.0", ["d"], "5.000", { prec := some 3 }⟩, ⟨"spec_group", "(ok ? n : m)", ["ok", "n", "m"], int32 { width := 7, align := some ('*', .center) } 4, { width := 7, align := some ('*', .center) }⟩,
  ⟨"spec_enum", "Hue::GREEN as int", [], int32 { width := 4 } 5, { width := 4 }⟩, ⟨"spec_concat", "s + t", ["s", "t"], "abcd  ", { width := 6, align := some (' ', .left) }⟩, ⟨"spec_space", "shop::RATE", [], int32 { width := 6, zero := true } 12, { width := 6, zero := true }⟩,
  ⟨"spec_deref", "*r", ["r"], "   11", { width := 5 }⟩, ⟨"spec_arrow", "q->y", ["q"], "00014", { width := 5, zero := true }⟩, ⟨"spec_minus", "-n", ["n"], "-0004", { width := 5, zero := true }⟩, ⟨"spec_length", "s.len()", ["s"], "  2", { width := 3 }⟩, ⟨"spec_method", "p.scaled(5)", ["p"], "   -5", { width := 5 }⟩, ⟨"spec_text_marks", "glue(s, \\\":}\\\")", ["s"], "ab:} ", { width := 5, align := some (' ', .left) }⟩,
  ⟨"spec_slice", "s[0:1]", ["s"], "    a", { width := 5, align := some (' ', .right) }⟩, ⟨"spec_struct", "Spot{x: 1, y: 2}.y", [], "  2", { width := 3 }⟩, ⟨"spec_ternary", "ok ? n : m", ["ok", "n", "m"], "   4", { width := 4 }⟩, ⟨"spec_literal", "255", [], "ff", { kind := some .hex }⟩, ⟨"spec_text", "\\\"ab\\\"", [], "**ab", { width := 4, align := some ('*', .right) }⟩ ]

/-- 書式の指定と同じ文字の名前など、変数の名前の形（名前、値、指定） -/
def nameCases : List ExecCase := [
  written "name_letters" [] ["int x = 26;", "int X = 27;", "int b = 5;", "int o = 8;", "double e = 1.5;", "int c = 65;", "println(\"{x} {x:x} {X} {X:X} {b} {b:b} {o} {o:o} {e} {e:e} {c} {c:c}\");"] ["26 1a 27 1B 5 101 8 10 1.5 1.500000e+00 65 A"],
  written "name_shapes" [] ["int v1 = 1;", "int v_2 = 2;", "int _v = 3;", "int camelCase = 4;", "int long_name_with_many_words_in_it = 5;", "println(\"{v1}{v_2}{_v}{camelCase}{long_name_with_many_words_in_it} {v1:3}{_v:03}\");"] ["12345   1003"] ]

/-- 区切りに使う文字の、文字リテラルを含む式 -/
def markCases : List ExecCase :=
  [("colon", "c == ':'", "false"), ("close", "c == '}'", "false"), ("open", "c == '{'", "false"), ("quote", "c == '\\\"'", "false"), ("question_spec", "c == '?' ? 1 : 2:4", "   2"), ("bracket_spec", "c == '(' ? 1 : 2:4", "   2"),
   ("question", "c == '?' ? 1 : 2", "2"), ("bracket", "c == ')' ? 1 : 2", "2"), ("colon_group", "(c == ':')", "false"), ("question_group_spec", "(c == '?' ? 1 : 2):4", "   2")].map fun (tag, e, v) =>
    written s!"mark_{tag}" [] ["char c = 'x';", "println(\"<{" ++ e ++ "}>\");"] ["<" ++ v ++ ">"]

/-- 数字、`[`、引用符で始まる式か -/
def Expr.leadsLiteral (e : Expr) : Bool := match e.text.toList.head? with
  | some c => c.isDigit || ['[', '\'', '\\'].contains c
  | none => false

/-- 名前の並びの、変数の宣言の文 -/
def scope (names : List String) : List String := exprVars.flatMap fun (n, ls) => if names.contains n then ls else []

#guard exprs.all fun e => e.uses.all fun u => exprVars.any (·.1 == u)

def Expr.cases (e : Expr) : List ExecCase :=
  let h := hole e.text e.spec
  -- 数字、`[`、引用符で始まる式は、同じリテラルに、変数のプレースホルダを足す
  let (uses, src, value) := if e.leadsLiteral then (dedup (e.uses ++ ["n"]), "{n} " ++ h, "4 " ++ e.value) else (e.uses, "<" ++ h ++ ">", "<" ++ e.value ++ ">")
  [ written s!"expr_{e.tag}" exprDecls (scope e.uses ++ ["println(\"" ++ h ++ "|" ++ h ++ "\");"]) [e.value ++ "|" ++ e.value],
    written s!"expr_init_{e.tag}" (showDecl :: exprDecls) (scope uses ++ ["string made = \"" ++ src ++ "\";", "show(made);"]) (shown value) ]

/-! ## 評価の回数 -/

def tickDecls : List String := [showDecl, "int calls = 0;", "int tick(int v) {\n    calls = calls + 1;\n    return v;\n}", "bool bump() {\n    calls = calls + 1;\n    return true;\n}", "struct Meter { int hits; }", "impl Meter {\n    int hit(int v) {\n        self.hits = self.hits + 1;\n        return v;\n    }\n}"]

def onceCases : List ExecCase := [
  written "once_print" tickDecls ["calls = 0;", "println(\"<{tick(5)}>\");", "println(calls);"] ["<5>", "1"],
  written "once_init" tickDecls ["calls = 0;", "string s = \"<{tick(5)}>\";", "println(calls);", "show(s);", "show(s);", "println(calls);"] (["1"] ++ shown "<5>" ++ shown "<5>" ++ ["1"]),
  written "once_spec" tickDecls ["calls = 0;", "println(\"<{tick(5):04}>\");", "println(calls);"] ["<0005>", "1"],
  written "once_three" tickDecls ["calls = 0;", "println(\"{tick(5)} {tick(6)} {tick(7)}\");", "println(calls);"] ["5 6 7", "3"],
  written "once_nested" tickDecls ["calls = 0;", "println(\"{tick(tick(tick(8)))}\");", "println(calls);"] ["8", "3"],
  written "once_loop" tickDecls ["calls = 0;", "for (int i = 0; i < 4; i++) {", "    println(\"{tick(i)}\");", "}", "println(calls);"] ["0", "1", "2", "3", "4"],
  written "once_branch" tickDecls ["calls = 0;", "bool left = false;", "string s = left ? \"a{tick(1)}\" : \"b{tick(2)}\";", "show(s);", "println(calls);"] (shown "b2" ++ ["1"]),
  written "once_short" tickDecls ["calls = 0;", "bool ok = true;", "println(\"{ok || bump()} {!ok && bump()} {ok && bump()}\");", "println(calls);"] ["true false true", "1"],
  written "once_ternary" tickDecls ["calls = 0;", "bool ok = true;", "println(\"{ok ? tick(3) : tick(4)}\");", "println(calls);"] ["3", "1"],
  written "once_increment" tickDecls ["int n = 4;", "println(\"{n++}\");", "println(\"{++n}\");", "string s = \"{n--}\";", "show(s);", "println(n);"] (["4", "6"] ++ shown "6" ++ ["5"]),
  written "once_recursive" (tickDecls ++ ["string nest(int n) {\n    calls = calls + 1;\n    return n == 0 ? \".\" : \"({n}{nest(n - 1)})\";\n}"]) ["calls = 0;", "println(\"{nest(3)}\");", "println(calls);"] ["(3(2(1.)))", "4"],
  written "once_method" tickDecls ["Meter meter = Meter{hits: 0};", "println(\"{meter.hit(9)} {meter.hit(9)}\");", "println(meter.hits);"] ["9 9", "2"],
  written "once_unused" tickDecls ["calls = 0;", "string s = \"{tick(5)}\";", "s = \"-\";", "show(s);", "println(calls);"] (shown "-" ++ ["1"]) ]

/-! ## 個数と、大きい値 -/

def manyCases : List ExecCase :=
  let twelve := "{a}{b}{c}{d}{e}{f}{a} {b} {c} {d} {e} {f}"
  let row := ["int a = 1;", "long b = -20;", "double c = 0.5;", "bool d = true;", "string e = \"xy\";", "char f = 'z';"]
  let long := String.join (List.replicate 1000 "aé😀")
  [ written "many_none" [showDecl] ["string s = \"plain text\";", "show(s);", "println(\"plain text\");", "string none = \"\";", "show(none);"] (shown "plain text" ++ ["plain text"] ++ shown ""),
    written "many_types" [showDecl] (row ++ [s!"println(\"{twelve}\");", s!"string s = \"{twelve}\";", "show(s);"]) (let v := "1-200.5truexyz1 -20 0.5 true xy z"; v :: shown v),
    written "many_same" [showDecl] ["int n = 7;", "string s = \"{n}{n}{n}{n}{n} {n:3}{n:03}{n:x}{n}\";", "show(s);"] (shown "77777   700777"),
    written "many_forty" [showDecl] ["int n = 5;", "string s = \"" ++ String.join (List.replicate 40 "{n}-") ++ "\";", "show(s);"] (shown (String.join (List.replicate 40 "5-"))),
    written "many_width" [showDecl] ["int n = -42;", "string s = \"[{n:300}]\";", "show(s);", "string z = \"[{n:0300}]\";", "show(z);"] (shown ("[" ++ Format.int { width := 300 } 32 (-42) ++ "]") ++ shown ("[" ++ Format.int { width := 300, zero := true } 32 (-42) ++ "]")),
    written "many_digits" [showDecl] ["double third = 1.0 / 3.0;", "string s = \"[{third:.100}]\";", "show(s);", "println(\"[{third:.60e}]\");"]
      (let bits := Spec.Float.div Float.binary64 (Spec.Float.ofRat Float.binary64 1 1 false) (Spec.Float.ofRat Float.binary64 3 1 false)
       shown ("[" ++ (Format.float { prec := some 100 } Float.binary64 bits).getD "?" ++ "]") ++ ["[" ++ (Format.float { prec := some 60, kind := some .scientific } Float.binary64 bits).getD "?" ++ "]"]),
    written "many_text" [showDecl] ["string base = \"aé😀\";", "string s = \"<{base.repeat(1000)}>\";", "println(s.len());", "println(s == \"<\" + base.repeat(1000) + \">\");", "string w = \"{base:*>1003}\";", "println(w.len());", "println(w.endsWith(\"*aé😀\"));"]
      [toString (Text.len long + 2), "true", "1003", "true"] ]

/-! ## ポインタ -/

def pointerDecls : List String := ["bool digits(string s) {\n    for (int i = 0; i < s.byte_len(); i++) {\n        int b = s.byte_at(i);\n        bool digit = b >= 48 && b <= 57 || b >= 97 && b <= 102 || b >= 65 && b <= 70;\n        if (!digit && !(i == 1 && b == 120)) {\n            return false;\n        }\n    }\n    return s.byte_len() > 0;\n}"]

def pointerCases : List ExecCase := [
  written "pointer_digits" pointerDecls ["int v = 5;", "int* p = &v;", "string s = \"{p}\";", "println(digits(s));"] ["true"],
  written "pointer_same" pointerDecls ["int v = 5;", "int w = 5;", "int* p = &v;", "int* q = &v;", "int* o = &w;", "string a = \"{p}\";", "string b = \"{q}\";", "string c = \"{o}\";", "println(a == b);", "println(a == c);"] ["true", "false"] ]

def exprBatches : List Batch := [{ name := "expr", cases := exprs.flatMap (·.cases) ++ nameCases ++ markCases }, { name := "once", cases := onceCases }, { name := "many", cases := manyCases ++ pointerCases }]

end CmVerify.Items.Cm.Builtin04
