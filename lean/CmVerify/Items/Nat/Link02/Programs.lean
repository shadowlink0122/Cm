import CmVerify.Items.Nat.Link01.Programs

/-!
# `NAT-LINK-02` で動かすプログラム

リンクの指定が違うプログラムを、種類ごとに並べる。

- `Link01.ways` と `Link01.uses`: 標準ライブラリのランタイムを使うプログラム
- `maths`: 数学のライブラリの関数が要るプログラム（浮動小数の `%` は、`fmod` の呼び出しになる）
- `parts`: 2つ以上のモジュールからなるプログラム
-/

namespace CmVerify.Items.Nat.Link02

open Link01 (Program source out)

/-- コンパイラが値を先に計算しないように、実行のときに決まる値を足す（いつも0） -/
def zero : String := "double zero() {\n    return getpid() < 0 ? 1.0 : 0.0;\n}"

def pid : String := "use libc {\n    int getpid();\n}"

def maths : List Program :=
  let make (tag : String) (imports decls body lines : List String) : Program := { tag := s!"math_{tag}", source := source imports ("\n\n".intercalate decls) body, lines }
  [make "remainder" [] [pid, zero] ["double a = 7.5 + zero();", "double b = 2.0 + zero();", out "a % b"] ["1.5"],
   make "remainder_float" [] [pid, zero] ["float a = (7.5 + zero()) as float;", "float b = (2.0 + zero()) as float;", out "a % b"] ["1.5"],
   make "extern" [] ["extern \"C\" double cos(double x);", pid, zero] ["double x = cos(zero());", out "x"] ["1"],
   make "extern_power" [] ["extern \"C\" double pow(double x, double y);", pid, zero] ["double x = pow(2.0 + zero(), 10.0);", out "x"] ["1024"],
   make "native" ["native::math::{sin, sqrt}"] [pid, zero] ["double x = sqrt(16.0 + zero()) + sin(zero());", out "x"] ["4"],
   make "native_module" ["native::math"] [pid, zero] ["double x = math::floor(math::pow(3.0 + zero(), 2.0) + 0.5);", out "x"] ["9"]]

def parts : List Program :=
  let make (tag : String) (imports decls body lines : List String) (files : List (String × String) := []) : Program := { tag := s!"part_{tag}", source := source imports ("\n\n".intercalate decls) body, lines, files }
  let left := ("left.cm", "import ./right::{down};\n\nexport int up(int n) {\n    return n == 0 ? 100 : down(n - 1) + 1;\n}\n")
  let right := ("right.cm", "export int down(int n) {\n    return n * 2;\n}\n\nexport struct Pair {\n    int a;\n    int b;\n}\n\nimpl Pair {\n    export int sum() {\n        return self.a + self.b;\n    }\n}\n")
  [make "two" ["./left::{up}", "./right::{down, Pair}"] [] ["Pair p = Pair{a: 3, b: 4};", out "up(5)", out "down(6)", out "p.sum()"] ["9", "12", "7"] [left, right],
   make "generic" ["./shelf::{Shelf}"] [] ["Shelf<int> s = Shelf<int>{v: 5};", "Shelf<string> t = Shelf<string>{v: \"abc\"};", out "s.get()", out "t.get()"] ["5", "abc"]
     [("shelf.cm", "export struct Shelf<T> {\n    T v;\n}\n\nimpl<T> Shelf<T> {\n    export T get() {\n        return self.v;\n    }\n}\n")],
   make "thread" ["./job::{run_job}"] [] [out "run_job()"] ["42"]
     [("job.cm", "import native::thread::{spawn, join};\n\nvoid* work(void* arg) {\n    return 42 as void*;\n}\n\nexport long run_job() {\n    ulong t = spawn(work as void*);\n    return join(t);\n}\n")],
   make "collections" ["std::collections::vector::Vector", "std::strings::from_bytes"] [] ["Vector<int> v();", "v.push(4);", "v.push(5);", out "v.len()", "utiny[] b = [];", "b.push(72 as utiny);", "b.push(105 as utiny);", out "from_bytes(b)"] ["2", "Hi"],
   make "own_write" [] ["int fwrite(int a) {\n    return a + 1;\n}"] ["int r = fwrite(4);", out "r"] ["5"]]

end CmVerify.Items.Nat.Link02
