import CmVerify.Items.Cm.Call03.Direct

/-!
# CM-CALL-03 の、呼び出しの形と、型の種類ごとの検査

- `form_` — レシーバの形
- `call_` — 呼ばれる実装の選び方、メソッドの中からの呼び出し、連鎖、`private` のメソッド、`return` の無い経路
- `enum_`、`nested_`、`generic_` — enum、ネストした型、ジェネリック構造体
- `default_` — デフォルト引数
- `merged_` — 同じ形の関数が並び、どちらも大きい構造体を返す形
- `name_` — 名前の先頭が大文字でない型
- `example_` — 文書の例
- `reject_` — コンパイルエラー
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen
open CmVerify.Spec

/-- 検査の表の1行（名前、宣言、本体、期待する行） -/
abbrev Row := String × List String × List String × List String

def Row.case (r : Row) : ExecCase := { name := r.1, decls := r.2.1, body := r.2.2.1, expect := lines r.2.2.2 }

/-! ## レシーバの形 -/

/-- レシーバの形の検査で使う構造体（`code` は、2つのフィールドと引数の全てで値が変わる） -/
def spotDecls : List String := ["struct Spot { tiny t; long b; }",
  "impl Spot { long code(int k) { return self.b * 1000 + (self.t as long) * 10 + (k as long); } Spot next(int d) { return Spot{t: self.t, b: self.b + (d as long)}; } }",
  "struct Nest { int pre; Spot s; Spot[3] arr; Spot[] sl; }",
  "impl Nest { long inner(int i) { return self.s.code(1) + self.arr[i].code(2) + self.sl[i].next(5).code(3); } Spot third() { return self.arr[2]; } }"]

/-- `code` の値 -/
def spotCode : Method.Method (Int × Int) Int Int := Method.reads fun (t, b) k => b * 1000 + t * 10 + k

/-- `next` の値 -/
def spotNext : Method.Method (Int × Int) Int (Int × Int) := Method.reads fun (t, b) d => (t, b + d)

def spotOf (n : Int) : Int × Int := (-3, -5000000000 - n)
def spotLit (n : Int) : String := s!"Spot\{t: -3 as tiny, b: {(spotOf n).2}}"
def codeOf (n k : Int) : Int := (Method.call .record spotCode (spotOf n) k).1

/-- レシーバの形（名前、`main` の前に書く宣言、用意する文、レシーバの式、レシーバの値の番号） -/
def spotForms : List (String × List String × List String × String × Int) :=
  let nest := "Nest n = Nest{pre: 1, s: " ++ spotLit 1 ++ ", arr: [" ++ ", ".intercalate ([2, 3, 4].map spotLit) ++ "], sl: [" ++ ", ".intercalate ([5, 6, 7].map spotLit) ++ "]};"
  [ ("variable", [], [s!"Spot s = {spotLit 1};"], "s.", 1), ("constant", [], [s!"const Spot s = {spotLit 1};"], "s.", 1),
    ("global", [s!"Spot spot_global = {spotLit 8};"], [], "spot_global.", 8), ("field", [], [nest], "n.s.", 1),
    ("field_element", [], [nest, "int i = 1;"], "n.arr[i].", 3), ("field_slice", [], [nest, "int i = 2;"], "n.sl[i].", 7),
    ("element", [], [s!"Spot[3] a = [{spotLit 1}, {spotLit 2}, {spotLit 3}];"], "a[2].", 3), ("slice_element", [], [s!"Spot[] a = [{spotLit 1}, {spotLit 2}];", "int i = 1;"], "a[i].", 2),
    ("arrow", [], [s!"Spot s = {spotLit 1};", "Spot* p = &s;"], "p->", 1), ("deref", [], [s!"Spot s = {spotLit 1};", "Spot* p = &s;"], "(*p).", 1),
    ("arrow_field", [], [nest, "Nest* p = &n;"], "p->s.", 1), ("call", [s!"Spot spot_made(int k) \{ if (k > 1) \{ return {spotLit 9}; } return {spotLit 1}; }"], [], "spot_made(2).", 9),
    ("method_result", [], [nest], "n.third().", 4), ("parameter", ["long spot_param(Spot s, int k) { return s.code(k); }"], [s!"Spot s = {spotLit 2};", say "{spot_param(s, 1)}"], "s.", 2) ]

def formCases : List ExecCase := spotForms.map fun (tag, decls, setup, recv, n) =>
  { name := "form_" ++ tag, decls := spotDecls ++ decls
    body := setup ++ [s!"long r = {recv}code(4);", say ("{r} " ++ hole s!"{recv}code(-2)" ++ " " ++ hole s!"{recv}next(6).code(5)")]
    expect := lines ((if tag == "parameter" then [toString (codeOf n 1)] else []) ++
      [s!"{codeOf n 4} {codeOf n (-2)} {(spotCode (Method.chain (spotOf n) [(spotNext, 6)]) 5).1}"]) }

/-! ## 呼ばれる実装と、メソッドの中からの呼び出し -/

def callRows : List Row :=
  let bodies := [("Dog", "speak", fun (n : Int) => s!"dog {n}"), ("Cat", "speak", fun n => s!"cat {n * 2}"), ("Cow", "speak", fun n => s!"cow {n * 3}")]
  let speak := fun ty (n : Int) => ((Method.select bodies ty "speak").map (· n)).getD "決まらない"
  [ ("form_nested_self", spotDecls, ["Nest n = Nest{pre: 1, s: " ++ spotLit 1 ++ ", arr: [" ++ spotLit 2 ++ ", " ++ spotLit 3 ++ ", " ++ spotLit 4 ++ "], sl: [" ++ spotLit 5 ++ ", " ++ spotLit 6 ++ "]};",
      say "{n.inner(1)}"], [toString (codeOf 1 1 + codeOf 3 2 + (spotCode (Method.chain (spotOf 6) [(spotNext, 5)]) 3).1)]),
    ("call_same_name", ["struct Dog { int n; }", "struct Cat { int n; }", "struct Cow { int n; }", "interface Speaks { string speak(); }", "impl Dog { string speak() { return \"dog {self.n}\"; } }",
      "impl Cat for Speaks { string speak() { return \"cat {self.n * 2}\"; } }", "impl Cow for Speaks { string speak() { return \"cow {self.n * 3}\"; } }"],
      ["Dog d = Dog{n: 7};", "Cat c = Cat{n: 7};", "Cow w = Cow{n: 7};", say "{d.speak()}, {c.speak()}, {w.speak()}, {d.speak()}"],
      [", ".intercalate (["Dog", "Cat", "Cow", "Dog"].map (speak · 7))]),
    ("call_same_static_name", ["struct Red_box { int n; }", "struct Blue_box { int n; }", "impl Red_box { static int id_of(int k) { return k + 100; } static Red_box make(int n) { return Red_box{n: n}; } }",
      "impl Blue_box { static int id_of(int k) { return k + 200; } static Blue_box make(int n) { return Blue_box{n: -n}; } }"],
      [say "{Red_box::id_of(5)} {Blue_box::id_of(5)} {Red_box::make(6).n} {Blue_box::make(6).n}"], ["105 205 6 -6"]),
    ("call_impl_mix", ["struct Mix { int n; }", "interface Reads_mix { int read_mix(int k); }", "interface Shows_mix { string show_mix(); }", "impl Mix { int raw(int k) { return self.n * k; } static Mix make(int n) { return Mix{n: n}; } }",
      "impl Mix for Reads_mix { int read_mix(int k) { return self.raw(k) + 1; } static int twice(int k) { return k * 2; } }", "impl Mix for Shows_mix { string show_mix() { return \"<{self.read_mix(2)}>\"; } }"],
      ["Mix m = Mix::make(-21);", say "{m.raw(3)} {m.read_mix(3)} {m.show_mix()} {Mix::twice(8)}"], ["-63 -62 <-41> 16"]),
    ("call_private_helper", ["struct Safe { int base; }", "interface Opens { int open_it(int x); }", "impl Safe { private int hidden(int n) { return n * 2 + self.base; } int direct(int n) { return self.hidden(n) + 1; } }",
      "impl Safe for Opens { int open_it(int x) { return self.hidden(x) * 10; } }"], ["Safe s = Safe{base: 3};", say "{s.direct(4)} {s.open_it(4)}"], ["12 110"]),
    ("call_private_static", ["struct Vault { int n; }", "impl Vault { private static int secret(int k) { return k * 3; } int use_it() { return Vault::secret(self.n); } static int pass_it(int k) { return Vault::secret(k) + 1; } }"],
      ["Vault v = Vault{n: 5};", say "{v.use_it()} {Vault::pass_it(6)}"], ["15 19"]),
    ("call_static_chain", ["struct Seed { long n; int k; }", "impl Seed { self(long n, int k) { self.n = n; self.k = k; } static Seed base(long n) { return Seed{n: n, k: 1}; } static Seed more(long n) { Seed s = Seed::base(n + 1); s.k = s.k + 10; return s; }",
      "    static Seed built(long n) { Seed s(n, 77); return s; } long sum() { return self.n + (self.k as long); } static long total(long n) { return Seed::more(n).sum() + Seed::built(n).sum(); } }"],
      [say "{Seed::more(-5000000001).sum()} {Seed::built(8).sum()} {Seed::total(5)}"], [s!"{-5000000001 + 1 + 11} 85 {5 + 1 + 11 + 5 + 77}"]),
    ("call_recursion", ["struct Tree { int step; }", "impl Tree { int down(int n) { if (n <= 0) { return self.step; } return self.down(n - 1) + n; } bool even(int n) { if (n == 0) { return true; } return self.odd(n - 1); } bool odd(int n) { if (n == 0) { return false; } return self.even(n - 1); }",
      "    static int fib(int n) { if (n < 2) { return n; } return Tree::fib(n - 1) + Tree::fib(n - 2); } }"], ["Tree t = Tree{step: 1000};", say "{t.down(20)} {t.even(9)} {t.odd(9)} {Tree::fib(15)}"], ["1210 false true 610"]),
    ("call_argument", ["struct Calc { int n; }", "impl Calc { int plus(int a, int b) { return self.n * 100 + a * 10 + b; } int one() { return self.n + 1; } }", "int calc_outer(int a, int b) { return a - b; }"],
      ["Calc c = Calc{n: 2};", "Calc d = Calc{n: 5};", "int r = c.plus(d.one(), c.one());", say "{r} {calc_outer(c.one(), d.one())} {c.plus(c.plus(0, 1), d.plus(0, 2))}"],
      [s!"{200 + 60 + 3} -3 {200 + 2010 + 502}"]),
    ("call_self_value", ["struct Whole { int x; int y; long z; }", "long whole_code(Whole w) { return w.z * 100 + ((w.x * 10 + w.y) as long); }", "impl Whole { long code() { return whole_code(self); } Whole me() { return self; } Whole shifted(int d) { self.x = self.x + d; return self; } }"],
      ["Whole w = Whole{x: 1, y: 9, z: -70000000001};", "Whole v = w.me();", say "{w.code()} {v.x} {v.y} {v.z}", "Whole u = w.shifted(4);", say "{u.x} {u.y} {u.z}"], [s!"{-7000000000100 + 19} 1 9 -70000000001", "5 9 -70000000001"]),
    ("call_self_generic", ["struct Whole_t { long x; int y; long z; }", "<T> T echo_whole(T v) { return v; }", "impl Whole_t { Whole_t echoed() { return echo_whole(self); } }"],
      ["Whole_t w = Whole_t{x: -70000000001, y: 9, z: 5000000001};", "Whole_t v = w.echoed();", say "{v.x} {v.y} {v.z}"], ["-70000000001 9 5000000001"]),
    ("call_argument_copy", ["struct Cell { int n; long m; }", "impl Cell { static Cell grown(Cell c) { c.n = c.n + 1; return c; } int taken(Cell c) { c.n = c.n * 2; return c.n + self.n; } }"],
      ["Cell a = Cell{n: 3, m: 4};", "Cell b = Cell::grown(a);", "int r = b.taken(a);", say "{a.n} {b.n} {b.m} {r}"], ["3 4 4 10"]),
    ("call_condition", ["struct Gate { int n; }", "impl Gate { bool is_open(int k) { return self.n > k; } static bool ready(int k) { return k == 3; } }"],
      ["Gate g = Gate{n: 3};", "int hits = 0;", "for (int i = 0; g.is_open(i); i++) { hits = hits * 10 + i + 1; }", "if (g.is_open(9) || Gate::ready(3)) { hits = hits + 1000; }", "while (!g.is_open(2)) { hits = 0; }",
        "int chosen = g.is_open(1) ? 70 : 80;", say "{hits} {chosen} {g.is_open(3) && Gate::ready(3)}"], ["1123 70 false"]),
    ("call_no_return", ["struct Half { int n; }", "impl Half { int some(bool c) { if (c) { return 5; } } string word(bool c) { if (c) { return \"w\"; } } static long wide(bool c) { if (c) { return -5000000001; } } }"],
      ["Half h = Half{n: 1};", say "{h.some(true)} {h.some(false)} [{h.word(true)}] [{h.word(false)}] {Half::wide(true)} {Half::wide(false)}"], ["5 0 [w] [] -5000000001 0"]),
    ("call_pointer_argument", ["struct Pen { int n; }", "impl Pen { void draw_to(int* out, int k) { *out = self.n + k; } static void clear(int* out) { *out = -1; } Pen* pick(Pen* other, bool mine) { return other; } }"],
      ["Pen p = Pen{n: 40};", "Pen q = Pen{n: 50};", "int[3] cells = [0, 0, 0];", "p.draw_to(&cells[1], 2);", "Pen::clear(&cells[2]);", "Pen* r = p.pick(&q, false);", say "{cells[0]} {cells[1]} {cells[2]} {r->n}"], ["0 42 -1 50"]) ]

/-! ## enum、ネストした型、ジェネリック構造体 -/

def hueDecls : List String := ["enum Hue { Red = 3, Green = 70000, Blue }", "impl Hue { int code(int k) { return self as int + k; } bool same_as(Hue o) { return self == o; } Hue turn() { return match (self) { Hue::Red => Hue::Green, Hue::Green => Hue::Blue, Hue::Blue => Hue::Red, }; } Hue me() { return self; } static Hue pick(int k) { if (k == 0) { return Hue::Red; } return Hue::Blue; } }"]

def boxDecls : List String := ["struct Box<T> { T v; }", "impl<T> Box<T> { static Box<T> new(T v) { return Box<T>{v: v}; } T get() { return self.v; } Box<T> me() { return self; } Box<T> swap_in(T w) { return Box<T>{v: w}; } int tag_of(int k) { return k + 1; } static int count(int k) { return k * 2; } T either(T o, bool mine) { if (mine) { return self.v; } return o; } T again() { return self.get(); } }"]

/-- `Box<T>` のメソッドを、型引数ごとに呼ぶ検査 -/
def boxCase (k : Kind) : ExecCase :=
  let b := s!"Box<{k.ty}>"
  { name := "generic_box_" ++ k.tag, decls := k.uses ++ boxDecls
    body := [s!"{k.ty} x = {k.lit 0};", s!"{k.ty} y = {k.lit 1};", s!"{b} b = {b}::new(x);", s!"{k.ty} p = b.get();", s!"{b} c = b.swap_in(y);", s!"{k.ty} q = c.again();", s!"{k.ty} r = b.either(y, true);",
      s!"{k.ty} s = b.either(y, false);", s!"{b} d = b.swap_in(y).me();", s!"{k.ty} t = d.get();"] ++ (["p", "q", "r", "s", "t"].map fun v => say (k.view v)) ++ [say (hole "b.tag_of(4)" ++ " " ++ hole s!"{b}::count(4)")]
    expect := lines ([0, 1, 0, 1, 1].map k.shown ++ ["5 8"]) }

def boxKinds : List Kind := [tiny, ushort, int, ulong, bool, char, float, double, text, record "li" [long, int], record "l5" [long, long, long, long, int]]

def typeRows : List Row := [
  ("enum_plain", hueDecls, ["Hue h = Hue::Green;", "Hue b = h.turn();", say "{h.code(1)} {b as int} {b.turn().code(0)} {h.same_as(Hue::Green)} {h.same_as(b)} {h.me() as int}", say "{Hue::pick(0).code(5)} {Hue::pick(1).turn() as int}"],
    ["70001 70001 3 true false 70000", "8 3"]),
  ("enum_plain_forms", hueDecls ++ ["struct Paint { tiny a; Hue h; }", "Hue hue_of(int k) { return Hue::pick(k); }"], ["Paint p = Paint{a: 1 as tiny, h: Hue::Blue};", "Hue[2] hs = [Hue::Red, Hue::Green];", "Hue* q = &hs[1];", say "{p.h.code(0)} {hs[1].code(0)} {hue_of(0).code(0)} {(*q).code(2)}"],
    ["70001 70000 3 70002"]),
  ("enum_plain_assign", ["enum Mode { Off, On, Auto }", "impl Mode { int last() { self = Mode::Auto; return self as int; } }"], ["Mode m = Mode::Off;", "int r = m.last();", say "{r} {m as int}"],
    let (v, after) := Method.call .plainEnum (fun (_ : Int) (_ : Unit) => ((2 : Int), (2 : Int))) 0 ()
    [s!"{v} {after.getD (-1)}"]),
  ("enum_payload", ["enum Event { Quit, Key(long), Text(string) }", "impl Event { long size(long k) { return match (self) { Event::Quit => k, Event::Key(n) => n + k, Event::Text(s) => (s.len() as long) * k, }; } static Event key(long n) { return Event::Key(n); } static Event word(string s) { return Event::Text(s); }",
      "    Event next() { return match (self) { Event::Quit => Event::Key(-1 as long), Event::Key(n) => Event::Text(\"k\"), Event::Text(s) => Event::Quit, }; } Event me() { return self; } }"],
    ["Event q = Event::Quit;", "Event k = Event::key(-5000000001);", "Event t = Event::word(\"あいう\");", say "{q.size(7)} {k.size(1)} {t.size(5)}", say "{q.next().size(3)} {k.next().size(3)} {t.next().size(4)} {k.me().size(0)}"],
    ["7 -5000000000 15", "2 3 4 -5000000001"]),
  ("nested_struct", ["struct Outer { struct Mid { struct Inner { long z; tiny t; } int m; } int o; }", "impl Outer::Mid::Inner { static Outer::Mid::Inner make(long z) { return Outer::Mid::Inner{z: z, t: 7 as tiny}; } long sum(int k) { return self.z + (self.t as long) + (k as long); } Outer::Mid::Inner me() { return self; } }",
      "impl Outer::Mid { static int twice(int k) { return k * 2; } int sum(int k) { return self.m * k; } }", "impl Outer { int sum(int k) { return self.o - k; } }"],
    ["Outer::Mid::Inner i = Outer::Mid::Inner::make(-5000000001);", "Outer::Mid m = Outer::Mid{m: 5};", "Outer o = Outer{o: 6};", say "{i.sum(1)} {m.sum(3)} {o.sum(4)} {Outer::Mid::twice(8)}", say "{Outer::Mid::Inner::make(3).me().sum(2)}"],
    ["-4999999993 15 2 16", "12"]),
  ("nested_enum", ["struct Motor { enum Mode { FAST, SLOW } int k; }", "impl Motor::Mode { bool fast() { return self == Motor::Mode::FAST; } static Motor::Mode pick(bool f) { if (f) { return Motor::Mode::FAST; } return Motor::Mode::SLOW; } }"],
    ["Motor::Mode m = Motor::Mode::pick(false);", say "{m.fast()} {Motor::Mode::pick(true).fast()}"], ["false true"]),
  ("enum_interface_impl", ["interface Named_kind { string label(); int plus(int k); }", "enum Grade { Low = 5, High = 70000 }", "impl Grade for Named_kind { string label() { return \"g{self as int}\"; } int plus(int k) { return self as int + k; } }",
      "enum Reply { Empty, Code(long) }", "impl Reply for Named_kind { string label() { return match (self) { Reply::Empty => \"empty\", Reply::Code(n) => \"code{n}\", }; } int plus(int k) { return k + 1; } }"],
    ["Grade g = Grade::High;", "Reply r = Reply::Code(-5000000001 as long);", "Reply e = Reply::Empty;", say "{g.label()} {g.plus(1)} {r.label()} {r.plus(3)} {e.label()}"], ["g70000 70001 code-5000000001 4 empty"]),
  ("nested_interface_impl", ["interface Scaled { long scaled(int k); }", "struct Case { struct Item { long z; int q; } int o; }", "impl Case::Item for Scaled { long scaled(int k) { return self.z * (k as long) + (self.q as long); } }",
      "impl Case for Scaled { long scaled(int k) { return (self.o + k) as long; } }"],
    ["Case::Item i = Case::Item{z: -5000000001, q: 6};", "Case c = Case{o: 10};", say "{i.scaled(3)} {c.scaled(3)}"], [s!"{-5000000001 * 3 + 6} 13"]),
  ("generic_interface_impl", ["interface Holds<T> { T first(); void push(T v); int size(); }", "struct Stack<T> { T a; T b; int n; }",
      "impl<T> Stack<T> for Holds<T> { T first() { return self.a; } void push(T v) { self.b = v; self.n = self.n + 1; } int size() { return self.n; } }"],
    ["Stack<long> v = Stack<long>{a: -5000000001, b: 0, n: 0};", "v.push(9 as long);", say "{v.first()} {v.b} {v.size()}", "Stack<string> s = Stack<string>{a: \"x\", b: \"y\", n: 4};", "s.push(\"zz\");", say "{s.first()} {s.b} {s.size()}"],
    ["-5000000001 9 1", "x zz 5"]),
  ("generic_nested", boxDecls, ["Box<int> b = Box<int>::new(7);", "Box<Box<int>> bb = Box<Box<int>>::new(b);", "Box<Box<Box<int>>> bbb = Box<Box<Box<int>>>::new(bb);", say "{bb.get().get()} {bb.me().get().swap_in(-8).get()} {bbb.get().get().get()}", "Box<Box<string>> bs = Box<Box<string>>::new(Box<string>::new(\"deep\"));", say "{bs.get().get()}"],
    ["7 -8 7", "deep"]),
  ("generic_pair", ["struct Two<A, B> { A a; B b; }", "impl<A, B> Two<A, B> { static Two<A, B> of(A a, B b) { return Two<A, B>{a: a, b: b}; } A fst() { return self.a; } B snd() { return self.b; } Two<B, A> flip() { return Two<B, A>{a: self.b, b: self.a}; } }"],
    ["Two<int, string> p = Two<int, string>::of(-3, \"x\");", "Two<string, int> q = p.flip();", say "{p.fst()} {p.snd()} {q.fst()} {q.snd()}", "tiny t = -5;", "long l = -5000000001;", "Two<tiny, long> r = Two<tiny, long>::of(t, l);", "Two<long, tiny> s = r.flip();", say "{r.fst()} {r.snd()} {s.fst()} {s.snd()}"],
    ["-3 x x -3", "-5 -5000000001 -5000000001 -5"]) ]

/-! ## デフォルト引数 -/

/-- `code(a, b, c)` の値と、`b` と `c` を省ける呼び出しの期待値（省いた引数は `-20` と `3` になる） -/
def filled (self : Int) (args : List Int) : String :=
  match Method.fill [none, some (-20), some 3] args with
  | some [a, b, c] => toString (self * 1000000 + a * 10000 + b * 100 + c)
  | _ => "決まらない"

def codeBody (self : String) : String := s!"\{ return {self} * 1000000 + a * 10000 + b * 100 + c; }"

/-- 省ける引数の検査（`calls` は、呼び出しの式と、`self` の値と、書いた実引数） -/
def fillCase (name : String) (decls setup : List String) (calls : List (String × Int × List Int)) : ExecCase :=
  { name := "default_" ++ name, decls, body := setup ++ [say (" ".intercalate (calls.map fun (c, _, as) => hole s!"{c}({", ".intercalate (as.map toString)})"))]
    expect := lines [" ".intercalate (calls.map fun (_, s, as) => filled s as)] }

def defaultCases : List ExecCase := [
  fillCase "method" ["struct Def { int n; }", "impl Def { int code(int a, int b = -20, int c = 3) " ++ codeBody "self.n" ++ " }"] ["Def d = Def{n: 9};"] [("d.code", 9, [1]), ("d.code", 9, [1, 5]), ("d.code", 9, [1, 5, 7])],
  fillCase "primitive" ["impl int { int def_code(int a, int b = -20, int c = 3) " ++ codeBody "self" ++ " }"] ["int d = -9;"] [("d.def_code", -9, [1]), ("d.def_code", -9, [1, 5]), ("d.def_code", -9, [1, 5, 7])],
  Row.case ("default_values", ["int def_global = 40;", "int def_next() { return def_global + 2; }", "struct Dval { int n; }",
      "impl Dval { string all(string s = \"あ\", long l = -5000000001, bool b = true, double d = 2.5, int g = def_global, int f = def_next()) { return \"{s} {l} {b} {d * 2.0 == 5.0} {g} {f} {self.n}\"; } }"],
    ["Dval d = Dval{n: 6};", "string a = d.all();", say "{a}", "def_global = 50;", "string b = d.all(\"z\", 1);", say "{b}"], ["あ -5000000001 true true 40 42 6", "z 1 true true 50 52 6"]) ]

/--
デフォルト引数の値に `self` を書く検査。

- デフォルト引数の値は、仮引数を束縛する前に、呼び出した側で評価されるので、ほかの仮引数を参照できない
- `self` も参照できないと読めるが、`self` を名指しした文は無いので、拒否するか、受理するなら、レシーバの値になることを確かめる
- 呼び出した側にも `self` があるとき（別の構造体、同じ構造体の別のオブジェクト、同じオブジェクト）に、取り違えないことを含む
- 今の `cm` は、`self` の無い関数から呼ぶと、決まらない値を使うので、値の違う2つのレシーバで呼び、偶然に一致しないようにする
-/
def selfDefaultCases : List ExecCase :=
  let take := fun value => s!"int take(int v, int w = {value}) \{ return v * 100000 + w; }"
  let holder := ["struct Holder { int k; }", "impl Holder { " ++ take "self.k" ++ " int inside() { return self.take(3); } int other(Holder o) { return o.take(1); } }"]
  let user := ["struct User { int k; }", "impl User { int run(Holder t) { return t.take(1); } }"]
  let shown := ["int a = m.take(1);", "int b = n.take(2);", say "{a} {b}"]
  let made := ["Holder m = Holder{k: 70007};", "Holder n = Holder{k: 80009};"]
  [ .undecided "default_self_main" holder (made ++ shown) [.exact "170007 280009"],
    .undecided "default_self_caller" (holder ++ user) (made ++ ["User r = User{k: 90001};", "int a = r.run(m);", "int b = r.run(n);", say "{a} {b}"]) [.exact "170007 180009"],
    .undecided "default_self_other" holder (made ++ ["int a = n.other(m);", "int b = m.other(n);", say "{a} {b}"]) [.exact "170007 180009"],
    .undecided "default_self_inside" holder (made ++ ["int a = m.inside();", "int b = n.take(2, 5);", say "{a} {b}"]) [.exact "370007 200005"],
    .undecided "default_self_interface" ["interface Takes { int take(int v, int w); }", "struct Taker { int k; }", "impl Taker for Takes { " ++ take "self.k" ++ " }"] (["Taker m = Taker{k: 70007};", "Taker n = Taker{k: 80009};"] ++ shown) [.exact "170007 280009"],
    .undecided "default_self_primitive" ["impl int { " ++ take "self" ++ " }"] (["int m = 70007;", "int n = 80009;"] ++ shown) [.exact "170007 280009"],
    .undecided "default_self_enum" ["enum Tone { Low = 70007, High = 80009 }", "impl Tone { " ++ take "self as int" ++ " }"] (["Tone m = Tone::Low;", "Tone n = Tone::High;"] ++ shown) [.exact "170007 280009"] ]

/-- 静的メソッドとジェネリック構造体のメソッドの検査（`full` なら全ての実引数を書き、そうでなければ省く） -/
def staticDefaultCases (full : Bool) : List ExecCase :=
  let (suffix, tag, calls) : String × String × List (List Int) := if full then ("_full", "f", [[1, 5, 7], [-2, -3, 4]]) else ("", "o", [[1], [1, 5]])
  let body := "int code(int a, int b = -20, int c = 3) " ++ codeBody "7" ++ " }"
  [ fillCase ("static" ++ suffix) [s!"struct Dst_{tag} \{ int n; }", s!"impl Dst_{tag} \{ static " ++ body] [] (calls.map (s!"Dst_{tag}::code", 7, ·)),
    fillCase ("generic_static" ++ suffix) [s!"struct Dgs_{tag}<T> \{ T n; }", s!"impl<T> Dgs_{tag}<T> \{ static " ++ body] [] (calls.map (s!"Dgs_{tag}<int>::code", 7, ·)),
    fillCase ("generic_method" ++ suffix) [s!"struct Dgm_{tag}<T> \{ T n; }", s!"impl<T> Dgm_{tag}<T> \{ " ++ body] [s!"Dgm_{tag}<int> d = Dgm_{tag}<int>\{n: 1};"] (calls.map ("d.code", 7, ·)) ]

/-! ## 同じ形の関数 -/

/-- 本体が同じ形で、64ビットの整数とポインタだけが違う2つの関数が、どちらも16バイトを超える構造体を返す検査 -/
def mergedRows : List Row := [
  ("merged_generic", ["struct Node<T> { T v; int depth; long stamp; }", "<T> Node<T> build_node(T v, int depth, long stamp) {\n    if (depth > 0) { return build_node(v, depth - 1, stamp * 3); }\n    return Node<T>{v: v, depth: depth, stamp: stamp};\n}"],
    ["long n = 5000000001;", "Node<long> a = build_node(n, 5, 2);", "Node<string> b = build_node(\"abc\", 4, 4);", say "{a.v} {a.depth} {a.stamp}", say "{b.v} {b.depth} {b.stamp}"], [s!"5000000001 0 {2 * 3 ^ 5}", s!"abc 0 {4 * 3 ^ 4}"]),
  ("merged_static", ["struct Num_part { long v; int k; }", "struct Text_part { string v; int k; }", "struct Num_host { int a; Num_part v; long z; }", "struct Text_host { int a; Text_part v; long z; }",
      "impl Num_host { static Num_host make(int before, Num_part x, long after) { if (before > 9999) { return Num_host::make(before - 10000, x, after); } return Num_host{a: before, v: x, z: after}; } }",
      "impl Text_host { static Text_host make(int before, Text_part x, long after) { if (before > 9999) { return Text_host::make(before - 10000, x, after); } return Text_host{a: before, v: x, z: after}; } }"],
    ["Num_part n = Num_part{v: 5000000001, k: 7};", "Text_part t = Text_part{v: \"abc\", k: 8};", "Num_host a = Num_host::make(1, n, 2);", "Text_host b = Text_host::make(3, t, 4);",
      say "{a.a} {a.v.v} {a.v.k} {a.z}", say "{b.a} {b.v.v} {b.v.k} {b.z}"], ["1 5000000001 7 2", "3 abc 8 4"]) ]

/-! ## 今の `cm` で誤る形 -/

def oddRows : List Row := [
  ("name_struct", ["struct point { int x; }", "impl point { static int seven() { return 7; } int get() { return self.x; } }"], ["point p = point{x: 5};", say "{p.get()}", "int s = point::seven();", say "{s}"], ["5", "7"]),
  ("name_enum", ["enum color { Dark, Light }", "impl color { static int seven() { return 7; } int get() { return self as int; } }"], ["color c = color::Light;", say "{c.get()}", "int s = color::seven();", say "{s}"], ["1", "7"]),
  ("enum_unit_receiver", ["enum Opt { Some(int), None }", "impl Opt { bool empty() { return match (self) { Opt::Some(n) => false, Opt::None => true, }; } }"], [say "{Opt::None.empty()}"], ["true"]),
  ("enum_built_receiver", ["enum Opt { Some(int), None }", "impl Opt { bool empty() { return match (self) { Opt::Some(n) => false, Opt::None => true, }; } }"], [say "{Opt::Some(3).empty()}"], ["false"]),
  ("call_self_constrained", ["interface Score { int score(); }", "struct Player { int level; int bonus; }", "impl Player for Score { int score() { return self.level * 10 + self.bonus; } }", "<T: Score> int doubled_score(T v) { return v.score() * 2; }",
      "impl Player { int doubled() { return doubled_score(self); } }"], ["Player p = Player{level: 7, bonus: 5};", say "{p.doubled()}"], [toString ((7 * 10 + 5) * 2 : Int)]),
  ("call_self_same", ["struct Twin { int x; int y; }", "<T> bool same_twin(T a, T b) { return a == b; }", "impl Twin { bool matches(Twin o) { return same_twin(self, o); } }"],
    ["Twin a = Twin{x: 7, y: 5};", "Twin b = Twin{x: 7, y: 5};", "Twin c = Twin{x: 7, y: 6};", say "{a.matches(b)} {a.matches(c)}"], ["true false"]),
  ("generic_slice_argument", boxDecls, ["int[] xs = [1, 2, 3];", "Box<int[]> b = Box<int[]>::new(xs);", "int[] got = b.get();", say "{got.len()} {got[2]}"], ["3 3"]) ]

/-! ## 文書の例 -/

/-- `docs/tutorials/ja/types/structs.md` の `translate` と `print` -/
def exampleRows : List Row :=
  let translate : Method.Method (Int × Int) (Int × Int) (List String) := fun (x, y) (dx, dy) => ([], (x + dx, y + dy))
  let print : Method.Method (Int × Int) (Int × Int) (List String) := Method.reads fun (x, y) _ => [s!"Point({x}, {y})"]
  let ran := ((Method.run .record (10, 20) [(print, (0, 0)), (translate, (5, 5)), (print, (0, 0))]).map (·.1.flatten)).getD []
  [ ("example_point", ["struct Point { int x; int y; }", "impl Point { self(int x, int y) { self.x = x; self.y = y; } void translate(int dx, int dy) { self.x += dx; self.y += dy; } void print() { println(\"Point({self.x}, {self.y})\"); } }"],
      ["Point p(10, 20);", "p.print();", "p.translate(5, 5);", "p.print();"], ran),
    ("example_value", ["struct Value { long number; string text; }", "impl Value { self() { self.number = 0; self.text = \"\"; } overload self(long n) { self.number = n; self.text = \"\"; } static Value from_text(string s) { return Value{number: 0, text: s}; } }"],
      ["Value a(5);", "Value b = Value::from_text(\"hello\");", say "{a.number} {b.text}"], ["5 hello"]),
    ("example_counter", ["struct Counter { int value; }", "impl Counter { void increment() { self.value++; } }"], ["Counter c;", "c.value = 0;", "c.increment();", say "{c.value}"], ["1"]),
    ("example_draw", ["interface Drawable { void draw(); }", "interface Printable { void print(); }", "struct Circle { int radius; }", "struct Square { int side; }", "impl Circle for Drawable { void draw() { println(\"Drawing a circle with radius {self.radius}\"); } }",
        "impl Square for Drawable { void draw() { println(\"Drawing a square with side {self.side}\"); } }", "impl Circle for Printable { void print() { println(\"Circle(radius={self.radius})\"); } }"],
      ["Circle c;", "c.radius = 10;", "c.draw();", "Square s;", "s.side = 5;", "s.draw();", "c.print();"], ["Drawing a circle with radius 10", "Drawing a square with side 5", "Circle(radius=10)"]),
    ("example_calculator", ["interface Calculator { int calculate(int x); }", "struct MyCalc { int base; }", "impl MyCalc for Calculator { private int helper(int n) { return n * 2; } int calculate(int x) { return self.helper(x) + self.base; } }"],
      ["MyCalc c;", "c.base = 10;", "int result = c.calculate(5);", say "{result}"], ["20"]),
    ("example_enum", ["enum Color { Red, Green, Blue }", "impl Color { string name() { return match (self) { Color::Red => \"red\", Color::Green => \"green\", Color::Blue => \"blue\", }; } bool is_warm() { return self == Color::Red; } }",
        "enum Figure { Circle(int), Square(int) }", "impl Figure { int area10() { return match (self) { Figure::Circle(r) => r * r * 3, Figure::Square(s) => s * s, }; } }"],
      ["Color c = Color::Green;", say "{c.name()} {c.is_warm()}", "Figure s = Figure::Square(4);", say "{s.area10()}"], ["green false", "16"]),
    ("example_wrap_twice", ["struct Wrap<T> { T v; }", "impl<T> Wrap<T> { static Wrap<T> new(T v) { return Wrap<T>{v: v}; } }", "<T> Wrap<Wrap<T>> wrap_twice(T x) {\n    Wrap<T> inner = Wrap<T>::new(x);\n    return Wrap<Wrap<T>>::new(inner);\n}"],
      ["Wrap<Wrap<int>> made = Wrap<Wrap<int>>::new(Wrap<int>{v: 7});", "Wrap<Wrap<int>> bi = wrap_twice(42);", "Wrap<Wrap<string>> bs = wrap_twice(\"deep\");", say "{made.v.v} {bi.v.v} {bs.v.v}"], ["7 42 deep"]),
    ("example_chain", ["struct Pos { int x; int y; }", "impl Pos { Pos moved(int dx, int dy) { return Pos { x: self.x + dx, y: self.y + dy }; } }", "struct Builder { int count; int total; }",
        "impl Builder { self() { self.count = 0; self.total = 0; } Builder add(int n) { self.count = self.count + 1; self.total = self.total + n; return self; } }"],
      ["Pos p = Pos { x: 1, y: 2 };", "const int x = p.moved(5, 5).moved(10, 10).x;", say "{x}", "Builder b = Builder();", "const Builder done = b.add(10).add(20);", say "{done.count} {done.total}"], ["16", "2 30"]) ]

/-! ## コンパイルエラー -/

/-- 診断の文面を定めた文書が無い拒否で、照合する文字列（エラーの見出しと、ソースの位置を示す行の目印） -/
def located : List String := ["error: ", " --> "]

/-- 拒否される形（名前、宣言、本体、照合する診断） -/
def rejects : List (String × List String × List String × List String) :=
  let base := "struct Calc { int base; }"
  let hidden := "impl Calc { private int helper(int n) { return n * 2; } }"
  [ ("private_main", [base, hidden], ["Calc c = Calc{base: 1};", say "{c.helper(5)}"], located),
    ("private_interface_impl", [base, "interface Calculator { int calculate(int x); }", "impl Calc for Calculator { private int helper(int n) { return n * 2; } int calculate(int x) { return self.helper(x) + self.base; } }"], ["Calc c = Calc{base: 1};", say "{c.helper(5)}"], located),
    ("private_other_impl", [base, hidden, "struct Other { Calc c; }", "impl Other { int reach() { return self.c.helper(3); } }"], ["Other o = Other{c: Calc{base: 1}};", say "{o.reach()}"], located),
    ("private_primitive", ["impl int { private int helper(int n) { return n * self; } int open_it() { return self.helper(2); } }"], ["int m = 3;", say "{m.helper(5)}"], located),
    ("overload_method", [base, "impl Calc { int known(int a) { return a; } overload int known(int a, int b) { return a + b; } }"], ["Calc c = Calc{base: 1};", say "{c.known(1)}"], ["syntax error: ", "'overload'"]),
    ("duplicate_method", [base, "impl Calc { int twin(int a) { return a; } int twin(int a) { return a + 1; } }"], ["Calc c = Calc{base: 1};", say "{c.twin(1)}"], ["Duplicate method: "]),
    ("duplicate_across_impls", [base, "interface Twins { int twin(int a); }", "impl Calc { int twin(int a) { return a; } }", "impl Calc for Twins { int twin(int a) { return a + 1; } }"], ["Calc c = Calc{base: 1};", say "{c.twin(1)}"], ["Duplicate method: "]),
    ("default_references_parameter", [base, "impl Calc { int known(int a, int b = a) { return a + b; } }"], ["Calc c = Calc{base: 1};", say "{c.known(1)}"], located),
    ("missing_method", ["interface Foo { void bar(int x); int baz(); }", "struct Sf { int n; }", "impl Sf for Foo { void bar(int x) { } }"], ["Sf s = Sf{n: 1};", "s.bar(1);"], ["Type 'Sf' does not implement method 'baz' required by interface 'Foo'"]),
    ("signature", ["interface Foo { void bar(int x); }", "struct Sf { int n; }", "impl Sf for Foo { void bar(string s) { } }"], ["Sf s = Sf{n: 1};", "s.bar(\"a\");"], ["expected 'void bar(int)', found 'void bar(string)'"]),
    ("anonymous_argument", ["struct Pt { int x; int y; }", "struct Acc { int n; }", "impl Acc { int sum(Pt p) { return p.x + p.y; } }"], ["Acc acc = Acc{n: 1};", say "{acc.sum({x: 1, y: 2})}"], ["Cannot infer the struct type of an anonymous struct literal"]) ]

/-- 今の `cm` が、診断なしに受理する形（`private` のメソッドの呼び出し、宣言していない名前を書いたデフォルト引数の値、静的メソッドの本体の `self`） -/
def leakyRejects : List (String × List String × List String × List String) := [
  ("private_static", ["struct Calc { int base; }", "impl Calc { private static int helper(int n) { return n * 3; } }"], [say "{Calc::helper(2)}"], located),
  ("private_generic", ["struct Gbox<T> { T v; }", "impl<T> Gbox<T> { private T helper() { return self.v; } }"], ["Gbox<int> b = Gbox<int>{v: 4};", say "{b.helper()}"], located),
  ("default_undeclared", ["struct Calc { int base; }", "impl Calc { int known(int a, int b = nothing) { return a + b; } }"], ["Calc c = Calc{base: 1};", say "{c.known(1)}"], located),
  ("static_self", ["struct Calc { int base; }", "impl Calc { static int spill(int n) { return n * 100000 + self.base; } }"], [say "{Calc::spill(1)}"], located) ]

def rejectCase (r : String × List String × List String × List String) : ExecCase :=
  { name := "reject_" ++ r.1, decls := r.2.1, body := r.2.2.1, expect := [], ending := .reject r.2.2.2 }

/-- 今の `cm` で、誤った値を出力するが、最後まで動く検査（まとめて1つのプログラムにする） -/
def misreadBatches : List (String × List ExecCase) := [("primitive-misread", misreadCases), ("primitive-generic", genericSelfCases), ("primitive-print", printCases)]

/-- 今の `cm` で、コンパイルできないか、異常終了するか、呼び出しが実行されない検査（検査ごとに、別のプログラムにする） -/
def brokenCases : List ExecCase :=
  [constantCase (num "short"), assignCase, printFloat .float, printFloat .double] ++ indexRows.map primRow ++ [primRow staticRow] ++ staticDefaultCases false ++ (oddRows ++ mergedRows).map Row.case ++ leakyRejects.map rejectCase

end CmVerify.Items.Cm.Call03
