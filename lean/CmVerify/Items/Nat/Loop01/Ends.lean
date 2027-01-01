import CmVerify.Item

/-!
# 止まるプログラム

止まらないループに似ているが、必ず終わるループと、実行されない場所にある止まらないループを確かめる。
値と、繰り返した回数は、Leanで同じ計算を繰り返して求める。
-/

namespace CmVerify.Items.Nat.Loop01

/-- 条件が成り立つ間 `step` を繰り返したときの、終わりの値と回数（`fuel` は回数の上限） -/
def iterate (go : σ → Bool) (step : σ → σ) (start : σ) (fuel : Nat := 100000) : σ × Nat := loop fuel start 0
where
  loop : Nat → σ → Nat → σ × Nat
    | 0, s, n => (s, n)
    | fuel + 1, s, n => if go s then loop fuel (step s) (n + 1) else (s, n)

def ends (name : String) (decls body lines : List String) : ExecCase :=
  { name := s!"ends_{name}", decls, body, expect := lines.map (.exact ·) }

/-- 止まらないループがあるが、実行されないか、途中で抜けるプログラム -/
def skipped : List ExecCase := [
  ends "branch" ["int pick(int n) {\n    if (n > 2) {\n        while (true) { }\n    }\n    return n * 3;\n}"] ["println(\"{pick(1)}\");", "println(\"{pick(2)}\");"] ["3", "6"],
  ends "else" [] ["for (int i = 1; i < 4; i++) {", "    if (i < 9) {", "        println(\"{i}\");", "    } else {", "        for (;;) { }", "    }", "}"] ["1", "2", "3"],
  ends "unused" ["void never_called() {\n    while (true) { }\n}"] ["println(\"end\");"] ["end"],
  ends "after_return" ["void early() {\n    println(\"end\");\n    return;\n    while (true) { }\n}"] ["early();"] ["end"],
  ends "false" [] ["while (false) { }", "println(\"end\");"] ["end"],
  ends "break" [] ["int count = 0;", "while (true) {", "    println(\"{count}\");", "    count++;", "    if (count >= 5) {", "        break;", "    }", "}"] ((List.range 5).map toString),
  ends "return" ["int find_over(int k) {\n    int n = 0;\n    for (;;) {\n        n += 2;\n        if (n > k) {\n            return n;\n        }\n    }\n}"] ["println(\"{find_over(7)}\");"] [toString (iterate (· ≤ 7) (· + 2) 0).1]]

/-- 1つの整数を進めるループ（`head` は関数の名前と仮引数、`go` は条件、`step` は進め方） -/
def counted (name head go step call : String) (count : Nat) : ExecCase :=
  ends name [s!"int {head} \{\n    int count = 0;\n    while ({go}) \{\n        {step}\n        count++;\n    }\n    return count;\n}"] [s!"println(\"\{{call}}\");"] [toString count]

/-- `-1` や `0` を渡したときにだけ止まらないループと、終わりの条件が値の折り返しで決まるループ -/
def finite : List ExecCase := [
  counted "digits" "digits(int n, int base)" "n != 0" "n /= base;" "digits(1000, 10)" (iterate (· != 0) (Int.tdiv · 10) 1000).2,
  counted "digits_long" "digits_long(long n, long base)" "n != (0 as long)" "n = n / base;" "digits_long(1000 as long, 10 as long)" (iterate (· != 0) (Int.tdiv · 10) 1000).2,
  counted "digits_uint" "digits_uint(uint n, uint base)" "n != (0 as uint)" "n = n / base;" "digits_uint(1000 as uint, 10 as uint)" (iterate (· != 0) (· / 10) 1000).2,
  counted "remainder" "remainder(int n, int step)" "n % step != 2" "n++;" "remainder(8, 5)" (iterate (· % 5 != 2) (· + 1) 8).2,
  counted "remainder_constant" "remainder_constant(int n)" "n % 5 != 2" "n++;" "remainder_constant(8)" (iterate (· % 5 != 2) (· + 1) 8).2,
  counted "shift" "shift(int n, int by)" "n > 0" "n = n >> by;" "shift(40, 2)" (iterate (· > 0) (· / 4) 40).2,
  counted "step_down" "step_down(int n, int by)" "n > 0" "n = n - by;" "step_down(20, 6)" (iterate (· > 0) (· - 6) (20 : Int)).2,
  counted "step_exact" "step_exact(int n, int by)" "n != 0" "n = n - by;" "step_exact(20, 5)" (iterate (· != 0) (· - 5) (20 : Int)).2,
  counted "grow" "grow(int n, int by)" "n < 1000" "n = n * by;" "grow(1, 3)" (iterate (· < 1000) (· * 3) 1).2,
  counted "collatz" "collatz(int n)" "n != 1" "n = n % 2 == 0 ? n / 2 : n * 3 + 1;" "collatz(27)" (iterate (· != 1) (fun n => if n % 2 == 0 then n / 2 else n * 3 + 1) 27).2,
  counted "wrap_tiny" "wrap_tiny(tiny n)" "n > 0" "n++;" "wrap_tiny(1 as tiny)" (iterate (fun (n : BitVec 8) => n.toInt > 0) (· + 1) 1).2,
  counted "wrap_ushort" "wrap_ushort(ushort n)" "n != 0" "n++;" "wrap_ushort(1 as ushort)" (iterate (fun (n : BitVec 16) => n != 0) (· + 1) 1).2,
  counted "wrap_uint" "wrap_uint(uint n)" "n != (0 as uint)" "n = n * (2 as uint);" "wrap_uint(1 as uint)" (iterate (fun (n : BitVec 32) => n != 0) (· * 2) 1).2,
  counted "double" "double_steps(double x)" "x != 1.0" "x = x + 0.125;" "double_steps(0.0)" (iterate (· != 8) (· + 1) 0).2,
  ends "gcd" ["int gcd(int a, int b) {\n    while (b != 0) {\n        int t = a % b;\n        a = b;\n        b = t;\n    }\n    return a;\n}"] ["println(\"{gcd(252, 105)}\");"] [toString (Nat.gcd 252 105)],
  ends "skip" ["int sum_steps(int n, int gap) {\n    int i = 0;\n    int sum = 0;\n    while (i < n) {\n        if (gap == 0) {\n            continue;\n        }\n        sum += i;\n        i += gap;\n    }\n    return sum;\n}"] ["println(\"{sum_steps(8, 2)}\");"] [toString (0 + 2 + 4 + 6)],
  ends "list" ["struct Node { int value; Node* next; }\nint total(Node* p) {\n    int s = 0;\n    while (p != null) {\n        s = s + p->value;\n        p = p->next;\n    }\n    return s;\n}"]
    ["Node c = Node{value: 3, next: null as Node*};", "Node b = Node{value: 2, next: &c};", "Node a = Node{value: 1, next: &b};", "println(\"{total(&a)}\");"] [toString (1 + 2 + 3)]]

end CmVerify.Items.Nat.Loop01
