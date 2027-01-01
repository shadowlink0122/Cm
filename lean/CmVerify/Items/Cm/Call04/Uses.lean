import CmVerify.Items.Cm.Call04.Base

/-!
# CM-CALL-04 の、関数ポインタの使い方の検査

- `higher_…`: 関数ポインタを受け取る関数、返す関数、メソッド
- `null_…`: ゼロ値と、`null` との比較
- `lambda_…`: キャプチャしないラムダ
- `payload_…`: enumのペイロードとユニオンの変種
- `each_…`: `for-in` で取り出した要素
- `copied_…`: 関数ポインタを持つ構造体と配列の複製

関数の名前は、`fn_1` などの番号付きのものと、`_fn` で終わるものだけにして、変数の名前と重ならないようにする。
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen

/-- 宣言、本体、期待する行から作る検査 -/
def simple (name : String) (decls body expect : List String) : ExecCase :=
  { name, decls := dedup ([aliasDecl] ++ fnDecls ++ decls), body, expect := expect.map (.exact ·) }

/-- 受け取った関数を、1回呼ぶ関数 -/
def applyFn : String := fn "int apply_fn(int*(int) f, int v)" ["return f(v);"]

/-- 受け取った関数を、2回続けて呼ぶ関数 -/
def twiceFn : String := fn "int twice_fn(int*(int) f, int v)" ["return f(f(v));"]

/-- 番号で選んだ関数を返す関数 -/
def pickFn : String := (Writing.result.decls.head?).getD ""

/-- 関数ポインタを変数に入れて、`5` で呼び出した結果の表記（番号の並び） -/
def after5 (calls : List Nat) : String := s!"5{digits calls}"

/-! ## 関数ポインタを受け取る関数、返す関数、メソッド -/

def higherCases : List ExecCase := [
  simple "higher_apply" [applyFn] ["int a = apply_fn(fn_1, 5);", "int b = apply_fn(fn_2, 5);", say "{a} {b}"] [s!"{after5 [1]} {after5 [2]}"],
  simple "higher_twice" [twiceFn] ["int a = twice_fn(fn_1, 5);", "int b = twice_fn(fn_3, 5);", say "{a} {b}"] [s!"{after5 [1, 1]} {after5 [3, 3]}"],
  simple "higher_compose" [fn "int compose_fn(int*(int) f, int*(int) g, int v)" ["return f(g(v));"]]
    ["int a = compose_fn(fn_1, fn_2, 5);", "int b = compose_fn(fn_2, fn_1, 5);", say "{a} {b}"] [s!"{after5 [2, 1]} {after5 [1, 2]}"],
  simple "higher_several_types"
    [fn "string mark_fn(string s)" ["return s + \"!\";"], fn "bool large_fn(long v)" ["return v > 5000000000;"],
     fn "void report_fn(int*(int) f, string*(string) g, bool*(long) h, long w)" ["int a = f(5);", "string b = g(\"ab\");", "bool c = h(w);", say "{a} {b} {c}"]]
    ["long big = 5000000001;", "long small = 5000000000;", "report_fn(fn_1, mark_fn, large_fn, big);", "report_fn(fn_2, mark_fn, large_fn, small);"]
    [s!"{after5 [1]} ab! true", s!"{after5 [2]} ab! false"],
  simple "higher_layers" [fn "int inner_fn(int*(int) f, int v)" ["return f(v);"], fn "int middle_fn(int*(int) f, int*(int) g, int v)" ["int w = inner_fn(f, v);", "return inner_fn(g, w);"],
      fn "int outer_fn(int*(int) f, int*(int) g, int v)" ["int w = middle_fn(g, f, v);", "return f(w);"]]
    ["int a = outer_fn(fn_1, fn_2, 5);", say "{a}"] [after5 [2, 1, 1]],
  simple "higher_recursion" [fn "int down_fn(int*(int) f, int n, int v)" ["if (n == 0) { return v; }", "return down_fn(f, n - 1, f(v));"]]
    ["int a = down_fn(fn_2, 5, 5);", "int b = down_fn(fn_3, 0, 5);", say "{a} {b}"] [s!"{after5 [2, 2, 2, 2, 2]} 5"],
  -- 自分を呼ぶたびに、2つの関数を入れ替える
  simple "higher_recursion_swap" [fn "int swing_fn(int*(int) f, int*(int) g, int n, int v)" ["if (n == 0) { return v; }", "int w = f(v);", "return swing_fn(g, f, n - 1, w);"]]
    ["int a = swing_fn(fn_1, fn_2, 5, 5);", say "{a}"] [after5 [1, 2, 1, 2, 1]],
  simple "higher_takes_higher" [applyFn, twiceFn, fn "int with_fn(int*(int*(int), int) h, int*(int) f, int v)" ["return h(f, v);"]]
    ["int a = with_fn(apply_fn, fn_1, 5);", "int b = with_fn(twice_fn, fn_2, 5);", say "{a} {b}"] [s!"{after5 [1]} {after5 [2, 2]}"],
  simple "higher_returns_param" [fn "Fn1 either_fn(int*(int) f, int*(int) g, bool first)" ["if (first) { return f; }", "return g;"]]
    ["int*(int) a = either_fn(fn_1, fn_2, true);", "int*(int) b = either_fn(fn_1, fn_2, false);", "int x = a(5);", "int y = b(5);", say "{x} {y}"] [s!"{after5 [1]} {after5 [2]}"],
  simple "higher_result_passed" [applyFn, pickFn] ["int a = apply_fn(pick_fn(2), 5);", "int b = apply_fn(pick_fn(3), 5);", say "{a} {b}"] [s!"{after5 [2]} {after5 [3]}"],
  simple "higher_array_param" [fn "int all_fn(Fn1[3] fs, int v)" ["int w = v;", "for (int i = 0; i < 3; i++) {", "    int*(int) f = fs[i];", "    w = f(w);", "}", "return w;"]]
    ["int*(int)[3] fs = [fn_2, fn_4, fn_1];", "int a = all_fn(fs, 5);", say "{a}"] [after5 [2, 4, 1]],
  simple "higher_struct_param" [holderDecl, fn "int hold_fn(Holder h, int v)" ["int*(int) f = h.f;", "return h.f(f(v));"]]
    [s!"Holder a = {holder "fn_2" 71};", "int x = hold_fn(a, 5);", "a.f = fn_3;", "int y = hold_fn(a, 5);", say "{x} {y}"] [s!"{after5 [2, 2]} {after5 [3, 3]}"],
  simple "higher_struct_pointer_param" [holderDecl, fn "void set_fn(Holder* p, int*(int) f)" ["p->f = f;"]]
    [s!"Holder a = {holder "fn_2" 71};", "set_fn(&a, fn_3);", "int x = a.f(5);", say "{x} {a.before} {a.after}"] [s!"{after5 [3]} 71 72"],
  simple "higher_method"
    ["struct Button { string label; int*(int) action; long clicks; }",
     "\n".intercalate (braces "impl Button" (braces "self(string label, int*(int) action)" ["self.label = label;", "self.action = action;", "self.clicks = 0;"] ++
        braces "int press(int v)" ["self.clicks = self.clicks + 1;", "return self.action(v);"] ++ braces "int press_bound(int v)" ["int*(int) f = self.action;", "return f(v);"] ++
        braces "void change(int*(int) action)" ["self.action = action;"] ++ braces "int*(int) current()" ["return self.action;"] ++
        braces "int press_with(int*(int) before, int v)" ["return self.action(before(v));"]))]
    ["Button b(\"ok\", fn_1);", "int x = b.press(5);", "b.change(fn_2);", "int y = b.press(5);", "int z = b.press_bound(5);", "int*(int) f = b.current();", "int u = f(5);", "int w = b.press_with(fn_3, 5);",
     say "{b.label} {b.clicks} {x} {y} {z} {u} {w}"]
    [s!"ok 2 {after5 [1]} {after5 [2]} {after5 [2]} {after5 [2]} {after5 [3, 2]}"],
  simple "higher_interface_method"
    ["interface Runner { int go(int*(int) f, int v); }", "struct Plain { int base; }", "struct Doubled { int base; }",
     "impl Plain for Runner {\n    int go(int*(int) f, int v) {\n        return f(v);\n    }\n}", "impl Doubled for Runner {\n    int go(int*(int) f, int v) {\n        return f(f(v));\n    }\n}",
     fn "int start_fn(Runner r, int*(int) f, int v)" ["return r.go(f, v);"]]
    ["Plain p = Plain{base: 1};", "Doubled d = Doubled{base: 2};", "int a = start_fn(p, fn_1, 5);", "int b = start_fn(d, fn_2, 5);", say "{a} {b}"] [s!"{after5 [1]} {after5 [2, 2]}"],
  simple "higher_generic" [fn "<T, U> U convert_fn(T v, U*(T) f)" ["return f(v);"], fn "string text_fn(int v)" ["return \"t{v}\";"], fn "int length_fn(string s)" ["return s.len() as int;"]]
    ["int a = convert_fn(5, fn_1);", "string b = convert_fn(7, text_fn);", "int c = convert_fn(\"abc\", length_fn);", say "{a} {b} {c}"] [s!"{after5 [1]} t7 3"],
  -- グローバル変数へ入れた関数を、別の関数が呼び出す
  simple "higher_handler" ["Fn1 g_handler = fn_1;", fn "void install_fn(int*(int) f)" ["g_handler = f;"], fn "int fire_fn(int v)" ["return g_handler(v);"]]
    ["int a = fire_fn(5);", "install_fn(fn_2);", "int b = fire_fn(5);", "install_fn((int v) => v * 10 + 7);", "int c = fire_fn(5);", say "{a} {b} {c}"] [s!"{after5 [1]} {after5 [2]} 57"],
  -- `static` 変数の値は、次の呼び出しまで残る
  simple "higher_static_kept" [fn "int turn_fn(int v)" ["static Fn1 next = fn_1;", "int r = next(v);", "if (v == 5) {", "    next = fn_2;", "} else {", "    next = fn_3;", "}", "return r;"]]
    ["int a = turn_fn(5);", "int b = turn_fn(6);", "int c = turn_fn(5);", "int d = turn_fn(5);", say "{a} {b} {c} {d}"] ["51 62 53 52"],
  simple "higher_void"
    ["struct Logger { long before; void*(int) out; long after; }", fn "void loud_fn(int v)" [say "loud {v}"], fn "void quiet_fn(int v)" [say "quiet {v}"], fn "void send_fn(void*(int) f, int v)" ["f(v);", "f(v + 1);"]]
    ["send_fn(loud_fn, 1);", "send_fn(quiet_fn, 3);", "Logger g = Logger{before: 21, out: loud_fn, after: 22};", "g.out(5);", "(g.out)(6);", "g.out = quiet_fn;", "g.out(7);", say "{g.before} {g.after}"]
    ["loud 1", "loud 2", "quiet 3", "quiet 4", "loud 5", "loud 6", "quiet 7", "21 22"],
  simple "higher_defer" [fn "void bye_fn(int v)" [say "bye {v}"], fn "void leave_fn(void*(int) f)" ["defer f(1);", "f(2);", say "leaving"]] ["leave_fn(bye_fn);"] ["bye 2", "leaving", "bye 1"],
  -- 呼び出しの結果を、条件、添字、ほかの呼び出しの引数、`match` の値に使う
  simple "higher_in_expressions" [fn "int add_fn(int a, int b, int c)" ["return a * 10000 + b * 100 + c;"],
      fn "void use_fn(int*(int) f, int*(int) g)" ["if (f(5) == 51) { println(\"if\"); }", "int[60] xs;", "xs[g(3)] = 9;", say "{xs[31]} {xs[32]} {xs[33]}", "int n = 0;", "while (f(n) < 40) { n++; }", say "{n}",
        "int s = add_fn(f(1), g(2), f(g(3)));", say "{s}", "int t = f(1) + g(2) * 2;", say "{t}", "int key = g(4);", "match (key) { 41 => { println(\"one\"); } 42 => { println(\"two\"); } _ => { println(\"other\"); } }"]]
    ["use_fn(fn_1, fn_2);"] ["if", "0 9 0", "4", s!"{11 * 10000 + 22 * 100 + 321}", s!"{11 + 44}", "two"]]

/-! ## ゼロ値と `null` -/

/-- `null` でなければ呼び出し、`null` なら `-1` を返す関数 -/
def safeFn : String := fn "int safe_fn(int*(int) f, int v)" ["if (f != null) { return f(v); }", "return -1;"]

def nullCases : List ExecCase := [
  simple "null_local" [] ["int*(int) f;", say "{f == null} {f != null}", "f = fn_1;", say "{f == null} {f != null} {f(5)}"] ["true false", s!"false true {after5 [1]}"],
  simple "null_field" [holderDecl] ["Holder h;", say "{h.f == null} {h.before} {h.after}", "h.f = fn_2;", say "{h.f == null} {h.before} {h.after} {h.f(5)}"] ["true 0 0", s!"false 0 0 {after5 [2]}"],
  simple "null_array" [] ["int*(int)[3] fs;", say "{fs[0] == null} {fs[1] == null} {fs[2] == null}", "fs[1] = fn_2;", say "{fs[0] == null} {fs[1] == null} {fs[2] == null}", "int*(int) f = fs[1];", say "{f(5)}"]
    ["true true true", "true false true", after5 [2]],
  simple "null_global_field" ["struct NullBox { long before; int*(int) f; long after; } g_null_box;"]
    [say "{g_null_box.f == null}", "g_null_box.f = fn_3;", say "{g_null_box.f == null} {g_null_box.f(5)} {g_null_box.before} {g_null_box.after}"] ["true", s!"false {after5 [3]} 0 0"],
  simple "null_static" [fn "int stored_fn(int v)" ["static Fn1 f;", "if (f == null) {", "    f = fn_4;", "    return -1;", "}", "return f(v);"]] ["int a = stored_fn(5);", "int b = stored_fn(5);", say "{a} {b}"] [s!"-1 {after5 [4]}"],
  simple "null_assigned" ["Fn1 g_maybe = null as Fn1;", holderDecl]
    [say "{g_maybe == null}", "g_maybe = fn_1;", say "{g_maybe == null} {g_maybe(5)}", "g_maybe = null as Fn1;", say "{g_maybe == null}", s!"Holder h = {holder "fn_2" 71};", "h.f = null as Fn1;",
     say "{h.f == null} {h.before} {h.after}", "h.f = fn_3;", say "{h.f == null} {h.f(5)}"]
    ["true", s!"false {after5 [1]}", "true", "true 71 72", s!"false {after5 [3]}"],
  simple "null_literal_field" [holderDecl] [s!"Holder h = {holder "null" 71};", say "{h.f == null} {h.before} {h.after}"] ["true 71 72"],
  simple "null_argument" [safeFn, holderDecl] ["Holder h;", "int a = safe_fn(h.f, 5);", "int b = safe_fn(null as Fn1, 5);", "int c = safe_fn(fn_2, 5);", say "{a} {b} {c}"] [s!"-1 -1 {after5 [2]}"]]

/-! ## キャプチャしないラムダ -/

def lambdaCases : List ExecCase := [
  simple "lambda_immediate" [] ["int a = ((int x) => x * 2)(21);", say "{a}"] ["42"],
  simple "lambda_block" [] ["int*(int) f = (int v) => {", "    int w = v * 10;", "    if (w > 60) { return w + 1; }", "    return w + 2;", "};", say "{f(5)} {f(7)}"] ["52 71"],
  simple "lambda_reassigned" [] ["int*(int) f = (int v) => v * 10 + 1;", "int a = f(5);", "f = (int v) => v * 10 + 2;", "int b = f(5);", "f = fn_3;", "int c = f(5);", "f = (int v) => v * 10 + 4;", "int d = f(5);", say "{a} {b} {c} {d}"]
    ["51 52 53 54"],
  simple "lambda_const" [] ["const int*(int) f = (int v) => v * 10 + 1;", say "{f(5)}"] ["51"],
  simple "lambda_argument" [applyFn, twiceFn] ["int a = apply_fn((int v) => v + 100, 5);", "int b = twice_fn((int v) => { return v * 3; }, 5);", say "{a} {b}"] ["105 45"],
  simple "lambda_returned" [fn "Fn1 maker_fn(int k)" ["if (k == 1) { return (int v) => v * 10 + 1; }", "return (int v) => v * 10 + 2;"]]
    ["int*(int) f = maker_fn(1);", "int*(int) g = maker_fn(2);", say "{f(5)} {g(5)}"] ["51 52"],
  simple "lambda_places" [holderDecl, "Fn1 g_lambda = (int v) => v * 10 + 1;", "Fn1[2] g_lambdas = [(int v) => v * 10 + 2, (int v) => v * 10 + 3];"]
    ["Holder h = Holder{before: 71, f: (int v) => v * 10 + 4, after: 72};", "int*(int)[2] fs = [(int v) => v * 10 + 5, (int v) => v * 10 + 6];", "static Fn1 kept = (int v) => v * 10 + 7;",
     "int*(int) a = g_lambdas[0];", "int*(int) b = g_lambdas[1];", "int*(int) c = fs[0];", "int*(int) d = fs[1];",
     say "{g_lambda(5)} {a(5)} {b(5)} {h.f(5)} {c(5)} {d(5)} {kept(5)} {h.before} {h.after}"] ["51 52 53 54 55 56 57 71 72"],
  simple "lambda_types" ["struct Spot { long x; string s; }", "typedef SpotFn = Spot*(long);"]
    ["string*(string) f = (string s) => s + \"!\";", "double*(double, double) g = (double a, double b) => a * b;", "long*(long) h = (long v) => v * 3;", "bool*(char) p = (char c) => c == 'q';",
     "SpotFn m = (long v) => Spot{x: v + 1, s: \"m\"};", "long big = 5000000000;", "string r0 = f(\"ab\");", "double r1 = g(1.5, 2.5);", "long r2 = h(big);", "bool r3 = p('q');", "Spot r4 = m(big);",
     say "{r0} {r1} {r2} {r3} {r4.x}{r4.s}"] ["ab! 3.75 15000000000 true 5000000001m"],
  simple "lambda_void" [] ["void*(int) f = (int x) => {", "    " ++ say "Value: {x}", "};", "f(42);"] ["Value: 42"],
  simple "lambda_cast" [] ["int*(int) f = (int v) => v * 10 + 1;", "void* p = f as void*;", "int*(int) g = p as Fn1;", say "{g(5)}"] ["51"]]

/-! ## enumのペイロードとユニオンの変種 -/

/-- 関数ポインタのペイロードを持つenum -/
def taskDecl : String := "enum Task { Idle, Run(Fn1), Number(int) }"

/-- 番号 `1` から `4` は関数、それより大きい数は `Number`、`0` は `Idle` になる値を作る関数 -/
def taskFn : List String := [pickFn, taskDecl, fn "Task task_fn(int n)" ["if (n == 0) { return Task::Idle; }", "if (n > 4) { return Task::Number(n); }", "return Task::Run(pick_fn(n));"]]

/-- 3つの値で関数 `use_…` を呼び出して、結果を出力する文 -/
def threeTasks (f : String) : List String :=
  ["Task t1 = task_fn(1);", "Task t2 = task_fn(2);", "Task t3 = task_fn(70);", s!"int a = {f}(t1);", s!"int b = {f}(t2);", s!"int c = {f}(t3);", say "{a} {b} {c}"]

def payloadCases : List ExecCase := [
  simple "payload_statement" (taskFn ++ [fn "int statement_fn(Task t)" ["match (t) {", "    Task::Run(f) => { return f(5); }", "    Task::Number(n) => { return n; }", "    Task::Idle => { return 0; }", "}", "return -1;"]])
    (threeTasks "statement_fn") ["51 52 70"],
  simple "payload_bound" (taskFn ++ [fn "int bound_fn(Task t)" ["match (t) {", "    Task::Run(f) => {", "        int*(int) g = f;", "        return g(f(5));", "    }", "    Task::Number(n) => { return n; }", "    Task::Idle => { return 0; }", "}", "return -1;"]])
    (threeTasks "bound_fn") ["511 522 70"],
  simple "payload_passed" (taskFn ++ [applyFn, fn "int passed_fn(Task t)" ["return match (t) {", "    Task::Run(f) => apply_fn(f, 5),", "    Task::Number(n) => n,", "    Task::Idle => 0,", "};"]])
    (threeTasks "passed_fn") ["51 52 70"],
  simple "payload_stored" (taskFn ++ [holderDecl, fn "int stored_task_fn(Task t)" ([s!"Holder h = {holder "fn_4" 71};"] ++ ["match (t) {", "    Task::Run(f) => { h.f = f; }", "    Task::Number(n) => { h.before = n; }", "    Task::Idle => { h.after = 0; }", "}",
      say "{h.before} {h.after}", "return h.f(5);"])])
    (threeTasks "stored_task_fn") ["71 72", "71 72", "70 72", "51 52 54"],
  simple "payload_loop" taskFn ["for (int i = 0; i < 6; i++) {", "    Task t = task_fn(i);", "    match (t) {", "        Task::Run(f) => { println(\"{i} {f(i)}\"); }", "        Task::Number(n) => { println(\"{i} number {n}\"); }", "        Task::Idle => { println(\"{i} idle\"); }", "    }", "}"]
    ["0 idle", "1 11", "2 22", "3 33", "4 44", "5 number 5"],
  -- 分岐の中で、関数の名前からenumの値を作る
  simple "payload_built_in_branch" [taskDecl, fn "int built_fn(int k)" ["Task t = Task::Idle;", "if (k == 1) {", "    t = Task::Run(fn_1);", "} else if (k == 2) {", "    t = Task::Run(fn_2);", "}",
      "match (t) {", "    Task::Run(f) => { return f(5); }", "    Task::Number(n) => { return n; }", "    Task::Idle => { return 0; }", "}", "return -1;"]]
    ["int a = built_fn(1);", "int b = built_fn(2);", "int c = built_fn(3);", say "{a} {b} {c}"] ["51 52 0"],
  simple "payload_option" [pickFn, fn "Option<Fn1> find_fn(int k)" ["if (k > 2) { return Option::None; }", "return Option::Some(pick_fn(k));"],
      fn "int option_fn(int k)" ["Option<Fn1> o = find_fn(k);", "match (o) {", "    Option::Some(f) => { return f(5); }", "    Option::None => { return 0; }", "}", "return -1;"],
      fn "Option<int> tried_fn(int k)" ["int*(int) f = find_fn(k)?;", "return Option::Some(f(6));"]]
    ["int a = option_fn(1);", "int b = option_fn(2);", "int c = option_fn(3);", say "{a} {b} {c}", "Option<Fn1> o = find_fn(2);", "int*(int) f = o.unwrap();", "Option<int> d = tried_fn(1);", "Option<int> e = tried_fn(3);",
     say "{f(5)} {d.unwrap_or(-1)} {e.unwrap_or(-1)}"] ["51 52 0", "52 61 -1"],
  simple "payload_result" [pickFn, fn "Result<Fn1, string> search_fn(int k)" ["if (k > 2) { return Result::Err(\"no {k}\"); }", "return Result::Ok(pick_fn(k));"]]
    ["for (int k = 1; k < 4; k++) {", "    Result<Fn1, string> r = search_fn(k);", "    match (r) {", "        Result::Ok(f) => { println(\"{k} {f(5)}\"); }", "        Result::Err(e) => { println(e); }", "    }", "}"] ["1 51", "2 52", "no 3"],
  simple "payload_union" ["typedef Entry = int | int*(int);", fn "int entry_fn(Entry e)" ["if (e is int) {", "    int n = e as int;", "    return n;", "}", "int*(int) f = e as int*(int);", "return f(5);"]]
    ["Entry a = 7;", "Entry b = fn_2;", "int x = entry_fn(a);", "int y = entry_fn(b);", "b = 8;", "int z = entry_fn(b);", say "{x} {y} {z}"] ["7 52 8"]]

/-- `match` の式の腕と、腕の条件で、束縛した関数ポインタを呼び出す検査 -/
def payloadExprCases : List ExecCase := [
  simple "payload_arm_call" (taskFn ++ [fn "int arm_fn(Task t)" ["return match (t) {", "    Task::Run(f) => f(5),", "    Task::Number(n) => n,", "    Task::Idle => 0,", "};"]]) (threeTasks "arm_fn") ["51 52 70"],
  simple "payload_guard_call" (taskFn ++ [fn "int guard_fn(Task t)" ["match (t) {", "    Task::Run(f) if f(5) == 51 => { return 1; }", "    Task::Run(g) => { return 2; }", "    Task::Number(n) => { return n; }", "    Task::Idle => { return 0; }", "}", "return -1;"]])
    (threeTasks "guard_fn") ["1 2 70"]]

/-! ## `for-in` で取り出した要素 -/

def eachCases : List ExecCase := [
  simple "each_inferred" [] ["int*(int)[3] fs = [fn_2, fn_1, fn_3];", "int v = 5;", "for (f in fs) {", "    v = f(v);", "}", say "{v}"] [after5 [2, 1, 3]],
  simple "each_alias" [] ["int*(int)[3] fs = [fn_2, fn_1, fn_3];", "int v = 5;", "for (Fn1 f in fs) {", "    v = f(v);", "    f = fn_4;", "}", "int*(int) g = fs[0];", say "{v} {g(5)}"] [s!"{after5 [2, 1, 3]} {after5 [2]}"]]

/-! ## 関数ポインタを持つ値の複製 -/

def copiedCases : List ExecCase := [
  simple "copied_struct" [holderDecl] [s!"Holder a = {holder "fn_1" 71};", "Holder b = a;", "b.f = fn_2;", "b.before = 1;", "Holder c = b;", "a.f = fn_3;", say "{a.f(5)} {b.f(5)} {c.f(5)} {a.before} {b.before} {c.before} {c.after}"]
    [s!"{after5 [3]} {after5 [2]} {after5 [2]} 71 1 1 72"],
  simple "copied_array" [] ["int*(int)[3] a = [fn_1, fn_2, fn_3];", "int*(int)[3] b = a;", "b[1] = fn_4;", "a[0] = fn_3;", "for (int i = 0; i < 3; i++) {", "    int*(int) f = a[i];", "    int*(int) g = b[i];", "    println(\"{f(5)} {g(5)}\");", "}"]
    [s!"{after5 [3]} {after5 [1]}", s!"{after5 [2]} {after5 [4]}", s!"{after5 [3]} {after5 [3]}"],
  simple "copied_argument" [holderDecl, fn "int altered_fn(Holder h, int v)" ["h.f = fn_4;", "return h.f(v);"]] [s!"Holder a = {holder "fn_1" 71};", "int x = altered_fn(a, 5);", say "{x} {a.f(5)}"] [s!"{after5 [4]} {after5 [1]}"],
  simple "copied_result" [holderDecl, fn "Holder made_fn(int*(int) f, long k)" ["Holder h = Holder{before: k, f: f, after: k + 1};", "return h;"]]
    ["Holder a = made_fn(fn_1, 11);", "Holder b = made_fn(fn_2, 21);", say "{a.f(5)} {a.before} {a.after} {b.f(5)} {b.before} {b.after}"] [s!"{after5 [1]} 11 12 {after5 [2]} 21 22"],
  simple "copied_nested" [holderDecl, "struct Pack { Holder[2] hs; int*(int) extra; }"]
    [s!"Pack p = Pack\{hs: [{holder "fn_1" 11}, {holder "fn_2" 21}], extra: fn_3};", "Pack q = p;", "q.hs[1].f = fn_4;", "p.extra = fn_1;", say "{p.hs[0].f(5)} {p.hs[1].f(5)} {p.extra(5)} {q.hs[0].f(5)} {q.hs[1].f(5)} {q.extra(5)}"]
    [s!"{after5 [1]} {after5 [2]} {after5 [1]} {after5 [1]} {after5 [4]} {after5 [3]}"]]

end CmVerify.Items.Cm.Call04
