import CmVerify.Items.Cm.Call01.Args

/-!
# CM-CALL-01 の再帰と相互再帰

期待する値は、`CmVerify/Spec/Call.lean` の参照実装から求める。
整数の引数は、`input` を通して、実行時に決まる値にする。
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Call

/-- 実引数を、実行時に決まる値にする関数（自分を呼ぶ枝は、使う値では通らない） -/
def input : String := fn "int input(int x)" ["if (x > 1000000) { return input(x - 1); }", "return x;"]

/-- 式の並びを、順に出力する検査（式の中の `$` に続く数は、`input(数)` に書き換える） -/
def exprCase (name : String) (decls : List String) (calls : List (String × String)) : ExecCase :=
  { name, decls := input :: decls, body := calls.map fun (e, _) => say (hole e), expect := lines (calls.map (·.2)) }

/-- `input` を通した整数の実引数 -/
def inp (n : Nat) : String := s!"input({n})"

/-- 型の範囲に収まる値の表記（収まらなければ、検査の誤りが分かる文字列にする） -/
def inRange (t : IntTy) (v : Int) : String := ((fits t v).map toString).getD "範囲の外の値"

/-! ## 自分を呼ぶ関数 -/

/-- 配列を値で受け取り、要素を1つ書き換えて自分へ渡し、戻り値の配列の先頭に、自分の仮引数の要素を足す関数の、参照実装 -/
def weave : List Int → Nat → List Int
  | xs, 0 => xs
  | xs, n + 1 =>
    let i := (n + 1) % 4
    let own := xs.set i (xs.getD i 0 * 2 + (n + 1 : Nat))
    let below := weave own n
    below.set 0 (below.getD 0 0 + own.getD 1 0)

def recursionCases : List ExecCase := [
  exprCase "rec_factorial_int" [fn "int fact_i(int n)" ["if (n <= 1) { return 1; }", "return n * fact_i(n - 1);"]]
    ([0, 1, 5, 12].map fun n => (s!"fact_i({inp n})", inRange .int (factorial n))),
  exprCase "rec_factorial_long" [fn "long fact_l(int n)" ["if (n <= 1) { return 1; }", "return fact_l(n - 1) * n;"]]
    ([0, 1, 13, 20].map fun n => (s!"fact_l({inp n})", inRange .long (factorial n))),
  exprCase "rec_factorial_tail" [fn "long fact_t(int n, long acc)" ["if (n <= 1) { return acc; }", "return fact_t(n - 1, acc * n);"]]
    ([1, 10, 20].map fun n => (s!"fact_t({inp n}, 1)", inRange .long (factorial n))),
  exprCase "rec_fibonacci" [fn "int fib(int n)" ["if (n < 2) { return n; }", "return fib(n - 1) + fib(n - 2);"]]
    ([0, 1, 2, 10, 20].map fun n => (s!"fib({inp n})", inRange .int (fibonacci n))),
  exprCase "rec_fibonacci_tail" [fn "long fib_t(int n, long a, long b)" ["return n == 0 ? a : fib_t(n - 1, b, a + b);"]]
    ([0, 1, 50, 90].map fun n => (s!"fib_t({inp n}, 0, 1)", inRange .long (fibonacci n))),
  exprCase "rec_gcd" [fn "int gcd_of(int a, int b)" ["if (b == 0) { return a; }", "return gcd_of(b, a % b);"]]
    ([(48, 36), (17, 5), (0, 9), (9, 0), (832040, 514229)].map fun (a, b) => (s!"gcd_of({inp a}, {inp b})", inRange .int (euclid a b))),
  exprCase "rec_power" [fn "long pow_of(long base, int n)" [
      "if (n == 0) { return 1; }", "long half = pow_of(base, n / 2);", "if (n % 2 == 0) { return half * half; }", "return half * half * base;"]]
    ([((2 : Int), 0), (2, 10), (2, 61), (-3, 39), (10, 18)].map fun (b, n) => (s!"pow_of({b}, {inp n})", inRange .long (power b n))),
  exprCase "rec_power_plain" [fn "int pow_i(int base, int n)" ["return n == 0 ? 1 : base * pow_i(base, n - 1);"]]
    ([((2 : Int), 30), (-2, 31), (7, 11)].map fun (b, n) => (s!"pow_i({b}, {inp n})", inRange .int (power b n))),
  exprCase "rec_sum_depth" [fn "int sum_i(int n)" ["if (n == 0) { return 0; }", "return n + sum_i(n - 1);"]]
    ([1, 10, 1000, 10000].map fun n => (s!"sum_i({inp n})", inRange .int (sumTo n))),
  exprCase "rec_sum_tail" [fn "long sum_t(int n, long acc)" ["if (n == 0) { return acc; }", "return sum_t(n - 1, acc + n);"]]
    ([1, 10, 1000, 10000].map fun n => (s!"sum_t({inp n}, 0)", inRange .long (sumTo n))),
  exprCase "rec_ackermann" [fn "int ack(int m, int n)" [
      "if (m == 0) { return n + 1; }", "if (n == 0) { return ack(m - 1, 1); }", "return ack(m - 1, ack(m, n - 1));"]]
    ([(0, 0), (1, 3), (2, 3), (3, 3)].map fun (m, n) => (s!"ack({inp m}, {inp n})", inRange .int (ackermann m n))),
  -- 二分探索（昇順の `3 * i + 1` の32個）
  exprCase "rec_search_pointer" [
      fn "int seek(int* xs, int lo, int hi, int key)" [
        "if (lo >= hi) { return -1; }", "int mid = lo + (hi - lo) / 2;", "if (xs[mid] == key) { return mid; }",
        "if (xs[mid] < key) { return seek(xs, mid + 1, hi, key); }", "return seek(xs, lo, mid, key);"],
      fn "int seek_all(int key)" ["int[32] xs;", "for (int i = 0; i < 32; i++) { xs[i] = i * 3 + 1; }", "return seek(&xs[0], 0, 32, key);"]]
    ([1, 49, 94, 50, 0, 200].map fun (key : Nat) =>
      (s!"seek_all({inp key})", toString (position ((List.range 32).map fun i => ((i * 3 + 1 : Nat) : Int)) key))),
  -- 固定長配列を、再帰のたびに値で渡す
  exprCase "rec_array_by_value" [fn "int drain(int[4] xs, int n)" [
      "if (n == 0) { return xs[0] + xs[1] * 10 + xs[2] * 100 + xs[3] * 1000; }", "xs[n % 4] = xs[n % 4] + 1;", "int below = drain(xs, n - 1);",
      "return below - xs[n % 4];"],
      fn "int drain_all(int n)" ["int[4] xs = [1, 2, 3, 4];", "int got = drain(xs, n);", "return got * 10 + xs[1];"]]
    ([0, 3, 6].map fun (n : Nat) =>
      let step := fun (xs : List Int) (i : Nat) => xs.set (i % 4) (xs.getD (i % 4) 0 + 1)
      let order := (List.range n).map (n - ·)
      let (last, taken) := order.foldl (fun (xs, t) i => let ys := step xs i; (ys, t + ys.getD (i % 4) 0)) (([1, 2, 3, 4] : List Int), (0 : Int))
      let got := last.getD 0 0 + last.getD 1 0 * 10 + last.getD 2 0 * 100 + last.getD 3 0 * 1000 - taken
      (s!"drain_all({inp n})", inRange .int (got * 10 + 2))),
  -- 固定長配列を、再帰のたびに値で返す
  exprCase "rec_array_return" [fn "int[4] weave(int[4] xs, int n)" [
      "if (n == 0) { return xs; }", "xs[n % 4] = xs[n % 4] * 2 + n;", "int[4] below = weave(xs, n - 1);", "below[0] = below[0] + xs[1];", "return below;"],
      fn "string weave_all(int n)" ["int[4] xs = [1, -2, 300000, 4];", "int[4] r = weave(xs, n);",
        "return \"{r[0]} {r[1]} {r[2]} {r[3]} / {xs[0]} {xs[1]} {xs[2]} {xs[3]}\";"]]
    ([0, 1, 5, 18].map fun n => (s!"weave_all({inp n})",
      " ".intercalate ((weave [1, -2, 300000, 4] n).map (inRange .int)) ++ " / 1 -2 300000 4")),
  -- 呼び出しごとのローカルの配列が、混ざらない
  exprCase "rec_local_array" [fn "int frames(int n)" [
      "int[8] own;", "for (int i = 0; i < 8; i++) { own[i] = n * 10 + i; }", "int below = n == 0 ? 0 : frames(n - 1);",
      "int bad = 0;", "for (int j = 0; j < 8; j++) { if (own[j] != n * 10 + j) { bad++; } }", "return below + own[n % 8] - bad * 1000000;"]]
    ([0, 1, 10, 1000].map fun n => (s!"frames({inp n})", inRange .int ((((List.range (n + 1)).map fun i => i * 10 + i % 8).foldl (· + ·) 0 : Nat)))),
  -- 構造体を値で渡し、構造体を返す（レジスタで渡る大きさと、メモリで渡る大きさ）
  exprCase "rec_small_struct" ["struct Pair { long a; long b; }",
      fn "Pair fib_pair(int n, Pair p)" ["if (n == 0) { return p; }", "return fib_pair(n - 1, Pair{a: p.b, b: p.a + p.b});"],
      fn "long fib_of(int n)" ["Pair start = Pair{a: 0, b: 1};", "Pair done = fib_pair(n, start);", "return done.a + start.a;"]]
    ([0, 1, 10, 90].map fun n => (s!"fib_of({inp n})", inRange .long (fibonacci n))),
  exprCase "rec_large_struct" ["struct Tally { long[6] at; int depth; }",
      fn "Tally tally(Tally t, int n)" ["if (n == 0) { return t; }", "t.at[n % 6] += n;", "t.depth++;", "Tally r = tally(t, n - 1);", "r.at[n % 6] -= t.depth;", "return r;"],
      fn "string tally_all(int n)" ["Tally t = Tally{at: [0, 0, 0, 0, 0, 0], depth: 0};", "Tally r = tally(t, n);",
        "return \"{r.at[0]}/{r.at[1]}/{r.at[2]}/{r.at[3]}/{r.at[4]}/{r.at[5]} {r.depth} {t.depth}\";"]]
    ([0, 7, 1000].map fun n =>
      -- `i` の段では、深さが `n - i + 1` になっている
      let at' := (List.range 6).map fun (s : Nat) => ((List.range n).map (· + 1)).foldl (fun (acc : Int) i => if i % 6 == s then acc + i - (n - i + 1 : Nat) else acc) 0
      (s!"tally_all({inp n})", "/".intercalate (at'.map toString) ++ s!" {n} 0")),
  -- ポインタの先へ書き込む再帰
  exprCase "rec_pointer_write" [
      fn "void count(int n, int* total)" ["if (n == 0) { return; }", "count(n - 1, total);", "*total = *total + n;"],
      fn "int count_all(int n)" ["int total = 0;", "count(n, &total);", "return total;"]]
    ([0, 10, 1000].map fun n => (s!"count_all({inp n})", inRange .int (sumTo n))),
  exprCase "rec_reverse_array" [
      fn "void flip(int* xs, int lo, int hi)" ["if (lo >= hi) { return; }", "int t = xs[lo];", "xs[lo] = xs[hi];", "xs[hi] = t;", "flip(xs, lo + 1, hi - 1);"],
      fn "string flip_all(int n)" ["int[5] xs = [10, 20, 30, 40, 50];", "flip(&xs[0], 0, n - 1);", "return \"{xs[0]} {xs[1]} {xs[2]} {xs[3]} {xs[4]}\";"]]
    ([1, 2, 5].map fun n => (s!"flip_all({inp n})", " ".intercalate ((([10, 20, 30, 40, 50].take n).reverse ++ [10, 20, 30, 40, 50].drop n).map toString))),
  -- `string` と浮動小数と幅の狭い型の再帰
  exprCase "rec_string" [fn "string repeat(string s, int n)" ["if (n == 0) { return \"\"; }", "return s + repeat(s, n - 1);"],
      fn "string repeat_all(int n)" ["return repeat(\"あb\", n);"]]
    ([0, 1, 40].map fun n => (s!"repeat_all({inp n})", String.join (List.replicate n "あb"))),
  exprCase "rec_double" [fn "double halve(double x, int n)" ["if (n == 0) { return x; }", "return halve(x / 2.0, n - 1);"]]
    [(s!"halve(1024.0, {inp 10})", "1"), (s!"halve(3.0, {inp 1})", "1.5")],
  exprCase "rec_tiny" [fn "tiny down(tiny x, utiny n)" ["if (n == (0 as utiny)) { return x; }", "tiny y = (x - 1) as tiny;", "utiny m = (n - 1) as utiny;", "return down(y, m);"]]
    [("down(-1 as tiny, 127 as utiny)", inRange .tiny (-1 - 127)), ("down(127 as tiny, 255 as utiny)", inRange .tiny (127 - 255))],
  -- 1つの式の中の2つの再帰の呼び出しと、呼び出しの後の出力
  { name := "rec_hanoi"
    decls := [input, fn "void hanoi(int n, string src, string dst, string tmp)" [
      "if (n == 0) { return; }", "hanoi(n - 1, src, tmp, dst);", say "{n}:{src}{dst}", "hanoi(n - 1, tmp, dst, src);"]]
    body := [s!"hanoi({inp 4}, \"A\", \"C\", \"B\");"]
    expect := lines ((Call.hanoi 4 "A" "C" "B").map fun (n, s, d) => s!"{n}:{s}{d}") },
  { name := "rec_order"
    decls := [input, fn "void nest(int n)" [say "in {n}", "if (n > 0) { nest(n - 1); }", say "out {n}"]]
    body := [s!"nest({inp 5});"]
    expect := lines (((List.range 6).reverse.map fun n => s!"in {n}") ++ ((List.range 6).map fun n => s!"out {n}")) } ]

/-! ## 互いに呼び合う関数 -/

def mutualCases : List ExecCase := [
  -- `is_even` の中の呼び出しは、定義より前の呼び出しである
  exprCase "mutual_even_odd" [
      fn "bool is_even(int n)" ["if (n == 0) { return true; }", "return is_odd(n - 1);"], fn "bool is_odd(int n)" ["if (n == 0) { return false; }", "return is_even(n - 1);"]]
    ([0, 1, 7, 1000, 9999].flatMap fun n => [(s!"is_even({inp n})", toString (isEven n)), (s!"is_odd({inp n})", toString (isOdd n))]),
  exprCase "mutual_ring3" [
      fn "string ring_a(int n)" ["if (n == 0) { return \"a\"; }", "return \"A\" + ring_b(n - 1);"],
      fn "string ring_b(int n)" ["if (n == 0) { return \"b\"; }", "return \"B\" + ring_c(n - 1);"],
      fn "string ring_c(int n)" ["if (n == 0) { return \"c\"; }", "return \"C\" + ring_a(n - 1);"]]
    ([0, 1, 2, 3, 20].flatMap fun n => [(s!"ring_a({inp n})", ringA n), (s!"ring_b({inp n})", ringB n), (s!"ring_c({inp n})", ringC n)]),
  -- 引数の型と個数が違う（`1` から `n` までの和を、`long` と `double` で運ぶ）
  exprCase "mutual_param_types" [
      fn "long by_long(int n, long acc)" ["if (n == 0) { return acc; }", "return by_double((acc + n) as double, (n - 1) as short, true);"],
      fn "long by_double(double acc, short n, bool on)" ["if (n == (0 as short)) { return acc as long; }", "return by_long((n as int) - 1, (acc as long) + n);"]]
    ([0, 1, 10, 1001].map fun n => (s!"by_long({inp n}, 0)", inRange .long (sumTo n))),
  -- 戻り値の型が違う
  exprCase "mutual_return_types" [
      fn "int as_int(int n)" ["if (n == 0) { return 0; }", "return (as_long(n - 1) as int) + n;"],
      fn "long as_long(int n)" ["if (n == 0) { return 0; }", "return (as_double(n - 1) as long) + n;"],
      fn "double as_double(int n)" ["if (n == 0) { return 0.0; }", "return (as_int(n - 1) as double) + n;"]]
    ([0, 1, 2, 3, 1000].map fun n => (s!"as_int({inp n})", inRange .int (sumTo n))),
  -- 構造体を返す関数と、構造体を受け取る関数
  exprCase "mutual_struct" ["struct Step { long total; int left; short tag; }",
      fn "Step grow(Step s)" ["if (s.left == 0) { return s; }", "return rest(s, s.left);"],
      fn "Step rest(Step s, int by)" ["s.total = s.total + by;", "s.left = s.left - 1;", "return grow(s);"],
      fn "string grow_all(int n)" ["Step s = Step{total: 0, left: n, tag: 9 as short};", "Step r = grow(s);", "return \"{r.total} {r.left} {r.tag} {s.total} {s.left}\";"]]
    ([0, 5, 1000].map fun n => (s!"grow_all({inp n})", s!"{sumTo n} 0 9 0 {n}")),
  -- ポインタの先へ、順に書き込む
  exprCase "mutual_pointer" [
      fn "void put_up(long* at, int n)" ["if (n == 0) { return; }", "*at = *at + n;", "put_down(at, n - 1);"],
      fn "void put_down(long* at, int n)" ["if (n == 0) { return; }", "*at = *at - n;", "put_up(at, n - 1);"],
      fn "long put_all(int n)" ["long v = 0;", "put_up(&v, n);", "return v;"]]
    -- `n - (n - 1) + (n - 2) - …` は、`n` を2で割って切り上げた値になる
    ([0, 1, 10, 999].map fun n => (s!"put_all({inp n})", toString ((n + 1) / 2))) ]

/-- 定義より前にある、いろいろな型の関数の呼び出し -/
def forwardCases : List ExecCase := [
  exprCase "mutual_forward" [
      fn "string early(int n)" ["Later v = later(n, 2.5);", "string t = later_text(\"x\", 3 as tiny);", "return \"{v.a} {v.b} {t}\";"],
      fn "Later later(int n, double d)" ["return Later{a: n, b: d};"], fn "string later_text(string s, tiny t)" ["return \"{s}{t}\";"],
      "struct Later { int a; double b; }"]
    [(s!"early({inp 7})", "7 2.5 x3")] ]

end CmVerify.Items.Cm.Call01
