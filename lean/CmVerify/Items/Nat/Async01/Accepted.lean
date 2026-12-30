import CmVerify.Items.Nat.Async01.Program

/-!
# 拒否しないのが正しいプログラム

- `plain`: `async` と `await` を使わない、普通のプログラム
- `words`: `async` と `await` のつづりを、予約語でない所（識別子、文字列、注釈）に含むプログラム
- `removed`: `async` と `await` を、nativeのプログラムに含まれない所（ほかの出力先だけの宣言と、条件付きコンパイルで外れる行）に書いたプログラム
-/

namespace CmVerify.Items.Nat.Async01

def plain : List Program := [
  program "plain_functions" [
      "int add(int a, int b = 2) {\n    return a + b;\n}", "int fact(int n) {\n    return n <= 1 ? 1 : (n * fact(n - 1));\n}",
      "static int once(int n) {\n    return n;\n}", "inline int twice(int n) {\n    return n * 2;\n}",
      "constexpr int square(int n) {\n    return n * n;\n}", "export int shown(int n) {\n    return n - 1;\n}", "int idle() {\n    return 9;\n}"]
    ["println(\"{add(1)} {fact(5)} {once(3)} {twice(4)} {square(5)} {shown(8)}\");"] (.runs ["3 120 3 8 25 7"]),
  program "plain_methods" [
      "struct Count {\n    int n;\n}",
      "impl Count {\n    self(int n) {\n        self.n = n;\n    }\n    static Count zero() {\n        return Count{n: 0};\n    }\n    int get() {\n        return self.n;\n    }\n    void step() {\n        self.n++;\n    }\n    ~self() {\n        println(\"drop {self.n}\");\n    }\n}"]
    ["Count c(3);", "c.step();", "Count z = Count::zero();", "println(\"{c.get()} {z.get()}\");"] (.runs ["4 0", "drop 0", "drop 4"]),
  program "plain_lambdas" ["int apply(int*(int) f, int v) {\n    return f(v);\n}", "int next(int v) {\n    return v + 1;\n}"]
    ["int k = 10;", "int*(int) f = next;", "int[] xs = [1, 2, 3];", "int[] ys = xs.map((int v) => v * k);", "println(\"{apply(f, 4)} {ys[2]} {apply((int v) => v - 1, 4)}\");"] (.runs ["5 30 3"]),
  program "plain_generics" ["struct Box<T> {\n    T v;\n}", "impl<T> Box<T> {\n    T get() {\n        return self.v;\n    }\n}", "<T: Ord> T larger(T a, T b) {\n    if (a > b) {\n        return a;\n    }\n    return b;\n}"]
    ["long n = 5000000001;", "Box<long> b = Box<long>{v: n};", "println(\"{b.get()} {larger(3, 9)}\");"] (.runs ["5000000001 9"]),
  program "plain_interface" ["interface Shape {\n    int area();\n}", "struct Square {\n    int side;\n}", "impl Square for Shape {\n    int area() {\n        return self.side * self.side;\n    }\n}"]
    ["Square q = Square{side: 4};", "Shape s = q;", out "s.area()"] (.runs ["16"]),
  program "plain_flow" []
    ["int sum = 0;", "for (int i = 0; i < 4; i++) {", "    if (i == 2) {", "        continue;", "    }", "    sum += i;", "}", "int[] xs = [5, 6];", "for (int x in xs) {", "    sum += x;", "}",
      "int m = match (sum) {", "    15 => 1,", "    _ => 0,", "};", "defer println(\"last\");", "println(\"{sum} {m}\");"] (.runs ["15 1", "last"]),
  program "plain_result" ["Result<int, string> half(int n) {\n    if (n % 2 != 0) {\n        return Result::Err(\"odd\");\n    }\n    return Result::Ok(n / 2);\n}", "Result<int, string> quarter(int n) {\n    int h = half(n)?;\n    return half(h);\n}"]
    ["Result<int, string> a = quarter(8);", "Result<int, string> b = quarter(6);", "println(\"{a.unwrap_or(-1)} {b.unwrap_or(-1)}\");"] (.runs ["2 -1"])]

def words : List Program := [
  program "word_names" ["int asyncx = 1;", "int my_async(int async_, int _await) {\n    return async_ * 10 + _await;\n}", "int awaiter(int n) {\n    return n + 1;\n}", "int async2() {\n    return 7;\n}"]
    ["int await_count = my_async(3, 4);", "int Async = async2();", "println(\"{asyncx} {await_count} {awaiter(5)} {Async}\");"] (.runs ["1 34 6 7"]),
  program "word_types" ["struct AsyncTask {\n    int await_ms;\n}", "enum AsyncState {\n    AwaitReady,\n    AsyncDone\n}", "interface Awaitable {\n    int async_poll();\n}", "impl AsyncTask for Awaitable {\n    int async_poll() {\n        return self.await_ms;\n    }\n}",
      "typedef AwaitId = int;", "macro int ASYNC = 5;", "namespace async_net {\n    int await_all() {\n        return 8;\n    }\n}"]
    ["AsyncTask t = AsyncTask{await_ms: 30};", "Awaitable a = t;", "AwaitId n = ASYNC;", "println(\"{t.async_poll()} {a.async_poll()} {n} {AsyncState::AsyncDone} {async_net::await_all()}\");"] (.runs ["30 30 5 1 8"]),
  program "word_text" [] ["println(\"async int f() {{ return await g(); }}\");", "string s = \"await\";", "println(\"{s} async {s.len()}\");", "println(`async await`);"] (.runs ["async int f() { return await g(); }", "await async 5", "async await"]),
  program "word_comment" ["// async int f() { return await g(); }", "/* async void h() {\n    await k();\n} */"] ["int n = 1; // async", "/* await */ println(\"{n}\");"] (.runs ["1"]),
  { tag := "word_module", want := .runs ["1"]
    source := s!"import std::io::println;\nimport ./async_lib::\{await_one};\n\n{mainOf [out "await_one()"]}\n"
    files := [("async_lib.cm", "module async_lib;\n\nexport int await_one() {\n    return 1;\n}\n")] }]

def removed : List Program := [
  program "removed_target" ["#[target(js)]\nasync int pick() {\n    return await four();\n}", "#[target(js)]\nint four() {\n    return 4;\n}", "#[target(!js)]\nint pick() {\n    return 2;\n}"] [out "pick()"] (.runs ["2"]),
  program "removed_ifdef" ["#ifdef NEVER_DEFINED\nasync int pick() {\n    return 1;\n}\n#else\nint pick() {\n    return 2;\n}\n#end"] [out "pick()"] (.runs ["2"])]

/-- 拒否しないのが正しい、全てのプログラム -/
def accepted : List Program := plain ++ words ++ removed

end CmVerify.Items.Nat.Async01
