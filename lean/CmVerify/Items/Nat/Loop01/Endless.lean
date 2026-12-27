import CmVerify.Item

/-!
# 止まらないループを持つプログラム

`break` と `return` で抜けることの無いループを持つプログラムを、次の2つに分けて作る。

- `idle_`: 止まらず、出力もしないループ
  - ループに入る前に、Cの `alarm(1)` を呼ぶ
  - 1秒の後に `SIGALRM` でプロセスが終わり、ループの後の文が実行されないことを確かめる
- `event_`: ループの中から、プロセスを終わらせるプログラム（常駐するプログラムの形）
  - 終わるまでの出力と、終了コードを確かめる
-/

namespace CmVerify.Items.Nat.Loop01

/-- 止まらないループの前に実行する文 -/
def armed : List String := ["println(\"start\");", "alarm(1 as uint);"]

def alarmDecl : String := "use libc { uint alarm(uint seconds); }"

/-- `SIGALRM`（どの機械でも14番）で終わったときの終了コード -/
def alarmed : Nat := 128 + 14

/-- 止まらず、出力もしないプログラム -/
def idle (name : String) (decls body : List String) : ExecCase :=
  { name := s!"idle_{name}", decls := alarmDecl :: decls, body := armed ++ body ++ ["println(\"never\");"], expect := [.exact "start"], ending := .stop alarmed }

/-- `main` の中に止まらないループがあるプログラム -/
def idleMain (name : String) (rest : List String) : ExecCase :=
  { name := s!"idle_main_{name}", expect := [.exact "start"], ending := .stop alarmed,
    whole := some ("\n".intercalate (["import std::io::println;", "", alarmDecl, "", "int main() {"] ++ (armed ++ ["while (true) { }"] ++ rest).map ("    " ++ ·) ++ ["}", ""])) }

/-- ループの書き方と、条件 -/
def loops : List ExecCase := [
  idleMain "return" ["return 0;"],
  idleMain "last" [],
  idle "for" [] ["for (;;) { }"],
  idle "equal" [] ["while (1 == 1) { }"],
  idle "const" ["const bool ON = true;"] ["while (ON) { }"],
  idle "continue" [] ["while (true) {", "    continue;", "}"],
  idle "nested" [] ["while (true) {", "    while (true) { }", "}"],
  idle "forgotten" [] ["int i = 0;", "int s = 0;", "while (i < 10) {", "    s = s + i;", "}"],
  idle "unsigned" [] ["for (uint i = 5 as uint; i >= (0 as uint); i--) { }"],
  idle "global" ["bool running = true;"] ["while (running) { }"],
  idle "parameter" ["void wait_while(int n) {\n    while (n > 0) { }\n}"] ["wait_while(3);"],
  idle "element" [] ["int[3] xs = [1, 2, 3];", "int i = 2;", "while (xs[i] == 3) { }"],
  idle "field" ["struct Lamp { bool on; }"] ["Lamp l = Lamp{on: true};", "while (l.on) { }"],
  idle "called" ["bool same(int n) {\n    return n == n;\n}"] ["while (same(4)) { }"]]

/-- ループの本体 -/
def bodies : List ExecCase := [
  idle "count" [] ["long n = 0;", "while (true) {", "    n++;", "}"],
  idle "store" ["long ticks = 0;"] ["while (true) {", "    ticks = ticks + 1;", "}"],
  idle "swap" ["struct Pair { int a; int b; }"] ["Pair p = Pair{a: 1, b: 2};", "while (true) {", "    Pair q = p;", "    p = Pair{a: q.b, b: q.a};", "}"],
  idle "walk" [] ["int[4] xs = [3, 1, 4, 1];", "int i = 0;", "long s = 0;", "while (true) {", "    s = s + xs[i];", "    i = (i + 1) % 4;", "}"],
  idle "text" [] ["string s = \"a\";", "while (true) {", "    s = s + \"x\";", "    if (s.len() > 50) {", "        s = \"a\";", "    }", "}"],
  idle "push" [] ["int[] xs = [];", "while (true) {", "    xs.push(1);", "    if (xs.len() > 100) {", "        xs.clear();", "    }", "}"],
  idle "extern" ["use libc { int getpid(); }"] ["while (true) {", "    getpid();", "}"],
  idle "sleep" ["use libc { int usleep(uint us); }"] ["while (true) {", "    usleep(1000 as uint);", "}"],
  idle "recursion" ["int count_down(int n) {\n    if (n == 0) {\n        return 0;\n    }\n    return count_down(n - 1);\n}"] ["while (true) {", "    count_down(3);", "}"],
  idle "states" ["use libc {\n    int usleep(uint us);\n    int abs(int n);\n}"]
    ["int s = 0;", "while (true) {", "    if (s == 0) {", "        s = abs(-1);", "    } else if (s == 1) {", "        usleep(1 as uint);", "        s = 2;", "    } else {", "        s = abs(0);", "    }", "}"],
  -- 抜ける条件が、実行時には決して成り立たない（`3` の累乗は `0` にならず、`a` は1、1、2、3、5と進む）
  idle "never_zero" [] ["uint x = 1 as uint;", "while (true) {", "    x = x * (3 as uint);", "    if (x == (0 as uint)) {", "        break;", "    }", "}"],
  idle "never_equal" [] ["int a = 1;", "int b = 0;", "while (true) {", "    int t = (a + b) % 1000;", "    b = a;", "    a = t;", "    if (a == 4) {", "        break;", "    }", "}"]]

/-- 呼び出すと止まらない関数 -/
def spin (ty : String) : String := s!"{ty} spin() \{\n    while (true) \{ }\n}"

/-- 値が、実行するまで分からない関数 -/
def three : String := "use libc { int abs(int n); }\nint three() {\n    return abs(-3);\n}"

/-- 止まらないループを書く場所 -/
def places : List ExecCase := [
  idle "function" [spin "void"] ["spin();"],
  idle "no_return" [spin "int"] ["println(\"{spin()}\");"],
  idle "method" ["struct Fan { long turns; }\nimpl Fan {\n    void spin() {\n        while (true) {\n            self.turns = self.turns + 1;\n        }\n    }\n}"] ["Fan f = Fan{turns: 0};", "f.spin();"],
  idle "static_method" ["struct Fan { int n; }\nimpl Fan {\n    static void spin() {\n        while (true) { }\n    }\n}"] ["Fan::spin();"],
  idle "interface" ["interface Turner { void turn(); }\nstruct Fan { long turns; }\nimpl Fan for Turner {\n    void turn() {\n        self.turns = self.turns + 1;\n    }\n}\n<T: Turner> void drive(T t) {\n    while (true) {\n        t.turn();\n    }\n}"] ["Fan f = Fan{turns: 0};", "drive(f);"],
  idle "constructor" ["struct Gate { int n; }\nimpl Gate {\n    self(int n) {\n        self.n = n;\n        while (self.n > 0) { }\n    }\n}"] ["Gate g(1);"],
  idle "destructor" ["struct Gate { int n; }\nimpl Gate {\n    self(int n) {\n        self.n = n;\n    }\n    ~self() {\n        while (true) { }\n    }\n}\nvoid work() {\n    Gate g(1);\n}"] ["work();"],
  idle "defer" ["void work() {\n    defer {\n        while (true) { }\n    }\n}"] ["work();"],
  idle "lambda" [] ["void*() f = () => {", "    while (true) { }", "};", "f();"],
  idle "pointer" [spin "void"] ["void*() f = spin;", "f();"],
  idle "callback" ["int hold(int x) {\n    while (x > 0) { }\n    return x;\n}"] ["int[] xs = [1, 2];", "int[] ys = xs.map(hold);", "println(\"{ys.len()}\");"],
  idle "inner" [] ["for (int i = 0; i < 3; i++) {", "    while (true) { }", "}"],
  idle "else" [three] ["if (three() == 4) {", "    println(\"four\");", "} else {", "    while (true) { }", "}"],
  idle "switch" [three] ["switch (three()) {", "    case(3) {", "        while (true) { }", "    }", "    else {", "        println(\"other\");", "    }", "}"],
  idle "match" [three] ["match (three()) {", "    3 => {", "        while (true) { }", "    }", "    _ => {", "        println(\"other\");", "    }", "}"],
  idle "condition" [three, spin "bool"] ["if (three() == 3 && spin()) {", "    println(\"yes\");", "}"],
  idle "ternary" [three, spin "int"] ["int v = three() == 3 ? spin() : 5;", "println(\"{v}\");"]]

/-- ループの中から、プロセスを終わらせるプログラム -/
def event (name : String) (decls body lines : List String) (code : Nat := 0) (imports : List String := []) : ExecCase :=
  { name := s!"event_{name}", imports, decls := "use libc { void exit(int code); }" :: decls, body := body ++ ["println(\"never\");"], expect := lines.map (.exact ·), ending := .stop code }

/-- 1から `n` まで -/
def upTo (n : Nat) : List Nat := (List.range n).map (· + 1)

def events : List ExecCase := [
  event "tick" [] ["int n = 0;", "while (true) {", "    n = n + 1;", "    println(\"tick {n}\");", "    if (n == 3) {", "        exit(0);", "    }", "}"] ((upTo 3).map fun (n : Nat) => s!"tick {n}"),
  event "code" [] ["for (int i = 5; ; i--) {", "    println(\"{i}\");", "    if (i == 3) {", "        exit(i);", "    }", "}"] ["5", "4", "3"] 3,
  event "serve" ["int done = 0;\nvoid serve_one() {\n    println(\"job {done}\");\n    done++;\n    if (done == 4) {\n        exit(0);\n    }\n}"] ["while (true) {", "    serve_one();", "}"] ((List.range 4).map fun (n : Nat) => s!"job {n}"),
  event "condition" ["int asked = 0;\nbool more() {\n    println(\"more {asked}\");\n    asked++;\n    if (asked == 2) {\n        exit(0);\n    }\n    return true;\n}"] ["while (more()) { }"] ["more 0", "more 1"],
  event "update" ["int step(int i) {\n    println(\"step {i}\");\n    if (i > 3) {\n        exit(0);\n    }\n    return i + 2;\n}"] ["for (int i = 0; ; i = step(i)) { }"] ["step 0", "step 2", "step 4"],
  event "method" ["struct Counter { int n; }\nimpl Counter {\n    void serve() {\n        while (true) {\n            self.n = self.n + 1;\n            println(\"n {self.n}\");\n            if (self.n == 2) {\n                exit(0);\n            }\n        }\n    }\n}"] ["Counter c = Counter{n: 0};", "c.serve();"] ["n 1", "n 2"],
  event "branches" [] ["int n = 0;", "while (true) {", "    n++;", "    if (n % 2 == 0) {", "        println(\"even {n}\");", "    } else {", "        println(\"odd {n}\");", "    }", "    if (n > 3) {", "        exit(0);", "    }", "}"] ["odd 1", "even 2", "odd 3", "even 4"],
  event "commands" [] ["int[] cs = [1, 2, 1, 0];", "int i = 0;", "while (true) {", "    switch (cs[i]) {", "        case(0) {", "            println(\"quit\");", "            exit(0);", "        }", "        case(1) {", "            println(\"one\");", "        }", "        else {", "            println(\"other\");", "        }", "    }", "    i++;", "}"] ["one", "other", "one", "quit"],
  event "enum" ["enum Cmd { Say(int), Quit }"] ["Cmd c = Cmd::Say(7);", "while (true) {", "    match (c) {", "        Cmd::Say(n) => {", "            println(\"say {n}\");", "            c = n == 7 ? Cmd::Say(8) : Cmd::Quit;", "        }", "        Cmd::Quit => {", "            println(\"quit\");", "            exit(0);", "        }", "    }", "}"] ["say 7", "say 8", "quit"],
  event "nested" [] ["int n = 0;", "while (true) {", "    for (int i = 0; i < 2; i++) {", "        println(\"{n} {i}\");", "    }", "    n++;", "    if (n == 2) {", "        exit(0);", "    }", "}"] ["0 0", "0 1", "1 0", "1 1"],
  event "inner_break" [] ["int n = 0;", "while (true) {", "    while (true) {", "        n++;", "        if (n % 2 == 0) {", "            break;", "        }", "        println(\"{n}\");", "    }", "    if (n > 4) {", "        exit(0);", "    }", "}"] ["1", "3", "5"],
  event "continue" [] ["int n = 0;", "while (true) {", "    n++;", "    if (n % 3 != 0) {", "        continue;", "    }", "    println(\"{n}\");", "    if (n == 9) {", "        exit(0);", "    }", "}"] ["3", "6", "9"],
  event "defer" [] ["int n = 0;", "while (true) {", "    defer {", "        println(\"end {n}\");", "    }", "    n++;", "    println(\"turn {n}\");", "    if (n == 2) {", "        exit(0);", "    }", "}"] ["turn 1", "end 1", "turn 2"],
  event "destructor" ["struct Res { int id; }\nimpl Res {\n    self(int id) {\n        self.id = id;\n        println(\"open {self.id}\");\n    }\n    ~self() {\n        println(\"close {self.id}\");\n    }\n}"] ["int n = 0;", "while (true) {", "    n++;", "    Res r(n);", "    if (n == 2) {", "        exit(0);", "    }", "}"] ["open 1", "close 1", "open 2"],
  event "text" [] ["string s = \"\";", "while (true) {", "    s = s + \"ab\";", "    if (s.len() == 8) {", "        println(s);", "        exit(0);", "    }", "}"] [String.join (List.replicate 4 "ab")],
  event "divide" [] ["int n = 2;", "while (true) {", "    println(\"{6 / n}\");", "    n--;", "}"] ["3", "6", "integer division by zero"] 1,
  event "assert" [] ["int n = 3;", "for (;;) {", "    println(\"{n}\");", "    n--;", "    assert(n > 0, \"n is {n}\");", "}"] ["3", "2", "1", "assertion failed: n is 0"] 1 ["std::debug::assert"],
  -- 自分へ `SIGTERM`（15番）を送る
  event "signal" ["use libc {\n    int getpid();\n    int kill(int pid, int sig);\n}"] ["println(\"bye\");", "kill(getpid(), 15);", "while (true) { }"] ["bye"] (128 + 15)]

end CmVerify.Items.Nat.Loop01
