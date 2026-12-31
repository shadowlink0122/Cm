import CmVerify.Items.Cm.Gen07.Rows

/-!
# CM-GEN-07 の、関数マクロの検査

関数マクロ（`macro int*(int, int) add = (int a, int b) => a + b;`）は、通常の関数と同じである。

- `fn_echo_<型>`: 全てのスカラの型と文字列の、実引数と戻り値
- `fn_convert_<型>_<型>`: 実引数の値を、仮引数の型へ変換する
- `fn_<名前>`: 字句の置き換えとの違い（実引数の評価の回数、式のまとまり、名前の有効範囲）、本体の書き方、呼び出す場所、関数の値としての使い方
  - 実引数の評価の順序は、規則を定めた文書が無いので、期待しない
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 値を渡して、そのまま返す検査 -/
def echoCase (t : Ty) : ExecCase :=
  let vs := (valuesOf t).zipIdx
  { name := s!"fn_echo_{t.name}"
    decls := s!"macro {t.name}*({t.name}) echo_{t.name} = ({t.name} v) => v;" :: helpers t
    body := vs.map (fun (e, i) => s!"{t.name} x{i} = echo_{t.name}({litLeaf e});") ++ vs.map fun (_, i) => printOf t s!"x{i}"
    expect := vs.map fun (e, _) => lineFor t e }

/-- 実引数の型と、仮引数の型（本体は、仮引数の型の計算をする） -/
def convertPairs : List (Ty × Ty) :=
  [(.int .int, .int .long), (.int .tiny, .int .int), (.int .utiny, .int .long), (.int .uint, .int .ulong), (.int .int, .flt .double), (.int .short, .flt .float), (.flt .float, .flt .double), (.int .int, .int .isize)]

/-- 型の違う実引数の検査 -/
def convertCase (p : Ty × Ty) : ExecCase :=
  let (s, d) := p
  let two : Expr := match d with | .int t => .num t 2 | .flt t => fl t 2 | .bool => .bool true
  let vs := (match s with
    | .int t => [Expr.num t 7, .num t (if t.signed then -5 else 200)]
    | .flt t => [fl t 3 1, fl t 5 2]
    | .bool => []).map fun e => (e, match eval [] e with
      | .val v => Macro.call [] ⟨[("v", d)], d, .bin .mul (.ref "v") two⟩ [v]
      | o => o)
  let name := s!"{s.name}_{d.name}"
  { name := s!"fn_convert_{name}"
    decls := s!"macro {d.name}*({d.name}) double_{name} = ({d.name} v) => v * {litLeaf two};" :: helpers d
    body := vs.zipIdx.map (fun ((e, _), i) => s!"{s.name} a{i} = {litLeaf e};") ++ vs.zipIdx.map (fun (_, i) => s!"{d.name} x{i} = double_{name}(a{i});") ++ vs.zipIdx.map fun (_, i) => printOf d s!"x{i}"
    expect := vs.map fun (e, o) => lineOf d (litLeaf e) o }

def functionMacroRows : List Row := [
  -- 文書の例
  once "example_add_mul" ["macro int*(int, int) add_@ = (int a, int b) => a + b;", "macro int*(int, int) mul_@ = (int a, int b) => a * b;"] ["int sum = add_@(3, 5);", "int product = mul_@(4, 6);", "int combined = add_@(mul_@(2, 3), 4);", "println(\"{sum} {product} {combined}\");"] ["8 24 10"],
  once "example_no_argument" ["macro int VERSION_@ = 13;", "macro int*() get_version_@ = () => VERSION_@;"] ["int v = get_version_@();", "println(v);"] ["13"],
  once "example_debug_log" ["macro bool DEBUG_@ = true;", "macro void*(string) debug_log_@ = (string msg) => { if (DEBUG_@) { println(\"[DEBUG] {msg}\"); } };"] ["debug_log_@(\"Starting...\");", "int result = 42;", "debug_log_@(\"Result: {result}\");"] ["[DEBUG] Starting...", "[DEBUG] Result: 42"],
  -- 字句の置き換えとの違い
  once "argument_grouped" ["macro int*(int, int) mul_@ = (int a, int b) => a * b;"] ["println(\"{mul_@(1 + 2, 3 + 4)} {10 - mul_@(1, 2) * 3}\");"] ["21 4"],
  once "result_grouped" ["macro int*(int, int) add_@ = (int a, int b) => a + b;"] ["println(\"{add_@(1, 2) * 3} {10 - add_@(1, 2)}\");"] ["9 7"],
  once "argument_once" ["int calls_@ = 0;", "int next_@() { calls_@++; return calls_@; }", "macro int*(int) twice_@ = (int x) => x + x;"] ["int a = twice_@(next_@());", "int b = twice_@(next_@());", "println(\"{a} {b} {calls_@}\");"] ["2 4 2"],
  once "argument_unused" ["int calls_@ = 0;", "int next_@() { calls_@++; return calls_@; }", "macro int*(int, int) first_@ = (int a, int b) => a;"] ["int a = first_@(7, next_@());", "println(\"{a} {calls_@}\");"] ["7 1"],
  once "argument_each_once" ["int calls_@ = 0;", "int mark_@(int v) { calls_@++; return v; }", "macro int*(int, int, int) pack_@ = (int a, int b, int c) => a * 100 + b * 10 + c;"] ["int a = pack_@(mark_@(1), mark_@(2), mark_@(3));", "println(\"{a} {calls_@}\");"] ["123 3"],
  once "argument_swapped" ["macro int*(int, int) sub_@ = (int a, int b) => a - b;"] ["int a = 3;", "int b = 10;", "println(\"{sub_@(b, a)} {sub_@(a, b)} {a} {b}\");"] ["7 -7 3 10"],
  once "argument_copied" ["macro int*(int) raise_@ = (int x) => { x = x + 1; return x; };"] ["int x = 5;", "int y = raise_@(x);", "println(\"{x} {y}\");"] ["5 6"],
  once "local_names" ["macro int*(int) f_@ = (int x) => { int t = x + 1; return t * 2; };"] ["int t = 100;", "int r = f_@(t);", "println(\"{t} {r}\");"] ["100 202"],
  once "outer_names" ["int base_@ = 7;", "macro int*(int) f_@ = (int x) => x + base_@;", "int call_@(int base_x) { return f_@(base_x); }"] ["println(\"{call_@(1)}\");", "base_@ = 8;", "println(\"{call_@(1)}\");"] ["8", "9"],
  -- 本体の書き方
  once "block_body" ["macro int*(int, int) max_@ = (int a, int b) => { if (a > b) { return a; } return b; };"] ["println(\"{max_@(3, 9)} {max_@(9, 3)} {max_@(max_@(1, 5), 4)}\");"] ["9 9 5"],
  once "loop_body" ["macro int*(int) sum_@ = (int n) => { int s = 0; for (int i = 1; i <= n; i++) { s += i; } return s; };"] ["println(\"{sum_@(4)} {sum_@(10)}\");"] ["10 55"],
  once "match_body" ["macro string*(int) word_@ = (int n) => { return match (n) { 0 => \"zero\", 1 => \"one\", _ => \"many\", }; };"] ["println(\"{word_@(0)} {word_@(1)} {word_@(2)}\");"] ["zero one many"],
  once "ternary_body" ["macro int*(int) abs_@ = (int x) => x < 0 ? -x : x;"] ["println(\"{abs_@(-5)} {abs_@(5)}\");"] ["5 5"],
  once "void_body" ["int total_@ = 0;", "macro void*(int) add_@ = (int x) => { total_@ += x; };"] ["add_@(3);", "add_@(4);", "println(\"{total_@}\");"] ["7"],
  once "recursive" ["macro int*(int) fact_@ = (int n) => n <= 1 ? 1 : n * fact_@(n - 1);"] ["println(\"{fact_@(5)}\");"] ["120"],
  once "calls_function" ["int twice_@(int x) { return x * 2; }", "macro int*(int) f_@ = (int x) => twice_@(x) + 1;"] ["println(\"{f_@(4)}\");"] ["9"],
  once "calls_macro" ["macro int STEP_@ = 5;", "macro int*(int) next_@ = (int x) => x + STEP_@;", "macro int*(int) after_@ = (int x) => next_@(next_@(x));"] ["println(\"{after_@(1)}\");"] ["11"],
  -- 値の種類
  once "text" ["macro string*(string, int) label_@ = (string s, int n) => \"{s}={n}\";"] ["string a = label_@(\"x\", 3);", "string b = label_@(\"yy\", -1);", "println(\"{a} {b}\");"] ["x=3 yy=-1"],
  once "structure" ["struct Point_@ { int x; long y; }", "macro Point_@*(int, long) at_@ = (int x, long y) => Point_@{x: x, y: y};", "macro long*(Point_@) sum_@ = (Point_@ p) => p.x + p.y;"] ["Point_@ p = at_@(3, 5000000000);", "println(\"{p.x} {p.y} {sum_@(p)}\");"] ["3 5000000000 5000000003"],
  once "pointer" ["macro void*(int*) bump_@ = (int* p) => { *p = *p + 1; };"] ["int x = 5;", "bump_@(&x);", "bump_@(&x);", "println(\"{x}\");"] ["7"],
  once "enumeration" ["enum Side_@ { Left, Right }", "macro Side_@*(Side_@) flip_@ = (Side_@ s) => s == Side_@::Left ? Side_@::Right : Side_@::Left;"] ["Side_@ s = flip_@(Side_@::Left);", "println(\"{s == Side_@::Right} {flip_@(s) == Side_@::Left}\");"] ["true true"],
  once "option" ["macro Option<int>*(int, int) divide_@ = (int a, int b) => { if (b == 0) { return Option::None; } return Option::Some(a / b); };"] ["Option<int> p = divide_@(12, 4);", "Option<int> q = divide_@(1, 0);", "println(\"{p.unwrap_or(-1)} {q.unwrap_or(-1)}\");"] ["3 -1"],
  -- 関数の値
  once "as_value" ["macro int*(int) twice_@ = (int x) => x * 2;"] ["int*(int) f = twice_@;", "int*(int) g = &twice_@;", "println(\"{f(4)} {g(5)}\");"] ["8 10"],
  once "as_argument" ["macro int*(int) twice_@ = (int x) => x * 2;", "int apply_@(int*(int) f, int x) { return f(f(x)); }"] ["println(\"{apply_@(twice_@, 3)}\");"] ["12"],
  once "as_map" ["macro int*(int) twice_@ = (int x) => x * 2;", "macro bool*(int) big_@ = (int x) => x > 2;"] ["int[] a = [1, 2, 3];", "int[] b = a.map(twice_@);", "int[] c = a.filter(big_@);", "println(\"{b[0]} {b[1]} {b[2]} {c.len()} {c[0]}\");"] ["2 4 6 1 3"],
  once "as_element" ["typedef Step_@ = int*(int);", "macro int*(int) twice_@ = (int x) => x * 2;", "macro int*(int) next_@ = (int x) => x + 1;"] ["Step_@[2] fs = [twice_@, next_@];", "int x = 3;", "for (int i = 0; i < 2; i++) { Step_@ f = fs[i]; x = f(x); }", "println(\"{x}\");"] ["7"],
  -- 宣言の書き方
  once "form_hash" ["#macro int*(int, int) add_@ = (int a, int b) => a + b;"] ["println(\"{add_@(3, 5)}\");"] ["8"],
  once "form_export" ["export macro int*(int) twice_@ = (int x) => x * 2;"] ["println(\"{twice_@(4)}\");"] ["8"],
  once "typedef_type" ["typedef Step_@ = int*(int);", "macro Step_@ twice_@ = (int x) => x * 2;"] ["println(\"{twice_@(4)}\");"] ["8"],
  -- 呼び出す場所
  once "in_condition" ["macro bool*(int) even_@ = (int x) => x % 2 == 0;"] ["int n = 0;", "for (int i = 0; i < 6; i++) { if (even_@(i) && !even_@(i / 2)) { n = n * 10 + i; } }", "println(\"{n}\");"] ["2"],
  once "in_method" ["macro int*(int) twice_@ = (int x) => x * 2;", "struct Host_@ { int v; }", "impl Host_@ { int run() { return twice_@(self.v) + 1; } }"] ["Host_@ h = Host_@{v: 4};", "println(\"{h.run()}\");"] ["9"],
  once "in_generic" ["macro int*(int) twice_@ = (int x) => x * 2;", "<T> int size_@(T[] v) { return twice_@(v.len()); }"] ["string[] s = [\"a\", \"b\"];", "println(\"{size_@(s)}\");"] ["4"],
  once "in_lambda" ["macro int*(int) twice_@ = (int x) => x * 2;"] ["int*(int) f = (int x) => twice_@(x) + 1;", "println(\"{f(4)}\");"] ["9"],
  once "in_map" ["macro int*(int) twice_@ = (int x) => x * 2;"] ["int[] a = [1, 2, 3];", "int[] b = a.map((int x) => twice_@(x) + 1);", "println(\"{b[0]} {b[1]} {b[2]}\");"] ["3 5 7"],
  once "in_global" ["macro int*(int) twice_@ = (int x) => x * 2;", "int g_@ = twice_@(4);"] ["println(\"{g_@}\");"] ["8"],
  once "in_macro_constant" ["macro int*(int) twice_@ = (int x) => x * 2;", "macro int N_@ = twice_@(4) + 1;"] ["println(\"{N_@}\");"] ["9"],
  once "in_default" ["macro int*(int) twice_@ = (int x) => x * 2;", "int next_@(int a, int b = twice_@(3)) { return a + b; }"] ["println(\"{next_@(1)}\");"] ["7"],
  once "in_index" ["macro int*(int) last_@ = (int n) => n - 1;"] ["int[4] a = [10, 20, 30, 40];", "int i = last_@(4);", "println(\"{a[last_@(4)]} {a[i - 1]}\");"] ["40 30"],
  once "in_return" ["macro int*(int, int) add_@ = (int a, int b) => a + b;", "long run_@(int x) { return add_@(x, 1); }"] ["println(\"{run_@(4)}\");"] ["5"] ]

def functionCases : List ExecCase := types.map echoCase ++ convertPairs.map convertCase ++ functionMacroRows.flatMap (·.cases "fn")

#guard (convertPairs.map convertCase).map (fun c => c.expect.map (·.text)) ==
  [["14", "-10"], ["14", "-10"], ["14", "400"], ["14", "400"], ["4624070917402656768", "13845191154443747328"], ["1096810496", "3240099840"], ["4613937818241073152", "4612811918334230528"], ["14", "-10"]]

end CmVerify.Items.Cm.Gen07
