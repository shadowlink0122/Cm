/-!
# 診断のヒントを確かめるプログラム

「Infinite loop risk detected」の診断が出るプログラム（今の `cm` では、最適化レベルによって出る形が違う）と、出ないプログラムを並べる。
どれも、仕様どおりの正しいプログラムである。
-/

namespace CmVerify.Items.Nat.Loop02

/-- プログラムと、期待する出力の行と終了コード -/
structure Program where
  tag : String
  source : String
  lines : List String
  code : Nat := 0
  deriving Inhabited

/-- `main` の本体から、プログラムの全体を作る -/
def program (tag : String) (decls : String) (body lines : List String) (code : Nat := 0) : Program :=
  { tag, lines, code, source := "import std::io::println;\n\n" ++ decls ++ "\n\nint main() {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "    return 0;\n}\n" }

/-- 止まらないプログラム（1秒の後に、`SIGALRM` で終わる） -/
def endless (tag : String) (decls : String) (body : List String) : Program :=
  program tag ("use libc { uint alarm(uint seconds); }\n" ++ decls) (["println(\"start\");", "alarm(1 as uint);"] ++ body ++ ["println(\"never\");"]) ["start"] (128 + 14)

/-- 最適化レベルを変えるヒントを確かめるプログラム -/
def programs : List Program := [
  endless "empty" "" ["while (true) { }"],
  endless "count" "" ["long n = 0;", "while (true) {", "    n++;", "}"],
  endless "call" "int count_down(int n) {\n    if (n == 0) {\n        return 0;\n    }\n    return count_down(n - 1);\n}" ["while (true) {", "    count_down(3);", "}"],
  endless "text" "" ["string s = \"a\";", "while (true) {", "    s = s + \"x\";", "    if (s.len() > 50) {", "        s = \"a\";", "    }", "}"],
  program "branch" "int pick(int n) {\n    if (n > 2) {\n        while (true) { }\n    }\n    return n * 3;\n}" ["println(\"{pick(2)}\");"] ["6"],
  program "skip" "int sum_steps(int n, int gap) {\n    int i = 0;\n    int sum = 0;\n    while (i < n) {\n        if (gap == 0) {\n            continue;\n        }\n        sum += i;\n        i += gap;\n    }\n    return sum;\n}" ["println(\"{sum_steps(8, 2)}\");"] ["12"],
  program "digits" "int digits(int n, int base) {\n    int count = 0;\n    while (n != 0) {\n        n /= base;\n        count++;\n    }\n    return count;\n}" ["println(\"{digits(1000, 10)}\");"] ["4"],
  program "remainder" "int next_two(int n, int step) {\n    while (n % step != 2) {\n        n++;\n    }\n    return n;\n}" ["println(\"{next_two(8, 5)}\");"] ["12"],
  program "tick" "use libc { void exit(int code); }" ["int n = 0;", "while (true) {", "    n++;", "    println(\"tick {n}\");", "    if (n == 3) {", "        exit(0);", "    }", "}"] ["tick 1", "tick 2", "tick 3"],
  program "break" "" ["int n = 0;", "while (true) {", "    n++;", "    if (n == 5) {", "        break;", "    }", "}", "println(\"{n}\");"] ["5"]]

/--
ほかのスレッドが値を変えるのを、ループで待つプログラム。

- `imports`: 取り込む名前
- `flag`: 待つ変数の宣言
- `write`、`read`: 書き込みの文と、読み出しの式
-/
def waiting (tag : String) (imports : List String) (flag write read : String) : Program :=
  program tag (String.join (("native::thread::{spawn, join}" :: imports).map fun i => s!"import {i};\n") ++
    s!"use libc \{ int usleep(uint us); }\n\n{flag}\n\nvoid* work(void* arg) \{\n    usleep(20000 as uint);\n    {write}\n    return null as void*;\n}")
    ["ulong t = spawn(work as void*);", s!"while ({read} == 0) \{ }", "join(t);", s!"println(\"ready \{{read}}\");"] ["ready 7"]

/-- 診断が勧める書き方（`native::sync::atomic_load_i32` と `AtomicInt.load()`）と、チュートリアルの書き方のプログラム -/
def advised : List Program := [
  waiting "function" ["native::sync::atomic_load_i32", "native::sync::atomic_store_i32"] "int ready = 0;" "atomic_store_i32(&ready, 7);" "atomic_load_i32(&ready)",
  waiting "method" ["native::sync::AtomicInt"] "AtomicInt ready = AtomicInt::new(0);" "ready.store(7);" "ready.load()",
  waiting "tutorial" ["native::sync::atomic::load_i32", "native::sync::atomic::store_i32"] "int ready = 0;" "store_i32(&ready, 7);" "load_i32(&ready)"]

end CmVerify.Items.Nat.Loop02
