import CmVerify.Items.Cm.Life08.Base

/-!
# CM-LIFE-08 の、関数の種類と、呼び出しの形と、宣言の場所の検査

どの検査も、`int` か `long` の `static` 変数へ、呼び出しごとに違う値を足して、足した後の値を返す関数（`acc`）を基本にする。
関数の種類、呼び出しの形、宣言の場所を変えても、変数が宣言ごとに1つで、値が残ることを確かめる。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-- `static int n = init; n = n + d; return n;` の動き -/
def acc (init : Int) : Static.Fn Int Int String := Static.always init fun s d => (s + d, toString (s + d))

/-- `acc` の本体（`extra` は、足す値の式） -/
def accBody (init : Int) (d : String := "d") : String := s!"static int n = {init}; n = n + {d}; return n;"

/-- 整数を返す式の、実引数からの呼び出し -/
def callOf (f : String) (a : Int) : String := hole s!"{f}({a})"

/-! ## 関数の種類 -/

def functionCases : List ExecCase := [
  -- 別の関数の、同じ名前の変数
  multiCase "fn_same_name" ["int sn_one(int d) { static int n = 5; n = n + d; return n; }", "int sn_two(int d) { static int n = -100; n = n + d; return n; }",
      "int sn_three(int d) { static int n = 5; n = n + d; return n; }"]
    [(callOf "sn_one", acc 5), (callOf "sn_two", acc (-100)), (callOf "sn_three", acc 5)] [(0, 1), (1, 10), (2, 100), (0, 1), (2, 100), (1, 10), (0, 1), (0, 1), (1, 10)],
  -- 1つの関数の、幾つかの変数（呼び出しごとに1つだけを書き換える）
  seqCase "fn_many_variables" ["string many(int k) { static int a = 1; static long b = 5000000000; static string c = \"c\"; static int e = 4; if (k == 0) { a = a + 10; } if (k == 1) { b = b + 1; } if (k == 2) { c = c + \"!\"; } if (k == 3) { e = e - 9; } return \"{a} {b} \" + c + \" {e}\"; }"]
    (fun (a : Int) => s!"many({a})")
    (Static.always (1, 5000000000, "c", 4) fun (a, b, c, e) k =>
      let v : Int × Int × String × Int := (if k == 0 then a + 10 else a, if k == 1 then b + 1 else b, if k == 2 then c ++ "!" else c, if k == 3 then e - 9 else e)
      (v, s!"{v.1} {v.2.1} {v.2.2.1} {v.2.2.2}")) [9, 0, 1, 2, 3, 2, 0, 9],
  -- メソッド（どのオブジェクトから呼んでも、同じ変数を使う）
  { seqCase "fn_method" ["struct Obj { int id; }", "impl Obj { int hit() { static int n = 1000; n = n + self.id; return n; } }"]
      (fun a => hole s!"o{a}.hit()") (acc 1000) [1, 20, 1, 300, 20] with
    body := ["Obj o1 = Obj{id: 1};", "Obj o20 = Obj{id: 20};", "Obj o300 = Obj{id: 300};"] ++ [1, 20, 1, 300, 20].map fun (a : Nat) => out (hole s!"o{a}.hit()") },
  -- 別の構造体の、同じ名前のメソッドの、同じ名前の変数と、同じ構造体の別のメソッド
  multiCase "fn_method_names" ["struct Left { int id; }", "struct Right { int id; }", "impl Left { int hit(int d) { static int n = 5; n = n + d; return n; } int hot(int d) { static int n = 50; n = n + d; return n; } }",
      "impl Right { int hit(int d) { static int n = 500; n = n + d; return n; } }", "int left_hit(int d) { Left x = Left{id: 0}; return x.hit(d); }",
      "int left_hot(int d) { Left x = Left{id: 0}; return x.hot(d); }", "int right_hit(int d) { Right x = Right{id: 0}; return x.hit(d); }"]
    [(callOf "left_hit", acc 5), (callOf "left_hot", acc 50), (callOf "right_hit", acc 500)] [(0, 1), (2, 1), (1, 1), (0, 1), (2, 1), (2, 1), (1, 1), (0, 1)],
  multiCase "fn_static_method" ["struct Maker { int id; }", "impl Maker { static int next(int d) { static int n = 30; n = n + d; return n; } static Maker make(int d) { static int n = 90; n = n + d; return Maker{id: n}; } }",
      "int made_id(int d) { Maker m = Maker::make(d); return m.id; }"]
    [(callOf "Maker::next", acc 30), (callOf "made_id", acc 90)] [(0, 1), (0, 2), (1, 5), (0, 3), (1, 5)],
  -- コンストラクタ（引数なしのものと、引数のあるもの）
  multiCase "fn_constructor" ["struct Built { int id; }", "impl Built { self() { static int n = 100; n = n + 1; self.id = n; } overload self(int d) { static int n = 200; n = n + d; self.id = n; } }",
      "int built_bare(int d) { Built b; return b.id; }", "int built_with(int d) { Built b(d); return b.id; }"]
    [(callOf "built_bare", Static.always 100 fun s _ => (s + 1, toString (s + 1))), (callOf "built_with", acc 200)] [(0, 0), (1, 7), (0, 0), (1, 9), (1, 1), (0, 0)],
  -- ジェネリック関数と、ジェネリック構造体のメソッド（型引数は1つだけ使う）
  seqCase "fn_generic" ["<T> T gen_last(T v) { static T keep = v; T r = keep; if (r != v) { keep = v; } return r; }"] (callOf "gen_last")
    (fun a => .decl a fun s => (a, toString s)) [5, 6, 6, -7, 8],
  seqCase "fn_generic_method" ["struct Hold<T> { T v; }", "impl<T> Hold<T> { int count(int d) { static int n = 60; n = n + d; return n; } }", "int hold_count(int d) { Hold<int> h = Hold<int>{v: d}; return h.count(d); }"]
    (callOf "hold_count") (acc 60) [1, 2, 3],
  -- インターフェースの値を通した呼び出し
  multiCase "fn_interface" ["interface Ticker { int tick(int d); }", "struct Fast { int v; }", "struct Slow { int v; }", "impl Fast for Ticker { int tick(int d) { static int n = 10; n = n + d * 100; return n; } }",
      "impl Slow for Ticker { int tick(int d) { static int n = 10; n = n + d; return n; } }", "int tick_any(Ticker t, int d) { return t.tick(d); }",
      "int tick_fast(int d) { Fast f = Fast{v: 0}; return tick_any(f, d); }", "int tick_slow(int d) { Slow f = Slow{v: 0}; return tick_any(f, d); }"]
    [(callOf "tick_fast", fun d => acc 10 (d * 100)), (callOf "tick_slow", acc 10)] [(0, 1), (1, 1), (0, 1), (1, 2), (1, 3), (0, 2)],
  seqCase "fn_primitive_impl" ["impl int { int seen() { static int n = 70; n = n + self; return n; } }", "int seen_int(int d) { return d.seen(); }"] (callOf "seen_int") (acc 70) [1, -5, 9],
  multiCase "fn_namespace" ["namespace north { int nsa(int d) { static int n = 100; n = n + d; return n; } }", "namespace south { int nsa(int d) { static int n = 200; n = n + d; return n; } }"]
    [(callOf "north::nsa", acc 100), (callOf "south::nsa", acc 200)] [(0, 1), (1, 1), (0, 1), (1, 1)],
  -- 再帰（再帰の呼び出しの間も、同じ変数を使う。深い呼び出しが足した後の値を、浅い呼び出しが読む）
  { name := "fn_recursion", decls := ["void dive(int k) { static int n = 5; n = n + 1; println(\"in {k} {n}\"); if (k > 0) { dive(k - 1); } println(\"out {k} {n}\"); }"]
    body := ["dive(3);", "dive(1);"]
    expect := exacts (Static.run (Static.always 5 fun (s : Int) (a : String × Bool) => let v := if a.2 then s + 1 else s; (v, s!"{a.1} {v}"))
      ([3, 1].flatMap fun k => (List.range (k + 1)).reverse.map (fun i => (s!"in {i}", true)) ++ (List.range (k + 1)).map fun i => (s!"out {i}", false))) },
  { name := "fn_mutual_recursion", decls := ["int ping(int k) { static int n = 0; n = n + 1; if (k > 0) { pong(k - 1); } return n; }", "int pong(int k) { static int n = 100; n = n + 1; if (k > 0) { ping(k - 1); } return n; }"]
    body := ["println(\"{ping(4)}\");", "println(\"{pong(0)}\");", "println(\"{pong(3)}\");", "println(\"{ping(0)}\");"], expect := exacts ["3", "103", "105", "6"] } ]

/-! ## 呼び出しの形 -/

/-- 呼び出しの形の検査で使う関数 -/
def stepDecl (name : String) (init : Int := 7) : String := s!"int {name}(int d) \{ {accBody init} }"

def callCases : List ExecCase :=
  let sum := fun (init : Int) (ds : List Int) => toString (ds.foldl (· + ·) init)
  [ { name := "call_loop", decls := [stepDecl "cl_loop"], body := ["for (int i = 1; i <= 5; i++) { println(\"{cl_loop(i)}\"); }", "println(\"{cl_loop(0)}\");"]
      expect := exacts (Static.run (acc 7) [1, 2, 3, 4, 5, 0]) },
    { name := "call_long_loop", decls := ["long cl_long(long d) { static long n = 5000000000; n = n + d; return n; }"]
      body := ["long last = 0;", "for (int i = 0; i < 100000; i++) { last = cl_long(i as long); }", "println(\"{last}\");", "println(\"{cl_long(1)}\");"]
      expect := exacts [toString (5000000000 + 4999950000 : Int), toString (5000000001 + 4999950000 : Int)] },
    { name := "call_ignored_result", decls := [stepDecl "cl_ignored"], body := ["cl_ignored(1);", "cl_ignored(2);", "println(\"{cl_ignored(0)}\");", "for (int i = 0; i < 3; i++) { cl_ignored(10); }", "println(\"{cl_ignored(0)}\");"]
      expect := exacts [sum 7 [1, 2], sum 7 [1, 2, 10, 10, 10]] },
    { name := "call_condition", decls := [stepDecl "cl_cond" 0], body := ["int turns = 0;", "while (cl_cond(3) < 20) { turns = turns + 1; }", "println(\"{turns}\");", "if (cl_cond(1) == 22) { println(\"hit\"); } else { println(\"miss\"); }", "println(\"{cl_cond(0)}\");"]
      expect := exacts ["6", "hit", "22"] },
    { name := "call_argument", decls := [stepDecl "cl_arg", "int cl_twice(int v, int w) { return v * 2 + w; }"], body := ["println(\"{cl_twice(cl_arg(1), 1)}\");", "println(\"{cl_twice(cl_arg(cl_arg(1)), 0)}\");", "println(\"{cl_arg(0)}\");"]
      expect := exacts ["17", "36", "18"] },
    -- 2つの関数から呼ぶ（小さい関数が呼び出し元へ展開されても、変数は1つである）
    { name := "call_two_callers", decls := [stepDecl "cl_shared", "int cl_from_a() { return cl_shared(1); }", "int cl_from_b() { int r = cl_shared(10); return r * 1000; }"]
      body := ["println(\"{cl_from_a()}\");", "println(\"{cl_from_b()}\");", "println(\"{cl_shared(100)}\");", "println(\"{cl_from_a()}\");", "println(\"{cl_from_b()}\");"]
      expect := exacts ["8", "18000", "118", "119", "129000"] },
    { name := "call_function_pointer", decls := [stepDecl "cl_ptr", stepDecl "cl_ptr_other" 500, "int cl_apply(int*(int) f, int v) { return f(v); }"]
      body := ["int*(int) f = cl_ptr;", "println(\"{f(1)}\");", "println(\"{cl_ptr(1)}\");", "println(\"{cl_apply(cl_ptr, 1)}\");", "println(\"{cl_apply(cl_ptr_other, 1)}\");", "println(\"{f(1)}\");", "println(\"{cl_ptr_other(1)}\");"]
      expect := exacts (Static.runAll (fun i => acc (if i = 0 then 7 else 500)) [(0, 1), (0, 1), (0, 1), (1, 1), (0, 1), (1, 1)]) },
    { name := "call_map", decls := [stepDecl "cl_map"], body := ["int[3] src = [1, 20, 300];", "int[] ys = src.map(cl_map);", "for (int y in ys) { println(\"{y}\"); }", "println(\"{cl_map(0)}\");"]
      expect := exacts (Static.run (acc 7) [1, 20, 300, 0]) },
    { name := "call_defer", decls := [stepDecl "cl_defer", "void cl_deferring() { defer cl_defer(10); cl_defer(1); println(\"{cl_defer(0)}\"); }"]
      body := ["cl_deferring();", "println(\"{cl_defer(0)}\");", "cl_deferring();", "println(\"{cl_defer(0)}\");"], expect := exacts ["8", "18", "19", "29"] },
    { name := "call_branches", decls := [stepDecl "cl_up", stepDecl "cl_down" 1000, "int cl_choose(bool up) { return up ? cl_up(1) : cl_down(-1); }", "int cl_match(int k) { return match (k) { 0 => cl_up(5), 1 => cl_down(-5), _ => 0 }; }"]
      body := ["println(\"{cl_choose(true)}\");", "println(\"{cl_choose(false)}\");", "println(\"{cl_match(1)}\");", "println(\"{cl_match(2)}\");", "println(\"{cl_match(0)}\");", "println(\"{cl_choose(true)}\");"]
      expect := exacts ["8", "999", "994", "0", "13", "14"] } ]

/-! ## 宣言の場所 -/

/-- 1回の呼び出しの中で、本体を `n` 回繰り返す（`f` は、変数の値と反復の番号から、新しい値を求める） -/
def iterate (n : Nat) (s : Int) (f : Int → Int → Int) : Int := (List.range n).foldl (fun s i => f s (Int.ofNat i)) s

def placeCases : List ExecCase := [
  -- 宣言を通らない呼び出しの後で、初めて通る
  seqCase "place_after_return" ["int pl_late(int k) { if (k < 2) { return -1; } static int n = k * 10; n = n + 1; return n; }"] (callOf "pl_late")
    (fun k => if k < 2 then .skip "-1" else .decl (k * 10) fun n => (n + 1, toString (n + 1))) [0, 1, 7, 1, 3, 2, 0, 9],
  -- 条件が真の呼び出しだけで宣言を通る
  seqCase "place_if" ["int pl_if(int k) { int r = 0; if (k % 2 == 1) { static int n = 40; n = n + k; r = n; } return r; }"] (callOf "pl_if")
    (fun k => if k % 2 == 1 then .decl 40 fun n => (n + k, toString (n + k)) else .skip "0") [0, 2, 3, 4, 5, 1, 6],
  multiCase "place_switch" ["int pl_switch(int k) { switch (k) { case(0) { static int a = 10; a = a + 1; return a; } case(1) { static int b = 20; b = b + 1; return b; } else { static int c = 30; c = c + 1; return c; } } return -1; }"]
    ([10, 20, 30].zipIdx.map fun (v, i) => (fun _ => hole s!"pl_switch({i})", Static.always v fun s _ => (s + 1, toString (s + 1)))) [(0, 0), (1, 0), (0, 0), (2, 0), (1, 0), (2, 0), (0, 0)],
  multiCase "place_match" ["int pl_match(int k) { int r = 0; match (k) { 0 => { static int a = 10; a = a + 1; r = a; } _ => { static int b = 20; b = b + 1; r = b; } } return r; }"]
    ([10, 20].zipIdx.map fun (v, i) => (fun _ => hole s!"pl_match({i})", Static.always v fun s _ => (s + 1, toString (s + 1)))) [(0, 0), (1, 0), (0, 0), (0, 0), (1, 0)],
  -- 入れ子のブロック（外側の変数を使う）
  seqCase "place_block" ["int pl_block(int d) { static int a = 1; { static int b = 100; b = b + a * d; a = a + 1; return b; } }"] (callOf "pl_block")
    (Static.always (1, 100) fun ((a, b) : Int × Int) d => ((a + 1, b + a * d), toString (b + a * d))) [1, 10, 100],
  -- ループの本体（反復をまたいで値が残り、初期化子は最初の反復でだけ評価される）
  seqCase "place_for" ["int pl_for(int n) { int t = 0; for (int i = 0; i < n; i++) { static int s = i + 5; s = s + i; t = s; } return t; }"] (callOf "pl_for")
    (Static.always 5 fun s n => let v := iterate n.toNat s (· + ·); (v, toString v)) [3, 4, 1],
  seqCase "place_while" ["long pl_while(int n) { int i = 0; long t = 0; while (i < n) { static long s = 1; s = s * 3; t = s; i = i + 1; } return t; }"] (callOf "pl_while")
    (Static.always 1 fun s n => let v := iterate n.toNat s fun s _ => s * 3; (v, toString v)) [4, 1, 20],
  seqCase "place_nested_loop" ["int pl_nested(int n) { int t = 0; for (int i = 0; i < n; i++) { for (int j = 0; j < 2; j++) { static int s = 100; s = s + i * 10 + j; t = s; } } return t; }"] (callOf "pl_nested")
    (Static.always 100 fun s n => let v := iterate (n.toNat * 2) s fun s k => s + (k / 2) * 10 + k % 2; (v, toString v)) [2, 3],
  seqCase "place_must" ["int pl_must(int d) { must { static int s = 60; s = s + d; return s; } }"] (callOf "pl_must") (acc 60) [1, 2, 3],
  -- ループの中で、`continue` で飛ばされなかった反復だけが宣言を通る
  seqCase "place_continue" ["int pl_skip(int n) { int t = -1; for (int i = 0; i < n; i++) { if (i % 3 != 2) { continue; } static int s = i * 10; s = s + 1; t = s; } return t; }"] (callOf "pl_skip")
    (fun n => if n < 3 then .skip "-1" else .decl 20 fun s => let v := s + n / 3; (v, toString v)) [2, 7, 1, 3, 12],
  -- 再帰の後で宣言を通る（最も深い呼び出しが初期化する）
  { name := "place_after_recursion", decls := ["int pl_deep(int k) { if (k > 0) { pl_deep(k - 1); } static int s = k * 10 + 5; s = s + k; println(\"{k} {s}\"); return s; }"], body := ["pl_deep(3);", "pl_deep(1);"]
    expect := exacts (Static.run (fun k => .decl (k * 10 + 5) fun s => (s + k, s!"{k} {s + k}")) [0, 1, 2, 3, 0, (1 : Int)]) },
  -- 初期化子を書いた変数の、書き換える前の値を返す
  seqCase "place_old_value" ["int pl_old(int d) { static int s = 3; int old = s; s = s + d; return old; }"] (callOf "pl_old") (Static.always 3 fun s d => (s + d, toString s)) [5, 60, 700],
  seqCase "place_postfix" ["int pl_postfix() { static int s = 0; return s++; }"] (fun (_ : Unit) => hole "pl_postfix()") (Static.always 0 fun (s : Int) _ => (s + 1, toString s)) [(), (), ()],
  -- 兄弟のブロックの、名前の違う変数（同じ名前の形は、別の検査にする）
  multiCase "place_siblings" ["int pl_sib(int k, int d) { if (k == 0) { static int left = 10; left = left + d; return left; } else { static int right = 200; right = right + d; return right; } }"]
    [(fun d => hole s!"pl_sib(0, {d})", acc 10), (fun d => hole s!"pl_sib(1, {d})", acc 200)] [(0, 1), (0, 1), (1, 1), (1, 1), (0, 1)],
  -- グローバル変数と同じ名前（宣言の中では隠し、グローバル変数は変わらない）
  { name := "place_hides_global", decls := ["int g_hidden = 7;", "int pl_hide(int d) { static int g_hidden = 70; g_hidden = g_hidden + d; return g_hidden; }"]
    body := ["println(\"{pl_hide(1)}\");", "println(\"{g_hidden}\");", "g_hidden = 9;", "println(\"{pl_hide(1)}\");", "println(\"{g_hidden}\");"], expect := exacts ["71", "7", "72", "9"] },
  -- 変数のアドレスを返す（外から書いた値が、次の呼び出しで見える）
  seqCase "place_address" ["int* pl_cell() { static int c = 40; c = c + 1; return &c; }", "int pl_poke(int v) { int* p = pl_cell(); int r = *p; if (v != 0) { *p = v; } return r; }"] (callOf "pl_poke")
    (Static.always 40 fun c v => (if v == 0 then c + 1 else v, toString (c + 1))) [0, 0, 500, 0, -9, 0],
  { name := "place_address_same", decls := ["long* pl_slot(int i) { static long[3] a = [1, 2, 3]; return &a[i]; }"]
    body := ["long* p = pl_slot(1);", "*p = 5000000001;", "long* q = pl_slot(1);", "println(\"{p == q} {*q}\");", "long* r = pl_slot(2);", "println(\"{p == r} {*r}\");"], expect := exacts ["true 5000000001", "false 3"] } ]

end CmVerify.Items.Cm.Life08
