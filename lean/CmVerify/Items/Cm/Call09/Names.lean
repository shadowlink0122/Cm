import CmVerify.Items.Cm.Call09.Base

/-!
# CM-CALL-09 の、関数、定数、変数の名前の検査

- `name_` — 名前空間の木の、いろいろな場所に、違う値を持つ関数、定数、変数を置き、いろいろな場所から、いろいろな書き方の名前で読む
- `variable_` — 名前空間の変数への書き込みと、文字列、配列、スライスなどの型の変数
- `function_` — 名前空間の関数の再帰、デフォルト引数、`static` 変数、関数ポインタなど
- `random_` — 疑似乱数で作った名前空間の木

宣言には、宣言ごとに違う値を持たせる。
読んだ値がどの宣言のものかは、`CmVerify/Spec/Scope.lean` の `resolve` で決める。
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-! ## 木から作るソース -/

/-- 値を持つ宣言の種類 -/
inductive Kind where
  | function | constant | variable
  deriving BEq, Repr, Inhabited

/-- 宣言の印（種類と、宣言ごとに違う値） -/
structure Mark where
  kind : Kind
  value : Int
  deriving BEq, Repr, Inhabited

/-- 印の付いた宣言 -/
def Mark.decl (name : String) (m : Mark) : String := match m.kind with
  | .function => s!"int {name}() \{ return {m.value}; }"
  | .constant => s!"const int {name} = {m.value};"
  | .variable => s!"int {name} = {m.value};"

/-- 名前 `p` で宣言の値を読む式 -/
def Mark.read (p : Path) (m : Mark) : String := match m.kind with
  | .function => p.text ++ "()"
  | _ => p.text

/-- 読み取り（書く場所と、書く名前） -/
structure Read where
  at' : Path
  name : Path
  deriving BEq, Repr, Inhabited

/-- 読み取りの値を返す関数の名前（`n` は、読み取りの番号） -/
def reader (id : String) (n : Nat) : String := s!"see{n}{id}"

mutual

/-- 1つの宣言のソース（`reads` のうち、この名前空間に書くものを、宣言の後ろに置く） -/
def source (id : String) (reads : List (Nat × Read × String)) (at' : Path) : Decl Mark → List String
  | .space n items => [block s!"namespace {n}" (sources id reads (at' ++ [n]) items ++ (reads.filter fun (_, r, _) => r.at' == at' ++ [n]).map fun (k, _, e) => s!"int {reader id k}() \{ return {e}; }")]
  | .type n _ nested => [block s!"struct {n}" (sources id reads (at' ++ [n]) nested ++ ["int own;"])]
  | .value n m => [m.decl n]

/-- 宣言の並びのソース -/
def sources (id : String) (reads : List (Nat × Read × String)) (at' : Path) : List (Decl Mark) → List String
  | [] => []
  | d :: ds => source id reads at' d ++ sources id reads at' ds

end

/-- 木 `ds` を宣言し、`reads` を順に読む検査（名前が決まらない読み取りがあれば、期待する行を空にする） -/
def treeCase (name id : String) (ds : List (Decl Mark)) (reads : List Read) : ExecCase :=
  let t := Decl.tables [] ds
  let found := reads.map fun r => resolve t r.at' r.name
  let ok := !reads.isEmpty && reads.all fun r => settled t r.at' r.name
  let rs := (List.range reads.length).filterMap fun (k : Nat) => (reads[k]?).map fun r => (k, r, ((found[k]?).join.map (·.read r.name)).getD "")
  let calls := rs.map fun (k, r, e) => if r.at'.isEmpty then e else Path.text (r.at' ++ [reader id k]) ++ "()"
  { name, decls := sources id rs [] ds, body := (List.range calls.length).map fun (k : Nat) => s!"println(\"{k}: " ++ hole (calls.getD k "") ++ "\");"
    expect := if ok then lines ((List.range found.length).map fun (k : Nat) => s!"{k}: " ++ ((found[k]?).join.elim "" fun m => toString m.value)) else [] }

/-- 関数、定数、変数を1つずつ宣言する（名前は `f`、`K`、`v` と `suffix`、値は `base` から1ずつ増やす） -/
def trio (suffix : String) (base : Int) : List (Decl Mark) := [.value ("f" ++ suffix) ⟨.function, base⟩, .value ("K" ++ suffix) ⟨.constant, base + 1⟩, .value ("v" ++ suffix) ⟨.variable, base + 2⟩]

/-- `trio` の3つを、場所 `at'` から、前に `pre` を付けて読む -/
def readTrio (suffix : String) (at' pre : Path) : List Read := ["f", "K", "v"].map fun n => { at', name := pre ++ [n ++ suffix] }

/-- 関数を除いた `trio` -/
def pair (suffix : String) (base : Int) : List (Decl Mark) := (trio suffix base).drop 1

def readPair (suffix : String) (at' pre : Path) : List Read := (readTrio suffix at' pre).drop 1

def nameCases : List ExecCase :=
  let a := fun (i : String) => "alpha" ++ i
  let b := fun (i : String) => "beta" ++ i
  let c := fun (i : String) => "gamma" ++ i
  [ -- 1つの名前空間: 外からは修飾して、中からは修飾せずに読む
    (let i := "_p01"; treeCase "name_single" i [.space (a i) (trio i 110)] (readTrio i [] [a i] ++ readTrio i [a i] [])),
    -- 中から、完全に修飾した名前でも読む
    (let i := "_p02"; treeCase "name_qualified_inside" i [.space (a i) (trio i 120)] (readTrio i [a i] [a i])),
    -- 2段と3段の入れ子
    (let i := "_p03"; treeCase "name_nested" i [.space (a i) [.space (b i) (trio i 130)]] (readTrio i [] [a i, b i] ++ readTrio i [a i, b i] [] ++ readTrio i [a i] [a i, b i])),
    (let i := "_p04"; treeCase "name_nested_three" i [.space (a i) [.space (b i) [.space (c i) (trio i 140)]]] (readTrio i [] [a i, b i, c i] ++ readTrio i [a i, b i, c i] [])),
    -- 内側の名前空間から、外側の名前空間の宣言を、修飾しない名前と、完全に修飾した名前で読む
    (let i := "_p05"; treeCase "name_outward" i [.space (a i) (trio i 150 ++ [.space (b i) [.value ("own" ++ i) ⟨.variable, 1⟩]])] (readTrio i [a i, b i] [] ++ readTrio i [a i, b i] [a i])),
    (let i := "_p06"; treeCase "name_outward_two" i [.space (a i) (trio i 160 ++ [.space (b i) [.space (c i) [.value ("own" ++ i) ⟨.variable, 1⟩]]])] (readTrio i [a i, b i, c i] [] ++ readTrio i [a i, b i, c i] [a i])),
    -- 名前空間の中から、トップレベルの宣言を読む
    (let i := "_p07"; treeCase "name_outward_top" i (trio i 170 ++ [.space (a i) [.value ("own" ++ i) ⟨.variable, 1⟩, .space (b i) [.value ("own2" ++ i) ⟨.variable, 1⟩]]]) (readTrio i [a i] [] ++ readTrio i [a i, b i] [] ++ readTrio i [] [])),
    -- 別々の名前空間の、同じ名前の宣言
    (let i := "_p08"; treeCase "name_siblings" i [.space (a i) (trio i 210), .space (b i) (trio i 220)] (readTrio i [] [a i] ++ readTrio i [] [b i] ++ readTrio i [a i] [] ++ readTrio i [b i] [] ++ readTrio i [a i] [b i] ++ readTrio i [b i] [a i])),
    -- 外側と内側の名前空間の、同じ名前の宣言
    (let i := "_p09"; treeCase "name_shadowed" i [.space (a i) (trio i 230 ++ [.space (b i) (trio i 240)])] (readTrio i [] [a i] ++ readTrio i [] [a i, b i] ++ readTrio i [a i] [] ++ readTrio i [a i, b i] [] ++ readTrio i [a i, b i] [a i])),
    (let i := "_p10"; treeCase "name_shadowed_middle" i [.space (a i) (trio i 250 ++ [.space (b i) (trio i 260 ++ [.space (c i) [.value ("own" ++ i) ⟨.variable, 1⟩]])])] (readTrio i [a i, b i, c i] [] ++ readTrio i [a i, b i, c i] [a i])),
    -- 内側の同じ名前の名前空間どうし
    (let i := "_p11"; treeCase "name_same_inner_space" i [.space (a i) [.space (c i) (trio i 270)], .space (b i) [.space (c i) (trio i 280)]] (readTrio i [] [a i, c i] ++ readTrio i [] [b i, c i] ++ readTrio i [a i, c i] [] ++ readTrio i [b i, c i] [])),
    -- トップレベルと名前空間の、同じ名前の定数と変数
    (let i := "_p12"; treeCase "name_top_values" i (pair i 310 ++ [.space (a i) (pair i 320 ++ [.space (b i) (pair i 330)])]) (readPair i [] [] ++ readPair i [] [a i] ++ readPair i [] [a i, b i] ++ readPair i [a i] [] ++ readPair i [a i, b i] [] ++ readPair i [a i, b i] [a i])),
    -- トップレベルと名前空間の、同じ名前の関数
    (let i := "_p13"; treeCase "name_top_function" i [.value ("f" ++ i) ⟨.function, 340⟩, .space (a i) [.value ("f" ++ i) ⟨.function, 350⟩]] [{ at' := [], name := [a i, "f" ++ i] }, { at' := [], name := ["f" ++ i] }]),
    (let i := "_p14"; treeCase "name_top_function_inside" i [.value ("f" ++ i) ⟨.function, 360⟩, .space (a i) [.value ("f" ++ i) ⟨.function, 370⟩]] [{ at' := [a i], name := ["f" ++ i] }]),
    (let i := "_p15"; treeCase "name_top_function_outer" i [.value ("f" ++ i) ⟨.function, 380⟩, .space (a i) [.value ("own" ++ i) ⟨.variable, 1⟩]] [{ at' := [], name := ["f" ++ i] }, { at' := [a i], name := ["f" ++ i] }]),
    -- 名前空間の名前と、その中の宣言の名前が同じ
    (let i := "_p16"; treeCase "name_same_as_space" i [.space (a i) [.value (a i) ⟨.function, 390⟩, .value (b i) ⟨.variable, 391⟩], .space (b i) [.value (b i) ⟨.constant, 392⟩]] [{ at' := [], name := [a i, a i] }, { at' := [], name := [a i, b i] }, { at' := [], name := [b i, b i] }, { at' := [a i], name := [b i] }]),
    -- `::` を `_` に置き換えると同じになる名前（`one::two_x` と `one_two::x`）
    (let i := "_p17"; treeCase "name_joined" i [.space "one" [.value ("two_f" ++ i) ⟨.function, 410⟩, .value ("two_K" ++ i) ⟨.constant, 411⟩, .value ("two_v" ++ i) ⟨.variable, 412⟩], .space "one_two" (trio i 420)]
      (["two_f", "two_K", "two_v"].map (fun n => { at' := [], name := ["one", n ++ i] }) ++ readTrio i [] ["one_two"])) ]

/-! ## 変数 -/

def variableCases : List ExecCase := [
  { name := "variable_write", decls := ["int level_q01 = 5;", "namespace alpha_q01 {\n    int level_q01 = 50;\n    void raise_q01(int d) { level_q01 = level_q01 + d; }\n    namespace beta_q01 {\n        int level_q01 = 500;\n        void raise_q01(int d) { level_q01 += d; }\n    }\n}"]
    body := ["alpha_q01::level_q01 = 51;", "alpha_q01::raise_q01(2);", "alpha_q01::beta_q01::raise_q01(4);", "alpha_q01::beta_q01::level_q01++;", "level_q01 += 1;", say "{level_q01} {alpha_q01::level_q01} {alpha_q01::beta_q01::level_q01}"], expect := lines ["6 53 505"] },
  { name := "variable_outward_write", decls := ["int level_q02 = 5;", "namespace alpha_q02 {\n    int depth_q02 = 50;\n    namespace beta_q02 {\n        void raise_q02(int d) { level_q02 = level_q02 + d; depth_q02 += d; }\n    }\n}"]
    body := ["alpha_q02::beta_q02::raise_q02(3);", "alpha_q02::beta_q02::raise_q02(4);", say "{level_q02} {alpha_q02::depth_q02}"], expect := lines ["12 57"] },
  { name := "variable_types", decls := ["namespace alpha_q03 {\n    long wide_q03 = -5000000000;\n    ulong big_q03 = 18446744073709551615;\n    double half_q03 = 2.5;\n    bool flag_q03 = true;\n    string tag_q03 = \"tag\";\n    utiny tiny_q03 = 200 as utiny;\n    void shift_q03() { wide_q03 = wide_q03 - 1; half_q03 = half_q03 * 2.0; flag_q03 = !flag_q03; tag_q03 = tag_q03 + \"!\"; }\n}"]
    body := [say "{alpha_q03::wide_q03} {alpha_q03::big_q03} {alpha_q03::half_q03} {alpha_q03::flag_q03} {alpha_q03::tag_q03} {alpha_q03::tiny_q03}", "alpha_q03::shift_q03();", "alpha_q03::tag_q03 = alpha_q03::tag_q03 + \"?\";", say "{alpha_q03::wide_q03} {alpha_q03::half_q03} {alpha_q03::flag_q03} {alpha_q03::tag_q03}"]
    expect := lines ["-5000000000 18446744073709551615 2.5 true tag 200", "-5000000001 5 false tag!?"] },
  { name := "variable_constant_types", decls := ["namespace alpha_q10 {\n    const string TAG_q10 = \"tag\";\n    const double HALF_q10 = 0.5;\n    const ulong BIG_q10 = 18446744073709551615;\n    const bool ON_q10 = true;\n    const long WIDE_q10 = -5000000000;\n    string both_q10() { return TAG_q10 + \"!\"; }\n    double sum_q10() { return HALF_q10 * 2.0 + 0.25; }\n}"]
    body := [say "{alpha_q10::TAG_q10} {alpha_q10::HALF_q10} {alpha_q10::BIG_q10} {alpha_q10::ON_q10} {alpha_q10::WIDE_q10}", say "{alpha_q10::both_q10()} {alpha_q10::sum_q10()}"], expect := lines ["tag 0.5 18446744073709551615 true -5000000000", "tag! 1.25"] },
  { name := "variable_array", decls := ["namespace alpha_q04 {\n    int[3] row_q04 = [1, 2, 3];\n    int[] list_q04 = [4, 5];\n    int sum_q04() { int t = 0; for (int x in row_q04) { t += x; } for (int y in list_q04) { t += y * 10; } return t; }\n}"]
    body := [say "{alpha_q04::sum_q04()} {alpha_q04::row_q04[2]} {alpha_q04::list_q04.len()}", "alpha_q04::row_q04[1] = 20;", "alpha_q04::list_q04.push(6);", say "{alpha_q04::sum_q04()} {alpha_q04::row_q04[1]} {alpha_q04::list_q04.len()} {alpha_q04::list_q04[2]}"], expect := lines ["96 3 2", "174 20 3 6"] },
  { name := "variable_pointer", decls := ["namespace alpha_q05 {\n    int base_q05 = 7;\n    int* where_q05() { return &base_q05; }\n}"]
    body := ["int* p = &alpha_q05::base_q05;", "*p = *p + 1;", "int* q = alpha_q05::where_q05();", "*q = *q + 10;", say "{alpha_q05::base_q05}"], expect := lines ["18"] },
  -- 定数を、同じ名前空間の定数と、別の名前空間の定数から計算する
  { name := "variable_constants", decls := ["namespace alpha_q06 {\n    const int K_q06 = 4;\n    const int L_q06 = K_q06 * 2 + 1;\n}", "namespace beta_q06 {\n    const int K_q06 = 100;\n    const int M_q06 = alpha_q06::L_q06 + K_q06;\n    int total_q06 = M_q06 + alpha_q06::K_q06;\n}"]
    body := [say "{alpha_q06::L_q06} {beta_q06::M_q06} {beta_q06::total_q06}"], expect := lines ["9 109 113"] },
  -- 配列の長さに、名前空間の定数を書く
  { name := "variable_length", decls := ["const int N_q07 = 2;", "namespace alpha_q07 {\n    const int N_q07 = 3;\n    int[N_q07] row_q07 = [5, 6, 7];\n    int len_q07() { return row_q07.len() as int; }\n}"]
    body := ["int[alpha_q07::N_q07] xs = [1, 2, 3];", "int[N_q07] ys = [8, 9];", say "{alpha_q07::len_q07()} {xs.len()} {xs[2]} {ys.len()}"], expect := lines ["3 3 3 2"] },
  -- `case` のラベルに、名前空間の定数を書く
  { name := "variable_case", decls := ["namespace alpha_q08 {\n    const int LOW_q08 = 3;\n    int pick_q08(int x) { switch (x) { case(LOW_q08) { return 1; } else { return 2; } } }\n}"]
    body := ["int r = 0;", "switch (3) { case(alpha_q08::LOW_q08) { r = 10; } else { r = 20; } }", say "{alpha_q08::pick_q08(3)} {alpha_q08::pick_q08(4)} {r}"], expect := lines ["1 2 10"] },
  -- ローカル変数と仮引数は、同じ名前の名前空間の宣言を隠す
  { name := "variable_hidden", decls := ["namespace alpha_q09 {\n    int level_q09 = 50;\n    int f_q09(int level_q09) { return level_q09 + 1; }\n    int g_q09() { int level_q09 = 7; level_q09 += 1; return level_q09; }\n    int h_q09() { int level_q09 = 7; return alpha_q09::level_q09 + level_q09; }\n}"]
    body := [say "{alpha_q09::f_q09(3)} {alpha_q09::g_q09()} {alpha_q09::h_q09()} {alpha_q09::level_q09}"], expect := lines ["4 8 57 50"] } ]

/-! ## 関数 -/

def functionCases : List ExecCase := [
  { name := "function_recursion", decls := ["namespace alpha_r01 {\n    int fact_r01(int n) { if (n <= 1) { return 1; } return n * fact_r01(n - 1); }\n    int even_r01(int n) { if (n == 0) { return 1; } return odd_r01(n - 1); }\n    int odd_r01(int n) { if (n == 0) { return 0; } return even_r01(n - 1); }\n}"]
    body := [say "{alpha_r01::fact_r01(5)} {alpha_r01::even_r01(7)} {alpha_r01::odd_r01(7)}"], expect := lines ["120 0 1"] },
  { name := "function_arguments", decls := ["namespace alpha_r02 {\n    long mix_r02(tiny a, long b, string s, double d) { return (a as long) * 1000 + b + (s.len() as long) * 100 + (d as long); }\n}", "namespace beta_r02 {\n    long mix_r02(long b, string s) { return b * 2 + (s.len() as long); }\n}"]
    body := ["long x = alpha_r02::mix_r02(-2 as tiny, 5000000000, \"abc\", 7.5);", "long y = beta_r02::mix_r02(5000000000, \"abcd\");", say "{x} {y}"], expect := lines [s!"{(-2000 : Int) + 5000000000 + 300 + 7} {(10000000004 : Int)}"] },
  -- デフォルト値の式の名前は、関数を宣言した名前空間のものを指す
  { name := "function_default", decls := ["const int K_r03 = 1;", "namespace alpha_r03 {\n    const int K_r03 = 30;\n    int next_r03() { return 5; }\n    int f_r03(int a, int b = K_r03, int c = next_r03()) { return a * 1000 + b * 10 + c; }\n}"]
    body := [say "{alpha_r03::f_r03(1)} {alpha_r03::f_r03(1, 2)} {alpha_r03::f_r03(1, 2, 3)}"], expect := lines ["1305 1025 1023"] },
  -- `static` 変数は、同じ名前の関数どうしでも、名前空間ごとに別のものになる
  { name := "function_static", decls := ["namespace alpha_r04 {\n    int next_r04() { static int n = 10; n = n + 1; return n; }\n}", "namespace beta_r04 {\n    int next_r04() { static int n = 20; n = n + 2; return n; }\n    namespace gamma_r04 {\n        int next_r04() { static int n = 30; n = n + 3; return n; }\n    }\n}"]
    body := ["int a = alpha_r04::next_r04();", "int b = beta_r04::next_r04();", "int c = beta_r04::gamma_r04::next_r04();", "int d = alpha_r04::next_r04();", "int e = beta_r04::next_r04();", "int f = beta_r04::gamma_r04::next_r04();", say "{a} {b} {c} {d} {e} {f}"], expect := lines ["11 22 33 12 24 36"] },
  { name := "function_pointer", decls := ["namespace alpha_r05 {\n    int half_r05(int x) { return x / 2; }\n    int apply_r05(int*(int) op, int x) { return op(x); }\n    int run_r05() { int*(int) g = alpha_r05::half_r05; return g(20) + apply_r05(alpha_r05::half_r05, 40); }\n}", "namespace beta_r05 {\n    int half_r05(int x) { return x / 2 + 1000; }\n}"]
    body := ["int*(int) f = alpha_r05::half_r05;", "int*(int) g = beta_r05::half_r05;", "int a = f(8);", "int b = g(8);", say "{a} {b} {alpha_r05::apply_r05(beta_r05::half_r05, 6)} {alpha_r05::run_r05()}"], expect := lines ["4 1004 1003 30"] },
  { name := "function_void", decls := ["namespace alpha_r06 {\n    void tell_r06(string s) { println(\"alpha {s}\"); }\n}", "namespace beta_r06 {\n    void tell_r06(string s) { alpha_r06::tell_r06(s + \"!\"); println(\"beta {s}\"); }\n}"]
    body := ["beta_r06::tell_r06(\"x\");", "alpha_r06::tell_r06(\"y\");"], expect := lines ["alpha x!", "beta x", "alpha y"] },
  { name := "function_lambda", decls := ["namespace alpha_r07 {\n    const int K_r07 = 7;\n    int run_r07(int x) { int*(int) f = (int v) => { return v + K_r07; }; return f(x); }\n}"]
    body := ["int*(int) g = (int v) => { return v * 2 + alpha_r07::K_r07; };", "int a = g(3);", say "{alpha_r07::run_r07(5)} {a}"], expect := lines ["12 13"] },
  { name := "function_higher_order", decls := ["namespace alpha_r08 {\n    bool big_r08(int x) { return x > 2; }\n    int twice_r08(int x) { return x * 2; }\n}"]
    body := ["int[] xs = [1, 2, 3, 4];", "int[] ys = xs.filter(alpha_r08::big_r08);", "int[] zs = xs.map(alpha_r08::twice_r08);", say "{ys.len()} {ys[0]} {zs[3]}"], expect := lines ["2 3 8"] },
  -- 関数の名前が、`println` の取り込みで宣言されるCの関数と同じ
  { name := "function_c_name", decls := ["namespace alpha_r09 {\n    int read(int x) { return x + 700; }\n}"], body := [say "{alpha_r09::read(1)}"], expect := lines ["701"] } ]

/-! ## 疑似乱数で作る木 -/

/-- 疑似乱数の状態 -/
abbrev Rand := StateM Nat

/-- `0` 以上 `n` 未満の疑似乱数 -/
def below (n : Nat) : Rand Nat := modifyGet fun s => let s' := lcgNext s; ((s' / 2 ^ 20) % (max n 1), s')

/-- 名前空間の中身（`depth` が残りの深さ。関数は、トップレベルの関数と名前を分けるために `top` で変える） -/
partial def randomItems (id : String) (depth : Nat) (top : Bool) (next : Int) : Rand (List (Decl Mark) × Int) := do
  let mut out : List (Decl Mark) := []
  let mut n := next
  for (name, kind) in [(if top then "t" else "f", Kind.function), (if top then "u" else "g", .function), ("K", .constant), ("L", .constant), ("v", .variable), ("w", .variable)] do
    if (← below 3) != 0 then
      out := out ++ [.value (name ++ id) ⟨kind, n⟩]
      n := n + 1
  if depth > 0 then
    for s in ["one", "two", "ten"] do
      if (← below 3) != 0 then
        let (items, m) ← randomItems id (depth - 1) false n
        out := out ++ [.space (s ++ id) items]
        n := m
  pure (out, n)

mutual

/-- 木の中の名前空間の場所 -/
def spacesOf (at' : Path) : Decl Mark → List Path
  | .space n items => (at' ++ [n]) :: spacesOfAll (at' ++ [n]) items
  | _ => []

def spacesOfAll (at' : Path) : List (Decl Mark) → List Path
  | [] => []
  | d :: ds => spacesOf at' d ++ spacesOfAll at' ds

end

/--
疑似乱数で作る検査。

- 読む場所と名前も、疑似乱数で選ぶ
- 名前は、完全に修飾した名前か、修飾しない名前だけを使う（名前空間を部分的に修飾した名前の規則を書いた文書が無い）
- 読み方によらず、同じ宣言を指す名前だけを使う
-/
def randomCase (seed n : Nat) : ExecCase :=
  let id := s!"_x{n}"
  let ((ds, _), s) := (randomItems id 2 true (1000 + 100 * (n : Int))).run (lcgNext (seed * 1000 + n))
  let t := Decl.tables [] ds
  let places := [] :: spacesOfAll [] ds
  let all : List Read := places.flatMap fun at' => (dedup (t.flatMap fun (p, _) => [p, p.drop (p.length - 1)])).filterMap fun name =>
    if settled t at' name then some { at', name } else none
  let pick := (List.range 14).foldl (init := (([] : List Read), s)) fun (acc, s) _ => let (k, s) := (below all.length).run s; (acc ++ (all[k]?).toList, s)
  treeCase s!"random_{n}" id ds (dedup pick.1)

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (if level == .full then 60 else 12)).map (randomCase seed ·)

end CmVerify.Items.Cm.Call09
