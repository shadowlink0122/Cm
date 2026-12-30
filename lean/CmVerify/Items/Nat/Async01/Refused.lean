import CmVerify.Items.Nat.Async01.Program

/-!
# 拒否するのが正しいプログラム

`async` の関数か、`await` の式を使うプログラムを、書く場所と形を変えて並べる。
どれも、`async` と `await` を除けば、文法と型の誤りが無いプログラムである（`grammarForms` だけは、文法で書けない形である）。

- `functions`: `async` を書く関数の形（呼び方、修飾子、名前空間、モジュール）
- `results`: 戻り値の型と仮引数（`async` だけの形と、`await` だけの形）
- `callees`: `await` する呼び出しの相手
- `places`: `await` を書く場所
- `optimized`: 最適化が、呼び出しや参照を取り除けるかもしれない形
- `generics`: ジェネリクスの関数の `async` と、ジェネリクスの本体の中の `await`
- `uncalled`: どこからも呼ばれない関数
- `dropped`: 実行されないことが決まっている場所と、値を求めない場所
- `values`: 関数の呼び出しでない式の `await`
- `declarations`: 関数でない宣言と、`constexpr` の関数の前の `async`
- `grammarForms`: `async` を書けない場所
-/

namespace CmVerify.Items.Nat.Async01

/--
戻り値の型と仮引数を変えた関数 `make` を、`main` から呼ぶ2つのプログラム（`body` では、`make` の呼び出しに `await` を付けておく）。
`async` の印と `await` の印のどちらかが消える誤りを、もう片方が隠さないように、片方だけを書く。

- `return_`: `make` を `async` にして、`await` を書かずに呼ぶ
- `result_`: `make` を普通の関数にして、`await` を付けて呼ぶ
-/
def returning (tag type params value : String) (body : List String) (decls : List String := []) : List Program :=
  let make := s!"{type} make({params}) \{\n    {value}\n}"
  [program s!"return_{tag}" (decls ++ ["async " ++ make]) (body.map (·.replace "await " "")),
    program s!"result_{tag}" (decls ++ [make]) body]

/-- `module lib;` の中身を `lib.cm` に置いたプログラム -/
def imported (tag items : String) (lib body : List String) (want : Want := .refuse) : Program :=
  { tag, want
    source := s!"import std::io::println;\nimport ./lib{items};\n\n{mainOf body}\n"
    files := [("lib.cm", "module lib;\n\n" ++ "\n\n".intercalate lib ++ "\n")] }

def functions : List Program := [
  program "call_await" [soon] ["int x = await soon();", out "x"],
  program "call_plain" [soon] ["int x = soon();", out "x"],
  program "call_statement" ["async void work() {\n    println(\"work\");\n}"] ["work();"],
  program "call_statement_await" ["async void work() {\n    println(\"work\");\n}"] ["await work();"],
  program "call_arguments" ["async int add(int a, long b = 2) {\n    return a + (b as int);\n}"] [out "add(1)"],
  program "call_chain" [soon, "async int middle() {\n    return await soon() + 1;\n}", "async int last() {\n    return await middle() + 1;\n}"] [out "await last()"],
  program "call_chain_inner" [soon, "int middle() {\n    return soon() + 1;\n}"] [out "middle()"],
  program "call_recursion" ["async int down(int n) {\n    if (n == 0) {\n        return 0;\n    }\n    return down(n - 1) + 1;\n}"] [out "down(3)"],
  program "call_text" [soon] ["string s = \"v={soon() + 1}\";", "println(s);"],
  program "call_global" [soon, "int start = soon();"] [out "start"],
  program "call_pointer" ["async int echo(int v) {\n    return v;\n}"] ["int*(int) f = echo;", out "f(5)"],
  program "call_pointer_argument" ["async int echo(int v) {\n    return v;\n}", "int apply(int*(int) f) {\n    return f(6);\n}"] [out "apply(echo)"],
  program "call_pointer_map" ["async int echo(int v) {\n    return v;\n}"] ["int[] xs = [1, 2];", "int[] ys = xs.map(echo);", out "ys[1]"],
  whole "main_int" ["async int main() {\n    return 0;\n}"],
  whole "main_void" ["async void main() {\n    println(\"ok\");\n}"],
  whole "main_static" ["static async int main() {\n    return 0;\n}"],
  whole "main_await" [soon, "async int main() {\n    println(\"{await soon()}\");\n    return 0;\n}"],
  program "modifier_static" ["static " ++ soon] [out "soon()"],
  program "modifier_inline" ["inline " ++ soon] [out "soon()"],
  program "modifier_static_inline" ["static inline " ++ soon] [out "soon()"],
  program "modifier_target" ["#[target(native)]\n" ++ soon] [out "soon()"],
  program "export_called" ["export " ++ soon] [out "soon()"],
  program "export_uncalled" ["export " ++ soon] ["println(\"ok\");"],
  program "export_await_uncalled" [four, "export int shown() {\n    return await four();\n}"] ["println(\"ok\");"],
  program "scope_namespace" ["namespace net {\n    async int soon() {\n        return 4;\n    }\n}"] [out "net::soon()"],
  program "scope_nested" ["namespace net {\n    namespace tcp {\n        async int soon() {\n            return 4;\n        }\n    }\n}"] [out "net::tcp::soon()"],
  imported "scope_module" "" ["export " ++ soon] [out "lib::soon()"],
  imported "scope_module_uncalled" "" ["export " ++ soon, "export int two() {\n    return 2;\n}"] [out "lib::two()"],
  imported "scope_module_item" "::{soon}" ["export " ++ soon] [out "soon()"],
  imported "scope_module_all" "::*" ["export " ++ soon] [out "soon()"],
  imported "scope_module_private" "::{two}" [soon, "export int two() {\n    return soon() - 2;\n}"] [out "two()"]]

def results : List Program := List.flatten [
  returning "void" "void" "int* p" "*p = 3;" ["int n = 0;", "await make(&n);", "println(\"done\");"],
  returning "tiny" "tiny" "" "return -7;" ["tiny n = await make();", out "n"],
  returning "ulong" "ulong" "ulong n" "return n;" ["ulong big = 5000000001;", "ulong n = await make(big);", out "n"],
  returning "double" "double" "double a, double b" "return a * b;" ["double d = await make(1.5, 2.0);", out "d"],
  returning "bool" "bool" "" "return true;" ["bool b = await make();", out "b"],
  returning "string" "string" "string s" "return s + \"!\";" ["string s = await make(\"a\");", "println(s);"],
  returning "struct" "Pair" "long a" "return Pair{a: a, b: 2, c: 3};" ["Pair p = await make(1);", out "p.a"] ["struct Pair {\n    long a;\n    long b;\n    long c;\n}"],
  returning "slice" "int[]" "" "int[] xs = [1, 2];\n    return xs;" ["int[] xs = await make();", out "xs.len()"],
  returning "option" "Option<int>" "" "return Option::Some(3);" ["Option<int> o = await make();", out "o.unwrap_or(0)"],
  returning "pointer" "int*" "int* p" "return p;" ["int n = 3;", "int* p = await make(&n);", out "*p"]]

def callees : List Program := [
  program "callee_function" [four] ["int x = await four();", out "x"],
  program "callee_method" cell ["Cell c = Cell{v: 3};", out "await c.get()"],
  program "callee_static" cell [out "await Cell::twice(3)"],
  program "callee_chain" ["struct Step {\n    int v;\n}", "impl Step {\n    Step next() {\n        return Step{v: self.v + 1};\n    }\n}"] ["Step s = Step{v: 1};", "Step t = (await s.next()).next();", out "t.v"],
  program "callee_interface" (["interface Named {\n    int id();\n}", "struct Dog {\n    int v;\n}", "impl Dog for Named {\n    int id() {\n        return self.v;\n    }\n}"]) ["Dog d = Dog{v: 3};", "Named n = d;", out "await n.id()"],
  program "callee_pointer" [echo] ["int*(int) f = echo;", out "await f(5)"],
  program "callee_lambda" [] ["int*(int) f = (int v) => v + 1;", out "await f(5)"],
  program "callee_constructor" ["struct Res {\n    int v;\n}", "impl Res {\n    self(int v) {\n        self.v = v;\n    }\n}"] ["Res r = await Res(3);", out "r.v"],
  program "callee_generic" ["<T> T same(T v) {\n    return v;\n}"] [out "await same(3)"],
  program "callee_generic_method" ["struct Box<T> {\n    T v;\n}", "impl<T> Box<T> {\n    T get() {\n        return self.v;\n    }\n}"] ["Box<int> b = Box<int>{v: 1};", out "await b.get()"],
  program "callee_constexpr" ["constexpr int square(int n) {\n    return n * n;\n}"] [out "await square(3)"],
  program "callee_extern" ["use libc {\n    int abs(int n);\n}"] [out "await abs(-3)"],
  program "callee_primitive" ["impl int {\n    int twice() {\n        return self * 2;\n    }\n}"] ["int n = 3;", out "await n.twice()"],
  program "callee_derived" ["struct Point with Clone {\n    int x;\n}"] ["Point p = Point{x: 3};", "Point q = await p.clone();", out "q.x"],
  program "callee_text_len" [] ["string s = \"abc\";", out "await s.len()"],
  program "callee_text_part" [] ["string s = \"abc\";", "string t = await s.substring(0, 1);", "println(t);"],
  program "callee_map" [] ["int[] xs = [1, 2];", "int[] ys = await xs.map((int v) => v * 2);", out "ys[1]"],
  -- 組み込みの関数とメソッドの呼び出し（専用の処理か、式に置き換えられるもの）
  program "builtin_println" [] ["await println(\"x\");"],
  program "builtin_slice_len" [] ["int[] xs = [1, 2];", out "await xs.len()"],
  program "builtin_slice_push" [] ["int[] xs = [1, 2];", "await xs.push(3);", out "xs.len()"],
  program "builtin_slice_pop" [] ["int[] xs = [1, 2];", "int x = await xs.pop();", out "x"],
  program "builtin_array_len" [] ["int[3] xs = [1, 2, 3];", out "await xs.len()"],
  program "builtin_option_unwrap" [] ["Option<int> o = Option::Some(3);", "int x = await o.unwrap_or(0);", out "x"],
  program "builtin_result_unwrap" ["Result<int, string> half(int n) {\n    return Result::Ok(n / 2);\n}"] [out "await half(8).unwrap_or(0)"]]

/-- `four` を `await` する式を、`main` の中に書いたプログラム -/
def place (tag : String) (body : List String) (decls : List String := [four]) : Program := program s!"place_{tag}" decls body

def places : List Program := [
  place "statement" ["await four();", "println(\"ok\");"],
  place "assign" ["int x = 1;", "x = await four();", out "x"],
  place "compound" ["int x = 1;", "x += await four();", out "x"],
  place "const" ["const int x = await four();", out "x"],
  place "static" ["static int x = await four();", out "x"],
  program "place_global" [four, "int start = await four();"] [out "start"],
  program "place_return" [four, "int relay() {\n    return await four();\n}"] [out "relay()"],
  place "argument" [out "echo(await four())"] [four, echo],
  program "place_default" [four, "int pick(int n = await four()) {\n    return n;\n}"] [out "pick()"],
  place "binary_left" [out "await four() + 1"],
  place "binary_right" [out "1 - await four()"],
  place "negate" [out "-await four()"],
  place "cast" ["long x = await four() as long;", out "x"],
  place "paren" [out "await (four())"],
  place "twice" [out "await await four()"],
  place "field" ["Cell c = Cell{v: await four()};", out "c.v"] (four :: cell),
  place "element" ["int[2] xs = [1, await four()];", out "xs[1]"],
  place "index" ["int[5] xs = [1, 2, 3, 4, 5];", out "xs[await four()]"],
  place "text" ["string s = \"v={await four()}\";", "println(s);"],
  place "text_format" [out "await four():04"],
  place "text_raw" ["println(`${await four()}`);"],
  place "if" ["if (await four() == 4) {", "    println(\"yes\");", "}"],
  place "and" ["bool b = true;", "if (b && await four() == 4) {", "    println(\"yes\");", "}"],
  place "branch" ["int n = 2;", "if (n > 1) {", "    n = await four();", "} else {", "    n = 0;", "}", out "n"],
  place "ternary" ["bool b = true;", "int x = b ? (await four()) : 0;", out "x"],
  place "while" ["int n = 0;", "while (n < await four()) {", "    n++;", "}", out "n"],
  place "for" ["for (int i = 0; i < 3; i = await echo(i + 1)) {", "    println(\"{i}\");", "}"] [echo],
  place "loop" ["int n = 0;", "for (int i = 0; i < 3; i++) {", "    n += await four();", "}", out "n"],
  place "for_in" ["for (int x in await list()) {", "    println(\"{x}\");", "}"] ["int[] list() {\n    int[] xs = [1, 2];\n    return xs;\n}"],
  place "switch" ["switch (await four()) {", "    case(4) {", "        println(\"four\");", "    }", "    else {", "        println(\"else\");", "    }", "}"],
  place "match_subject" ["int x = match (await four()) {", "    4 => 1,", "    _ => 0,", "};", out "x"],
  place "match_arm" ["int n = 2;", "int x = match (n) {", "    2 => await four(),", "    _ => 0,", "};", out "x"],
  place "match_guard" ["int n = 2;", "int x = match (n) {", "    2 if await four() == 4 => 1,", "    _ => 0,", "};", out "x"],
  place "defer" ["defer await four();", "println(\"ok\");"],
  place "must" ["must {", "    await four();", "}", "println(\"ok\");"],
  program "place_try" ["Result<int, string> half(int n) {\n    return Result::Ok(n / 2);\n}", "Result<int, string> quarter(int n) {\n    int h = (await half(n))?;\n    return half(h);\n}"] ["Result<int, string> r = quarter(8);", out "r.unwrap_or(0)"],
  place "lambda" ["int*(int) f = (int v) => await Cell::twice(v);", out "f(5)"] cell,
  place "lambda_block" ["int*(int) f = (int v) => {", "    int r = await Cell::twice(v);", "    return r;", "};", out "f(5)"] cell,
  place "lambda_map" ["int[] xs = [1, 2];", "int k = 10;", "int[] ys = xs.map((int v) => (await Cell::twice(v)) + k);", out "ys[1]"] cell,
  program "place_method" [four, "struct Late {\n    int v;\n}", "impl Late {\n    int get() {\n        return self.v + await four();\n    }\n}"] ["Late l = Late{v: 1};", out "l.get()"],
  program "place_constructor" [four, "struct Late {\n    int v;\n}", "impl Late {\n    self() {\n        self.v = await four();\n    }\n}"] ["Late l();", out "l.v"],
  program "place_destructor" [four, "struct Late {\n    int v;\n}", "impl Late {\n    ~self() {\n        await four();\n    }\n}"] ["Late l = Late{v: 1};", out "l.v"],
  program "place_operator" [four, "struct Late {\n    int v;\n}", "impl Late {\n    operator Late +(Late o) {\n        return Late{v: o.v + await four()};\n    }\n}"] ["Late l = Late{v: 1};", "Late m = l + l;", out "m.v"],
  program "place_constexpr" [four, "constexpr int more(int n) {\n    return n + await four();\n}"] [out "more(1)"]]

def optimized : List Program := [
  program "level_false" [four] ["if (false) {", "    println(\"{await four()}\");", "}", "println(\"ok\");"],
  program "level_const" [four, "const bool DEBUG = false;"] ["if (DEBUG) {", "    println(\"{await four()}\");", "}", "println(\"ok\");"],
  program "level_known" [soon] ["int n = 3;", "if (n > 5) {", "    println(\"{soon()}\");", "}", "println(\"ok\");"],
  program "level_and" [four] ["if (false && await four() == 4) {", "    println(\"no\");", "}", "println(\"ok\");"],
  program "level_ternary" [four] ["int x = true ? 1 : (await four());", out "x"],
  program "level_loop" [soon] ["while (false) {", "    println(\"{soon()}\");", "}", "println(\"ok\");"],
  program "level_result" [four] ["int x = await four();", "println(\"ok\");"],
  program "level_tail" ["int down(int n) {\n    if (n == 0) {\n        return 7;\n    }\n    return await down(n - 1);\n}"] [out "down(3)"],
  program "level_ignored" ["async int echo(int v) {\n    return v;\n}", "int ignore(int*(int) f) {\n    return 6;\n}"] [out "ignore(echo)"],
  -- 参照する文が最適化で消えると、`async` の関数も残らない
  program "level_pointer" ["async int echo(int v) {\n    return v;\n}"] ["int*(int) f = echo;", "println(\"ok\");"],
  program "level_pointer_replaced" ["async int echo(int v) {\n    return v;\n}", "int next(int v) {\n    return v + 1;\n}"] ["int*(int) f = echo;", "f = next;", out "f(1)"],
  program "level_pointer_false" ["async int echo(int v) {\n    return v;\n}"] ["if (false) {", "    int*(int) f = echo;", "}", "println(\"ok\");"],
  program "level_pointer_cast" ["async int echo(int v) {\n    return v;\n}"] ["void* p = echo as void*;", "println(\"ok\");"]]

/-- `async` を付けたジェネリクスの関数 -/
def same : String := "async <T> T same(T v) {\n    return v;\n}"

/-- ジェネリクスの構造体 -/
def box : String := "struct Box<T> {\n    T v;\n}"

def generics : List Program := [
  program "generic_await" [same] [out "await same(3)"],
  program "generic_call" [same] [out "same(3)"],
  program "generic_explicit" ["async <A, B> B second(A a, B b) {\n    return b;\n}"] ["long n = 4;", out "second<int, long>(3, n)"],
  program "generic_two" [same] ["string s = \"a\";", "println(\"{same(3)} {same(s)}\");"],
  program "generic_static" ["static " ++ same] [out "same(3)"],
  program "generic_export" ["export " ++ same] [out "same(3)"],
  program "generic_namespace" ["namespace net {\n    async <T> T same(T v) {\n        return v;\n    }\n}"] [out "net::same(3)"],
  program "generic_calls_async" [soon, "<T> int run(T v) {\n    return soon();\n}"] [out "run(3)"],
  program "generic_method_calls_async" [box, "impl<T> Box<T> {\n    int run() {\n        return soon();\n    }\n}", soon] ["Box<int> b = Box<int>{v: 1};", out "b.run()"],
  -- ジェネリクスの本体の中の `await`
  program "inner_function" [four, "<T> int run(T v) {\n    return await four();\n}"] [out "run(3)"],
  program "inner_two" [four, "<T> int run(T v) {\n    return await four();\n}"] ["string s = \"a\";", "println(\"{run(3)} {run(s)}\");"],
  program "inner_generic" ["<T> T same(T v) {\n    return v;\n}", "<T> T run(T v) {\n    return await same(v);\n}"] [out "run(3)"],
  program "inner_argument_method" (cell ++ ["<T> int run(T v, Cell c) {\n    return await c.get();\n}"]) ["Cell c = Cell{v: 5};", out "run(3, c)"],
  program "inner_method" [four, box, "impl<T> Box<T> {\n    int run() {\n        return await four();\n    }\n}"] ["Box<int> b = Box<int>{v: 1};", out "b.run()"],
  program "inner_static" [box, "impl<T> Box<T> {\n    static int three() {\n        return 3;\n    }\n    int run() {\n        return await Box<T>::three();\n    }\n}"] ["Box<int> b = Box<int>{v: 1};", out "b.run()"]]

/-- `main` から使わない宣言を置いたプログラム -/
def unused (tag : String) (decls : List String) : Program := program s!"uncalled_{tag}" decls ["println(\"ok\");"]

def uncalled : List Program := [
  unused "async" [soon],
  unused "async_void" ["static async void work() {\n    println(\"work\");\n}"],
  unused "await" [four, "int relay() {\n    return await four();\n}"],
  unused "chain" [soon, "int relay() {\n    return soon();\n}"],
  unused "mutual" ["async int left(int n) {\n    return await right(n);\n}", "async int right(int n) {\n    return await left(n);\n}"],
  unused "generic" [same],
  unused "generic_await" [four, "<T> int relay(T v) {\n    return await four();\n}"],
  unused "namespace" ["namespace net {\n    async int soon() {\n        return 4;\n    }\n}"],
  unused "method" [four, "struct Late {\n    int v;\n}", "impl Late {\n    int get() {\n        return await four();\n    }\n}"],
  unused "export_list" [soon, "export { soon };"],
  imported "uncalled_module_private" "" [soon, "export int two() {\n    return 2;\n}"] [out "lib::two()"],
  -- 呼ばれない関数でも、残る理由があるもの（同じ型のメソッド、インターフェースの表、ラムダ）
  program "kept_method" [four, "struct Late {\n    int v;\n}", "impl Late {\n    int get() {\n        return await four();\n    }\n    int id() {\n        return self.v;\n    }\n}"] ["Late l = Late{v: 1};", out "l.id()"],
  program "kept_interface" [four, "interface Two {\n    int first();\n    int second();\n}", "struct Late {\n    int v;\n}", "impl Late for Two {\n    int first() {\n        return self.v;\n    }\n    int second() {\n        return await four();\n    }\n}"] ["Late l = Late{v: 1};", "Two t = l;", out "t.first()"],
  program "kept_lambda" (cell ++ ["int make() {\n    int*(int) f = (int v) => await Cell::twice(v);\n    return f(1);\n}"]) ["println(\"ok\");"]]

def dropped : List Program := [
  whole "dropped_return_await" [four, "int main() {\n    println(\"ok\");\n    return 0;\n    await four();\n}"],
  whole "dropped_return_async" [soon, "int main() {\n    println(\"ok\");\n    return 0;\n    int x = soon();\n}"],
  program "dropped_both_return" [four, "int sign(int n) {\n    if (n > 0) {\n        return 1;\n    } else {\n        return 2;\n    }\n    return await four();\n}"] [out "sign(1)"],
  program "dropped_break" [four] ["for (int i = 0; i < 2; i++) {", "    break;", "    await four();", "}", "println(\"ok\");"],
  program "dropped_continue" [four] ["for (int i = 0; i < 2; i++) {", "    continue;", "    await four();", "}", "println(\"ok\");"],
  program "dropped_default_await" [four, "int pick(int a, int n = await four()) {\n    return a + n;\n}"] [out "pick(1, 2)"],
  program "dropped_default_async" [soon, "int pick(int n = soon()) {\n    return n;\n}"] [out "pick(1)"],
  program "dropped_typeof" [four] ["typeof(await four()) x = 3;", out "x"],
  program "dropped_sizeof" [four] [out "__sizeof__(await four())"],
  program "dropped_typename" [four] ["println(__typename__(await four()));"],
  program "dropped_typeof_async" [soon] ["typeof(soon()) x = 3;", out "x"],
  program "dropped_sizeof_async" [soon] [out "__sizeof__(soon())"]]

/-- `value_` の検査 -/
def value (tag : String) (body : List String) (decls : List String := []) : Program := program s!"value_{tag}" decls body .stop

def values : List Program := [
  value "variable" ["int y = 5;", "int x = await y;", out "x"],
  value "statement" ["int y = 5;", "await y;", out "y"],
  value "integer" ["int x = await 4;", out "x"],
  value "text" ["string s = await \"a\";", "println(s);"],
  value "sum" ["int y = 5;", "int x = await (y + 1);", out "x"],
  value "sum_of_call" [out "await (four() + 1)"] [four],
  value "negated_call" [out "await -four()"] [four],
  value "field" ["Cell c = Cell{v: 6};", out "await c.v"] cell,
  value "element" ["int[3] xs = [1, 2, 3];", out "await xs[1]"],
  value "dereference" ["int y = 5;", "int* p = &y;", out "await *p"],
  value "struct" ["Cell c = await Cell{v: 6};", out "c.v"] cell,
  value "lambda" ["int*(int) f = await ((int v) => v + 1);", out "f(2)"],
  value "interpolation" ["int y = 5;", out "await y"],
  value "ternary" ["bool b = true;", out "await (b ? four() : 1)"] [four],
  value "field_of_call" [out "await make().v"] (cell ++ ["Cell make() {\n    return Cell{v: 8};\n}"]),
  value "element_of_call" [out "await list()[1]"] ["int[] list() {\n    int[] xs = [1, 2];\n    return xs;\n}"],
  value "try_of_call" ["Result<int, string> r = quarter(8);", out "r.unwrap_or(0)"] ["Result<int, string> half(int n) {\n    return Result::Ok(n / 2);\n}", "Result<int, string> quarter(int n) {\n    int h = await half(n)?;\n    return half(h);\n}"],
  value "variant" ["Option<int> o = await Option::Some(3);", out "o.unwrap_or(0)"],
  value "operator" ["Late l = Late{v: 1};", "Late m = await (l + l);", out "m.v"] ["struct Late {\n    int v;\n}", "impl Late {\n    operator Late +(Late o) {\n        return Late{v: self.v + o.v};\n    }\n}"],
  value "global" [out "start"] ["int start = await 4;"]]

/-- `decl_` の検査 -/
def declared (tag : String) (decls body : List String) : Program := program s!"decl_{tag}" decls body .stop

def declarations : List Program := [
  declared "struct" ["async struct Point {\n    int x;\n}"] ["Point p = Point{x: 1};", out "p.x"],
  declared "struct_modifiers" ["static inline async struct Point {\n    int x;\n}"] ["Point p = Point{x: 1};", out "p.x"],
  declared "struct_generic" ["async " ++ box] ["Box<int> b = Box<int>{v: 1};", out "b.v"],
  declared "enum" ["async enum Color {\n    Red = 5,\n    Blue\n}"] [out "Color::Blue"],
  declared "enum_payload" ["async enum Shape {\n    Dot,\n    Circle(int)\n}"] ["Shape s = Shape::Circle(4);", "int n = match (s) {", "    Shape::Circle(r) => r,", "    Shape::Dot => 0,", "};", out "n"],
  declared "interface" ["async interface Named {\n    int id();\n}", "struct Dog {\n    int v;\n}", "impl Dog for Named {\n    int id() {\n        return self.v;\n    }\n}"] ["Dog d = Dog{v: 3};", "Named n = d;", out "n.id()"],
  declared "impl" ["struct Dog {\n    int v;\n}", "async impl Dog {\n    int id() {\n        return self.v;\n    }\n}"] ["Dog d = Dog{v: 3};", out "d.id()"],
  declared "impl_for" ["interface Named {\n    int id();\n}", "struct Dog {\n    int v;\n}", "async impl Dog for Named {\n    int id() {\n        return self.v;\n    }\n}"] ["Dog d = Dog{v: 3};", out "d.id()"],
  declared "typedef" ["async typedef Num = int;"] ["Num n = 3;", out "n"],
  declared "const" ["async const int LIMIT = 3;"] [out "LIMIT"],
  declared "macro" ["async macro int LIMIT = 3;"] [out "LIMIT"],
  declared "hash_macro" ["async #macro int LIMIT = 3;"] [out "LIMIT"],
  declared "constexpr" ["async constexpr int cube(int n) {\n    return n * n * n;\n}"] [out "cube(3)"]]

/-- `grammar_` の検査 -/
def unwritable (tag : String) (decls : List String) (body : List String := ["println(\"ok\");"]) : Program := program s!"grammar_{tag}" decls body .stop

def grammarForms : List Program := [
  unwritable "method" ["struct Dog {\n    int v;\n}", "impl Dog {\n    async int id() {\n        return self.v;\n    }\n}"] ["Dog d = Dog{v: 3};", out "d.id()"],
  unwritable "method_static" ["struct Dog {\n    int v;\n}", "impl Dog {\n    static async int id() {\n        return 3;\n    }\n}"] [out "Dog::id()"],
  unwritable "constructor" ["struct Dog {\n    int v;\n}", "impl Dog {\n    async self(int v) {\n        self.v = v;\n    }\n}"] ["Dog d(3);", out "d.v"],
  unwritable "operator" ["struct Dog {\n    int v;\n}", "impl Dog {\n    async operator Dog +(Dog o) {\n        return Dog{v: self.v + o.v};\n    }\n}"],
  unwritable "interface_method" ["interface Named {\n    async int id();\n}"],
  unwritable "lambda" [] ["int*(int) f = async (int v) => v;", out "f(1)"],
  unwritable "variable" ["async int count = 1;"] [out "count"],
  unwritable "order" ["async static int late() {\n    return 4;\n}"] [out "late()"],
  unwritable "extern" ["extern \"C\" {\n    async int abs(int n);\n}"] [out "abs(-1)"]]

/-- 拒否するのが正しい、全てのプログラム -/
def refused : List Program :=
  functions ++ results ++ callees ++ places ++ optimized ++ generics ++ uncalled ++ dropped ++ values ++ declarations ++ grammarForms

end CmVerify.Items.Nat.Async01
