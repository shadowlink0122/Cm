import CmVerify.Items.Cm.Call05.Base

/-!
# CM-CALL-05 の、ラムダの書き方とキャプチャを使う位置の検査

期待する行は、検査ごとに、`docs/tutorials/ja/advanced/lambda.md` の規則から求めて書く。

- `form_`: 本体の書き方（式、文、制御の文、戻り値の型の推論、仮引数の個数）
- `use_`: 本体の中で、キャプチャした変数を使う位置
- `variable_`: キャプチャする変数の宣言の場所（`static`、`const`、ループの変数、`match` の束縛）
- `call_`: 本体から呼ぶもの（メソッド、静的メソッド、キャプチャしないラムダ、組み込みのメソッド）
- `pointer_`: ポインタのキャプチャを通した書き込みの書き方
- `copy_`: キャプチャが値の複製であること
- `self_`: メソッドの中のラムダが使う `self`
- `accept_`: チュートリアルが挙げている、キャプチャ付きクロージャの使い方と、拒否される持ち出し方の、キャプチャしないラムダでの対照
- `example_`: チュートリアルの例

検査の中の関数の名前は `fn_` で始め、ラムダを入れる変数の名前と重ならないようにする。
-/

namespace CmVerify.Items.Cm.Call05

/-- 2つのフィールドを持つ構造体 -/
def spot : String := "struct Spot { int x; long y; }"
/-- `Spot` のメソッド -/
def spotImpl : String := "\n".intercalate ["impl Spot {", "    int bump(int d) { self.x = self.x + d; return self.x; }",
  "    long scaled(long by) { return self.y * by + self.x; }", "    static int origin() { return 90; }", "}"]

/-- 本体の書き方 -/
def formCases : List ExecCase := [
  plain "form_no_params" ["const int*() f = () => 41;", "const int*() h = () => { int t = f(); return t + 1; };", "println(\"{f()} {h()}\");"] ["41 42"],
  plain "form_void" ["const void*() f = () => { println(\"none\"); };", "const void*(int, string) h = (int x, string s) => { if (x < 0) { println(\"early {s}\"); return; } println(\"late {s} {x}\"); };",
    "f();", "h(-1, \"a\");", "h(2, \"b\");"] ["none", "early a", "late b 2"],
  plain "form_ten_params" ["const long*(long, tiny, long, short, int, bool, long, char, utiny, long) f = (long a, tiny b, long c, short d, int e, bool g, long h, char i, utiny j, long k) => {",
    "    println(\"{a} {b} {c} {d} {e} {g} {h} {i} {j} {k}\");", "    return a - k;", "};",
    "tiny b = -100;", "short d = -30000;", "utiny j = 200;", "long r = f(-5000000001, b, 3, d, -5, true, 5000000007, 'q', j, 10);", "println(\"{r}\");"]
    ["-5000000001 -100 3 -30000 -5 true 5000000007 q 200 10", "-5000000011"],
  -- 式の本体の戻り値の型は、式から推論される
  plain "form_inferred_types" ["const long*(long) f1 = (long x) => x * 3;", "const string*(string) f2 = (string s) => s + \"!\" + s;", "const bool*(int) f3 = (int x) => x > 3;",
    "const double*(double) f4 = (double d) => d * 0.5;", "const char*(string) f5 = (string s) => s[1];", "const Spot*(int) f6 = (int x) => Spot{x: x, y: -5000000001};",
    "Spot p = f6(4);", "double h = f4(5.0);", "string ab = \"ab\";", "string xyz = \"xyz\";", "println(\"{f1(-2000000001)} {f2(ab)} {f3(3)} {f3(4)} {h == 2.5} {f5(xyz)} {p.x} {p.y}\");"]
    ["-6000000003 ab!ab false true true y 4 -5000000001"] [spot],
  plain "form_loops" ["int limit = 5;", "const int*(int) f = (int step) => {", "    int sum = 0;", "    for (int i = 0; i < limit; i++) {", "        if (i == 3) { continue; }", "        sum += i * step;", "    }",
    "    while (sum < 100) { sum = sum * limit; }", "    for (;;) { sum++; if (sum > limit * 40) { break; } }", "    return sum;", "};", "println(\"{f(1)} {f(10)}\");", "limit = 6;", "println(\"{f(10)}\");"]
    ["201 351", "241"],
  plain "form_branches" ["int k = 3;", "const int*(int) f = (int x) => {", "    switch (x) {", "        case(1) { return k; }", "        case(2) { return k * 10; }", "        else { }", "    }",
    "    if (x > 50) { return 1; } else if (x > k) { int t = x - k; return t; }", "    return -1;", "};", "println(\"{f(1)} {f(2)} {f(60)} {f(10)} {f(3)}\");"] ["3 30 1 7 -1"],
  plain "form_defer" ["int k = 3;", "const int*() f = () => { defer println(\"defer {k}\"); println(\"body {k}\"); return k; };", "int a = f();", "k = 4;", "int b = f();", "println(\"{a} {b}\");"]
    ["body 3", "defer 3", "body 4", "defer 4", "3 4"],
  -- ループの反復ごとに宣言するラムダと、ループの中で呼び出すラムダ
  plain "form_declared_in_loop" ["int total = 0;", "for (int i = 1; i < 5; i++) {", "    int sq = i * i;", "    const int*(int) f = (int x) => x * 10 + sq;", "    total = total * 100 + f(i);", "}", "println(\"{total}\");"] ["11243956"],
  plain "form_called_in_loop" ["long acc = 1;", "const long*(long) f = (long x) => acc * x;", "for (int i = 1; i < 16; i++) { acc = f(i); }", "println(\"{acc}\");"] ["1307674368000"],
  plain "form_eight_captures" ["fn_eight(-100, 60000, \"ss\", Spot{x: 1, y: -5000000001}, true, 'z');"]
    ["-100 60000 ss 1 -5000000001 true z 70 5000000007 2 -5000000002", "-100 9 tt 8 -5000000001 true z 71 5000000007 3 4"]
    [spot, fn "void fn_eight(tiny a, ushort b, string c, Spot d, bool e, char g)" ["int h = 70;", "long i = 5000000007;",
      "const void*(int, long) f = (int x, long y) => { println(\"{a} {b} {c} {d.x} {d.y} {e} {g} {h} {i} {x} {y}\"); };", "f(2, -5000000002);", "b = 9;", "c = \"tt\";", "d.x = 8;", "h = 71;", "f(3, 4);"]]]

/-- キャプチャした変数 `x`、`s`、`xs` を本体で使うラムダを、`x` と `s` を書き換える前と後に呼び出す検査 -/
def useCase (name ty body before after : String) (decls : List String := []) : ExecCase :=
  plain ("use_" ++ name) [s!"fn_use_{name}(3, \"abcdef\");"] [before, after]
    (decls ++ [fn s!"void fn_use_{name}(int x, string s)" ["int[] xs = [10, 20, 30, 40];", s!"const {ty}*() f = () => {body};", s!"{ty} a = f();", say "{a}",
      "x = 2;", "s = \"uvwxyz\";", s!"{ty} b = f();", say "{b}"]])

/-- キャプチャした変数を使う位置（`x` は `3` から `2`、`s` は `abcdef` から `uvwxyz` になり、`xs` は `[10, 20, 30, 40]` である） -/
def useCases : List ExecCase :=
  [ useCase "interpolation" "string" "\"x={x} {x + 1} {x:04} {s}\"" "x=3 4 0003 abcdef" "x=2 3 0002 uvwxyz",
    useCase "match_subject" "int" "{ int r = 0; match (x) { 3 => { r = 70; }, _ => { r = 80; } } return r; }" "70" "80",
    useCase "match_arm" "int" "{ int q = 1; int r = match (q) { 1 => x * 100, _ => 0 }; return r; }" "300" "200",
    useCase "match_guard" "int" "{ int q = 5; int r = match (q) { n if n - x > 2 => 1, _ => 0 }; return r; }" "0" "1",
    useCase "match_result" "int" "match (x) { 3 => 33, 2 => 22, _ => 0 }" "33" "22",
    useCase "method_argument" "string" "s.substring(1, x)" "bc" "v",
    useCase "string_range" "string" "s[1:x]" "bc" "v",
    useCase "slice_range" "int" "{ int[] t = xs[1:x]; return (t.len() as int) * 100 + t[0]; }" "220" "120",
    useCase "index" "int" "xs[x] + x" "43" "32",
    useCase "ternary" "int" "x == 3 ? x * 7 : 0 - x" "21" "-2",
    useCase "condition" "int" "{ int n = 0; if (x > 2) { n = 1; } while (n < x) { n += 2; } return n; }" "3" "2",
    useCase "for_in" "int" "{ int r = 0; for (int e in xs) { r = r * x + e; } return r; }" "580" "260",
    useCase "array_literal" "int" "{ int[3] q = [x, x * 2, x * 3]; return q[2] * 10 + q[0]; }" "93" "62",
    useCase "struct_literal" "long" "{ Spot q = Spot{x: x, y: x * 5}; return q.y * 10 + q.x; }" "153" "102" [spot],
    useCase "cast" "long" "(x as long) * 5000000000" "15000000000" "10000000000",
    useCase "logical" "bool" "x > 2 && s.len() == 6" "true" "false",
    useCase "enum_payload" "int" "{ Pack q = Pack::Full(x); match (q) { Pack::Full(n) => { return n * 5; }, Pack::Empty => { return 0; } } return -1; }" "15" "10" ["enum Pack { Full(int), Empty }"],
    useCase "immediate_argument" "int" "((int y) => y * 10 + x)(x + 1)" "43" "32" ]

/-- キャプチャする変数の宣言の場所（ローカル変数、仮引数、グローバル変数のほか） -/
def variableCases : List ExecCase := [
  plain "variable_static" ["println(\"{fn_kept_total()}\");", "println(\"{fn_kept_total()}\");"] ["616", "1626"]
    [fn "int fn_kept_total()" ["static int n = 5;", "const int*(int) f = (int x) => x + n;", "int a = f(1);", "n = n + 10;", "return a * 100 + f(1);"]],
  plain "variable_const_local" ["const long k = -5000000001;", "const long*(long) f = (long x) => x + k;", "println(\"{f(1)}\");"] ["-5000000000"],
  plain "variable_const_global" ["const long*(long) f = (long x) => x + LIMIT;", "println(\"{f(1)}\");"] ["-5000000000"] ["const long LIMIT = -5000000001;"],
  plain "variable_loop" ["int r = 0;", "for (int i = 1; i < 4; i++) {", "    const int*(int) f = (int x) => x * i;", "    r = r * 10 + f(2);", "}", "println(\"{r}\");"] ["246"],
  plain "variable_for_in" ["int[3] a = [4, 5, 6];", "int r = 0;", "for (int e in a) {", "    const int*(int) f = (int x) => x + e;", "    r = r * 10 + f(1);", "}", "println(\"{r}\");"] ["567"],
  plain "variable_match_binding" ["fn_match_binding(Parcel::Heavy(-5000000001));", "fn_match_binding(Parcel::Light);"] ["-5000000000", "light"]
    ["enum Parcel { Heavy(long), Light }", fn "void fn_match_binding(Parcel o)" ["match (o) {", "    Parcel::Heavy(n) => { const long*(long) f = (long x) => x + n; println(\"{f(1)}\"); },", "    Parcel::Light => { println(\"light\"); },", "}"]]]

/-- 本体から呼ぶもの -/
def callCases : List ExecCase := [
  plain "call_method" ["fn_call_method(Spot{x: 3, y: 5000000001});"] ["10000000005", "20000000005 90"]
    [spot, spotImpl, fn "void fn_call_method(Spot p)" ["const long*(long) f = (long by) => p.scaled(by);", "println(\"{f(2)}\");", "p.x = 1;",
      "const int*() h = () => Spot::origin();", "println(\"{f(4)} {h()}\");"]],
  plain "call_plain_lambda" ["int k = 5;", "int*(int) first = (int x) => x + 100;", "const int*(int) f = (int x) => first(x) * k + first(k);", "println(\"{f(2)}\");", "k = 6;", "println(\"{f(3)}\");"] ["615", "724"],
  plain "call_function_pointer" ["int k = 5;", "int*(int) way = fn_thrice;", "const int*(int) f = (int x) => way(x) + k;", "println(\"{f(2)}\");", "fn_given_pointer(fn_thrice, 4);"] ["11", "12 1"]
    [fn "int fn_thrice(int v)" ["return v * 3;"], fn "void fn_given_pointer(int*(int) way, int n)" ["const int*(int) f = (int x) => way(x + n - 1) - way(n - 1) + n - 1;", "println(\"{f(1) + n + 2} {n - 3}\");"]],
  plain "call_builtin" ["string s = \"hello\";", "int[] xs = [3, 4, 5];", "const long*(long) f = (long x) => (s.len() as long) * 100 + (xs.len() as long) * 10 + x;", "println(\"{f(2)}\");", "s = \"ab\";", "xs.push(6);", "println(\"{f(7)}\");"] ["532", "247"],
  plain "call_interface" ["Chirp b = Chirp{n: 4};", "Speaks t = b;", "const int*(int) f = (int x) => t.speak(x);", "println(\"{f(5)}\");"] ["45"]
    ["interface Speaks { int speak(int x); }", "struct Chirp { int n; }", "impl Chirp for Speaks { int speak(int x) { return self.n * 10 + x; } }"],
  -- グローバル変数を書き換えるメソッドを呼んでも、呼び出した時点の複製は変わらない
  plain "call_global_changed" ["Counter c = Counter{step: 1};", "const int*() f = () => { c.advance(); return g_count; };", "int a = f();", "println(\"{a} {g_count}\");", "int b = f();", "println(\"{b} {g_count}\");"] ["1 2", "2 3"]
    ["int g_count = 1;", "struct Counter { int step; }", "impl Counter { void advance() { g_count = g_count + self.step; } }"]]

/-- ポインタのキャプチャを通した書き込み（`v` は `5`、`p` は `x` が `1` で `y` が `2` の `Spot`、`a` は `[1, 2, 3]`） -/
def pointerCases : List ExecCase :=
  let at' := fun (name body shown line : String) => plain ("pointer_" ++ name)
    ["int[3] store = [5, 6, 7];", "int* v = &store[1];", "Spot[2] spots = [Spot{x: 9, y: 8}, Spot{x: 1, y: 2}];", "Spot* p = &spots[1];", s!"const void*(int) f = (int d) => \{ {body} };", "f(40);", "fn_show_store(&store[0], &spots[0]);", "f(3);", "fn_show_store(&store[0], &spots[0]);"]
    [shown, line] [spot, spotImpl, fn "void fn_show_store(int* s, Spot* q)" ["println(\"{*s} {*(s + 1)} {*(s + 2)} {q->x} {q->y} {(q + 1)->x} {(q + 1)->y}\");"]]
  [ at' "assign" "*v = d;" "5 40 7 9 8 1 2" "5 3 7 9 8 1 2",
    at' "compound" "*v += d; *v *= 2;" "5 92 7 9 8 1 2" "5 190 7 9 8 1 2",
    at' "increment" "(*v)++; ++(*v); (*v)--;" "5 7 7 9 8 1 2" "5 8 7 9 8 1 2",
    at' "offset" "*(v + 1) = d; *(v - 1) = d + 1;" "41 6 40 9 8 1 2" "4 6 3 9 8 1 2",
    at' "arrow" "p->x = d; p->y -= 5000000001;" "5 6 7 9 8 40 -4999999999" "5 6 7 9 8 3 -10000000000",
    at' "arrow_increment" "p->x++; ++p->y;" "5 6 7 9 8 2 3" "5 6 7 9 8 3 4",
    at' "deref_field" "(*p).x = d;" "5 6 7 9 8 40 2" "5 6 7 9 8 3 2",
    at' "method" "p->bump(d);" "5 6 7 9 8 41 2" "5 6 7 9 8 44 2",
    at' "whole_struct" "*p = Spot{x: d, y: -5000000001};" "5 6 7 9 8 40 -5000000001" "5 6 7 9 8 3 -5000000001",
    at' "nested_lambda" "const void*() deep = () => { *v = d; p->x = d + 1; }; deep();" "5 40 7 9 8 41 2" "5 3 7 9 8 4 2",
    plain "pointer_in_field" ["int[2] store = [5, 6];", "Holder h = Holder{at: &store[1], n: 7};", "const void*(int) f = (int d) => { *h.at = d + h.n; };", "f(40);", "fn_show_pair(&store[0]);"] ["5 47"]
      ["struct Holder { int* at; int n; }", fn "void fn_show_pair(int* s)" ["println(\"{*s} {*(s + 1)}\");"]],
    plain "pointer_to_pointer" ["int[2] store = [5, 6];", "int*[1] ways = [&store[0]];", "int** q = &ways[0];", "int* second = &store[1];", "const void*(int) f = (int d) => { **q = d; *q = second; };", "f(40);", "f(41);", "fn_show_two(&store[0]);"] ["40 41"]
      [fn "void fn_show_two(int* s)" ["println(\"{*s} {*(s + 1)}\");"]] ]

/-- ポインタのキャプチャの、添字による書き込み（`p[n]` は `*(p + n)` と同じ場所である） -/
def pointerIndexCases : List ExecCase :=
  let at' := fun (name body line : String) => plain ("pointer_index_" ++ name)
    ["int[3] store = [5, 6, 7];", "int* v = &store[1];", s!"const void*(int) f = (int d) => \{ {body} };", "f(40);", "fn_show_three(&store[0]);"] [line]
    [fn "void fn_show_three(int* s)" ["println(\"{*s} {*(s + 1)} {*(s + 2)}\");"]]
  [ at' "assign" "v[1] = d;" "5 6 40", at' "compound" "v[0] += d;" "5 46 7",
    plain "pointer_index_field" ["Spot[2] spots = [Spot{x: 9, y: 8}, Spot{x: 1, y: 2}];", "Spot* p = &spots[0];", "const void*(int) f = (int d) => { p[1].x = d; };", "f(40);", "fn_show_spot(&spots[1]);"] ["40 2"]
      [spot, fn "void fn_show_spot(Spot* q)" ["println(\"{q->x} {q->y}\");"]] ]

/-- 値の複製 -/
def copyCases : List ExecCase := [
  -- 本体のローカル変数へ写してから書き換える
  plain "copy_local_struct" ["Spot p = Spot{x: 1, y: 2};", "const long*(int) f = (int d) => { Spot q = p; q.x = d; q.y = 50; return q.x * 1000 + q.y + p.x * 10 + p.y; };", "println(\"{f(3)} {p.x} {p.y}\");"] ["3062 1 2"] [spot],
  plain "copy_local_array" ["int[3] a = [1, 2, 3];", "const int*(int) f = (int d) => { int[3] b = a; b[1] = d; return b[0] * 1000 + b[1] * 10 + a[1]; };", "println(\"{f(7)} {a[0]} {a[1]} {a[2]}\");"] ["1072 1 2 3"],
  -- メソッドが `self` を書き換えても、書き換わるのは複製で、次の呼び出しは元の変数の値から始まる
  plain "copy_method_struct" ["Spot p = Spot{x: 1, y: 2};", "const int*(int) f = (int d) => { int a = p.bump(d); int b = p.bump(d); return a * 100 + b; };", "println(\"{f(3)}\");", "println(\"{f(4)}\");", "println(\"{p.x} {p.y}\");"] ["407", "509", "1 2"] [spot, spotImpl],
  plain "copy_method_element" ["Spot[2] ps = [Spot{x: 1, y: 2}, Spot{x: 10, y: 3}];", "const int*(int) f = (int d) => { int a = ps[1].bump(d); return a * 100 + ps[1].x; };", "println(\"{f(3)}\");", "println(\"{f(4)}\");", "println(\"{ps[0].x} {ps[1].x} {ps[1].y}\");"]
    ["1313", "1414", "1 10 3"] [spot, spotImpl]]

/-- メソッドの中のラムダ -/
def selfCases : List ExecCase :=
  let decls := ["struct Robot { int id; long mass; string name; }", "\n".intercalate ["impl Robot {",
    "    long weigh(long by) {", "        const long*(long) f = (long v) => v * 10 + self.mass;", "        long a = f(by);", "        self.mass = self.mass + 5;", "        println(\"{a}\");", "        return f(by);", "    }",
    "    string label() { const string*(string) f = (string s) => s + self.name + \"{self.id}\"; return f(\"<\"); }",
    "    int deep(int d) { const int*(int) f = (int v) => { const int*(int) h = (int w) => w * self.id; return h(v + 1); }; return f(d); }", "}"]]
  [ plain "self_struct" ["Robot r = Robot{id: 7, mass: -5000000001, name: \"rb\"};", "long w = r.weigh(2);", "println(\"{w} {r.mass}\");", "println(\"{r.label()} {r.deep(5)}\");"] ["-4999999981", "-4999999976 -4999999996", "<rb7 42"] decls,
    plain "self_enum" ["Tone1 c = Tone1::High;", "println(\"{c.via(4)}\");"] ["70004"] ["enum Tone1 { Low = 3, High = 70000 }", "impl Tone1 { int via(int d) { const int*(int) f = (int v) => v + (self as int); return f(d); } }"],
    plain "self_primitive_copied" ["long c = -5000000001;", "println(\"{c.shifted(4)}\");"] ["-4999999997"] ["impl long { long shifted(long d) { long me = self; const long*(long) f = (long v) => v + me; return f(d); } }"] ]

/-- 使ってよい形と、持ち出し方の対照 -/
def acceptCases : List ExecCase :=
  let plus := "const int*(int) f = (int x) => x + 9;"
  [ plain "accept_direct" ["int k = 5;", "bool c = true;", "const int*(int) f = (int x) => x + k;", "const int*(int) h = (int x) => x - k;", "int d = c ? f(10) : h(10);", "c = false;", "int e = c ? f(10) : h(10);", "println(\"{d} {e}\");"] ["15 5"],
    plain "accept_moved" ["int k = 5;", "int*(int) f = (int x) => x + k;", "int*(int) h = move f;", "println(\"{h(1)}\");", "k = 9;", "println(\"{h(1)}\");"] ["6", "10"],
    plain "accept_reassign_plain" ["int*(int) f = (int x) => x + 1;", "println(\"{f(1)}\");", "f = (int x) => x * 50;", "println(\"{f(1)}\");"] ["2", "50"],
    -- 拒否の検査と同じ形を、キャプチャしないラムダで書いた対照
    plain "accept_plain_arguments" [plus, "Taker m(f);", "println(\"{m.k} {m.take(f, 1)} {Taker::run(f)} {fn_apply(f, 3)} {fn_apply(&f, 4)} {fn_apply_alias(f)} {fn_apply_generic(f, 5)}\");"] ["11 21 11 12 13 10 14"]
      ["typedef Way = int*(int);", "\n".intercalate ["struct Taker { int k; }", "impl Taker {", "    self(int*(int) way) { self.k = way(2); }", "    int take(int*(int) way, int v) { return way(v) + self.k; }", "    static int run(int*(int) way) { return way(2); }", "}"],
        fn "int fn_apply(int*(int) way, int v)" ["return way(v);"], fn "int fn_apply_alias(Way way)" ["return way(1);"], fn "<T> T fn_apply_generic(T*(T) way, T v)" ["return way(v);"]],
    plain "accept_plain_places" [plus, "Keeper h = Keeper{cb: f, z: 1};", "println(\"{(h.cb)(1)}\");", "h.cb = (int x) => x * 2;", "println(\"{(h.cb)(4)} {h.z}\");", "Way2[2] ws = [f, f];", "ws[0] = (int x) => x - 1;", "Way2 w0 = ws[0];", "Way2 w1 = ws[1];", "println(\"{w0(1)} {w1(1)}\");",
      "Way2[] many = [];", "many.push(f);", "println(\"{many.len()}\");", "static int*(int) kept = (int x) => x + 2;", "println(\"{kept(1)}\");", "void* p = f as void*;", "const int*(int) back = p as int*(int);", "println(\"{back(1)}\");"] ["10", "8 1", "0 10", "1", "3", "10"]
      ["typedef Way2 = int*(int);", "struct Keeper { int*(int) cb; int z; }"],
    plain "accept_plain_assigned" ["static int*(int) kept = (int x) => x;", "g_plain_later = (int x) => x * 50;", "ns_plain_later::slot = (int x) => x * 60;", "kept = (int x) => x * 70;", "Way9 f = ns_plain_later::slot;", "println(\"{g_plain_later(1)} {f(1)} {kept(1)}\");",
      "int*(int) g = (int x) => x * 10;", "g_plain_later = g;", "ns_plain_later::slot = g;", "kept = g;", "Way9 h = ns_plain_later::slot;", "println(\"{g_plain_later(1)} {h(2)} {kept(3)}\");"] ["50 60 70", "10 20 30"]
      ["typedef Way9 = int*(int);", "Way9 g_plain_later = (int x) => x;", "\n".intercalate (braces "namespace ns_plain_later" ["Way9 slot = (int x) => x;"])],
    plain "accept_plain_leaks" [plus, "Agent m = Agent(f);", "const int*(Way4) h = fn_pointed_plain;", "Option<Way4> o = Option::Some(f);", "Way4 g = o.unwrap();", "Result<Way4, int> r = Result::Ok(f);", "Slack u = f;", "Way4 w = u as Way4;",
      "println(\"{m.k} {Agent::run_after(3, f)} {Agent::run((int x) => x * 3)} {h(f)} {g(1)} {r.is_ok()} {w(2)}\");"] ["11 12 6 10 10 true 11"]
      ["typedef Way4 = int*(int);", "typedef Slack = int*(int) | int;", fn "int fn_pointed_plain(int*(int) way)" ["return way(1);"], "\n".intercalate ["struct Agent { int k; }", "impl Agent {", "    self(int*(int) way) { self.k = way(2); }",
        "    static int run(int*(int) way) { return way(2); }", "    static int run_after(int v, int*(int) way) { return way(v); }", "}"]],
    -- 呼び出し先のレシーバの形（ポインタ、インターフェース値、ジェネリック構造体、enumとジェネリック構造体の静的メソッド）
    plain "accept_plain_receivers" [plus, "Pump m = Pump{k: 2};", "Pump* p = &m;", "Drives i = m;", "Cask<int> b = Cask<int>{v: 3};", "println(\"{p->take(f)} {i.take(f)} {b.apply(f)} {Shade::run(f)} {Cask<int>::run(f, 5)}\");"] ["11 11 12 13 14"]
      ["interface Drives { int take(int*(int) way); }", "struct Pump { int k; }", "impl Pump for Drives { int take(int*(int) way) { return way(self.k); } }", "enum Shade { Dark = 1, Pale = 2 }", "impl Shade { static int run(int*(int) way) { return way(4); } }",
        "struct Cask<T> { T v; }", "impl<T> Cask<T> { T apply(T*(T) way) { return way(self.v); } static T run(T*(T) way, T w) { return way(w); } }"],
    -- 分岐の値、リテラルの要素、ペイロード、キャスト（どちらの分岐を選んでも同じ値になるラムダを並べて、分岐の値に書けることだけを確かめる）
    plain "accept_plain_values" [plus, "bool c = f(0) > 3;", "int*(int) g = c ? f : (int x) => x + 9;", "int b = (c ? f : f)(10);", "int*(int) h = match (b) { 19 => f, _ => (int x) => x + 9 };", "Way5[] ws = [f];", "Duty e = Duty::Work(f);", "int*(int) k = f as int*(int);",
      "println(\"{g(1)} {b} {h(2)} {ws.len()} {k(3)}\");", "match (e) { Duty::Work(w) => { println(\"{w(4)}\"); }, Duty::Rest => { println(\"rest\"); } }"] ["10 19 11 1 12", "13"]
      ["typedef Way5 = int*(int);", "enum Duty { Work(int*(int)), Rest }"],
    -- 別名、型引数、ユニオンで書いた格納先
    plain "accept_plain_aliases" [plus, "Rack h = Rack{cb: f, z: 1};", "Tray<Way6> t = Tray<Way6>{v: f};", "Way6 g = t.v;", "Crate u = Crate{e: f};", "Way6 w = u.e as Way6;", "Loose[] es = [];", "es.push(f);", "Chore a = Chore::Work(f);", "Perhaps<Way6> b = Perhaps::Has(f);",
      "println(\"{(h.cb)(1)} {g(2)} {w(3)} {es.len()} {fn_loose_argument(f)}\");", "match (a) { Chore::Work(x) => { println(\"{x(5)}\"); }, Chore::Rest => { println(\"rest\"); } }", "match (b) { Perhaps::Has(y) => { println(\"{y(6)}\"); }, Perhaps::Gone => { println(\"gone\"); } }"]
      ["10 11 12 1 13", "14", "15"]
      ["typedef Way6 = int*(int);", "typedef Loose = int*(int) | int;", "struct Rack { Way6 cb; int z; }", "struct Tray<T> { T v; }", "struct Crate { Loose e; }", "enum Chore { Work(Way6), Rest }", "enum Perhaps<T> { Has(T), Gone }",
        fn "int fn_loose_argument(Loose e)" ["Way6 v = e as Way6;", "return v(4);"]],
    -- 宣言の初期化子と、デフォルト引数の値に書いた、何もキャプチャしないラムダ（グローバル変数を使う形は `Globals.lean` にある）
    plain "accept_plain_defaults" ["Way8 a = g_plain_row[0];", "Way8 b = g_plain_row[1];", "Way8 c = g_plain_loose as Way8;", "Way8 d = ns_plain::slot;", "Lever t = Lever{k: 10};", "long p = 5000000000;", "string q = \"a\";",
      "println(\"{g_plain_slot(1)} {G_PLAIN_SLOT(1)} {(g_plain_kept.cb)(1)} {a(1)} {b(1)} {c(1)} {d(1)}\");",
      "println(\"{fn_plain_default(1)} {fn_plain_default(1, (int x) => x * 9)} {t.take(1)} {t.take(1, (int x) => x * 9)}\");",
      "println(\"{fn_plain_middle(2)} {fn_plain_middle(2, (int x) => x * 9)} {fn_plain_generic(p)} {fn_plain_generic(q)}\");"] ["2 8 3 4 5 10 11", "6 9 17 19", "17 21 9 9"]
      ["typedef Way8 = int*(int);", "typedef Loose8 = int*(int) | int;", "struct Kept { int*(int) cb; int z; }", "Way8 g_plain_slot = (int x) => x + 1;", "const Way8 G_PLAIN_SLOT = (int x) => x + 7;",
        "Kept g_plain_kept = Kept{cb: (int x) => x + 2, z: 1};", "Way8[2] g_plain_row = [(int x) => x + 3, (int x) => x + 4];", "Loose8 g_plain_loose = (int x) => x + 9;", "\n".intercalate (braces "namespace ns_plain" ["Way8 slot = (int x) => x + 10;"]),
        fn "int fn_plain_default(int v, int*(int) way = (int x) => x + 5)" ["return way(v);"], fn "int fn_plain_middle(int v, int*(int) way = (int x) => x * 7, int w = 3)" ["return way(v) + w;"],
        fn "<T> int fn_plain_generic(T v, int*(int) way = (int x) => x + 8)" ["T w = v;", "return way(1);"], "struct Lever { int k; }",
        "\n".intercalate (braces "impl Lever" (braces "int take(int v, int*(int) way = (int x) => x + 6)" ["return way(v) + self.k;"]))],
    plain "accept_plain_return" ["int*(int) f = fn_make();", "const Way3*() mk = () => (int x) => x + 1;", "Way3 h = mk();", "println(\"{f(1)} {h(1)}\");"] ["8 2"] ["typedef Way3 = int*(int);", fn "int*(int) fn_make()" ["return (int x) => { return x + 7; };"]] ]

/-- チュートリアルの例 -/
def exampleCases : List ExecCase := [
  plain "example_basic" ["int*(int) double_it = (int x) => { return x * 2; };", "int*(int) triple = (int x) => x * 3;", "println(\"{double_it(5)}\");", "println(\"{triple(5)}\");"] ["10", "15"],
  plain "example_higher" ["int[5] arr = [1, 2, 3, 4, 5];", "int[] doubled = arr.map((int x) => x * 2);", "int[] evens = arr.filter((int x) => x % 2 == 0);", "int total = arr.reduce((int acc, int x) => acc + x, 0);",
    "println(\"{doubled.len()} {doubled[0]} {doubled[4]} {evens.len()} {evens[0]} {evens[1]} {total}\");", "int[4] a = [3, 1, 4, 2];", "int[] desc = a.sortBy((int x, int y) => y - x);", "println(\"{desc[0]} {desc[1]} {desc[2]} {desc[3]}\");"] ["5 2 10 2 2 4 15", "4 3 2 1"],
  plain "example_parameters" ["int*(int, int) add = (int a, int b) => { return a + b; };", "println(\"{add(3, 4)}\");", "void*(int) print_it = (int x) => {", "    println(\"Value: {x}\");", "};", "print_it(42);"] ["7", "Value: 42"],
  plain "example_callback" ["fn_process((int x) => x + 100, 5);"] ["105"] [fn "void fn_process(int*(int) callback, int value)" ["println(\"{callback(value)}\");"]],
  plain "example_pointer" ["int x = 1;", "int* px = &x;", "const void*() f = () => { *px = 42; };", "f();", "println(\"{x}\");"] ["42"],
  plain "example_captured" ["int base = 10;", "const int*(int) calc = (int v) => {", "    int t = v * 2;", "    println(\"base={base}\");", "    return t + base;", "};", "println(\"{calc(3)}\");", "base = 20;", "println(\"{calc(3)}\");"] ["base=10", "16", "base=20", "26"],
  plain "example_destructor" ["fn_example_destructor();"] ["101 101", "end", "dtor 1"]
    ["struct Res { int id; }", "impl Res { ~self() { println(\"dtor {self.id}\"); } }",
      fn "void fn_example_destructor()" ["Res r = Res{id: 1};", "const int*() f = () => r.id + 100;", "Res* p = &r;", "const int*() h = () => p->id + 100;", "println(\"{f()} {h()}\");", "println(\"end\");"]],
  plain "example_nested" ["int a = 5;", "const int*() outer = () => {", "    const int*() inner = () => a + 1;", "    return inner();", "};", "println(\"{outer()}\");"] ["6"],
  plain "example_forms" ["int n = 7;", "int v = ((int x) => x + n)(1);", "const int*(int) f = (int x) => x + n;", "auto h = f;", "println(\"{v} {h(1)}\");", "int[3] arr = [1, 2, 3];", "int[] added = arr.map(h);", "println(\"{added.len()} {added[0]} {added[1]} {added[2]}\");"] ["8 8", "3 8 9 10"],
  plain "example_body_local" ["int*(int) f = (int x) => {", "    int d = x * 2;", "    return d;", "};", "int now = ((int x) => x * 2)(21);", "println(\"{f(4)} {now}\");"] ["8 42"]]

/-! ## 今の `cm` でコンパイルできない形と、誤る形（検査ごとに別のプログラムにする） -/

/-- 本体から呼ぶトップレベルの関数 -/
def functionCases : List ExecCase :=
  let twice := fn "int fn_twice(int v)" ["return v * 2;"]
  [ plain "function_only" ["const int*(int) f = (int x) => fn_twice(x) + 3;", "println(\"{f(1)}\");"] ["5"] [twice],
    plain "function_and_capture" ["int base = 3;", "const int*(int) f = (int x) => { return fn_twice(x) + base; };", "println(\"{f(1)}\");"] ["5"] [twice],
    plain "function_no_params" ["int a = 4;", "int b = 5;", "const long*() f = () => fn_pair(a, b);", "println(\"{f()}\");"] ["400000000005"] [fn "long fn_pair(long a, long b)" ["return a * 100000000000 + b;"]],
    plain "function_two_functions" ["string s = \"ab\";", "const string*(int, string) f = (int n, string t) => fn_wrap(t) + fn_wrap(s) + \"{n}\";", "println(f(3, \"q\"));"] ["<q><ab>3"] [fn "string fn_wrap(string t)" ["return \"<\" + t + \">\";"]],
    plain "function_nested" ["const int*(int) f = (int x) => { const int*(int) h = (int y) => fn_twice(y); return h(x + 1); };", "println(\"{f(1)}\");"] ["4"] [twice],
    plain "function_immediate" ["int r = ((int x) => fn_twice(x) + 1)(4);", "println(\"{r}\");"] ["9"] [twice],
    plain "function_passed" ["int r = fn_run((int x) => fn_twice(x) + 3, 1);", "println(\"{r}\");"] ["5"] [twice, fn "int fn_run(int*(int) way, int v)" ["return way(v);"]] ]

/-- プリミティブ型の `self` を直接書いたラムダ -/
def primitiveSelfCases : List ExecCase :=
  let at' := fun (ty value : String) => plain s!"self_{ty}" [s!"{ty} c = {value};", s!"{ty} r = c.itself();", "println(\"{r}\");"] [value] [s!"impl {ty} \{ {ty} itself() \{ const {ty}*() f = () => self; return f(); } }"]
  [at' "int" "7000001", at' "long" "-5000000001", at' "double" "2.5"]

/-- ラムダの先頭の仮引数の型（構文エラーになるもの） -/
def firstParamCases : List ExecCase :=
  ([("isize", "-5000000001"), ("usize", "5000000001"), ("udouble", "2.5")].map fun (ty, v) =>
    plain s!"first_{ty}" [s!"const bool*({ty}) f = ({ty} v) => v == (({v}) as {ty});", s!"{ty} x = ({v}) as {ty};", "println(\"{f(x)}\");"] ["true"])
  ++ [plain "first_slice_postfix" ["const int*(Row) f = (int[] v) => v[1];", "int[] x = [4, 5, 6];", "println(\"{f(x)}\");"] ["5"] ["typedef Row = int[];"],
    plain "first_array_postfix" ["const int*(Row3) f = (int[3] v) => v[1];", "int[3] x = [4, 5, 6];", "println(\"{f(x)}\");"] ["5"] ["typedef Row3 = int[3];"],
    plain "first_slice_alias" ["const long*(Row4) f = (Row4 v) => v.len() as long;", "int[] x = [4, 5, 6];", "println(\"{f(x)}\");"] ["3"] ["typedef Row4 = int[];"]]

end CmVerify.Items.Cm.Call05
