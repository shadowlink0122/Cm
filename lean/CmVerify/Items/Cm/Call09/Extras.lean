import CmVerify.Items.Cm.Call09.Base

/-!
# CM-CALL-09 の、場所と使い方の掛け合わせに入らない検査

- `same_` — 同じ名前で、フィールドの型か並びが違う型を、別々の場所に宣言する（取り違えると、値が変わるかコンパイルできない）
- `partial_` — 外側の型の本体の中で、修飾しない名前と、部分的に修飾した名前を使う
- `single_` — 型の定義と同時に、変数やフィールドを宣言する書き方
- `generic_` — 名前空間の中のジェネリック関数とジェネリック構造体、名前に `::` を含む型の型引数
- `alias_` — 名前空間とネストした型の、`typedef` の別名
- `example_` — 仕様書とチュートリアルの例
- `module_` — 同じ名前の関数を持つ、標準ライブラリの2つのモジュールを取り込んで、修飾した名前で呼ぶ
- `reject_` — コンパイルエラーになる書き方。`accept_` は、同じ宣言で受理される書き方（対照）
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-! ## 同じ名前の型 -/

def sameCases : List ExecCase := [
  { name := "same_siblings", decls := ["namespace alpha_e01 {\n    struct Item_e01 { utiny n; string s; }\n    Item_e01 make_e01() { return Item_e01{n: 200 as utiny, s: \"alpha\"}; }\n}", "namespace beta_e01 {\n    struct Item_e01 { string s; long n; }\n    Item_e01 make_e01() { return Item_e01{s: \"beta\", n: 5000000000}; }\n}"]
    body := ["alpha_e01::Item_e01 a = alpha_e01::make_e01();", "beta_e01::Item_e01 b = beta_e01::make_e01();", "beta_e01::Item_e01 c = beta_e01::Item_e01{s: \"c\", n: -5000000000};", say "{a.n} {a.s} {b.n} {b.s} {c.n} {c.s}"], expect := lines ["200 alpha 5000000000 beta -5000000000 c"] },
  { name := "same_as_top_outside", decls := ["struct Item_e02 { utiny n; string s; }", "namespace alpha_e02 {\n    struct Item_e02 { string s; long n; }\n}"]
    body := ["Item_e02 a = Item_e02{n: 200 as utiny, s: \"top\"};", "alpha_e02::Item_e02 b = alpha_e02::Item_e02{s: \"inner\", n: 5000000000};", say "{a.n} {a.s} {b.n} {b.s}"], expect := lines ["200 top 5000000000 inner"] },
  { name := "same_as_top_inside", decls := ["struct Item_e03 { int n; int m; }", "namespace alpha_e03 {\n    struct Item_e03 { int m; int n; long k; }\n    long run_e03() { Item_e03 x = Item_e03{m: 1, n: 2, k: 5000000000}; return x.k + (x.n as long); }\n}"]
    body := [say "{alpha_e03::run_e03()}"], expect := lines ["5000000002"] },
  { name := "same_as_top_result", decls := ["struct Item_e04 { int n; int m; }", "namespace alpha_e04 {\n    struct Item_e04 { int n; int m; }\n    Item_e04 make_e04(int k) { return Item_e04{n: k, m: k + 1}; }\n}"]
    body := ["alpha_e04::Item_e04 x = alpha_e04::make_e04(5);", say "{x.n} {x.m}"], expect := lines ["5 6"] },
  { name := "same_outer_space", decls := ["namespace alpha_e05 {\n    struct Item_e05 { utiny n; }\n    namespace beta_e05 {\n        struct Item_e05 { long n; }\n        long run_e05() { Item_e05 x = Item_e05{n: 5000000000}; return x.n; }\n    }\n    int run_e05() { Item_e05 x = Item_e05{n: 200 as utiny}; return x.n as int; }\n}"]
    body := [say "{alpha_e05::run_e05()} {alpha_e05::beta_e05::run_e05()}"], expect := lines ["200 5000000000"] },
  { name := "same_nested", decls := ["struct Left_e06 {\n    struct Item_e06 { utiny n; string s; }\n    Item_e06 x;\n}", "struct Right_e06 {\n    struct Item_e06 { string s; long n; }\n    Item_e06 x;\n}"]
    body := ["Left_e06 a = Left_e06{x: Left_e06::Item_e06{n: 200 as utiny, s: \"left\"}};", "Right_e06 b = Right_e06{x: Right_e06::Item_e06{s: \"right\", n: 5000000000}};", "Right_e06::Item_e06 c = b.x;", "c.n = c.n + 1;", say "{a.x.n} {a.x.s} {b.x.n} {b.x.s} {c.n}"], expect := lines ["200 left 5000000000 right 5000000001"] },
  { name := "same_nested_as_top", decls := ["struct Item_e07 { utiny n; }", "struct Outer_e07 {\n    struct Item_e07 { long n; string s; }\n    Item_e07 x;\n    int tail;\n}"]
    body := ["Item_e07 a = Item_e07{n: 200 as utiny};", "Outer_e07 o = Outer_e07{x: Outer_e07::Item_e07{n: 5000000000, s: \"in\"}, tail: 9};", say "{a.n} {o.x.n} {o.x.s} {o.tail}"], expect := lines ["200 5000000000 in 9"] },
  -- 1つ外側の型にも、同じ名前のネストした型がある
  { name := "same_nested_levels", decls := ["struct Outer_e08 {\n    struct Item_e08 { utiny n; }\n    struct Middle_e08 {\n        struct Item_e08 { long n; string s; }\n        Item_e08 near;\n    }\n    Item_e08 x;\n    Middle_e08::Item_e08 y;\n    Middle_e08 m;\n}"]
    body := ["Outer_e08::Middle_e08::Item_e08 deep = Outer_e08::Middle_e08::Item_e08{n: 5000000000, s: \"d\"};", "Outer_e08::Item_e08 flat = Outer_e08::Item_e08{n: 200 as utiny};", "Outer_e08 o = Outer_e08{x: flat, y: deep, m: Outer_e08::Middle_e08{near: deep}};", "o.y.n = o.y.n + 1;", say "{o.x.n} {o.y.n} {o.y.s} {o.m.near.n} {deep.n}"], expect := lines ["200 5000000001 d 5000000000 5000000000"] },
  { name := "same_enums", decls := ["enum Mode_e09 { ON = 1, OFF }", "struct Left_e09 {\n    enum Mode_e09 { OFF = 10, ON }\n    Mode_e09 m;\n}", "enum Right_e09 { enum Mode_e09 { OFF = 20, ON = 25 }, ON = 30 }"]
    body := ["Left_e09 a = Left_e09{m: Left_e09::Mode_e09::ON};", "Right_e09::Mode_e09 b = Right_e09::Mode_e09::ON;", "Mode_e09 c = Mode_e09::ON;", say "{a.m as int} {b as int} {c as int} {Right_e09::ON as int} {Left_e09::Mode_e09::OFF as int} {Mode_e09::OFF as int}"], expect := lines ["11 25 1 30 10 2"] },
  { name := "same_methods", decls := ["struct Left_e10 { struct Item_e10 { int n; } int own; }", "struct Right_e10 { struct Item_e10 { int n; } int own; }", "impl Left_e10::Item_e10 {\n    int code() { return self.n + 100; }\n    static int kind() { return 1; }\n}", "impl Right_e10::Item_e10 {\n    int code() { return self.n + 200; }\n    static int kind() { return 2; }\n}"]
    body := ["Left_e10::Item_e10 a = Left_e10::Item_e10{n: 1};", "Right_e10::Item_e10 b = Right_e10::Item_e10{n: 2};", "int x = Left_e10::Item_e10::kind();", "int y = Right_e10::Item_e10::kind();", say "{a.code()} {b.code()} {x} {y}"], expect := lines ["101 202 1 2"] },
  -- `::` を `_` に置き換えると、ネストした型と同じ名前になるトップレベルの型
  { name := "same_joined", decls := ["struct Outer_e11 { struct Item { utiny n; } int own; }", "struct Outer_e11_Item { long n; }", "impl Outer_e11::Item {\n    int code() { return (self.n as int) + 100; }\n}", "impl Outer_e11_Item {\n    long code() { return self.n + 200; }\n}"]
    body := ["Outer_e11::Item a = Outer_e11::Item{n: 200 as utiny};", "Outer_e11_Item b = Outer_e11_Item{n: 5000000000};", say "{a.n} {a.code()} {b.n} {b.code()}"], expect := lines ["200 300 5000000000 5000000200"] } ]

-- 検査に使う名前は、`resolve` の決めるとおりの宣言を指す
def sameTable : Table String := Decl.tables [] [.type "Item" "top" [], .space "alpha" [.type "Item" "alpha" [], .space "beta" [.type "Item" "beta" []]],
  .type "Outer" "outer" [.type "Item" "flat" [], .type "Middle" "middle" [.type "Item" "deep" []]]]
#guard [([], ["Item"], "top"), (["alpha"], ["Item"], "alpha"), (["alpha", "beta"], ["Item"], "beta"), ([], ["alpha", "Item"], "alpha"), (["Outer"], ["Item"], "flat"), (["Outer"], ["Middle", "Item"], "deep"), (["Outer", "Middle"], ["Item"], "deep"),
    ([], ["Outer", "Middle", "Item"], "deep")].all fun ((at', name, want) : Path × Path × String) => settled sameTable at' name && resolve sameTable at' name == some want

/-! ## 外側の型の本体の中での名前 -/

def partialCases : List ExecCase := [
  { name := "partial_struct", decls := ["struct Outer_f01 {\n    struct Middle_f01 {\n        struct Item_f01 { int a; long b; }\n        Item_f01 own;\n    }\n    Middle_f01::Item_f01 near;\n    Middle_f01 m;\n    Outer_f01::Middle_f01::Item_f01 full;\n}"]
    body := ["Outer_f01::Middle_f01::Item_f01 x = Outer_f01::Middle_f01::Item_f01{a: 1, b: 5000000001};", "Outer_f01 o = Outer_f01{near: x, m: Outer_f01::Middle_f01{own: x}, full: x};", "o.near.a = 2;", "o.m.own.b = 5000000003;", "o.full.a = 4;", say "{o.near.a} {o.near.b} {o.m.own.a} {o.m.own.b} {o.full.a} {o.full.b} {x.a}"], expect := lines ["2 5000000001 1 5000000003 4 5000000001 1"] },
  { name := "partial_enum", decls := ["struct Outer_f02 {\n    struct Middle_f02 {\n        enum Mode_f02 { LOW = 3, HIGH }\n        Mode_f02 own;\n    }\n    Middle_f02::Mode_f02 near;\n    Middle_f02 m;\n}"]
    body := ["Outer_f02 o = Outer_f02{near: Outer_f02::Middle_f02::Mode_f02::HIGH, m: Outer_f02::Middle_f02{own: Outer_f02::Middle_f02::Mode_f02::LOW}};", say "{o.near as int} {o.m.own as int}"], expect := lines ["4 3"] },
  { name := "partial_payload", decls := ["enum Outer_f03 {\n    struct Data_f03 { int code; long more; },\n    enum Kind_f03 { P = 7, Q },\n    First(Data_f03),\n    Second(Outer_f03::Data_f03),\n    Third(Kind_f03),\n    None_f03\n}"]
    body := ["Outer_f03 a = Outer_f03::First(Outer_f03::Data_f03{code: 1, more: 5000000001});", "Outer_f03 b = Outer_f03::Second(Outer_f03::Data_f03{code: 2, more: 5000000002});", "Outer_f03 c = Outer_f03::Third(Outer_f03::Kind_f03::Q);", "Outer_f03[3] xs = [a, b, c];",
      "for (int i = 0; i < 3; i++) {\n    match (xs[i]) {\n        Outer_f03::First(d) => { println(\"first {d.code} {d.more}\"); }\n        Outer_f03::Second(d) => { println(\"second {d.code} {d.more}\"); }\n        Outer_f03::Third(k) => { println(\"third {k as int}\"); }\n        Outer_f03::None_f03 => { println(\"none\"); }\n    }\n}"]
    expect := lines ["first 1 5000000001", "second 2 5000000002", "third 8"] },
  { name := "partial_containers", decls := ["struct Outer_f04 {\n    struct Item_f04 { int n; }\n    Item_f04[2] row;\n    Item_f04[] list;\n    Item_f04* link;\n    int tail;\n}"]
    body := ["Outer_f04::Item_f04 x = Outer_f04::Item_f04{n: 5};", "Outer_f04 o = Outer_f04{row: [x, Outer_f04::Item_f04{n: 6}], list: [], link: &x, tail: 9};", "o.list.push(Outer_f04::Item_f04{n: 7});", "o.link->n = 50;", say "{o.row[0].n} {o.row[1].n} {o.list[0].n} {o.link->n} {x.n} {o.tail}"], expect := lines ["5 6 7 50 50 9"] },
  -- 同じ型の中に並べて宣言した型を、修飾しない名前で使う
  { name := "partial_beside", decls := ["struct Outer_f09 {\n    struct Item_f09 { int n; long m; }\n    enum Mode_f09 { LOW = 3, HIGH }\n    struct Pair_f09 { Item_f09 a; Item_f09 b; Mode_f09 mode; int tail; }\n    Pair_f09 p;\n}"]
    body := ["Outer_f09 o;", "o.p.a.n = 1;", "o.p.b.m = 5000000000;", "o.p.mode = Outer_f09::Mode_f09::HIGH;", "o.p.tail = 7;", "Outer_f09::Pair_f09 q = Outer_f09::Pair_f09{a: Outer_f09::Item_f09{n: 4, m: 5}, b: o.p.b, mode: Outer_f09::Mode_f09::LOW, tail: 6};",
      say "{o.p.a.n} {o.p.b.m} {o.p.mode as int} {o.p.tail}", say "{q.a.n} {q.a.m} {q.b.m} {q.mode as int} {q.tail}"], expect := lines ["1 5000000000 4 7", "4 5 5000000000 3 6"] },
  { name := "partial_four_levels", decls := ["struct Aa_f05 {\n    struct Bb_f05 {\n        struct Cc_f05 {\n            struct Dd_f05 { long n; }\n            Dd_f05 d;\n        }\n        Cc_f05::Dd_f05 c;\n        Cc_f05 cc;\n    }\n    Bb_f05::Cc_f05::Dd_f05 b;\n    Bb_f05 bb;\n}"]
    body := ["Aa_f05::Bb_f05::Cc_f05::Dd_f05 d = Aa_f05::Bb_f05::Cc_f05::Dd_f05{n: 5000000000};", "Aa_f05 a = Aa_f05{b: d, bb: Aa_f05::Bb_f05{c: d, cc: Aa_f05::Bb_f05::Cc_f05{d: d}}};", "a.b.n += 1;", "a.bb.c.n += 2;", "a.bb.cc.d.n += 3;", say "{a.b.n} {a.bb.c.n} {a.bb.cc.d.n} {d.n}"], expect := lines ["5000000001 5000000002 5000000003 5000000000"] },
  { name := "partial_in_space", decls := ["namespace alpha_f06 {\n    struct Outer_f06 {\n        struct Item_f06 { int n; }\n        Item_f06 x;\n        int tail;\n    }\n}"]
    body := ["alpha_f06::Outer_f06 o = alpha_f06::Outer_f06{x: alpha_f06::Outer_f06::Item_f06{n: 5}, tail: 9};", say "{o.x.n} {o.tail}"], expect := lines ["5 9"] },
  { name := "partial_enum_in_space", decls := ["namespace alpha_f07 {\n    struct Outer_f07 {\n        enum Mode_f07 { LOW = 3, HIGH }\n        Mode_f07 m;\n        int tail;\n    }\n}"]
    body := ["alpha_f07::Outer_f07 o = alpha_f07::Outer_f07{m: alpha_f07::Outer_f07::Mode_f07::HIGH, tail: 9};", say "{o.m as int} {o.tail}"], expect := lines ["4 9"] },
  { name := "partial_method", decls := ["struct Outer_f08 {\n    struct Item_f08 { int n; }\n    Item_f08 x;\n    int tail;\n}", "impl Outer_f08 {\n    int sum() { return self.x.n * 10 + self.tail; }\n    Outer_f08::Item_f08 take() { Outer_f08::Item_f08 r = self.x; r.n = r.n + 1; return r; }\n}"]
    body := ["Outer_f08 o = Outer_f08{x: Outer_f08::Item_f08{n: 5}, tail: 9};", "Outer_f08::Item_f08 y = o.take();", say "{o.sum()} {y.n} {o.x.n}"], expect := lines ["59 6 5"] } ]

/-! ## 型の定義と同時の宣言 -/

def singleCases : List ExecCase := [
  { name := "single_global", decls := ["struct {\n    struct { int mem; long wide; } str;\n    int[3] nums;\n    string tag;\n    bool flag;\n    double half;\n} g_box_g01;"]
    body := [say "{g_box_g01.str.mem} {g_box_g01.str.wide} {g_box_g01.nums[2]} [{g_box_g01.tag}] {g_box_g01.flag} {g_box_g01.half}", "g_box_g01.str.mem = 42;", "g_box_g01.str.wide = 5000000000;", "g_box_g01.nums[2] = 7;", "g_box_g01.tag = \"t\";", say "{g_box_g01.str.mem} {g_box_g01.str.wide} {g_box_g01.nums[1]} {g_box_g01.nums[2]} [{g_box_g01.tag}]"], expect := lines ["0 0 0 [] false 0", "42 5000000000 0 7 [t]"] },
  { name := "single_named", decls := ["struct Named_g02 {\n    int v;\n    long w;\n} g1_g02, g2_g02;"]
    body := [say "{g1_g02.v} {g2_g02.w}", "g1_g02.v = 8;", "g2_g02 = g1_g02;", "g2_g02.w = 5000000009;", "Named_g02 n = g1_g02;", "n.v = 80;", say "{g1_g02.v} {g1_g02.w} {g2_g02.v} {g2_g02.w} {n.v}"], expect := lines ["0 0", "8 0 8 5000000009 80"] },
  { name := "single_enum", decls := ["enum Tone_g03 { LOW = 4, HIGH } g_tone_g03;"], body := [say "{g_tone_g03 as int}", "g_tone_g03 = Tone_g03::HIGH;", say "{g_tone_g03 as int}"], expect := lines ["0", "5"] },
  { name := "single_fields", decls := ["struct Outer_g04 {\n    struct Inner_g04 { int mem; string s; } a, b;\n    enum { FAST, SLOW = 5, LAST } mode;\n    struct { int x; int y; } pos, vel;\n    int tail;\n};"]
    body := ["Outer_g04 o;", "o.a.mem = 1;", "o.a.s = \"aa\";", "o.b.mem = 2;", "o.b.s = \"bb\";", "o.pos.x = 3;", "o.pos.y = 4;", "o.vel.x = 5;", "o.vel.y = 6;", "o.tail = 7;", "Outer_g04::Inner_g04 i = o.b;", "i.mem = 20;", say "{o.a.mem} {o.a.s} {o.b.mem} {o.b.s} {o.pos.x} {o.pos.y} {o.vel.x} {o.vel.y} {o.tail} {i.mem} {i.s}", "o.pos = o.vel;", say "{o.pos.x} {o.pos.y}"]
    expect := lines ["1 aa 2 bb 3 4 5 6 7 20 bb", "5 6"] },
  -- 匿名のenumのメンバは、合成した名前（`__anon_<宣言子>`）で参照できる
  { name := "single_anonymous_enum", decls := ["struct Outer_g05 {\n    enum { FAST, SLOW = 5, LAST } mode;\n    int tail;\n};"]
    body := ["Outer_g05 o;", "o.tail = 7;", "o.mode = Outer_g05::__anon_mode::LAST;", say "{o.mode as int} {o.tail}"], expect := lines ["6 7"] },
  { name := "single_in_space", decls := ["namespace alpha_g06 {\n    struct { int a; long b; } cfg_g06;\n    struct Item_g06 { int n; } first_g06, second_g06;\n    void set_g06(int k) { cfg_g06.a = k; cfg_g06.b = (k as long) + 5000000000; first_g06.n = k * 2; second_g06.n = first_g06.n + 1; }\n}"]
    body := [say "{alpha_g06::cfg_g06.a} {alpha_g06::cfg_g06.b} {alpha_g06::first_g06.n}", "alpha_g06::set_g06(4);", "alpha_g06::cfg_g06.a = 50;", say "{alpha_g06::cfg_g06.a} {alpha_g06::cfg_g06.b} {alpha_g06::first_g06.n} {alpha_g06::second_g06.n}"], expect := lines ["0 0 0", "50 5000000004 8 9"] },
  { name := "single_methods", decls := ["struct Count_g07 { int n; } g_count_g07;", "impl Count_g07 {\n    void up(int d) { self.n = self.n + d; }\n    int twice() { return self.n * 2; }\n}"]
    body := ["g_count_g07.up(3);", "g_count_g07.up(4);", say "{g_count_g07.n} {g_count_g07.twice()}"], expect := lines ["7 14"] },
  { name := "single_nested_anonymous", decls := ["struct {\n    struct {\n        struct { int deep; } c;\n        int mid;\n    } b;\n    int top;\n} g_a_g08;"]
    body := ["g_a_g08.b.c.deep = 1;", "g_a_g08.b.mid = 2;", "g_a_g08.top = 3;", say "{g_a_g08.b.c.deep} {g_a_g08.b.mid} {g_a_g08.top}"], expect := lines ["1 2 3"] },
  -- 宣言子と、末尾の `;` を省いた型の後ろの関数を区別する
  { name := "single_then_function", decls := ["struct Pair_g09 { int a; int b; }\nPair_g09 make_g09() { return Pair_g09{a: 1, b: 2}; }"], body := ["Pair_g09 p = make_g09();", say "{p.a} {p.b}"], expect := lines ["1 2"] } ]

/-! ## ジェネリクス -/

def genericCases : List ExecCase := [
  { name := "generic_function_outside", decls := ["namespace alpha_h01 {\n    <T> T first_h01(T a, T b) { return a; }\n}"], body := ["int x = alpha_h01::first_h01(8, 9);", "long y = alpha_h01::first_h01(5000000000, 1);", "string s = alpha_h01::first_h01(\"a\", \"b\");", say "{x} {y} {s}"], expect := lines ["8 5000000000 a"] },
  { name := "generic_function_inside", decls := ["namespace alpha_h02 {\n    <T> T first_h02(T a, T b) { return a; }\n    int run_h02() { return first_h02(4, 5); }\n}"], body := [say "{alpha_h02::run_h02()}"], expect := lines ["4"] },
  { name := "generic_function_explicit", decls := ["namespace alpha_h03 {\n    <T> T first_h03(T a, T b) { return a; }\n}"], body := ["int x = alpha_h03::first_h03<int>(4, 5);", say "{x}"], expect := lines ["4"] },
  { name := "generic_struct_outside", decls := ["namespace alpha_h04 {\n    struct Cell_h04<T> { T v; int tail; }\n}"], body := ["alpha_h04::Cell_h04<long> c = {v: 5000000000, tail: 9};", "alpha_h04::Cell_h04<string> d = {v: \"s\", tail: 8};", "c.v = c.v + 1;", say "{c.v} {c.tail} {d.v} {d.tail}"], expect := lines ["5000000001 9 s 8"] },
  { name := "generic_struct_inside", decls := ["namespace alpha_h05 {\n    struct Cell_h05<T> { T v; int tail; }\n    long run_h05() { Cell_h05<long> c = Cell_h05<long>{v: 5000000000, tail: 9}; return c.v + (c.tail as long); }\n}"], body := [say "{alpha_h05::run_h05()}"], expect := lines ["5000000009"] },
  { name := "generic_struct_literal", decls := ["namespace alpha_h06 {\n    struct Cell_h06<T> { T v; int tail; }\n}"], body := ["alpha_h06::Cell_h06<long> c = alpha_h06::Cell_h06<long>{v: 5000000000, tail: 9};", say "{c.v} {c.tail}"], expect := lines ["5000000000 9"] },
  { name := "generic_struct_method", decls := ["namespace alpha_h07 {\n    struct Cell_h07<T> { T v; int tail; }\n    impl<T> Cell_h07<T> {\n        T get() { return self.v; }\n    }\n}"], body := ["alpha_h07::Cell_h07<long> c = {v: 5000000000, tail: 9};", "long r = c.get();", say "{r}"], expect := lines ["5000000000"] },
  { name := "generic_enum_outside", decls := ["namespace alpha_h08 {\n    enum Maybe_h08<T> { Nothing, Just(T) }\n}"], body := ["alpha_h08::Maybe_h08<int> m = alpha_h08::Maybe_h08::Just(5);", "match (m) {\n    alpha_h08::Maybe_h08::Just(v) => { println(\"just {v}\"); }\n    alpha_h08::Maybe_h08::Nothing => { println(\"nothing\"); }\n}"], expect := lines ["just 5"] },
  -- 名前に `::` を含む型を、型引数に渡す
  { name := "generic_argument_method_space", decls := ["namespace alpha_h09 {\n    struct Item_h09 { int n; long m; }\n}", "struct Cell_h09<T> { T v; int tail; }", "impl<T> Cell_h09<T> {\n    T get() { return self.v; }\n    int end() { return self.tail; }\n}"]
    body := ["Cell_h09<alpha_h09::Item_h09> c = {v: alpha_h09::Item_h09{n: 5, m: 5000000000}, tail: 9};", "alpha_h09::Item_h09 r = c.get();", say "{r.n} {r.m} {c.end()}"], expect := lines ["5 5000000000 9"] },
  { name := "generic_argument_method_nested", decls := ["struct Outer_h10 { struct Item_h10 { int n; long m; } int own; }", "struct Cell_h10<T> { T v; int tail; }", "impl<T> Cell_h10<T> {\n    T get() { return self.v; }\n    int end() { return self.tail; }\n}"]
    body := ["Cell_h10<Outer_h10::Item_h10> c = {v: Outer_h10::Item_h10{n: 5, m: 5000000000}, tail: 9};", "Outer_h10::Item_h10 r = c.get();", say "{r.n} {r.m} {c.end()}"], expect := lines ["5 5000000000 9"] },
  { name := "generic_argument_function", decls := ["namespace alpha_h11 {\n    struct Item_h11 { int n; long m; }\n}", "struct Outer_h11 { struct Item_h11 { long m; int n; } int own; }", "<T> T second_h11(T a, T b) { return b; }"]
    body := ["alpha_h11::Item_h11 a = alpha_h11::Item_h11{n: 1, m: 5000000001};", "alpha_h11::Item_h11 b = alpha_h11::Item_h11{n: 2, m: 5000000002};", "alpha_h11::Item_h11 r = second_h11(a, b);", "Outer_h11::Item_h11 c = Outer_h11::Item_h11{m: 5000000003, n: 3};", "Outer_h11::Item_h11 d = Outer_h11::Item_h11{m: 5000000004, n: 4};", "Outer_h11::Item_h11 s = second_h11(c, d);", say "{r.n} {r.m} {s.n} {s.m}"], expect := lines ["2 5000000002 4 5000000004"] } ]

/-! ## 型の別名 -/

def aliasCases : List ExecCase := [
  { name := "alias_of_space_type", decls := ["namespace alpha_i01 {\n    struct Item_i01 { int n; long m; }\n}", "typedef Short_i01 = alpha_i01::Item_i01;"], body := ["Short_i01 x = Short_i01{n: 5, m: 5000000000};", "alpha_i01::Item_i01 y = x;", "y.n = 6;", say "{x.n} {x.m} {y.n}"], expect := lines ["5 5000000000 6"] },
  { name := "alias_of_nested_type", decls := ["struct Outer_i02 { struct Item_i02 { int n; long m; } int own; }", "typedef Short_i02 = Outer_i02::Item_i02;"], body := ["Short_i02 x = Short_i02{n: 5, m: 5000000000};", "Outer_i02::Item_i02 y = x;", "y.n = 6;", say "{x.n} {x.m} {y.n}"], expect := lines ["5 5000000000 6"] },
  { name := "alias_in_space_inside", decls := ["namespace alpha_i03 {\n    typedef Length_i03 = long;\n    Length_i03 twice_i03(Length_i03 x) { return x * 2; }\n}"], body := [say "{alpha_i03::twice_i03(5000000000)}"], expect := lines ["10000000000"] },
  { name := "alias_in_space_outside", decls := ["namespace alpha_i04 {\n    typedef Length_i04 = long;\n}"], body := ["alpha_i04::Length_i04 x = 5000000000;", say "{x}"], expect := lines ["5000000000"] },
  { name := "alias_same_name", decls := ["namespace alpha_i05 {\n    typedef Length_i05 = long;\n    long run_i05() { Length_i05 x = 5000000000; return x; }\n}", "namespace beta_i05 {\n    typedef Length_i05 = utiny;\n    int run_i05() { Length_i05 x = 200 as utiny; return x as int; }\n}"], body := [say "{alpha_i05::run_i05()} {beta_i05::run_i05()}"], expect := lines ["5000000000 200"] },
  { name := "alias_union_in_space", decls := ["namespace alpha_i06 {\n    typedef Value_i06 = int | string;\n    string tell_i06(int n) { Value_i06 v = n; if (v is int) { return \"int {v as int}\"; } return \"string\"; }\n}"], body := ["println(alpha_i06::tell_i06(5));"], expect := lines ["int 5"] } ]

/-! ## 文書の例 -/

def exampleCases : List ExecCase := [
  -- 仕様書の6.2節とチュートリアルの `Outer`
  { name := "example_outer", decls := ["struct Outer_j01 {\n    struct Inner_j01 {\n        int mem;\n    };\n    enum Mode_j01 {\n        FAST,\n        SLOW,\n    }\n    Inner_j01 inner;\n    Mode_j01 mode;\n}"]
    body := ["Outer_j01 o;", "o.inner.mem = 42;", "o.mode = Outer_j01::Mode_j01::FAST;", "Outer_j01::Inner_j01 i;", "i.mem = 99;", say "{o.inner.mem} {o.mode as int} {i.mem}", "o.mode = Outer_j01::Mode_j01::SLOW;", say "{o.mode as int}"], expect := lines ["42 0 99", "1"] },
  -- 仕様書の6.2節とチュートリアルの `Category`
  { name := "example_category", decls := ["enum Category_j02 {\n    enum Sub_j02 {\n        MEM = 10,\n        REG,\n    },\n    A = 5,\n    B,\n}"]
    body := [say "{Category_j02::A as int} {Category_j02::B as int} {Category_j02::Sub_j02::MEM as int} {Category_j02::Sub_j02::REG as int}", "Category_j02::Sub_j02 s = Category_j02::Sub_j02::REG;", "match (s) {\n    Category_j02::Sub_j02::MEM => { println(\"mem\"); }\n    Category_j02::Sub_j02::REG => { println(\"reg\"); }\n}"], expect := lines ["5 6 10 11", "reg"] },
  -- チュートリアルの `Msg`
  { name := "example_message", decls := ["enum Msg_j03 {\n    struct Payload_j03 {\n        int code;\n    },\n    Data(Msg_j03::Payload_j03),\n    Quit,\n}"]
    body := ["Msg_j03::Payload_j03 p;", "p.code = 7;", "Msg_j03 m = Msg_j03::Data(p);", "match (m) {\n    Msg_j03::Data(d) => { println(\"data {d.code}\"); }\n    Msg_j03::Quit => { println(\"quit\"); }\n}"], expect := lines ["data 7"] },
  -- 仕様書の6.3節の例
  { name := "example_single", decls := ["struct {\n    struct {\n        int mem;\n    } str;\n} STR_j04;", "struct Named_j04 {\n    int v;\n} g1_j04, g2_j04;", "struct Outer_j04 {\n    struct Inner_j04 {\n        int mem;\n    } a, b;\n    enum { FAST, SLOW } mode;\n};"]
    body := ["STR_j04.str.mem = 42;", "println(STR_j04.str.mem);", "g1_j04.v = 1;", "Outer_j04 o;", "o.a.mem = 1;", "o.b.mem = 2;", say "{g1_j04.v} {g2_j04.v} {o.a.mem} {o.b.mem}"], expect := lines ["42", "1 0 1 2"] },
  -- 10.20節の例の、名前空間の定数（`K` は `hw::K` を指す）
  { name := "example_constant", decls := ["const ulong K_j05 = 9;", "namespace hw_j05 {\n    const ulong K_j05 = 5;\n    ulong read_k_j05() { ulong r = K_j05; return r; }\n}"], body := [say "{hw_j05::read_k_j05()} {hw_j05::K_j05} {K_j05}"], expect := lines ["5 5 9"] } ]

/-! ## 標準ライブラリの2つのモジュール -/

/-- 同じ名前の関数（`std::math` とは `abs`、`std::debug` とは `panic`）を持つ `std::core` を一緒に取り込んで、修飾した名前で呼ぶ検査 -/
def moduleCases : List ExecCase := [
  { name := "module_core_math", imports := ["std::core", "std::math"], body := [say "{core::clamp(12, 0, 9)} {math::gcd(6, 4)}"], expect := lines ["9 2"] },
  { name := "module_core_debug", imports := ["std::core", "std::debug"], body := ["debug::assert(core::max(1, 2) == 2, \"max\");", say "{core::max(3, 4)}"], expect := lines ["4"] } ]

/-! ## コンパイルエラー -/

/-- 本体の文だけを変える、拒否される書き方と、受理される書き方の対 -/
def refused (name : String) (decls : List String) (bad good want : List String) : List ExecCase := [
  { name := "reject_" ++ name, decls, body := bad, expect := [], ending := .reject ["error: ", " --> "] },
  { name := "accept_" ++ name, decls, body := good, expect := lines want } ]

/-- 宣言を変える、拒否される書き方と、受理される書き方の対（構文エラーは、ソースの位置の示し方が違うので、`error: ` だけを照合する） -/
def refusedDecl (name : String) (bad good body want : List String) : List ExecCase := [
  { name := "reject_" ++ name, decls := bad, body, expect := [], ending := .reject ["error: "] },
  { name := "accept_" ++ name, decls := good, body, expect := lines want } ]

def rejectCases : List ExecCase :=
  let nested := fun (i : String) => [s!"struct Outer{i} \{\n    struct Middle{i} \{\n        struct Item{i} \{ int n; }\n        Item{i} x;\n    }\n    enum Mode{i} \{ LOW = 3, HIGH }\n    Middle{i} m;\n}"]
  let space := fun (i : String) => [s!"namespace alpha{i} \{\n    const int K{i} = 5;\n    int f{i}() \{ return 6; }\n    struct Item{i} \{ int n; }\n    enum Mode{i} \{ LOW, HIGH }\n}"]
  -- 外側から、ネストした型を、修飾しない名前や、部分的に修飾した名前で参照する
  refused "nested_bare" (nested "_k01") ["Item_k01 x;", "x.n = 1;"] ["Outer_k01::Middle_k01::Item_k01 x;", "x.n = 1;", say "{x.n}"] ["1"] ++
  refused "nested_partial" (nested "_k02") ["Middle_k02::Item_k02 x;", "x.n = 1;"] ["Outer_k02::Middle_k02::Item_k02 x;", "x.n = 1;", say "{x.n}"] ["1"] ++
  refused "nested_wrong_outer" (nested "_k03") ["Outer_k03::Item_k03 x;", "x.n = 1;"] ["Outer_k03::Middle_k03 x;", "x.x.n = 1;", say "{x.x.n}"] ["1"] ++
  refused "nested_enum_bare" (nested "_k04") ["int r = Mode_k04::HIGH as int;"] ["int r = Outer_k04::Mode_k04::HIGH as int;", say "{r}"] ["4"] ++
  refused "nested_enum_skipped" (nested "_k05") ["int r = Outer_k05::HIGH as int;"] ["int r = Outer_k05::Mode_k05::HIGH as int;", say "{r}"] ["4"] ++
  -- 無い名前
  refused "missing_member" (space "_k06") ["int r = alpha_k06::L_k06;"] ["int r = alpha_k06::K_k06;", say "{r}"] ["5"] ++
  refused "missing_function" (space "_k07") ["int r = alpha_k07::g_k07();"] ["int r = alpha_k07::f_k07();", say "{r}"] ["6"] ++
  refused "missing_type" (space "_k08") ["alpha_k08::Other_k08 x;", "x.n = 1;"] ["alpha_k08::Item_k08 x;", "x.n = 1;", say "{x.n}"] ["1"] ++
  refused "missing_space" (space "_k09") ["int r = beta_k09::f_k09();"] ["int r = alpha_k09::f_k09();", say "{r}"] ["6"] ++
  -- enumのメンバを、スコープ解決の演算子なしで書く
  refused "enum_bare" ["enum Status_k10 { Ok_k10 = 4 }"] ["Status_k10 s = Ok_k10;"] ["Status_k10 s = Status_k10::Ok_k10;", say "{s as int}"] ["4"] ++
  -- 別々の外側の型の、同じ名前のネストした型は、違う型である
  refused "nested_other_type" ["struct Left_k11 { struct Item_k11 { int n; } int own; }", "struct Right_k11 { struct Item_k11 { int n; } int own; }"] ["Left_k11::Item_k11 x = Right_k11::Item_k11{n: 1};"] ["Left_k11::Item_k11 x = Left_k11::Item_k11{n: 1};", say "{x.n}"] ["1"] ++
  refused "nested_other_variable" ["struct Left_k18 { struct Item_k18 { int n; } int own; }", "struct Right_k18 { struct Item_k18 { int n; } int own; }"] ["Right_k18::Item_k18 y = Right_k18::Item_k18{n: 1};", "Left_k18::Item_k18 x = y;"] ["Right_k18::Item_k18 y = Right_k18::Item_k18{n: 1};", "Right_k18::Item_k18 x = y;", say "{x.n}"] ["1"] ++
  refused "space_other_type" ["namespace alpha_k19 { struct Item_k19 { int n; } }", "namespace beta_k19 { struct Item_k19 { int n; } }"] ["beta_k19::Item_k19 y = beta_k19::Item_k19{n: 1};", "alpha_k19::Item_k19 x = y;"] ["beta_k19::Item_k19 y = beta_k19::Item_k19{n: 1};", "beta_k19::Item_k19 x = y;", say "{x.n}"] ["1"] ++
  -- 6.2節と6.3節の制約
  refusedDecl "single_initializer" ["struct Named_k12 { int v; } g_k12 = Named_k12{v: 1};"] ["struct Named_k12 { int v; }", "Named_k12 g_k12 = Named_k12{v: 1};"] [say "{g_k12.v}"] ["1"] ++
  refusedDecl "single_in_enum" ["enum Outer_k13 { enum Sub_k13 { X = 3 } field_k13, A = 5 }"] ["enum Outer_k13 { enum Sub_k13 { X = 3 }, A = 5 }"] [say "{Outer_k13::A as int}"] ["5"] ++
  refusedDecl "generic_nested" ["struct Outer_k14<T> { struct Item_k14 { int n; } T v; }"] ["struct Outer_k14<T> { T v; }"] ["Outer_k14<int> o = {v: 5};", say "{o.v}"] ["5"] ++
  refusedDecl "nested_generic" ["struct Outer_k15 { struct Item_k15<T> { T n; } int own; }"] ["struct Outer_k15 { struct Item_k15 { int n; } int own; }"] ["Outer_k15 o;", "o.own = 5;", say "{o.own}"] ["5"] ++
  refusedDecl "single_generic" ["struct Cell_k16<T> { T v; } g_k16;"] ["struct Cell_k16<T> { T v; }"] ["Cell_k16<int> o = {v: 5};", say "{o.v}"] ["5"] ++
  refusedDecl "anonymous_without_name" ["struct Outer_k17 { struct { int n; } int own; }"] ["struct Outer_k17 { struct { int n; } x; int own; }"] ["Outer_k17 o;", "o.own = 5;", say "{o.own}"] ["5"]

end CmVerify.Items.Cm.Call09
