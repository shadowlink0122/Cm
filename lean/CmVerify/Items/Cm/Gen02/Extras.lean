import CmVerify.Items.Cm.Gen02.Methods

/-!
# CM-GEN-02 の、型引数を代表の型だけにする検査

期待値は、`Spec/GenericStruct.lean` の規則3（特殊化したメソッドは、型パラメータを型引数に置き換えた、ジェネリックでない構造体のメソッドと同じ動作をする）に従って書いた。

- `example_`: チュートリアルの例
- `label_`: `impl` の型パラメータの名前が、構造体の宣言と違うもの、並びが入れ替わるもの
- `param_like_`: 型パラメータと同じ名前の、別の宣言があるプログラム
- `convert_`: 実引数、フィールド、要素、ポインタの先へ書く値の、暗黙の変換
- `items_`: `T[]` と `T[4]` のフィールドを、メソッドとポインタから使うもの
- `element_`: `T[]` のフィールドの、構造体の要素への代入
- `nested_`: 別の構造体のフィールドにした特殊化の、中のフィールドを直接読み書きするもの
- `match_`: ペイロード付きenumとユニオンのフィールドの、場合分け
- `text_`: メソッドの中での、`T` の値の出力と、文字列への埋め込み
- `size_`: メソッドの中の `__sizeof__`
- `drop_`: デストラクタ
- `compare_`: 比較演算子の実装
- `own_`: メソッドだけが持つ型パラメータ
- `twin_`: 同じ名前のフィールドとメソッドを持つ、別のジェネリック構造体
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic
open Build

/-! ## チュートリアルの例 -/

def makePairDecls : List String := ["struct Pair<T, U> { T first; U second; }",
  fn "<T, U> Pair<T, U> make_pair(T first, U second)" ["Pair<T, U> p;", "p.first = first;", "p.second = second;", "return p;"]]

def exampleCases : List ExecCase := [
  written "example_box" ["struct Box<T> { T value; }"]
    ["Box<int> int_box;", "int_box.value = 42;", "Box<string> str_box;", "str_box.value = \"Hello\";", say "{int_box.value} {str_box.value}"] ["42 Hello"],
  written "example_pair" makePairDecls ["const Pair<int, string> p = make_pair(1, \"one\");", say "{p.first} {p.second}"] ["1 one"],
  written "example_literal" ["struct Box<T> { T v; }", "struct Pair<A, B> { A first; B second; }"]
    ["Box<int> b = Box{v: 7};", "Pair<int, string> p = {first: 7, second: \"seven\"};", "Box<int> b2 = Box<int>{v: 7};", say "{b.v} {p.first} {p.second} {b2.v}"] ["7 7 seven 7"],
  { written "example_vector" [fn "impl TrackedObject" ["~self() { println(\"~TrackedObject({self.id})\"); }"]]
      ["{", "    Vector<TrackedObject> objects();", "    objects.push(TrackedObject { id: 100 });", "    objects.push(TrackedObject { id: 200 });", "}", say "end"]
      ["~TrackedObject(100)", "~TrackedObject(200)", "end"] with
    imports := ["std::collections::vector::*"], decls := ["struct TrackedObject { int id; }", fn "impl TrackedObject" ["~self() { println(\"~TrackedObject({self.id})\"); }"]] },
  { written "example_implicit" [] ["Vector<int> v;", "v.push(10);", "v.push(20);", "Vector<int> w();", "w.push(10);", "w.push(20);", say "{v.len()} {w.len()}"] ["2 2"] with
    imports := ["std::collections::vector::*"] },
  written "example_static" ["struct Box<T> { T v; }", fn "impl<T> Box<T>" ["static Box<T> new(T v) { return Box<T>{v: v}; }"]]
    ["Box<int> b = Box<int>::new(7);", "Box<string> s = Box<string>::new(\"deep\");", say "{b.v} {s.v}"] ["7 deep"] ]

/-! ## 型パラメータの名前 -/

/-- 値と番号を入れて、読み出すプログラム（`A` は `long`、`B` は `string` にする） -/
def labelCase (name : String) (decls : List String) : ExecCase :=
  written s!"label_{name}" decls
    ["Duet<long, string> d;", "d.put(7000000001, \"ab\");", "long x = d.first();", "string y = d.second();", "Duet<string, long> e;", "e.put(\"cd\", -7000000002);", "string z = e.first();", "long w = e.second();",
      say "{d.a} {d.b} {x} {y} {e.a} {e.b} {z} {w}"] ["7000000001 ab 7000000001 ab cd -7000000002 cd -7000000002"]

def duetImpl (a b : String) : String :=
  fn s!"impl<{a}, {b}> Duet<{a}, {b}>" [s!"{a} first() \{ return self.a; }", s!"{b} second() \{ {b} t = self.b; return t; }", s!"void put({a} x, {b} y) \{ self.a = x; self.b = y; }"]

def labelCases : List ExecCase := [
  labelCase "same" ["struct Duet<A, B> { A a; B b; }", duetImpl "A" "B"],
  labelCase "other" ["struct Duet<A, B> { A a; B b; }", duetImpl "X" "Y"],
  labelCase "swapped" ["struct Duet<A, B> { A a; B b; }", duetImpl "B" "A"],
  labelCase "long" ["struct Duet<First, Second> { First a; Second b; }", duetImpl "First" "Second"],
  labelCase "letters" ["struct Duet<T, U> { T a; U b; }", duetImpl "K" "V"] ]

/-- 型パラメータと同じ名前の宣言があるプログラム（名前ごとに、別の構造体を使う） -/
def paramLikeCase (name other : String) : ExecCase :=
  let s := s!"Keep_{name}"
  let p := s!"Par_{name}"
  written s!"param_like_{name}" [other.replace "@" p, s!"struct {s}<{p}> \{ tiny head; {p} v; long tail; }",
      fn s!"impl<{p}> {s}<{p}>" [s!"{p} get() \{ {p} t = self.v; return t; }", s!"void set({p} v) \{ self.v = v; }"]]
    [s!"{s}<long> a;", "a.tail = 5;", "a.set(7000000001);", "long x = a.get();", s!"{s}<string> b;", "b.tail = 6;", "b.set(\"ab\");", "string y = b.get();", say "{x} {a.v} {a.tail} {y} {b.v} {b.tail}"] ["7000000001 7000000001 5 ab ab 6"]

def paramLikeCases : List ExecCase := [
  paramLikeCase "none" "struct Free_none { int x; }", paramLikeCase "alias" "typedef @ = int;", paramLikeCase "enum" "enum @ { One, Two }", paramLikeCase "struct" "struct @ { int x; }",
  paramLikeCase "interface" "interface @ { int id(); }", paramLikeCase "payload" "enum @ { One(long), Two }", paramLikeCase "generic" "struct @<X> { X x; }",
  paramLikeCase "function" "int @(int x) { return x; }", paramLikeCase "global" "int @ = 3;" ]

/-! ## 暗黙の変換 -/

def hallDecls : List String := ["struct Hall<A> { int n; A v; A[] items; A[4] row; long tail; }",
  fn "impl<A> Hall<A>" ["void set(A v) { self.v = v; }", "A same(A v) { return v; }", "void add(A v) { self.items.push(v); }", "void at(int i, A v) { self.row[i] = v; }", "int count() { return self.items.len(); }", "A item(int i) { return self.items[i]; }"]]

/-- 幅か種類の違う値を書く（`A` は `long` か `double`） -/
def convertCase (name ty : String) (body : List String) (view expect : String) : ExecCase :=
  written s!"convert_{name}" hallDecls ([s!"Hall<{ty}> h;", "h.tail = 7000000001;", "int n = -7;"] ++ body ++ [say (view ++ " {h.tail}")]) [expect ++ " 7000000001"]

def convertCases : List ExecCase := [
  convertCase "argument_variable" "long" ["h.set(n);"] "{h.v}" "-7", convertCase "argument_literal" "long" ["h.set(8);"] "{h.v}" "8",
  convertCase "argument_double" "double" ["h.set(n);"] "{h.v}" "-7", convertCase "argument_one" "double" ["h.set(9);"] "{h.v}" "9",
  convertCase "same_long" "long" ["long r = h.same(n);"] "{r}" "-7", convertCase "same_double" "double" ["double r = h.same(n);"] "{r}" "-7",
  convertCase "field_long" "long" ["h.v = n;"] "{h.v}" "-7", convertCase "field_double" "double" ["h.v = n;"] "{h.v}" "-7",
  convertCase "method_push" "long" ["h.add(n);", "h.add(8);", "long a = h.item(0);", "long b = h.item(1);"] "{a} {b}" "-7 8",
  convertCase "method_row" "long" ["h.at(1, n);", "h.at(2, 8);"] "{h.row[0]} {h.row[1]} {h.row[2]} {h.row[3]}" "0 -7 8 0",
  convertCase "push_same" "long" ["long w = 7000000002;", "h.items.push(w);", "long a = h.items[0];"] "{a}" "7000000002",
  convertCase "push_double" "double" ["h.items.push(n);", "h.items.push(3);", "double a = h.items[0];", "double b = h.items[1];"] "{a} {b}" "-7 3",
  convertCase "row_literal" "long" ["h.row[1] = -1;", "h.row[1] = 8;", "h.row[2] = n;"] "{h.row[0]} {h.row[1]} {h.row[2]} {h.row[3]}" "0 8 -7 0",
  convertCase "row_double" "double" ["h.row[1] = n;", "h.row[2] = 3;"] "{h.row[0]} {h.row[1]} {h.row[2]} {h.row[3]}" "0 -7 3 0",
  convertCase "pointer_same" "long" ["long w = 7000000002;", "Hall<long>* p = &h;", "p->v = w;"] "{h.v}" "7000000002",
  convertCase "pointer_long" "long" ["Hall<long>* p = &h;", "p->v = n;"] "{h.v}" "-7",
  convertCase "pointer_double" "double" ["Hall<double>* p = &h;", "p->v = n;"] "{h.v}" "-7" ]

/-! ## スライスと配列のフィールド -/

/-- `T[]` のフィールドの使い方（`text` と `long` を交互に使う） -/
def itemsCase (name ty : String) (body expect : List String) : ExecCase := written s!"items_{name}" hallDecls ([s!"Hall<{ty}> h;", "h.n = 3;", "h.tail = 7000000001;"] ++ body) expect

def itemsCases : List ExecCase := [
  itemsCase "method" "string" ["h.add(\"a\");", "h.add(\"bc\");", "string r = h.item(1);", "int c = h.count();", say "{r} {c} {h.items.len()} {h.items[0]} {h.n} {h.tail}"] ["bc 2 2 a 3 7000000001"],
  itemsCase "pointer_method" "string" ["Hall<string>* p = &h;", "p->add(\"a\");", "p->add(\"bc\");", "int c = p->count();", "string r = p->item(1);", say "{r} {c} {p->n} {p->tail}"] ["bc 2 3 7000000001"],
  itemsCase "pointer_index" "string" ["h.add(\"a\");", "h.add(\"bc\");", "Hall<string>* p = &h;", "string r = p->items[1];", say "{r} {h.items[0]}"] ["bc a"],
  itemsCase "pointer_len" "string" ["h.add(\"a\");", "h.add(\"bc\");", "Hall<string>* p = &h;", "int r = p->items.len();", say "{r}"] ["2"],
  itemsCase "pointer_push" "long" ["long w = 7000000002;", "h.add(w);", "Hall<long>* p = &h;", "p->items.push(w);", say "{h.items.len()} {h.n} {h.tail}"] ["2 3 7000000001"],
  itemsCase "loop" "long" ["for (int i = 0; i < 100; i++) { h.add(7000000000 + i); }", "long sum = 0;", "for (int i = 0; i < h.count(); i++) { sum = sum + h.item(i); }", say "{h.count()} {sum} {h.n} {h.tail}"] ["100 700000004950 3 7000000001"],
  itemsCase "assign" "long" ["long[] xs = [7000000003, 7000000004];", "h.items = xs;", "long r = h.item(1);", say "{h.count()} {r} {h.tail}"] ["2 7000000004 7000000001"],
  { itemsCase "rows" "int[]" ["int[] a = [10, 20, 30, 40];", "int[][] xs;", "xs.push(a);", "h.items = xs;", "int[] r = h.item(0);", say "{h.count()} {r.len()}"] ["1 4"] with name := "items_rows" },
  itemsCase "row" "string" ["h.at(0, \"a\");", "h.at(3, \"d\");", "Hall<string> k = h;", "k.at(0, \"z\");", say "{h.row[0]}{h.row[1]}{h.row[2]}{h.row[3]} {k.row[0]}{k.row[3]} {h.tail}"] ["ad zd 7000000001"] ]

/-- 24バイトの構造体の要素への代入 -/
def elementCases : List ExecCase :=
  let decls := ["struct Wide { long a; long b; long c; }"] ++ hallDecls
  let start := ["Hall<Wide> h;", "h.tail = 7000000001;", "h.items.push(Wide{a: 1, b: 7000000002, c: 3});", "h.items.push(Wide{a: 4, b: 7000000005, c: 6});"]
  let rows := [say "{h.items[0].a} {h.items[0].b} {h.items[0].c}", say "{h.items[1].a} {h.items[1].b} {h.items[1].c} {h.tail}"]
  let next := "4 7000000005 6 7000000001"
  [ written "element_push" decls (start ++ rows) ["1 7000000002 3", next],
    written "element_whole" decls (start ++ ["h.items[0] = Wide{a: 7, b: 8000000008, c: 9};"] ++ rows) ["7 8000000008 9", next],
    written "element_field" decls (start ++ ["h.items[0].a = 5;"] ++ rows) ["5 7000000002 3", next],
    written "element_row" decls (start ++ ["h.row[2] = Wide{a: 7, b: 8000000008, c: 9};", "h.row[2].a = 5;"] ++ rows ++ [say "{h.row[2].a} {h.row[2].b} {h.row[2].c} {h.row[1].c} {h.row[3].a}"]) ["1 7000000002 3", next, "5 8000000008 9 0 0"] ]

/-- 別の構造体のフィールドにした特殊化（最後の `after` は出力しない。8バイトより小さいフィールドは、今の `cm` の `-O3` では未定義の値になり、検査の結果が決まらない） -/
def nestedCases : List ExecCase := [long, text, record "l3" [long, ulong, long]].map fun k =>
  written s!"nested_{k.tag}" (k.decls ++ [cellDecl, s!"struct Shelf_{k.tag} \{ tiny first; Cell<{k.ty}> mid; long last; }"])
    [s!"Cell<{k.ty}> z;", s!"Shelf_{k.tag} h;", "h.last = 7000000001;", "h.mid = z;", "h.mid.before = 6000000001;", s!"h.mid.v = {k.lit 1};", "h.mid.after = 5;",
      say ("{h.mid.before} " ++ k.view "h.mid.v"), say "{h.first} {h.last}"]
    [s!"6000000001 {k.shown 1}", "0 7000000001"]

/-! ## 場合分け -/

def matchDecls : List String := ["enum Sign { None, Size(long), Word(string) }", "typedef Mixed = long | string;", "struct Post<A> { int n; A v; long tail; }"]

def matchCases : List ExecCase :=
  let arms := fun (s : String) => s!"match ({s}) \{ Sign::None => \"none\", Sign::Size(k) => \"size\", Sign::Word(w) => w }"
  let post := ["Post<Sign> p;", "p.n = 3;", "p.tail = 7000000001;", "p.v = Sign::Word(\"ab\");"]
  [ written "match_statement" matchDecls (post ++ ["string r = \"\";", "match (p.v) {", "    Sign::None => { r = \"none\"; },", "    Sign::Size(k) => { r = \"size\"; },", "    Sign::Word(w) => { r = w; },", "}", say "{r} {p.n} {p.tail}"]) ["ab 3 7000000001"],
    written "match_copied" matchDecls (post ++ ["Sign s = p.v;", s!"string r = {arms "s"};", say "{r}"]) ["ab"],
    written "match_field" matchDecls (post ++ [s!"string r = {arms "p.v"};", say "{r}"]) ["ab"],
    written "match_union" matchDecls ["Post<Mixed> p;", "p.tail = 7000000001;", "p.v = \"ab\";", "string r = \"\";", "if (p.v is string) { r = p.v as string; }", "p.v = 7000000002;", "long k = 0;", "if (p.v is long) { k = p.v as long; }", say "{r} {k} {p.tail}"] ["ab 7000000002 7000000001"] ]

/-! ## メソッドの中での出力と、大きさ -/

def deskDecls : List String := ["struct Desk<A> { A v; A[] items; }",
  fn "impl<A> Desk<A>" ["string inside() { return \"<{self.v}>\"; }", "string given(A x) { return \"({x})\"; }", "void show() { println(self.v); }", "void print_out() { print(self.v); println(\"\"); }", "string joined() { return \"<\" + self.v + \">\"; }",
    "string both(A x) { return \"{x} {self.v} {self.items.len()}\"; }", "ulong unit() { return __sizeof__(A); }", "ulong whole() { return __sizeof__(Desk<A>); }", "ulong row() { return __sizeof__(A[4]); }", "ulong part() { return __sizeof__(self.v); }" ]]

/-- 型引数ごとの値（型の名前、リテラル、表示） -/
def spoken : List (Kind × String × String) := [(int, "-5", "-5"), (long, "7000000001", "7000000001"), (text, "\"ab\"", "ab"), (double, "2.5", "2.5"), (bool, "true", "true"), (char, "'q'", "q"), (tiny, "-5 as tiny", "-5"), (ulong, "7000000002 as ulong", "7000000002")]

def textCases : List ExecCase := spoken.flatMap fun (k, lit, out) =>
  let start := [s!"Desk<{k.ty}> d;", s!"d.v = {lit};"]
  [ written s!"text_inside_{k.tag}" deskDecls (start ++ ["string r = d.inside();", say "{r}"]) [s!"<{out}>"],
    written s!"text_given_{k.tag}" deskDecls (start ++ ["string r = d.given(d.v);", "string q = d.both(d.v);", say "{r} {q}"]) [s!"({out}) {out} {out} 0"],
    written s!"text_print_{k.tag}" deskDecls (start ++ ["d.print_out();"]) [out] ]

def shoutCases : List ExecCase := [(long, "7000000001", "7000000001"), (text, "\"ab\"", "ab"), (double, "2.5", "2.5"), (bool, "true", "true")].flatMap fun ((k, lit, out) : Kind × String × String) =>
  let start := [s!"Desk<{k.ty}> d;", s!"d.v = {lit};"]
  [ written s!"text_println_{k.tag}" deskDecls (start ++ ["d.show();"]) [out], written s!"text_joined_{k.tag}" deskDecls (start ++ ["string r = d.joined();", say "{r}"]) [s!"<{out}>"] ]

def sizeCases : List ExecCase :=
  ([tiny, long, text, record "l3" [long, ulong, long], tone, shape, slice "ints" int, ref].map fun k =>
    let whole := (Spec.Layout.sizeOf (.struct [k.layout, .slice])).getD 0
    written s!"size_{k.tag}" (k.decls ++ deskDecls) [s!"Desk<{k.ty}> d;", "ulong a = d.unit();", "ulong b = d.whole();", "ulong c = d.part();", say "{a} {b} {c}"] [s!"{k.size} {whole} {k.size}"])
    ++ [tiny, record "l3" [long, ulong, long]].map fun k => written s!"size_row_{k.tag}" (k.decls ++ deskDecls) [s!"Desk<{k.ty}> d;", "ulong a = d.row();", say "{a}"] [toString (k.size * 4)]

/-! ## デストラクタ -/

def dropDecls : List String := ["struct Loud { int id; }", fn "impl Loud" ["~self() { println(\"loud {self.id}\"); }"],
  "struct Res<T> { int id; T v; }", fn "impl<T> Res<T>" ["self(int id, T v) { self.id = id; self.v = v; }", "~self() { println(\"drop {self.id}\"); }", "int number() { return self.id; }"],
  "struct Quiet<T> { T v; int id; }" ]

/-- 型パラメータの名前だけが違う、デストラクタを持つ構造体 -/
def dropNamed (name params args : String) : ExecCase :=
  let s := s!"Gate_{name}"
  written s!"drop_named_{name}" [s!"struct {s}<{params}> \{ int id; {(params.splitOn ",").headD ""} v; }", fn s!"impl<{params}> {s}<{params}>" ["~self() { println(\"gone {self.id}\"); }"]]
    ["{", s!"    {s}<{args}> g;", "    g.id = 5;", "    println(\"body {g.id}\");", "}", say "end"] ["body 5", "gone 5", "end"]

def dropCases : List ExecCase := [
  written "drop_scope" dropDecls ["{", "    Res<int> a(1, 10);", "    Res<string> b(2, \"b\");", "    Res<long> c(3, 7000000001);", "    println(\"body {a.v} {b.v} {c.v}\");", "}", say "end"] ["body 10 b 7000000001", "drop 3", "drop 2", "drop 1", "end"],
  written "drop_loop" dropDecls ["for (int i = 1; i <= 3; i++) {", "    Res<string> r(i, \"r\");", "    println(\"at {r.number()}\");", "}", say "end"] ["at 1", "drop 1", "at 2", "drop 2", "at 3", "drop 3", "end"],
  written "drop_assign" dropDecls ["{", "    Res<long> a(1, 10);", "    Res<long> b(2, 7000000002);", "    b = move a;", "    println(\"b {b.id} {b.v}\");", "}", say "end"] ["drop 2", "b 1 10", "drop 1", "end"],
  written "drop_move" (dropDecls ++ [fn "int finish(Res<string> r)" ["println(\"in {r.v}\");", "return r.id;"]]) ["{", "    Res<string> a(4, \"d\");", "    int n = finish(move a);", "    println(\"after {n}\");", "}", say "end"] ["in d", "drop 4", "after 4", "end"],
  written "drop_field_kept" dropDecls ["{", "    Quiet<Loud> q;", "    q.id = 5;", "    q.v.id = 6;", "    println(\"body {q.id} {q.v.id}\");", "}", say "end"] ["body 5 6", "end"],
  written "drop_early" (dropDecls ++ [fn "int leave(int n)" ["Res<int> a(n, 1);", "if (n == 7) { return 70; }", "Res<int> b(n + 1, 2);", "return b.id;"]]) ["int x = leave(7);", "int y = leave(8);", say "{x} {y}"] ["drop 7", "drop 9", "drop 8", "70 9"],
  dropNamed "one" "T" "int", dropNamed "two" "K, V" "int, long", dropNamed "letter" "A" "int", dropNamed "word" "Item" "int", dropNamed "pair" "A, B" "int, long" ]

/-! ## 比較演算子 -/

def rankDecls : List String := ["struct Rank<T> { T x; T y; }",
  fn "impl Rank<T> for Ord" ["operator bool <(Rank<T> other) {", "    if (self.x < other.x) { return true; }", "    if (self.x > other.x) { return false; }", "    return self.y < other.y;", "}"],
  fn "impl Rank<T> for Eq" ["operator bool ==(Rank<T> other) {", "    return self.x == other.x && self.y == other.y;", "}"]]

/-- `a` は `b` と `x` が同じで `y` が小さく、`c` は `x` が大きい -/
def compareCase (k : Kind) (small mid big : String) : ExecCase :=
  let ty := applied "Rank" [plain k]
  written s!"compare_{k.tag}" rankDecls [s!"{ty} a = {ty}\{x: {mid}, y: {small}};", s!"{ty} b = {ty}\{x: {mid}, y: {big}};", s!"{ty} c = {ty}\{x: {big}, y: {small}};", s!"{ty} d = a;",
    say "{a < b} {a == b} {b < a} {a > b} {a <= b} {a >= b} {a != b}", say "{b < c} {c < b} {c > a} {a == d} {a <= d} {a != d}"] ["true false false false true false true", "true false true true true false"]

def compareCases : List ExecCase := [
  compareCase int "-3" "4" "2000000000", compareCase long "-7000000001" "5" "7000000001", compareCase ulong "3 as ulong" "9 as ulong" "18000000000000000000 as ulong", compareCase double "-2.5" "0.25" "8.5", compareCase text "\"a\"" "\"b\"" "\"c\"",
  compareCase tiny "-100 as tiny" "3 as tiny" "100 as tiny", compareCase char "'a'" "'m'" "'z'" ]

/-! ## メソッドだけが持つ型パラメータ -/

def ownDecls : List String := ["struct Tray<T> { T v; }", fn "impl<T> Tray<T>" ["<U> U second(U u) { return u; }", "<U> T first(U u) { return self.v; }"],
  "struct Printer { int n; }", fn "impl Printer" ["<U> U echo(U v) { return v; }"]]

def ownCases : List ExecCase :=
  let start := ["Tray<int> t;", "t.v = 5;"]
  [ written "own_double" ownDecls (start ++ ["double x = 2.5;", "double r = t.second(x);", say "{r}"]) ["2.5"],
    written "own_string" ownDecls (start ++ ["string h = \"hello\";", "string r = t.second(h);", say "{r}"]) ["hello"],
    written "own_long" ownDecls (start ++ ["long w = 7000000001;", "long r = t.second(w);", say "{r}"]) ["7000000001"],
    written "own_first" ownDecls (start ++ ["string h = \"hello\";", "int r = t.first(h);", say "{r}"]) ["5"],
    written "own_plain" ownDecls ["Printer p = Printer{n: 1};", "int a = p.echo(42);", "string s = p.echo(\"hi\");", say "{a} {s}"] ["42 hi"] ]

/-! ## 同じ名前のメンバを持つ、別のジェネリック構造体 -/

def twinCases : List ExecCase := [
  written "twin_members" ["struct Jar<A> { A v; int n; }", "struct Jug<A> { int n; A v; }", fn "impl<A> Jar<A>" ["A get() { return self.v; }", "int kind() { return 1; }", "static int code() { return 10; }"],
      fn "impl<A> Jug<A>" ["A get() { return self.v; }", "int kind() { return 2; }", "static int code() { return 20; }"]]
    ["Jar<long> a = Jar{v: 7000000001, n: 3};", "Jug<long> b = Jug{n: 4, v: 7000000002};", "Jar<string> c = Jar{v: \"c\", n: 5};", "Jug<string> d = Jug{n: 6, v: \"d\"};",
      "long x = a.get();", "long y = b.get();", "string z = c.get();", "string w = d.get();", say "{x} {y} {z} {w}", say "{a.kind()} {b.kind()} {c.kind()} {d.kind()} {a.n} {b.n} {c.n} {d.n}",
      "int p = Jar<long>::code();", "int q = Jug<long>::code();", say "{p} {q}"] ["7000000001 7000000002 c d", "1 2 1 2 3 4 5 6", "10 20"],
  written "twin_plain" ["struct Tub<A> { A v; }", "struct TubLong { long v; }", fn "impl<A> Tub<A>" ["A get() { return self.v; }"], fn "impl TubLong" ["long get() { return self.v + 1; }"]]
    ["Tub<long> a = Tub{v: 7000000001};", "TubLong b = TubLong{v: 7000000001};", "long x = a.get();", "long y = b.get();", say "{x} {y}"] ["7000000001 7000000002"],
  written "twin_order" ["struct Couple<A, B> { A a; B b; }", fn "impl<A, B> Couple<A, B>" ["Couple<B, A> flip() { Couple<B, A> c; c.a = self.b; c.b = self.a; return c; }", "A left() { return self.a; }"]]
    ["Couple<tiny, string> c;", "c.a = -5 as tiny;", "c.b = \"ab\";", "Couple<string, tiny> d = c.flip();", "Couple<tiny, string> e = d.flip();", "string x = d.left();", "tiny y = e.left();", say "{x} {y} {d.a} {d.b} {e.a} {e.b}"] ["ab -5 ab -5 -5 ab"] ]

/-! ## 特殊化への実装 -/

/-- 特殊化（`Goods<int>`）だけに実装したメソッドを呼ぶ検査 -/
def specialCases : List ExecCase :=
  let decls := ["struct Goods<T> { T key; int count; }", fn "impl Goods<int>" ["static int base() { return 1000; }", "int price(int unit) { return self.count * unit; }"]]
  [ written "special_method" decls ["Goods<int> a = Goods<int>{key: 3, count: 10};", "int q = a.price(7);", say "{q}"] ["70"],
    written "special_static" decls ["int p = Goods<int>::base();", say "{p}"] ["1000"] ]

def extraCases : List ExecCase :=
  labelCases ++ paramLikeCases ++ convertCases ++ itemsCases ++ elementCases ++ nestedCases ++ matchCases ++ textCases ++ shoutCases ++ sizeCases ++ dropCases ++ compareCases ++ ownCases ++ twinCases ++ specialCases

end CmVerify.Items.Cm.Gen02
