import CmVerify.Items.Cm.Call04.Uses

/-!
# CM-CALL-04 の、書き方と、文書の例の検査

- `declare_…`: 宣言の書き方（別名、`const`、`auto`、戻り値や引数の型を直接書く形）
- `same_name_…`: 関数ポインタの変数の名前が、トップレベルの関数の名前と同じ形
- `namespace_…`: 名前空間の中で宣言した関数ポインタの変数を使う形
- `bound_…` と `reject_…`: 式が生む関数ポインタを、変数へ束ねて呼ぶ形と、束ねずに呼ぶ形
- `example_…`: チュートリアルの例（値を出力する文を足した）
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen

/-! ## 宣言の書き方 -/

/-- 構造体を返す関数 -/
def spotDecls : List String := ["struct Spot { long x; string s; }", fn "Spot spot_fn(int v)" ["Spot p = Spot{x: v + 5000000000, s: \"s\"};", "return p;"]]

/-- スライスと番号を受け取る関数 -/
def sumDecls : List String := ["typedef IntList = int[];", fn "int sum_fn(int[] xs, int k)" ["int s = k;", "for (int x in xs) { s = s + x; }", "return s;"]]

def declareCases : List ExecCase := [
  simple "declare_const" [] ["const int*(int) f = fn_1;", "const Fn1 g = fn_2;", say "{f(5)} {g(5)}"] ["51 52"],
  simple "declare_auto" [holderDecl] ["auto f = fn_1;", s!"Holder h = {holder "fn_2" 71};", "auto g = h.f;", "int*(int)[2] fs = [fn_3, fn_4];", "auto k = fs[1];", say "{f(5)} {g(5)} {k(5)}"] ["51 52 54"],
  simple "declare_auto_returned" [fn "int*(int) chosen_fn(int n)" ["if (n == 1) { return fn_1; }", "return fn_2;"]] ["auto f = chosen_fn(1);", "auto g = chosen_fn(2);", say "{f(5)} {g(5)}"] ["51 52"],
  simple "declare_alias_of_alias" ["typedef Fn1Again = Fn1;", applyFn] ["Fn1Again f = fn_1;", "Fn1 g = f;", "int a = apply_fn(f, 5);", say "{f(5)} {g(5)} {a}"] ["51 51 51"],
  simple "declare_user_type_alias" (spotDecls ++ ["typedef MakeSpot = Spot*(int);"]) ["MakeSpot f = spot_fn;", "Spot p = f(3);", say "{p.x} {p.s}"] ["5000000003 s"],
  simple "declare_user_type_const" spotDecls ["const Spot*(int) f = spot_fn;", "Spot p = f(3);", say "{p.x} {p.s}"] ["5000000003 s"],
  simple "declare_slice_alias" (sumDecls ++ ["typedef SumList = int*(IntList, int);"]) ["SumList f = sum_fn;", "int[] xs = [1, 2, 3];", "int a = f(xs, 10);", say "{a}"] ["16"],
  simple "declare_alias_field_paren" ["struct Aliased { long before; Fn1 f; long after; }"] ["Aliased h = Aliased{before: 1, f: fn_2, after: 2};", "int a = (h.f)(5);", "h.f = fn_3;", "int*(int) g = h.f;", say "{a} {g(5)} {h.before} {h.after}"] ["52 53 1 2"]]

/-- 今はコンパイルできない、宣言と呼び出しの書き方 -/
def refusedForms : List ExecCase := [
  simple "declare_auto_alias_returned" [pickFn] ["auto f = pick_fn(1);", "auto g = pick_fn(2);", say "{f(5)} {g(5)}"] ["51 52"],
  simple "declare_user_type_direct" spotDecls ["Spot*(int) f = spot_fn;", "Spot p = f(3);", say "{p.x} {p.s}"] ["5000000003 s"],
  simple "declare_slice_direct" sumDecls ["int*(int[], int) f = sum_fn;", "int[] xs = [1, 2, 3];", "int a = f(xs, 10);", say "{a}"] ["16"],
  simple "declare_global_direct" ["int*(int) g_direct = fn_1;"] ["int a = g_direct(5);", "g_direct = fn_2;", "int b = g_direct(5);", say "{a} {b}"] ["51 52"],
  simple "declare_alias_field_method" ["struct Aliased { long before; Fn1 f; long after; }"] ["Aliased h = Aliased{before: 1, f: fn_2, after: 2};", "int a = h.f(5);", say "{a} {h.before} {h.after}"] ["52 1 2"],
  simple "each_direct_type" [] ["int*(int)[3] fs = [fn_2, fn_1, fn_3];", "int v = 5;", "for (int*(int) f in fs) {", "    v = f(v);", "}", say "{v}"] [after5 [2, 1, 3]]]

/-! ## トップレベルの関数と同じ名前の変数 -/

/-- トップレベルの関数 `step` と `other`（`step` は、下の検査の変数と同じ名前） -/
def stepDecls : List String := [fn "int step(int v)" ["return v * 10 + 7;"], fn "int other(int v)" ["return v * 10 + 8;"]]

/-- 変数の値を読む形（呼び出しは、別の名前の変数で行う） -/
def sameNameReads : List ExecCase := [
  simple "same_name_read" (stepDecls ++ [applyFn, fn "int read_fn(int*(int) step, int v)" ["int*(int) g = step;", "int a = g(v);", "return apply_fn(step, a);"]]) ["int a = read_fn(other, 5);", "int b = step(5);", say "{a} {b}"] ["588 57"],
  simple "same_name_field" (stepDecls ++ ["struct Walker { long before; int*(int) step; long after; }"]) ["Walker w = Walker{before: 1, step: other, after: 2};", "int a = w.step(5);", say "{a} {w.before} {w.after}"] ["58 1 2"]]

/-- 変数を呼び出す形 -/
def sameNameCalls : List ExecCase := [
  simple "same_name_param" (stepDecls ++ [fn "int param_fn(int*(int) step, int v)" ["return step(v);"]]) ["int a = param_fn(other, 5);", say "{a}"] ["58"],
  simple "same_name_local" (stepDecls ++ [fn "int local_fn(int v)" ["int*(int) step = other;", "return step(v);"]]) ["int a = local_fn(5);", say "{a}"] ["58"],
  simple "same_name_lambda" (stepDecls ++ [fn "int lambda_fn(int v)" ["int*(int) step = (int x) => x * 10 + 9;", "return step(v);"]]) ["int a = lambda_fn(5);", say "{a}"] ["59"],
  simple "same_name_each" (stepDecls ++ [fn "int each_fn(int v)" ["int*(int)[2] fs = [other, other];", "int w = v;", "for (step in fs) {", "    w = step(w);", "}", "return w;"]]) ["int a = each_fn(5);", say "{a}"] ["588"],
  simple "same_name_match" (stepDecls ++ [taskDecl, fn "int matched_fn(Task t)" ["match (t) {", "    Task::Run(step) => { return step(5); }", "    Task::Number(n) => { return n; }", "    Task::Idle => { return 0; }", "}", "return -1;"]])
    ["Task t = Task::Run(other);", "int a = matched_fn(t);", say "{a}"] ["58"],
  simple "same_name_method" (stepDecls ++ ["struct Mover { int base; }", "impl Mover {\n    int go(int*(int) step, int v) {\n        return step(v) + self.base;\n    }\n}"]) ["Mover m = Mover{base: 100};", "int a = m.go(other, 5);", say "{a}"] ["158"],
  -- 標準ライブラリの `sort_by` は、比較関数を `cmp` という名前の仮引数で受け取る
  { name := "same_name_sort_by", ending := .normal
    whole := some ("import std::io::println;\nimport std::slices::{sort_by};\n\n" ++ fn "int cmp(int a, int b)" ["return a - b;"] ++ "\n\n" ++ fn "int descending(int a, int b)" ["return b - a;"] ++ "\n\n" ++
      fn "int main()" ["int[] xs = [3, 1, 4, 2];", "sort_by(xs, descending);", say "{xs[0]} {xs[1]} {xs[2]} {xs[3]}", "sort_by(xs, cmp);", say "{xs[0]} {xs[1]} {xs[2]} {xs[3]}", "return 0;"] ++ "\n")
    expect := [.exact "4 3 2 1" "descending で並べた結果", .exact "1 2 3 4" "cmp で並べた結果"] }]

/-! ## 名前空間の変数 -/

/-- 名前空間の宣言 -/
def space (name : String) (inner : List String) : String := "\n".intercalate (braces s!"namespace {name}" inner)

/-- 名前空間の変数の宣言の書き方と、使う場所（代入してから呼ぶ形は、置き場所の検査にある） -/
def namespaceCases : List ExecCase := [
  simple "namespace_const" [space "ns_const" ["const Fn1 FIXED = fn_2;"]] ["int a = ns_const::FIXED(5);", "Fn1 g = ns_const::FIXED;", say "{a} {g(5)}"] ["52 52"],
  simple "namespace_deep" [space "ns_deep" (braces "namespace lower" ["Fn1 f = fn_1;"])] ["Fn1 g = ns_deep::lower::f;", "int a = ns_deep::lower::f(5);", say "{a} {g(5)}"] ["51 51"],
  simple "namespace_void" ["typedef Act = void*(int);", fn "void act_fn(int v)" [say "act {v}"], space "ns_void" ["Act act = act_fn;"]] ["ns_void::act(5);", say "end"] ["act 5", "end"],
  simple "namespace_passed" [applyFn, space "ns_passed" ["Fn1 f = fn_3;"]] ["int a = apply_fn(ns_passed::f, 5);", say "{a}"] ["53"],
  simple "namespace_field" [holderDecl, space "ns_field" [s!"Holder h = {holder "fn_1" 71};"]]
    ["int a = ns_field::h.f(5);", "ns_field::h.f = fn_2;", "int b = ns_field::h.f(5);", say "{a} {b} {ns_field::h.before} {ns_field::h.after}"] ["51 52 71 72"],
  simple "namespace_element" [space "ns_element" ["Fn1[2] fs = [fn_1, fn_2];"]] ["Fn1 g = ns_element::fs[0];", "ns_element::fs[0] = fn_3;", "Fn1 h = ns_element::fs[0];", "Fn1 k = ns_element::fs[1];", say "{g(5)} {h(5)} {k(5)}"] ["51 53 52"],
  -- 名前空間の中の関数から使う形（修飾しない名前でも使える）
  simple "namespace_inside_bound" [space "ns_bound" (["Fn1 f = fn_1;"] ++ braces "int run(int v)" ["int*(int) g = f;", "return g(v);"] ++ braces "void put(int*(int) g)" ["f = g;"])]
    ["int a = ns_bound::run(5);", "ns_bound::put(fn_2);", "int b = ns_bound::run(5);", say "{a} {b}"] ["51 52"],
  simple "namespace_inside_plain" [space "ns_plain" (["Fn1 f = fn_1;"] ++ braces "int run(int v)" ["return f(v);"])] ["int a = ns_plain::run(5);", say "{a}"] ["51"],
  simple "namespace_inside_qualified" [space "ns_full" (["Fn1 f = fn_1;"] ++ braces "int run(int v)" ["return ns_full::f(v);"])] ["int a = ns_full::run(5);", say "{a}"] ["51"]]

/-! ## 式が生む関数ポインタの呼び出し -/

/-- 関数ポインタを返すメソッド -/
def opsDecls : List String := ["struct Ops { int*(int) f; }", "impl Ops {\n    int*(int) pick() {\n        return self.f;\n    }\n}"]

/-- 変数へ束ねてから呼ぶ形（拒否される形と、束ねるかどうかだけが違う） -/
def boundCases : List ExecCase := [
  simple "bound_result" [pickFn] ["int*(int) f = pick_fn(2);", "int a = f(5);", say "{a}"] ["52"],
  simple "bound_element" [] ["int*(int)[2] fs = [fn_1, fn_2];", "int*(int) f = fs[1];", "int a = f(5);", say "{a}"] ["52"],
  simple "bound_method_result" opsDecls ["Ops ops = Ops{f: fn_2};", "int*(int) f = ops.pick();", "int a = f(5);", say "{a}"] ["52"],
  simple "bound_field_paren" [holderDecl] [s!"Holder h = {holder "fn_2" 71};", "int a = (h.f)(5);", say "{a}"] ["52"]]

/-- 束ねるように案内する診断 -/
def bindFirst : List String := ["calling a function pointer produced by an expression", "assign it to a variable first"]

/-- 束ねずに呼ぶ形（変数へ束ねるように診断される） -/
def rejectCases : List ExecCase := [
  { simple "reject_result" [pickFn] ["int a = pick_fn(2)(5);", say "{a}"] [] with ending := .reject bindFirst },
  { simple "reject_element" [] ["int*(int)[2] fs = [fn_1, fn_2];", "int a = fs[1](5);", say "{a}"] [] with ending := .reject bindFirst },
  { simple "reject_method_result" opsDecls ["Ops ops = Ops{f: fn_2};", "int a = ops.pick()(5);", say "{a}"] [] with ending := .reject bindFirst }]

/-! ## 文書の例 -/

/-- 1つのプログラムの全体 -/
def program (name : String) (decls main expect : List String) : ExecCase :=
  { name, whole := some ("import std::io::println;\n\n" ++ "\n\n".intercalate (decls ++ [fn "int main()" (main ++ ["return 0;"])]) ++ "\n"), expect := expect.map (.exact ·) }

/-- チュートリアルの、2つの引数を受け取る関数 -/
def addMultiply : List String := [fn "int add(int a, int b)" ["return a + b;"], fn "int multiply(int a, int b)" ["return a * b;"]]

def maxMin : List String := [fn "int apply(int*(int, int) fn, int x, int y)" ["return fn(x, y);"], fn "int max(int a, int b)" ["return a > b ? a : b;"], fn "int min(int a, int b)" ["return a < b ? a : b;"]]

def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/advanced/function-pointers.md` の「関数ポインタの宣言」
  program "example_declaration" addMultiply ["int*(int, int) op;", "", "op = add;", "int result1 = op(10, 20);", "", "op = multiply;", "int result2 = op(10, 20);", "", say "{result1} {result2}"] ["30 200"],
  -- 同じ文書の「高階関数」
  program "example_higher_order" maxMin ["int max_val = apply(max, 10, 5);", "int min_val = apply(min, 10, 5);", say "{max_val} {min_val}"] ["10 5"],
  -- 同じ文書の「式が生む関数ポインタの呼び出し」
  program "example_bind_first" (maxMin ++ [fn "int*(int, int) getop()" ["return max;"], "struct Handler { int*(int, int) f; }"])
    ["int*(int, int) f = getop();", "int r = f(10, 5);", "int s = ((int x) => x * 2)(21);", "Handler h = Handler{f: min};", "int t = (h.f)(10, 5);", say "{r} {s} {t}"] ["10 42 5"],
  -- 同じ文書の「void戻り値の関数ポインタ」
  program "example_void" [fn "void print_upper(string s)" ["println(s.toUpperCase());"], fn "void print_lower(string s)" ["println(s.toLowerCase());"]]
    ["void*(string) printer;", "", "printer = print_upper;", "printer(\"Hello\");", "", "printer = print_lower;", "printer(\"WORLD\");", ""] ["HELLO", "world"],
  -- `docs/tutorials/ja/basics/arrays.md` の、`void*` の配列へ入れる例
  program "example_void_pointers" [fn "int add(int a, int b)" ["return a + b;"]] ["void*[1] fns = [&add];", "int*(int, int) op = fns[0] as int*(int, int);", "const int r = op(3, 2);", say "{r}"] ["5"],
  -- `docs/tutorials/ja/advanced/lambda.md` の「基本構文」「複数引数」「戻り値なし」「コールバック」
  program "example_lambda" [fn "void process(int*(int) callback, int value)" [say "{callback(value)}"]]
    ["int*(int) double_it = (int x) => { return x * 2; };", "int*(int) triple = (int x) => x * 3;", say "{double_it(5)}", say "{triple(5)}", "int*(int, int) add = (int a, int b) => { return a + b; };", say "{add(3, 4)}",
     "void*(int) print_it = (int x) => {", "    " ++ say "Value: {x}", "};", "print_it(42);", "process((int x) => x + 100, 5);"] ["10", "15", "7", "Value: 42", "105"]]

/-- `docs/tutorials/ja/basics/pointers.md` の「関数ポインタ宣言」（関数ポインタのグローバル変数を、型を直接書いて宣言する） -/
def globalExample : List ExecCase := [
  program "example_global" (["int*(int, int) op;"] ++ addMultiply) ["op = add;", "int result1 = op(10, 20);", "", "op = multiply;", "int result2 = op(10, 20);", "", say "{result1} {result2}"] ["30 200"]]

end CmVerify.Items.Cm.Call04
