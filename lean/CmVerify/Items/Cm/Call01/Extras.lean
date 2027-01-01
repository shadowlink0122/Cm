import CmVerify.Items.Cm.Call01.Recursion

/-!
# CM-CALL-01 の構造体の並び、呼び出しの形、デフォルト引数、文書の例、コンパイルエラー

- 構造体をほかの引数と混ぜた並び（レジスタが足りなくなる前後、大きい構造体を返す関数）
- 同じ変数を値とポインタの両方で渡す呼び出し、戻り値を使わない呼び出し、`void` の関数の早い `return`、大きい固定長配列の値渡し
- デフォルト引数の、省略と明示
- 同じ名前の関数の定義、外部関数と同じ名前の関数の定義、ほかの仮引数を参照するデフォルト引数、型の合わないデフォルト引数の、コンパイルエラー
- `main` を、プログラムから呼ぶ形
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Call

/-- 名前で選んだ構造体の形 -/
def shapeOf (tag : String) : Kind := (shapes.find? (·.tag == tag)).getD int

/-! ## 構造体を混ぜた引数の並び -/

def mixLists : List (String × List Kind) :=
  let s := shapeOf
  [ -- 整数のレジスタが残り1個のときの、レジスタ2個分の構造体（arm64は8個、x86-64は6個のレジスタを使う）
    ("ints7_l2", List.replicate 7 int ++ [s "l2", int]), ("longs5_l2", List.replicate 5 long ++ [s "l2", long]), ("longs9_l2", List.replicate 9 long ++ [s "l2"]),
    -- 浮動小数のレジスタが足りなくなる前後の、浮動小数だけの構造体
    ("doubles7_d2", List.replicate 7 double ++ [s "d2", double]), ("doubles6_d4", List.replicate 6 double ++ [s "d4", double]),
    ("floats7_f3", List.replicate 7 float ++ [s "f3", float]), ("d4_d4_d4", [s "d4", s "d4", s "d4"]),
    -- 大きい構造体（ポインタで渡る）と、小さい値の混ざった並び
    ("large_small", [s "l3", tiny, s "l16", double, s "t1", s "l3"]), ("small_large", [s "t3", s "l2", s "it", s "id", s "l8"]),
    ("tiny_shapes", [s "t1", s "t2", s "t3", s "s2", s "t8", s "bcs"]), ("mixed_class", [s "id", s "di", s "fi", s "fd", s "id", s "di", int, double]),
    ("same3", [s "l3", s "l3", s "l3"]), ("many_l2", List.replicate 6 (s "l2")),
    ("text_shapes", [text, s "txt", int, s "txt2", s "tone_in", text]), ("others", [ref, s "ptr", tone, s "nest", s "t17", char]),
    ("enums", [shape, int, shape, s "shape_in", shape]), ("slices", [slice "ints" int, s "slc", bool, slice "ints" int]) ]

def mixCases : List ExecCase := mixLists.map fun (n, ks) => argsCase "mix" n ks "run"

/-! ## 呼び出しの形 -/

def formCases : List ExecCase := [
  -- 同じ変数を、値とポインタの両方で渡す（値の仮引数は、ポインタ越しの書き込みの影響を受けない）
  { name := "form_alias_small"
    decls := ["struct Duo { long a; long b; }", fn "long clash_s(Duo v, Duo* p)" ["p->a = 50;", "v.b = 60;", "return v.a * 1000 + p->b;"]]
    body := ["Duo s = Duo{a: 1, b: 2};", "long r = clash_s(s, &s);", say "{r} {s.a} {s.b}"], expect := lines ["1002 50 2"] },
  { name := "form_alias_large"
    decls := ["struct Quad { long a; long b; long c; long d; }", fn "long clash_l(Quad v, Quad* p, Quad w)" [
      "p->a = 50;", "v.b = 60;", "w.c = 70;", "return v.a * 1000000 + p->b * 10000 + v.c * 100 + w.b;"]]
    body := ["Quad s = Quad{a: 1, b: 2, c: 3, d: 4};", "long r = clash_l(s, &s, s);", say "{r} {s.a} {s.b} {s.c} {s.d}"], expect := lines ["1020302 50 2 3 4"] },
  -- 配列の要素とフィールドを値で渡し、戻り値を要素とフィールドへ入れる
  { name := "form_places"
    decls := ["struct Trio { long a; long b; long c; }", "struct Hold { int k; Trio t; }",
      fn "Trio turn(Trio v)" ["long a = v.a;", "v.a = v.b;", "v.b = v.c;", "v.c = a;", "return v;"]]
    body := ["Trio[2] ts = [Trio{a: 1, b: 2, c: 3}, Trio{a: 4, b: 5, c: 6}];", "Hold h = Hold{k: 9, t: Trio{a: 7, b: 8, c: 9}};",
      "ts[0] = turn(ts[1]);", "h.t = turn(h.t);", "long f = turn(ts[1]).a;",
      say "{ts[0].a}{ts[0].b}{ts[0].c} {ts[1].a}{ts[1].b}{ts[1].c} {h.k} {h.t.a}{h.t.b}{h.t.c} {f}"]
    expect := lines ["564 456 9 897 5"] },
  -- グローバルの構造体を値で渡し、呼び出し先でグローバルを書き換える
  { name := "form_global"
    decls := ["struct Glob { long a; long b; long c; }", "Glob shared = Glob{a: 1, b: 2, c: 3};",
      fn "long use_shared(Glob v)" ["shared.a = 100;", "v.b = 200;", "return v.a;"]]
    body := ["long r = use_shared(shared);", say "{r} {shared.a} {shared.b}"], expect := lines ["1 100 2"] },
  -- 戻り値を使わない呼び出しと、`void` の関数の早い `return`
  { name := "form_discard"
    decls := ["int bumps = 0;", "struct Big { long[5] at; }", fn "Big bump(int by)" ["bumps = bumps + by;", "return Big{at: [1, 2, 3, 4, 5]};"],
      fn "void stop_early(int n)" ["if (n < 0) { println(\"negative\"); return; }", "if (n == 0) { return; }", say "positive {n}"]]
    body := ["bump(3);", "bump(4);", say "{bumps}", "stop_early(-1);", "stop_early(0);", "stop_early(5);"], expect := lines ["7", "negative", "positive 5"] },
  -- 呼び出しを、実引数と演算の中に入れ子に書く
  { name := "form_nested"
    decls := [fn "int sub3(int a, int b, int c)" ["return a * 100 + b * 10 + c;"], fn "bool less(int a, int b)" ["return a < b;"]]
    body := [say "{sub3(sub3(0, 0, 1), sub3(0, 0, 2), sub3(0, 0, 3))}", say "{sub3(1, 2, 3) - sub3(0, 2, 3) * 2}", "int n = 0;",
      "while (less(n, 5)) { n = n + sub3(0, 0, 2); }", say "{n}", say "{less(3, 2) ? sub3(1, 1, 1) : sub3(2, 2, 2)}"]
    expect := lines ["123", "77", "6", "222"] },
  -- 仮引数の関数ポインタと、関数名のどちらかを返す関数（今の `cm` で異常終了する）
  { name := "form_func_choice"
    decls := func.uses ++ [fn "int*(int) choose(int*(int) f, bool other)" ["if (other) { return plus_1; }", "return f;"]]
    body := ["int*(int) f = choose(plus_0, false);", say "{f(1000)}"], expect := lines ["1007"] } ]

/-- 要素が65536個の固定長配列を、値で渡す検査（仮引数を書き換えても、渡した変数は変わらない） -/
def largeArrayCase : ExecCase :=
  { name := "form_large_array"
    decls := [fn "int bump_last(int[65536] m)" ["m[65535] = m[65535] + 1;", "return m[65535];"]]
    body := ["static int[65536] big;", "big[65535] = 7;", "int r = bump_last(big);", say "{r} {big[65535]} {big[0]}"], expect := lines ["8 7 0"] }

/-! ## デフォルト引数 -/

/-- 3つの整数の仮引数 -/
def pickDefaults (written : List Nat) : List String :=
  match complete [some 1, some 2, some 3] written with
  | some vs => ["/".intercalate (vs.map toString)]
  | none => ["定義されない呼び出し"]

def defaultCases : List ExecCase := [
  { name := "default_literal_count", decls := [fn "void three(int a = 1, int b = 2, int c = 3)" [say "{a}/{b}/{c}"]]
    body := ["three();", "three(7);", "three(7, 8);", "three(7, 8, 9);"], expect := lines ([[], [7], [7, 8], [7, 8, 9]].flatMap pickDefaults) },
  { name := "default_literal_types"
    decls := [fn "void wide(double a = 1.5, string s = \"dflt\", long l = 5000000000, bool b = true, char c = 'q')" [say "{a} {s} {l} {b} {c}"]]
    body := ["wide();", "wide(2.5, \"x\");", "wide(3.5, \"y\", 6, false, 'z');"]
    expect := lines ["1.5 dflt 5000000000 true q", "2.5 x 5000000000 true q", "3.5 y 6 false z"] },
  { name := "default_narrow"
    decls := [fn "int narrow(tiny t = -5, utiny u = 200, short s = -30000)" ["return (t as int) + (u as int) + (s as int);"]]
    body := [say "{narrow()}", say "{narrow(5 as tiny)}"], expect := lines [toString (-5 + 200 - 30000 : Int), toString (5 + 200 - 30000 : Int)] },
  { name := "default_expression", decls := [fn "int calc(int a = 1 + 2 * 3, int b = -4)" ["return a * 100 + b;"]]
    body := [say "{calc()}", say "{calc(1)}"], expect := lines ["696", "96"] },
  -- 関数呼び出しの既定の値は、省略した呼び出しごとに1回だけ評価し、明示した呼び出しでは評価しない
  { name := "default_function_call"
    decls := ["int issued = 0;", fn "int next_no()" ["issued = issued + 1;", "return issued * 100;"], fn "int take_no(int a, int b = next_no())" ["return a + b;"]]
    body := [say "{take_no(1)}", say "{take_no(1, 5)}", say "{take_no(2)}", say "{issued}"], expect := lines ["101", "6", "202", "2"] },
  -- グローバル変数の既定の値は、呼び出しのときの値になる
  { name := "default_global", decls := ["int base_no = 40;", fn "int from_base(int a, int b = base_no)" ["return a * 1000 + b;"]]
    body := [say "{from_base(1)}", "base_no = 41;", say "{from_base(1)} {from_base(2, 3)}"], expect := lines ["1040", "1041 2003"] },
  { name := "default_struct"
    decls := ["struct Org { long a; long b; long c; }", fn "Org origin()" ["return Org{a: 7, b: 8, c: 9};"],
      fn "long at_call(int k, Org p = origin())" ["p.a = p.a + k;", "return p.a * 100 + p.b * 10 + p.c;"],
      fn "long at_lit(int k, Org p = Org{a: 1, b: 2, c: 3})" ["p.a = p.a + k;", "return p.a * 100 + p.b * 10 + p.c;"]]
    body := [say "{at_call(1)} {at_call(2)} {at_call(1, Org{a: 5, b: 5, c: 5})}", say "{at_lit(1)} {at_lit(1)}"], expect := lines ["889 989 655", "223 223"] },
  -- 固定長配列の既定の値を書き換えても、次の呼び出しの既定の値は変わらない
  { name := "default_array"
    decls := ["int[3] usual = [1, 2, 3];", fn "int of_lit(int[3] xs = [4, 5, 6])" ["return xs[0] * 100 + xs[1] * 10 + xs[2];"],
      fn "int of_global(int[3] xs = usual)" ["xs[0] = xs[0] + 1;", "return xs[0] * 100 + xs[1] * 10 + xs[2];"]]
    body := [say "{of_lit()} {of_global()} {of_global()}"], expect := lines ["456 223 223"] },
  { name := "default_slice_enum"
    decls := tone.uses ++ [fn "int count_of(int[] xs = [4, 5, 6, 7])" ["return xs.len() * 100 + xs[3];"], fn "int tone_of(Tone t = Tone::Re)" ["return t as int;"]]
    body := [say "{count_of()} {tone_of()} {tone_of(Tone::Mi)}"], expect := lines ["407 10 250"] },
  { name := "default_recursive", decls := [fn "int sum_from(int n, int acc = 0)" ["if (n == 0) { return acc; }", "return sum_from(n - 1, acc + n);"],
      fn "int strides(int n, int by = 2)" ["if (n <= 0) { return 0; }", "return 1 + strides(n - by);"]]
    body := [say "{sum_from(10)} {strides(7)} {strides(7, 3)}"], expect := lines [s!"{sumTo 10} 4 3"] },
  { name := "default_forward", decls := [fn "int ask(int a)" ["return answer_of(a);"], fn "int answer_of(int a, int b = 77)" ["return a * 100 + b;"]]
    body := [say "{ask(3)}"], expect := lines ["377"] } ]

/-- 静的メソッドのデフォルト引数（今の `cm` でコンパイルできない） -/
def staticDefaultCase : ExecCase :=
  { name := "default_static_method", decls := ["struct Maker { int v; }", "impl Maker {\n    static int mk(int a = 3) { return a * 2; }\n}"]
    body := ["Maker m = Maker{v: 1};", say "{m.v} {Maker::mk(4)}", say "{Maker::mk()}"], expect := lines ["1 8", "6"] }

/-! ## 文書の例 -/

def exampleCases : List ExecCase :=
  let inc := fun (p : Pass) => toString (call p (10 : Int) (· + 1)).caller
  let filled := fun (p : Pass) => toString ((call p [1, 2, 3] (·.set 0 777)).caller.headD 0)
  let moved := fun (p : Pass) => toString (call p (10 : Int) fun _ => 100).caller
  [ { name := "example_basic"
      decls := [fn "int ex_add(const int a, const int b)" ["return a + b;"], fn "void ex_greet(const string name)" [say "Hello, {name}!"]]
      body := ["const int result = ex_add(3, 5);", "ex_greet(\"Alice\");", say "{result}"], expect := lines ["Hello, Alice!", "8"] },
    { name := "example_value_pointer", decls := [fn "void ex_inc(int n)" ["n++;"], fn "void ex_inc_ptr(int* n)" ["(*n)++;"]]
      body := ["int x = 10;", "ex_inc(x);", say "{x}", "ex_inc_ptr(&x);", say "{x}"], expect := lines [inc .value, inc .pointer] },
    { name := "example_array", decls := [fn "void fill_copy(int[3] xs)" ["xs[0] = 777;"], fn "void fill_ptr(int* xs)" ["xs[0] = 777;"]]
      body := ["int[3] a = [1, 2, 3];", "fill_copy(a);", say "{a[0]}", "fill_ptr(a);", say "{a[0]}"], expect := lines [filled .value, filled .pointer] },
    { name := "example_struct", decls := ["struct ExPoint { int x; int y; }", fn "void ex_modify(ExPoint p)" ["p.x = 100;"], fn "void ex_modify_ptr(ExPoint* p)" ["(*p).x = 100;"]]
      body := ["ExPoint p1 = ExPoint{x: 10, y: 20};", "ex_modify(p1);", say "{p1.x}", "ex_modify_ptr(&p1);", say "{p1.x} {p1.y}"]
      expect := lines [moved .value, moved .pointer ++ " 20"] },
    { name := "example_default", decls := [fn "void ex_log(string message, int level = 1)" [say "[Level {level}] {message}"]]
      body := ["ex_log(\"System started\");", "ex_log(\"Debug info\", 3);"], expect := lines ["[Level 1] System started", "[Level 3] Debug info"] },
    { name := "example_factorial", decls := [fn "int ex_factorial(int n)" ["if (n <= 1) { return 1; }", "return n * ex_factorial(n - 1);"]]
      body := [say "5! = {ex_factorial(5)}"], expect := lines [s!"5! = {factorial 5}"] } ]

/-! ## コンパイルエラー -/

/-- プログラムの全体を1つの検査にする -/
def program (name : String) (decls main : List String) (expect : List String) (ending : Ending := .normal) (imports : List String := []) : ExecCase :=
  { name, ending, expect := lines expect
    whole := some ("\n".intercalate (["import std::io::println;"] ++ imports.map (s!"import {·};") ++ decls ++ [fn "int main()" (main ++ ["return 0;"])]) ++ "\n") }

/-- 同じ名前の2つの関数の定義（シグネチャの関係から、診断の文面を決める） -/
def clashCase (tag : String) (a b : Sig) (types : List String := []) : ExecCase :=
  let define := fun (s : Sig) => fn s!"{s.ret} twin({", ".intercalate (s.params.zipIdx.map fun (t, i) => s!"{t} a{i}")})" [if s.ret == "void" then "return;" else "return 1;"]
  let diag := match clash a b with
    | .overload => "'twin' is already defined with a different signature"
    | .duplicate => "'twin' is already defined (duplicate definition"
  program s!"reject_twin_{tag}" (types ++ [define a, define b]) [say "main"] [] (.reject ["error: ", diag])

/-- 外部関数の宣言と、同じ名前の関数の定義（`first` は、宣言を先に書くかどうか） -/
def externCase (tag : String) (first : Bool) : ExecCase :=
  let declared := "extern double sin(double x);"
  let defined := fn "double sin(double x)" ["return 1.25;"]
  program s!"reject_{tag}" (if first then [declared, defined] else [defined, declared]) [say "{sin(1.0)}"] []
    (.reject ["error: ", "function 'sin' is defined with a body but is also declared as an external function"])

def rejectCases : List ExecCase := [
  clashCase "type" ⟨"int", ["int"]⟩ ⟨"double", ["double"]⟩, clashCase "count" ⟨"int", ["int"]⟩ ⟨"int", ["int", "int"]⟩,
  clashCase "struct" ⟨"int", ["Only"]⟩ ⟨"int", ["int"]⟩ ["struct Only { int v; }"], clashCase "return" ⟨"int", ["int"]⟩ ⟨"long", ["int"]⟩,
  clashCase "duplicate" ⟨"int", []⟩ ⟨"int", []⟩, clashCase "duplicate_params" ⟨"void", ["int", "string"]⟩ ⟨"void", ["int", "string"]⟩,
  program "reject_default_other_param" [fn "int both(int a, int b = a)" ["return a + b;"]] [say "{both(1, 2)}"] []
    (.reject ["error: ", "default value of parameter 'b' cannot reference parameter 'a'"]),
  -- 同じ名前のジェネリック関数の定義
  program "reject_twin_generic" [fn "<T> T twin(T a)" ["return a;"], fn "<T> T twin(T b)" ["return b;"]] [say "{twin(1)}"] []
    (.reject ["error: ", "'twin' is already defined (duplicate definition"]),
  externCase "extern_first" true, externCase "extern_last" false ]

/--
型エラーの診断が含むはずの文字列（診断の文面を定めた文書は無いので、文面は照合しない）。
` --> ` は、ソースの位置を示す行に出る（リンクエラーとコード生成のエラーの出力には無い）。
-/
def typeDiags : List String := ["error: ", " --> "]

/-- 仮引数の型と合わない既定の値（変換の表で、明示の変換が要る組）と、同じ型の組を実引数に書いた対照 -/
def defaultTypeCases : List ExecCase :=
  ([("bool_int", "bool", "2"), ("string_int", "string", "5"), ("int_string", "int", "\"5\""), ("int_char", "int", "'x'")].map fun (tag, ty, value) =>
    program s!"reject_default_type_{tag}" [fn s!"void opt(int a, {ty} b = {value})" [say "{a}"]] ["opt(1);"] [] (.reject typeDiags)) ++
  [program "reject_argument_type_bool_int" [fn "void opt(int a, bool b = true)" [say "{a}"]] ["opt(1, 2);"] [] (.reject typeDiags)]

/-! ## `main` の呼び出し -/

def mainCases : List ExecCase :=
  let count := "int entered = 0;"
  let enter := ["entered = entered + 1;", say "enter {entered}"]
  let whole := fun (name : String) (decls main : List String) (expect : List String) =>
    ({ (program name decls main expect) with } : ExecCase)
  [ -- 自分の本体から呼ぶ
    whole "main_from_itself" [count] (enter ++ ["if (entered < 3) {", "    int r = main();", "    " ++ say "back {entered} {r}", "}"])
      ["enter 1", "enter 2", "enter 3", "back 3 0", "back 3 0"],
    -- 先に定義した関数から呼ぶ
    whole "main_from_function" [count, fn "void again()" ["int r = main();", say "back {r}"]] (enter ++ ["if (entered < 2) { again(); }"]) ["enter 1", "enter 2", "back 0"],
    -- 通らない枝の中の呼び出し
    whole "main_not_reached" [count] (enter ++ ["if (entered > 5) { main(); }"]) ["enter 1"] ]

end CmVerify.Items.Cm.Call01
