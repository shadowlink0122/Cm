import CmVerify.Items.Cm.Gen05.Calls

/-!
# CM-GEN-05 の、境界の書き方と、実装の形ごとの検査

- `or_`: ORの境界（本体では、メソッドを呼ばない）
- `where_`: `where` 句で書いた境界
- `change_`: `self` のフィールドを書き換えるメソッドを、境界を通して呼ぶ
- `generic_`: ジェネリックなインターフェースの境界
- `clone_`: 組み込みの境界 `Clone`
- `special_`: 同じジェネリック構造体の違う特殊化への実装、ジェネリックな実装、特殊化の演算子
- `named_`: ネストした型、`typedef` の別名、名前空間の型
- `form_`: デフォルト引数、3つのインターフェースの境界、互いに呼び合う関数、メソッドの中の `self`、固定長配列の実引数
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Bound (Bound)

/-! ## 境界の書き方 -/

/-- `First` は `Probe` だけを、`Second` は `Rank` だけを、`Third` は両方を実装する -/
private def implementers : List String := [
  "interface Probe { string tell(); }", "interface Rank { int rank(int a); }",
  "struct First { int m; }", "struct Second { long m; int n; }", "struct Third { int m; string s; }",
  "impl First for Probe { string tell() { return \"first {self.m}\"; } }", "impl Second for Rank { int rank(int a) { return a * 2 + self.n; } }",
  "impl Third for Probe { string tell() { return \"third {self.s}\"; } }", "impl Third for Rank { int rank(int a) { return a * 3 + self.m; } }"]

private def implemented : List String := ["First f = {m: 41};", "Second s = {m: 7000000001, n: 52};", "Third t = {m: 63, s: \"tail\"};"]

private def either : Bound := .any (.one "Probe") (.one "Rank")
private def both : Bound := .all (.one "Probe") (.one "Rank")

def boundCases : List ExecCase :=
  let same := s!"<T: {either.text}> T keep_either(T v, bool c, T w) \{ if (c) \{ return w; } return v; }"
  let row := fun (name decl call want : String) => written name (implementers ++ [decl]) (implemented ++ [s!"string r = {call};", say "{r}"]) [want]
  [written "or_first" (implementers ++ [same]) (implemented ++ ["First g = {m: 42};", "First r = keep_either(f, false, g);", say "{r.m}"]) ["41"],
    written "or_second" (implementers ++ [same]) (implemented ++ ["Second g = {m: 8000000002, n: 53};", "Second r = keep_either(s, true, g);", say "{r.m} {r.n}"]) ["8000000002 53"],
    written "or_both" (implementers ++ [same]) (implemented ++ ["Third g = {m: 64, s: \"other\"};", "Third r = keep_either(t, true, g);", say "{r.m} {r.s}"]) ["64 other"],
    row "where_one" "<T> string run(T v) where T: Probe { return v.tell(); }" "run(f)" "first 41",
    row "where_and" s!"<T> string run(T v) where T: {both.text} \{ string a = v.tell(); int b = v.rank(5); return \"\{a} \{b}\"; }" "run(t)" "third tail 78",
    row "where_two" "<T, U> string run(T v, U w) where T: Probe, U: Rank { string a = v.tell(); int b = w.rank(5); return \"{a} {b}\"; }" "run(f, s)" "first 41 62"]

/-! ## `self` の書き換え -/

/-- 書き換えるメソッドを、いろいろな受け手で呼ぶ（`fields` は構造体のフィールド、`ty` は合計の型） -/
private def changed (tag fields ty : String) : List ExecCase :=
  let decls := [s!"interface Meter \{ void add(int n); {ty} total(); }", s!"struct Tank \{ {fields} }",
    fn "impl Tank for Meter" ["void add(int n) { self.sum = self.sum + n; self.id = self.id + 1; }", s!"{ty} total() \{ return self.sum; }"]]
  let start := ["Tank k;", "k.id = 10;", "k.sum = 500;"]
  let row := fun (name : String) (more body expect : List String) => written s!"change_{name}_{tag}" (decls ++ more) (start ++ body) expect
  [row "value" [s!"<T: Meter> {ty} run(T v) \{ v.add(7); v.add(20); return v.total(); }"] [s!"{ty} r = run(k);", say "{r} {k.id} {k.sum}"] ["527 10 500"],
    row "local" ["<T: Meter> T run(T v) { T w = v; w.add(7); return w; }"] ["Tank r = run(k);", say "{r.id} {r.sum} {k.id} {k.sum}"] ["11 507 10 500"],
    row "pointer" ["<T: Meter> void run(T* p) { p->add(7); p->add(20); }"] ["run(&k);", say "{k.id} {k.sum}"] ["12 527"],
    row "element" [s!"<T: Meter> {ty} run(T[] xs) \{ xs[1].add(7); return xs[1].total(); }"] ["Tank[] xs = [];", "xs.push(k);", "xs.push(k);", s!"{ty} r = run(xs);", say "{r}"] ["507"],
    row "field" ["struct Held<U: Meter> { int n; U v; }", "impl<U: Meter> Held<U> { void run() { self.v.add(7); } }"] ["Held<Tank> h;", "h.n = 3;", "h.v = k;", "h.run();", "Tank r = h.v;", say "{h.n} {r.id} {r.sum}"] ["3 11 507"]]

/-- 今の `cm` では、どの形でも書き換えが失われるので、形ごとに1つの大きさだけを確かめる -/
def changeCases : List ExecCase :=
  ((changed "small" "int id; int sum;" "int").zip (changed "large" "long before; int id; long sum; int after;" "long")).zipIdx.map fun ((a, b), i) => if i % 2 == 0 then a else b

/-! ## ジェネリックなインターフェースと、組み込みの `Clone` -/

def genericCases : List ExecCase := [
  written "generic_method" ["interface Order<T> { int order(T other); }", "struct Ver { int major; long minor; }", "struct Name { string s; int n; }",
      "impl Ver for Order<Ver> { int order(Ver o) { if (self.major != o.major) { return self.major - o.major; } return (self.minor - o.minor) as int; } }", "impl Name for Order<Name> { int order(Name o) { return o.n - self.n; } }",
      "<T: Order> T last(T a, T b) { return a.order(b) < 0 ? b : a; }"]
    ["Ver a = {major: 3, minor: 9000000001};", "Ver b = {major: 3, minor: 9000000005};", "Name c = {s: \"left\", n: 1};", "Name d = {s: \"right\", n: 2};", "Ver v = last(a, b);", "Name w = last(c, d);", "Ver x = last(b, a);", "Name y = last(d, c);",
      say "{v.major}/{v.minor} {w.s} {x.minor} {y.s}"] ["3/9000000005 left 9000000005 left"],
  written "generic_operator" ["interface Comparable<T> { operator bool <(T other); }", "struct Ver { int major; int minor; }", "impl Ver for Comparable<Ver> { operator bool <(Ver o) { return self.minor > o.minor; } }", "<T: Comparable> T min(T a, T b) {\n    return a < b ? a : b;\n}"]
    ["Ver a = {major: 1, minor: 5};", "Ver b = {major: 2, minor: 3};", "Ver v = min(a, b);", "Ver w = min(b, a);", say "{v.major} {w.major}"] ["1 1"] ]

def twinDecl : String := "<T: Clone> T twin(T v) { return v.clone(); }"

/-- 利用者が書いた `clone` と、`with Clone` の `clone` -/
def cloneCases : List ExecCase := [
  written "clone_written" ["struct Tag { int n; string s; long m; }", "impl Tag for Clone { Tag clone() { return Tag{n: self.n + 1, s: self.s, m: self.m * 2}; } }", twinDecl] ["Tag a = {n: 5, s: \"q\", m: 4000000001};", "Tag r = twin(a);", say "{r.n} {r.s} {r.m} {a.n} {a.m}"]
    ["6 q 8000000002 5 4000000001"],
  written "clone_derived" ["struct Tag with Clone { int n; string s; long m; }", twinDecl] ["Tag a = {n: 5, s: \"q\", m: 4000000001};", "Tag r = twin(a);", "a.n = 9;", say "{r.n} {r.s} {r.m} {a.n}"] ["5 q 4000000001 9"],
  written "clone_int" [twinDecl] ["int a = -7;", "int r = twin(a);", say "{r}"] ["-7"],
  written "clone_string" [twinDecl] ["string a = \"text\";", "string r = twin(a);", say "{r}"] ["text"] ]

/-! ## ジェネリック構造体の特殊化 -/

private def crate : String := "struct Crate<T> { T v; int z; }"
private def crates : List String := ["Crate<int> a;", "a.v = 3;", "a.z = 90;", "Crate<int> b;", "b.v = 8;", "b.z = 20;"]

private def aliased : List String := ["interface Probe { int tell(); }", "struct Row { int k; }", "typedef Line = Row;", "impl Row for Probe { int tell() { return self.k + 2; } }", "<T: Probe> int run(T v) { return v.tell(); }"]

def specialCases : List ExecCase := [
  written "special_two" [crate, "interface Probe { string tell(int k); }", "impl Crate<int> for Probe { string tell(int k) { return \"int {self.v} {k}\"; } }", "impl Crate<string> for Probe { string tell(int k) { return \"string {self.v} {self.z}\"; } }", "<T: Probe> string run(T v) { return v.tell(6); }"]
    (crates ++ ["Crate<string> c;", "c.v = \"w\";", "c.z = 7;", "string r = run(a);", "string s = run(c);", say "{r} {s}"]) ["int 3 6 string w 7"],
  written "special_generic" [crate, "interface Probe { int tell(int k); }", "impl<T> Crate<T> for Probe { int tell(int k) { return self.z + k; } }", "<T: Probe> int run(T v) { return v.tell(6); }"] (crates ++ ["int r = run(a);", "int s = run(b);", say "{r} {s}"]) ["96 26"],
  written "special_order" [crate, "impl Crate<int> for Ord { operator bool <(Crate<int> o) { return self.z < o.z; } }", "<T: Ord> bool below(T a, T b) { return a < b; }"] (crates ++ ["bool r = below(a, b);", "bool s = below(b, a);", "bool t = below(a, a);", say "{r} {s} {t}"]) ["false true false"],
  written "special_equal" [crate, "impl Crate<int> for Eq { operator bool ==(Crate<int> o) { return self.v == o.v; } }", "<T: Eq> bool same(T a, T b) { return a == b; }"] (crates ++ ["Crate<int> c;", "c.v = 3;", "c.z = 1;", "bool r = same(a, b);", "bool s = same(a, c);", say "{r} {s}"]) ["false true"],
  written "special_add" [crate, "impl Crate<int> for Add { operator Crate<int> +(Crate<int> o) { Crate<int> r; r.v = self.v * 10 + o.v; r.z = self.z - o.z; return r; } }", "<T: Add> T join(T a, T b) { return a + b; }"] (crates ++ ["Crate<int> r = join(a, b);", say "{r.v} {r.z}"]) ["38 70"],
  { written "special_core" [crate, "impl Crate<int> for Ord { operator bool <(Crate<int> o) { return self.z < o.z; } }"] (crates ++ ["Crate<int> r = max(a, b);", "Crate<int> s = max(b, a);", "Crate<int> t = min(a, b);", "Crate<int> u = min(b, a);", say "{r.v} {s.v} {t.v} {u.v}"]) ["3 3 8 8"] with
    imports := ["std::core::{min, max}"] },
  written "named_nested" ["interface Probe { int tell(); }", "struct Outer { int z; struct Inner { int k; long m; } }", "impl Outer::Inner for Probe { int tell() { return self.k + 1; } }", "<T: Probe> int run(T v) { return v.tell(); }"] ["Outer::Inner i = Outer::Inner{k: 5, m: 1};", "int r = run(i);", say "{r}"] ["6"],
  written "named_alias" aliased ["Line i = Row{k: 5};", "int r = run(i);", say "{r}"] ["7"],
  written "named_given" aliased ["Line i = Row{k: 5};", "int r = run<Line>(i);", say "{r}"] ["7"] ]

/-! ## 名前空間と、呼び出しの形 -/

private def priced : List String := ["interface Priced { int price(); }", "struct Item { int k; long m; }", "impl Item for Priced { int price() { return self.k * 2; } }"]
private def total : String := fn "<T: Priced> int total(T[] xs)" ["int s = 0;", "for (int i = 0; i < xs.len(); i++) { s = s * 100 + xs[i].price(); }", "return s;"]
private def best : String := fn "<T: Ord> int best(T[] xs)" ["int b = 0;", "for (int i = 1; i < xs.len(); i++) { if (xs[b] < xs[i]) { b = i; } }", "return b;"]

def formCases : List ExecCase := [
  written "named_space_outside" ["interface Priced { int price(); }", "namespace shop { struct Item { int k; long m; } }", "impl shop::Item for Priced { int price() { return self.k + 1; } }", "<T: Priced> int run(T v) { return v.price(); }"]
    ["shop::Item i = shop::Item{k: 5, m: 1};", "int r = run(i);", say "{r}"] ["6"],
  written "named_space_inside" ["interface Priced { int price(); }", "namespace shop { struct Item { int k; long m; } impl Item for Priced { int price() { return self.k + 1; } } }", "<T: Priced> int run(T v) { return v.price(); }"]
    ["shop::Item i = shop::Item{k: 5, m: 1};", "int r = run(i);", say "{r}"] ["6"],
  written "form_default" (priced ++ ["<T: Priced> int run(T v, int n = 4) { return v.price() * n; }"]) ["Item i = Item{k: 5, m: 1};", "int r = run(i);", "int s = run(i, 7);", say "{r} {s}"] ["40 70"],
  written "form_three" ["interface First { int first(); }", "interface Second { int second(); }", "interface Third { int third(); }", "struct Item { int k; long m; }", "impl Item for First { int first() { return self.k + 1; } }", "impl Item for Second { int second() { return self.k + 20; } }",
      "impl Item for Third { int third() { return self.k + 300; } }", "<T: First + Second + Third> string run(T v) { int a = v.first(); int b = v.second(); int c = v.third(); return \"{a} {b} {c}\"; }"] ["Item i = Item{k: 5, m: 1};", "string r = run(i);", say "{r}"] ["6 25 305"],
  written "form_mutual" (priced ++ ["interface Rank { int rank(int a); }", "impl Item for Rank { int rank(int a) { return self.k * a; } }", "<T: Priced + Rank> int even(T v, int n) { if (n <= 0) { return v.price(); } return odd(v, n - 1) + 1; }",
      "<T: Priced + Rank> int odd(T v, int n) { if (n <= 0) { return v.rank(7); } return even(v, n - 1) + 100; }"]) ["Item i = Item{k: 5, m: 1};", "int r = even(i, 3);", "int s = even(i, 2);", say "{r} {s}"] ["137 111"],
  written "form_self" (priced ++ ["<T: Priced> int run(T v) { return v.price() + 3; }", "impl Item { int twice() { int r = run(self); return r * 2; } }"]) ["Item i = Item{k: 5, m: 1};", "int r = i.twice();", say "{r}"] ["26"],
  written "form_array_total" (priced ++ [total]) ["Item[3] xs = [Item{k: 5, m: 1}, Item{k: 6, m: 1}, Item{k: 7, m: 1}];", "int r = total(xs);", say "{r}"] ["101214"],
  written "form_array_best" [best] ["double[4] xs = [1.5, 2.25, 3.75, 2.5];", "int r = best(xs);", say "{r}"] ["2"] ]

def extraCases : List ExecCase := boundCases ++ changeCases ++ genericCases ++ cloneCases ++ specialCases ++ formCases

end CmVerify.Items.Cm.Gen05
