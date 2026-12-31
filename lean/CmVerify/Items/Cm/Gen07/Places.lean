import CmVerify.Items.Cm.Gen07.Rows

/-!
# CM-GEN-07 の、定数マクロを使う場所の検査

`at_<場所>` で、大きさや `case` のような定数の文脈と、文と式の中のいろいろな場所に、マクロを書く。
初期化子の書き方が2通りある検査は、名前の後ろに `bare` か `made` を付ける（`Base.lean`）。
-/

namespace CmVerify.Items.Cm.Gen07

/-- 配列の大きさ -/
def sizeRows : List Row := [
  both "size_local" ["macro int N_@ = ‹5›;"] ["int[N_@] a = [1, 2, 3, 4, 5];", "println(\"{a.len()} {a[4]}\");"] ["5 5"],
  both "size_expression" ["macro int N_@ = ‹5›;"] ["int[N_@ * 2 + 1] a;", "a[10] = 7;", "println(\"{a.len()} {a[10]}\");"] ["11 7"],
  both "size_two_macros" ["macro int A_@ = ‹2›;", "macro int B_@ = ‹3›;"] ["int[A_@ + B_@] a = [1, 2, 3, 4, 5];", "println(\"{a.len()} {a[4]}\");"] ["5 5"],
  both "size_field" ["macro int N_@ = ‹5›;", "struct Row_@ { int[N_@] xs; long tail; }"] ["Row_@ h;", "h.tail = 77;", "for (int i = 0; i < N_@; i++) { h.xs[i] = i; }", "println(\"{h.xs.len()} {h.xs[4]} {h.tail}\");"] ["5 4 77"],
  both "size_parameter" ["macro int N_@ = ‹5›;", "int total_@(int[N_@] a) { int s = 0; for (int i = 0; i < N_@; i++) { s += a[i]; } return s; }"] ["int[5] a = [1, 2, 3, 4, 5];", "println(\"{total_@(a)}\");"] ["15"],
  both "size_return" ["macro int N_@ = ‹5›;", "int[N_@] made_@() { int[N_@] r = [1, 2, 3, 4, 5]; return r; }"] ["int[5] a = made_@();", "println(\"{a.len()} {a[4]}\");"] ["5 5"],
  both "size_global" ["macro int N_@ = ‹5›;", "int[N_@] g_@ = [1, 2, 3, 4, 5];"] ["println(\"{g_@.len()} {g_@[4]}\");"] ["5 5"],
  both "size_matrix" ["macro int WIDE_@ = ‹2›;", "macro int HIGH_@ = ‹3›;"] ["int[WIDE_@][HIGH_@] m = [[1, 2], [3, 4], [5, 6]];", "println(\"{m.len()} {m[2][0]} {m[2][1]}\");"] ["3 5 6"],
  both "size_double" ["macro int N_@ = ‹3›;"] ["double[N_@] a = [0.5, 1.5, 2.5];", "println(\"{a.len()} {a[2]}\");"] ["3 2.5"],
  both "size_method" ["macro int N_@ = ‹4›;", "struct Host_@ { int base; }", "impl Host_@ { int run() { int[N_@] a = [1, 2, 3, 4]; int s = self.base; for (int v in a) { s += v; } return s; } }"] ["Host_@ h = Host_@{base: 10};", "println(\"{h.run()}\");"] ["20"] ]

/-- `switch` と `match` -/
def caseRows : List Row := [
  both "case" ["macro int LOW_@ = ‹1›;", "macro int HIGH_@ = ‹9›;", "string pick_@(int x) { switch (x) { case(LOW_@) { return \"low\"; } case(HIGH_@) { return \"high\"; } else { return \"other\"; } } return \"none\"; }"]
    ["println(\"{pick_@(1)} {pick_@(5)} {pick_@(9)}\");"] ["low other high"],
  both "case_or" ["macro int LOW_@ = ‹1›;", "macro int HIGH_@ = ‹9›;", "string pick_@(int x) { switch (x) { case(LOW_@ | HIGH_@) { return \"end\"; } else { return \"other\"; } } return \"none\"; }"]
    ["println(\"{pick_@(1)} {pick_@(5)} {pick_@(9)}\");"] ["end other end"],
  both "case_range" ["macro int LOW_@ = ‹3›;", "macro int HIGH_@ = ‹6›;", "string pick_@(int x) { switch (x) { case(LOW_@...HIGH_@) { return \"in\"; } else { return \"out\"; } } return \"none\"; }"]
    ["println(\"{pick_@(2)} {pick_@(3)} {pick_@(6)} {pick_@(7)}\");"] ["out in in out"],
  both "case_char" ["macro char LETTER_@ = ‹'b'›;", "string pick_@(char c) { switch (c) { case(LETTER_@) { return \"yes\"; } else { return \"no\"; } } return \"none\"; }"] ["println(\"{pick_@('a')} {pick_@('b')}\");"] ["no yes"],
  both "switch_subject" ["macro int X_@ = ‹5›;"] ["switch (X_@) {", "    case(1) { println(\"one\"); }", "    case(5) { println(\"five\"); }", "    else { println(\"other\"); }", "}"] ["five"],
  both "match_subject" ["macro int X_@ = ‹5›;"] ["string s = match (X_@) { 1 => \"one\", 5 => \"five\", _ => \"other\", };", "println(\"{s}\");"] ["five"],
  both "match_arm" ["macro int LOW_@ = ‹1›;", "macro int HIGH_@ = ‹9›;"] ["for (int i = 0; i < 2; i++) {", "    int r = match (i) { 0 => LOW_@, _ => HIGH_@, };", "    println(\"{r}\");", "}"] ["1", "9"],
  both "match_guard" ["macro int LOW_@ = ‹3›;", "macro int HIGH_@ = ‹6›;", "int pick_@(int x) { return match (x) { n if n < LOW_@ => 1, n if n > HIGH_@ => 2, _ => 3, }; }"] ["println(\"{pick_@(2)} {pick_@(3)} {pick_@(6)} {pick_@(7)}\");"] ["1 3 3 2"],
  both "match_enum_arm" ["macro int NONE_@ = ‹-1›;", "int open_@(Option<int> o) { return match (o) { Option::Some(v) => v, Option::None => NONE_@, }; }"] ["println(\"{open_@(Option::Some(4))} {open_@(Option::None)}\");"] ["4 -1"] ]

/-- 関数とメソッドの中 -/
def functionRows : List Row := [
  both "default_argument" ["macro int STEP_@ = ‹5›;", "int next_@(int a, int b = STEP_@) { return a + b; }"] ["println(\"{next_@(1)} {next_@(1, 2)}\");"] ["6 3"],
  both "default_expression" ["macro int STEP_@ = ‹5›;", "int next_@(int a, int b = STEP_@ * 2) { return a + b; }"] ["println(\"{next_@(1)} {next_@(1, 2)}\");"] ["11 3"],
  both "method" ["macro int STEP_@ = ‹5›;", "struct Host_@ { int v; }", "impl Host_@ { int next() { return self.v + STEP_@; } void bump() { self.v += STEP_@; } static int twice() { return STEP_@ * 2; } }"]
    ["Host_@ h = Host_@{v: 1};", "h.bump();", "println(\"{h.next()} {h.v} {Host_@::twice()}\");"] ["11 6 10"],
  both "constructor" ["macro int START_@ = ‹5›;", "struct Host_@ { int v; }", "impl Host_@ { self() { self.v = START_@; } overload self(int v) { self.v = v + START_@; } }"] ["Host_@ a();", "Host_@ b(1);", "println(\"{a.v} {b.v}\");"] ["5 6"],
  both "destructor" ["macro int MARK_@ = ‹5›;", "struct Host_@ { int v; }", "impl Host_@ { self(int v) { self.v = v; } ~self() { println(\"end {self.v + MARK_@}\"); } }"] ["{ Host_@ a(1); println(\"in\"); }", "println(\"out\");"] ["in", "end 6", "out"],
  both "operator" ["macro int SCALE_@ = ‹5›;", "struct Host_@ { int v; }", "impl Host_@ for Add { operator Host_@ +(Host_@ o) { return Host_@{v: (self.v + o.v) * SCALE_@}; } }"] ["Host_@ a = Host_@{v: 1};", "Host_@ b = Host_@{v: 2};", "Host_@ c = a + b;", "println(\"{c.v}\");"] ["15"],
  both "generic" ["macro int N_@ = ‹3›;", "<T> T[] repeat_@(T v) { T[] r = []; for (int i = 0; i < N_@; i++) { r.push(v); } return r; }"] ["string[] s = repeat_@(\"a\");", "int[] n = repeat_@(4);", "println(\"{s.len()} {s[2]} {n.len()} {n[2]}\");"] ["3 a 3 4"],
  both "generic_struct" ["macro int N_@ = ‹3›;", "struct Host_@<T> { T v; }", "impl<T> Host_@<T> { int size() { return N_@ + 1; } }"] ["Host_@<double> h = Host_@<double>{v: 0.5};", "println(\"{h.size()} {h.v}\");"] ["4 0.5"],
  both "interface" ["macro int N_@ = ‹3›;", "interface Sized_@ { int size(); }", "struct Host_@ { int v; }", "impl Host_@ for Sized_@ { int size() { return self.v * N_@; } }"] ["Host_@ h = Host_@{v: 7};", "Sized_@ s = h;", "println(\"{h.size()} {s.size()}\");"] ["21 21"],
  both "lambda" ["macro int STEP_@ = ‹5›;"] ["int*(int) f = (int x) => x + STEP_@;", "int*(int) g = (int x) => { int y = x * STEP_@; return y + STEP_@; };", "println(\"{f(1)} {g(2)}\");"] ["6 15"],
  both "map" ["macro int STEP_@ = ‹5›;"] ["int[] a = [1, 2, 3];", "int[] b = a.map((int x) => x + STEP_@);", "int[] c = a.filter((int x) => x * 2 < STEP_@);", "println(\"{b[0]} {b[2]} {c.len()}\");"] ["6 8 2"],
  both "namespace" ["macro int STEP_@ = ‹5›;", "namespace area_@ { int next(int x) { return x + STEP_@; } }"] ["println(\"{area_@::next(1)}\");"] ["6"],
  both "recursion" ["macro int LAST_@ = ‹5›;", "int sum_@(int i) { if (i > LAST_@) { return 0; } return i + sum_@(i + 1); }"] ["println(\"{sum_@(1)}\");"] ["15"],
  both "function_pointer" ["macro int LEFT_@ = ‹8›;", "macro int RIGHT_@ = ‹5›;", "int sub_@(int a, int b) { return a - b; }"] ["int*(int, int) f = &sub_@;", "println(\"{f(LEFT_@, RIGHT_@)} {sub_@(RIGHT_@, LEFT_@)}\");"] ["3 -3"],
  both "many_arguments" ["macro int A_@ = ‹1›;", "macro long B_@ = ‹2›;", "macro double D_@ = 0.5;", "macro bool F_@ = ‹true›;", "macro string S_@ = \"s\";", "string all_@(int a, long b, double d, bool f, string s) { return \"{a} {b} {d} {f} {s}\"; }"] ["println(\"{all_@(A_@, B_@, D_@, F_@, S_@)}\");"] ["1 2 0.5 true s"] ]

/-- 条件、繰り返し、添字 -/
def flowRows : List Row := [
  both "if_else" ["macro int LOW_@ = ‹3›;", "macro int HIGH_@ = ‹6›;", "string pick_@(int x) { if (x < LOW_@) { return \"low\"; } else if (x < HIGH_@) { return \"mid\"; } else { return \"high\"; } }"] ["println(\"{pick_@(2)} {pick_@(3)} {pick_@(6)}\");"] ["low mid high"],
  both "if_flag" ["macro bool ON_@ = ‹true›;", "macro bool OFF_@ = ‹false›;"] ["if (ON_@) { println(\"on\"); } else { println(\"no\"); }", "if (OFF_@) { println(\"no\"); } else { println(\"off\"); }", "if (!OFF_@ && ON_@) { println(\"both\"); }"] ["on", "off", "both"],
  both "short_circuit" ["macro bool ON_@ = ‹true›;", "macro bool OFF_@ = ‹false›;", "int calls_@ = 0;", "bool called_@() { calls_@++; return true; }"] ["bool a = OFF_@ && called_@();", "bool b = ON_@ || called_@();", "bool c = ON_@ && called_@();", "println(\"{a} {b} {c} {calls_@}\");"] ["false true true 1"],
  both "while_flag" ["macro bool FOREVER_@ = ‹true›;"] ["int n = 0;", "while (FOREVER_@) { n++; if (n == 4) { break; } }", "println(\"{n}\");"] ["4"],
  both "for_bound" ["macro int N_@ = ‹4›;"] ["int s = 0;", "for (int i = 0; i < N_@; i++) { s += i; }", "println(\"{s}\");"] ["6"],
  both "for_step" ["macro int START_@ = ‹10›;", "macro int END_@ = ‹1›;", "macro int STEP_@ = ‹3›;"] ["int s = 0;", "int n = 0;", "for (int i = START_@; i > END_@; i -= STEP_@) { s += i; n++; }", "println(\"{s} {n}\");"] ["21 3"],
  both "nested_loops" ["macro int ROWS_@ = ‹3›;", "macro int COLS_@ = ‹2›;"] ["int n = 0;", "for (int i = 0; i < ROWS_@; i++) { for (int j = 0; j < COLS_@; j++) { n = n * 10 + i + j; } }", "println(\"{n}\");"] ["11223"],
  both "for_in_literal" ["macro int A_@ = ‹1›;", "macro int B_@ = ‹2›;"] ["int s = 0;", "int[3] list = [A_@, B_@, A_@ + B_@];", "for (int v in list) { s = s * 10 + v; }", "println(\"{s}\");"] ["123"],
  both "ternary" ["macro int LOW_@ = ‹3›;", "macro int HIGH_@ = ‹6›;", "int clamp_@(int x) { return x < LOW_@ ? LOW_@ : (x > HIGH_@ ? HIGH_@ : x); }"] ["println(\"{clamp_@(1)} {clamp_@(4)} {clamp_@(9)}\");"] ["3 4 6"],
  both "index" ["macro int LAST_@ = ‹2›;"] ["int[3] a = [10, 20, 30];", "int[] s = [40, 50, 60];", "println(\"{a[LAST_@]} {a[LAST_@ - 1]} {s[LAST_@]}\");"] ["30 20 60"],
  both "index_write" ["macro int LAST_@ = ‹2›;"] ["int[3] a = [10, 20, 30];", "int[] s = [40, 50, 60];", "a[LAST_@] = 7;", "s[LAST_@ - 1] = 8;", "println(\"{a[1]} {a[2]} {s[1]} {s[2]}\");"] ["20 7 8 60"],
  both "range" ["macro int LOW_@ = ‹1›;", "macro int HIGH_@ = ‹3›;"] ["int[5] a = [10, 20, 30, 40, 50];", "int[] s = a[LOW_@:HIGH_@];", "println(\"{s.len()} {s[0]} {s[1]}\");"] ["2 20 30"],
  both "pointer_step" ["macro int STEP_@ = ‹2›;"] ["int[4] a = [10, 20, 30, 40];", "int* p = &a[0];", "println(\"{*(p + STEP_@)}\");"] ["30"],
  both "bit_base" ["macro int LOW_@ = ‹4›;"] ["uint x = 43981;", "uint y = x[LOW_@ +: 4];", "println(\"{y}\");"] ["12"],
  both "defer" ["macro int MARK_@ = ‹5›;", "void run_@() { defer println(\"end {MARK_@}\"); println(\"start {MARK_@}\"); }"] ["run_@();"] ["start 5", "end 5"],
  both "must" ["macro int MARK_@ = ‹5›;"] ["must { int x = MARK_@ + 1; println(\"{x}\"); }"] ["6"] ]

/-- 宣言の書き方（`#macro` と `export macro`）、初期化子、代入 -/
def storeRows : List Row := [
  both "form_hash" ["#macro int N_@ = ‹5›;"] ["println(\"{N_@ + 1}\");"] ["6"],
  both "form_export" ["export macro int N_@ = ‹5›;"] ["println(\"{N_@ + 1}\");"] ["6"],
  both "global" ["macro int N_@ = ‹5›;", "int g_@ = N_@;", "int h_@ = N_@ * 2 + 1;", "const int K_@ = N_@ - 1;"] ["println(\"{g_@} {h_@} {K_@}\");"] ["5 11 4"],
  both "global_struct" ["macro int N_@ = ‹5›;", "struct Pair_@ { int a; long b; }", "Pair_@ g_@ = Pair_@{a: N_@, b: N_@ * 2};"] ["println(\"{g_@.a} {g_@.b}\");"] ["5 10"],
  both "global_array" ["macro int N_@ = ‹5›;", "int[3] g_@ = [N_@, 1, N_@ + 1];"] ["println(\"{g_@[0]} {g_@[1]} {g_@[2]}\");"] ["5 1 6"],
  both "static" ["macro int N_@ = ‹5›;", "int count_@() { static int c = N_@; c += N_@; return c; }"] ["int a = count_@();", "int b = count_@();", "println(\"{a} {b}\");"] ["10 15"],
  both "struct_literal" ["macro int N_@ = ‹5›;", "struct Pair_@ { int a; long b; }"] ["Pair_@ p = Pair_@{a: N_@, b: N_@ + 1};", "Pair_@ q = Pair_@{b: 1, a: N_@};", "println(\"{p.a} {p.b} {q.a} {q.b}\");"] ["5 6 5 1"],
  both "array_literal" ["macro int N_@ = ‹5›;"] ["int[3] a = [N_@, N_@ + 1, 0];", "int[] s = [0, N_@];", "println(\"{a[0]} {a[1]} {s[1]}\");"] ["5 6 5"],
  both "payload" ["macro int N_@ = ‹5›;", "enum Kind_@ { Num(int), Text(string), None }"] ["Kind_@ k = Kind_@::Num(N_@);", "match (k) { Kind_@::Num(v) => { println(\"{v}\"); } _ => { println(\"other\"); } }", "Result<int, string> r = Result::Ok(N_@ + 1);", "println(\"{r.unwrap_or(0)}\");"] ["5", "6"],
  both "compound" ["macro int N_@ = ‹5›;"] ["int x = 20;", "x += N_@;", "println(\"{x}\");", "x -= N_@ * 2;", "println(\"{x}\");", "x *= N_@;", "println(\"{x}\");", "x /= N_@ - 1;", "println(\"{x}\");", "x %= N_@;", "println(\"{x}\");", "x <<= N_@;", "println(\"{x}\");", "x |= N_@;", "println(\"{x}\");", "x ^= N_@;", "println(\"{x}\");", "x >>= N_@;", "println(\"{x}\");"]
    ["25", "15", "75", "18", "3", "96", "101", "96", "3"],
  both "pointer_write" ["macro int N_@ = ‹5›;"] ["int x = 1;", "int* p = &x;", "*p = N_@;", "println(\"{x}\");"] ["5"],
  both "converted" ["macro int N_@ = ‹5›;"] ["long a = N_@;", "double b = N_@;", "tiny c = N_@ as tiny;", "println(\"{a} {b} {c}\");"] ["5 5 5"],
  once "initializer_once" ["int calls_@ = 0;", "int made_@() { calls_@++; return 5; }", "macro int N_@ = made_@();"] ["int a = N_@ + N_@;", "println(\"{a} {calls_@}\");"] ["10 1"],
  once "initializer_grouped" ["macro int SUM_@ = 1 + 2;"] ["println(\"{SUM_@ * 3} {10 - SUM_@} {-SUM_@} {12 / SUM_@}\");"] ["9 7 -3 4"],
  once "initializer_literals_grouped" ["macro int SUM_@ = 1 + 2 * 3;", "macro int HALF_@ = SUM_@ / 2;"] ["int x = 2;", "println(\"{SUM_@ * x} {x * SUM_@} {HALF_@ + x}\");"] ["14 14 5"],
  both "negative" ["macro int NEG_@ = ‹-5›;"] ["int x = 10;", "println(\"{x - NEG_@} {x + NEG_@} {NEG_@ * NEG_@} {-NEG_@} {NEG_@ / 2} {NEG_@ % 3}\");"] ["15 5 25 5 -2 -2"] ]

/-- 文字列のマクロ -/
def textRows : List Row := [
  once "text_shown" ["macro string NAME_@ = \"Cm\";"] ["println(NAME_@);", "println(\"<{NAME_@}>\");"] ["Cm", "<Cm>"],
  once "text_joined" ["macro string NAME_@ = \"Cm\";"] ["string a = NAME_@ + \"!\";", "string b = \"<\" + NAME_@ + \">\";", "println(\"{a} {b} {NAME_@ + NAME_@}\");"] ["Cm! <Cm> CmCm"],
  once "text_compared" ["macro string NAME_@ = \"Cm\";"] ["string s = \"C\";", "s = s + \"m\";", "string t = \"Cn\";", "println(\"{s == NAME_@} {NAME_@ != s} {NAME_@ < t}\");"] ["true false true"],
  once "text_measured" ["macro string NAME_@ = \"abcd\";"] ["println(\"{NAME_@.len()} {NAME_@[1]}\");"] ["4 b"],
  once "text_empty" ["macro string NONE_@ = \"\";"] ["string t = \"\";", "println(\"[{NONE_@}] {NONE_@.len()} {NONE_@ == t}\");"] ["[] 0 true"],
  once "text_unicode" ["macro string NAME_@ = \"日本語\";"] ["println(\"{NAME_@} {NAME_@.len()}\");"] ["日本語 3"],
  once "text_escapes" ["macro string NAME_@ = \"a\\tb\\\"c\\\\d\";"] ["println(NAME_@);", "println(\"{NAME_@.len()}\");"] ["a\tb\"c\\d", "7"],
  once "text_braces" ["macro string NAME_@ = \"{{x}}\";"] ["println(NAME_@);", "println(\"{NAME_@}\");"] ["{x}", "{x}"],
  once "text_argument" ["macro string NAME_@ = \"Cm\";", "string twice_@(string s) { return s + s; }", "string get_@() { return NAME_@; }"] ["println(\"{twice_@(NAME_@)} {get_@()}\");"] ["CmCm Cm"],
  once "text_stored" ["macro string NAME_@ = \"Cm\";", "struct Tag_@ { int id; string name; }", "string g_@ = NAME_@;"] ["Tag_@ t = Tag_@{id: 1, name: NAME_@};", "string[2] a = [NAME_@, \"x\"];", "string[] s = [];", "s.push(NAME_@);", "string v = \"\";", "v = NAME_@;", "println(\"{t.name} {a[0]} {s[0]} {v} {g_@}\");"] ["Cm Cm Cm Cm Cm"],
  once "text_payload" ["macro string NAME_@ = \"Cm\";"] ["Option<string> o = Option::Some(NAME_@);", "string t = o.unwrap_or(\"none\");", "println(\"{o.unwrap()} {t}\");"] ["Cm Cm"],
  once "text_picked" ["macro string YES_@ = \"yes\";", "macro string NO_@ = \"no\";", "string word_@(bool b) { return b ? YES_@ : NO_@; }"] ["println(\"{word_@(true)} {word_@(false)}\");"] ["yes no"],
  once "text_generic" ["macro string NAME_@ = \"Cm\";", "<T> T same_@(T v) { return v; }"] ["println(\"{same_@(NAME_@)}\");"] ["Cm"],
  once "text_interpolated" ["macro int MAJOR_@ = 3;", "macro string FULL_@ = \"v{MAJOR_@}\";"] ["string s = FULL_@;", "println(\"{s} {FULL_@}\");"] ["v3 v3"],
  both "format" ["macro int N_@ = ‹255›;"] ["println(\"[{N_@:x}] [{N_@:X}] [{N_@:b}] [{N_@:o}] [{N_@:05}]\");"] ["[ff] [FF] [11111111] [377] [00255]"] ]

/-- スカラの外の型のマクロ -/
def kindRows : List Row := [
  once "kind_enum" ["enum Color_@ { Red, Green, Blue }", "macro Color_@ BEST_@ = Color_@::Green;"] ["Color_@ c = BEST_@;", "println(\"{c == Color_@::Green} {BEST_@ == Color_@::Red} {BEST_@ as int}\");", "string s = match (BEST_@) { Color_@::Red => \"red\", Color_@::Green => \"green\", _ => \"other\", };", "println(\"{s}\");"] ["true false 1", "green"],
  once "kind_struct" ["struct Point_@ { int x; string name; }", "macro Point_@ ORIGIN_@ = Point_@{x: 3, name: \"o\"};"] ["Point_@ p = ORIGIN_@;", "p.x = 9;", "println(\"{ORIGIN_@.x} {ORIGIN_@.name} {p.x} {p.name}\");"] ["3 o 9 o"],
  once "kind_struct_short" ["struct Point_@ { int x; int y; }", "macro Point_@ ORIGIN_@ = {x: 3, y: 4};"] ["println(\"{ORIGIN_@.x} {ORIGIN_@.y}\");"] ["3 4"],
  once "kind_struct_list" ["struct Point_@ { int x; long y; }", "macro Point_@[2] LINE_@ = [Point_@{x: 1, y: 2}, Point_@{x: 3, y: 4}];", "macro Point_@[] PATH_@ = [Point_@{x: 5, y: 6}, Point_@{x: 7, y: 8}];"] ["println(\"{LINE_@[0].x} {LINE_@[1].y} {PATH_@.len()} {PATH_@[0].y} {PATH_@[1].x}\");"] ["1 4 2 6 7"],
  once "kind_struct_generic" ["struct Both_@<T> { T a; T b; }", "macro Both_@<long> PAIR_@ = Both_@<long>{a: 1, b: 5000000000};"] ["println(\"{PAIR_@.a} {PAIR_@.b}\");"] ["1 5000000000"],
  once "kind_struct_argument" ["struct Point_@ { int x; int y; }", "macro Point_@ ORIGIN_@ = Point_@{x: 3, y: 4};", "int sum_@(Point_@ p) { p.x = p.x * 10; return p.x + p.y; }"] ["println(\"{sum_@(ORIGIN_@)} {ORIGIN_@.x} {ORIGIN_@.y}\");"] ["34 3 4"],
  once "kind_array" ["macro int[3] TABLE_@ = [10, 20, 30];"] ["int s = 0;", "for (int i = 0; i < 3; i++) { s += TABLE_@[i]; }", "int[3] copy = TABLE_@;", "copy[0] = 7;", "println(\"{s} {TABLE_@.len()} {TABLE_@[0]} {copy[0]}\");"] ["60 3 10 7"],
  once "kind_null" ["macro int* NONE_@ = null as int*;"] ["int x = 1;", "int* p = &x;", "println(\"{NONE_@ == null} {p == NONE_@}\");", "p = NONE_@;", "println(\"{p == null}\");"] ["true false", "true"],
  once "kind_null_bare" ["macro int* NONE_@ = null;"] ["int x = 1;", "int* p = &x;", "println(\"{NONE_@ == null} {p == NONE_@}\");"] ["true false"],
  once "kind_text_list" ["macro string[3] WORDS_@ = [\"a\", \"\", \"bc\"];", "macro string[] NAMES_@ = [\"d\", \"ef\"];"] ["println(\"{WORDS_@.len()} [{WORDS_@[0]}{WORDS_@[1]}{WORDS_@[2]}] {NAMES_@.len()} [{NAMES_@[0]}{NAMES_@[1]}]\");"] ["3 [abc] 2 [def]"],
  once "kind_matrix" ["macro tiny[2][3] GRID_@ = [[1, 2], [3, 4], [5, -6]];"] ["println(\"{GRID_@.len()} {GRID_@[0][1]} {GRID_@[2][0]} {GRID_@[2][1]}\");"] ["3 2 5 -6"],
  once "kind_typedef" ["typedef Meters_@ = int;", "macro Meters_@ LIMIT_@ = 5;"] ["Meters_@ m = LIMIT_@ + 1;", "int n = LIMIT_@;", "println(\"{m} {n}\");"] ["6 5"],
  once "kind_sizeof" ["struct Wide_@ { long a; long b; }", "macro uint BYTES_@ = __sizeof__(Wide_@);"] ["println(\"{BYTES_@} {BYTES_@ * 2}\");"] ["16 32"],
  once "kind_option_some" ["macro Option<int> FULL_@ = Option::Some(4);"] ["Option<int> a = FULL_@;", "println(\"{a.is_some()} {FULL_@.is_some()} {FULL_@.unwrap_or(0)}\");"] ["true true 4"],
  once "kind_option_none" ["macro Option<int> EMPTY_@ = Option::None;"] ["Option<int> a = EMPTY_@;", "println(\"{a.is_some()} {EMPTY_@.is_some()} {EMPTY_@.unwrap_or(7)}\");"] ["false false 7"],
  once "kind_option_list" ["macro Option<int>[2] SLOTS_@ = [Option::None, Option::Some(4)];"] ["println(\"{SLOTS_@[0].is_some()} {SLOTS_@[1].is_some()} {SLOTS_@[1].unwrap_or(7)}\");"] ["false true 4"],
  once "kind_result" ["macro Result<int, string> GOOD_@ = Result::Ok(4);", "macro Result<int, string> BAD_@ = Result::Err(\"bad\");"] ["println(\"{GOOD_@.is_ok()} {GOOD_@.unwrap_or(0)} {BAD_@.is_ok()} {BAD_@.unwrap_or(9)}\");"] ["true 4 false 9"],
  once "kind_payload" ["enum Shape_@ { Dot, Circle(int) }", "macro Shape_@ POINT_@ = Shape_@::Dot;", "macro Shape_@ ROUND_@ = Shape_@::Circle(4);", "string word_@(Shape_@ s) { return match (s) { Shape_@::Dot => \"dot\", Shape_@::Circle(r) => \"circle {r}\", }; }"] ["println(\"{word_@(POINT_@)} {word_@(ROUND_@)}\");"] ["dot circle 4"],
  once "kind_function" ["int twice_@(int x) { return x * 2; }", "typedef Step_@ = int*(int);", "macro Step_@ RUN_@ = &twice_@;"] ["Step_@ f = RUN_@;", "println(\"{f(4)}\");"] ["8"] ]

def placeCases : List ExecCase := (sizeRows ++ caseRows ++ functionRows ++ flowRows ++ storeRows ++ textRows ++ kindRows).flatMap (·.cases "at")

end CmVerify.Items.Cm.Gen07
