import CmVerify.Items.Cm.Call10.Base
import CmVerify.Str

/-!
# CM-CALL-10: 取り込みの書き方と、使う物の組の検査

1つのモジュール `shop` を、6つの書き方で取り込み、公開した関数、定数、型を使う。
どの書き方でも、同じファイルの中に宣言した場合と同じ値になることを確かめる。

使う側の文の `@` は、書き方ごとの修飾（`shop::`、`s::`、何も付けない）に置き換える。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify CmVerify.Gen

/-- 取り込まれるモジュール（公開していない変数と関数を、公開した関数の中で使う） -/
def shop : List String := [
  "int hidden_base = 70007;",
  "int hidden_calls = 0;",
  "export int level = 40;",
  "export int gauge = 50;",
  "export const int LIMIT = 300;",
  "export const string TITLE = \"shop\";",
  "export struct Item { int k; long v; }",
  "export struct Box { Item inner; int[] list; string name; }",
  "export enum Tone { Low = 3, High = 250 }",
  "export enum Shape { Dot, Circle(int), Named(string) }",
  "export typedef Num = int | string;",
  "export typedef Id = long;",
  "export interface Priced { int price(int n); }",
  "export struct Cell<T> { T v; }",
  "impl Item {",
  "    int sum(int n) { return self.k + n; }",
  "    void grow() { self.k = self.k + 1; }",
  "    static Item make(int k) { return Item{k: k, v: 9}; }",
  "}",
  "impl Item for Priced { int price(int n) { return self.k * n; } }",
  "impl<T> Cell<T> { T get() { return self.v; } }",
  "int hidden(int n) { return n + hidden_base; }",
  "export int total(int n) { return hidden(n) * 2; }",
  "export int tick() { hidden_calls = hidden_calls + 1; return hidden_calls; }",
  "export Item make_item(int k) { return Item{k: k, v: 5000000001}; }",
  "export Box make_box() { return Box{inner: Item{k: 4, v: 5}, list: [6, 7], name: \"b\"}; }",
  "export int code(Shape s) {",
  "    match (s) { Shape::Dot => { return 1; }, Shape::Circle(r) => { return r; }, Shape::Named(n) => { return 100 + (n.len() as int); }, }",
  "    return 0;",
  "}",
  "export int tone_value(Tone t) { return t as int; }",
  "export int num_value(Num n) { return n is int ? n as int : -1; }",
  "export int ask(Priced p, int n) { return p.price(n); }",
  "export <T> T pick(bool first, T a, T b) { return first ? a : b; }",
  "export int apply(int*(int) f, int n) { return f(n); }",
  "export int with_default(int n, int w = LIMIT) { return n * 1000 + w; }",
  "export int plus_one(int n) { return n + 1; }",
  "export int read_gauge() { return gauge; }",
  "typedef Way = int*(int);",
  "export Way way = plus_one;" ]

/-- 取り込みの書き方 -/
structure Style where
  tag : String
  /-- `import` の右側（引数は、使う名前） -/
  imports : List String → List String
  /-- 名前の前に付ける修飾 -/
  pre : String

def styles : List Style := [
  { tag := "whole", imports := fun _ => ["./shop"], pre := "shop::" },
  { tag := "plain", imports := fun _ => ["./shop"], pre := "" },
  { tag := "alias", imports := fun _ => ["./shop as s"], pre := "s::" },
  { tag := "star", imports := fun _ => ["./shop::*"], pre := "" },
  { tag := "select", imports := fun names => ["./shop::{" ++ ", ".intercalate names ++ "}"], pre := "" },
  { tag := "single", imports := fun names => names.map ("./shop::" ++ ·), pre := "" } ]

/-- 使う物（`uses` は使う名前、`text` は出力する文字列の中身） -/
structure Use where
  name : String
  uses : List String
  decls : List String := []
  body : List String := []
  text : String
  expect : String

def useRows : List Use := [
  { name := "function", uses := ["total"], text := "{@total(3)}", expect := "140020" },
  { name := "state", uses := ["tick"], body := ["int a = @tick();", "int b = @tick();"], text := "{a} {b}", expect := "1 2" },
  { name := "constant", uses := ["LIMIT", "TITLE"], text := "{@LIMIT} {@TITLE}", expect := "300 shop" },
  { name := "constant_sum", uses := ["LIMIT"], body := ["int a = @LIMIT + 1;"], text := "{a}", expect := "301" },
  { name := "variable", uses := ["level"], text := "{@level}", expect := "40" },
  { name := "variable_write", uses := ["gauge", "read_gauge"], body := ["@gauge = 55;", "int a = @read_gauge();", "@gauge = @gauge + 1;", "int b = @read_gauge();"], text := "{a} {b} {@gauge}", expect := "55 56 56" },
  { name := "variable_lambda", uses := ["level"], body := ["int*(int) f = (int x) => x + @level;"], text := "{f(2)}", expect := "42" },
  { name := "struct_result", uses := ["Item", "make_item"], body := ["@Item i = @make_item(4);"], text := "{i.k} {i.v}", expect := "4 5000000001" },
  { name := "struct_literal", uses := ["Item"], body := ["@Item i = @Item{k: 5, v: 6};"], text := "{i.k} {i.v}", expect := "5 6" },
  { name := "struct_zero", uses := ["Item"], body := ["@Item i;", "i.k = 8;"], text := "{i.k} {i.v}", expect := "8 0" },
  { name := "struct_array", uses := ["Item"], body := ["@Item[2] xs = [@Item{k: 5, v: 6}, @Item{k: 7, v: 8}];"], text := "{xs[1].k} {xs[0].v}", expect := "7 6" },
  { name := "struct_slice", uses := ["Item"], body := ["@Item[] xs = [];", "xs.push(@Item{k: 5, v: 6});"], text := "{xs.len()} {xs[0].v}", expect := "1 6" },
  { name := "struct_nested", uses := ["Box", "make_box"], body := ["@Box b = @make_box();"], text := "{b.inner.k} {b.list[1]} {b.name}", expect := "4 7 b" },
  { name := "struct_parameter", uses := ["Item"], decls := ["int take_item_@@(@Item i) { return i.v as int; }"], body := ["int r = take_item_@@(@Item{k: 5, v: 6});"], text := "{r}", expect := "6" },
  { name := "method", uses := ["Item"], body := ["@Item i = @Item{k: 5, v: 6};", "i.grow();"], text := "{i.sum(3)}", expect := "9" },
  { name := "static_method", uses := ["Item"], body := ["@Item i = @Item::make(12);"], text := "{i.k} {i.v}", expect := "12 9" },
  { name := "interface", uses := ["Item", "Priced", "ask"], body := ["@Item i = @Item{k: 5, v: 6};", "@Priced p = i;"], text := "{p.price(3)} {@ask(i, 4)}", expect := "15 20" },
  { name := "enum", uses := ["Tone", "tone_value"], body := ["@Tone t = @Tone::High;", "int low = @tone_value(@Tone::Low);", "bool same = t == @Tone::High;"], text := "{t as int} {low} {same}", expect := "250 3 true" },
  { name := "enum_switch", uses := ["Tone"], body := ["@Tone t = @Tone::High;", "int r = 0;", "switch (t) { case (@Tone::Low) { r = 1; } case (@Tone::High) { r = 2; } }"], text := "{r}", expect := "2" },
  { name := "payload", uses := ["Shape", "code"], body := ["@Shape s = @Shape::Circle(33);", "int a = @code(s);", "int b = @code(@Shape::Named(\"abc\"));"], text := "{a} {b}", expect := "33 103" },
  { name := "payload_match", uses := ["Shape"], body := ["@Shape s = @Shape::Circle(33);", "int r = 0;", "match (s) { @Shape::Circle(n) => { r = n; }, _ => { r = -1; }, }"], text := "{r}", expect := "33" },
  { name := "union", uses := ["Num", "num_value"], body := ["@Num n = 5;", "int a = @num_value(7);", "int b = @num_value(\"a\");"], text := "{n as int} {a} {b}", expect := "5 7 -1" },
  { name := "typedef", uses := ["Id"], body := ["@Id n = 5000000001;"], text := "{n}", expect := "5000000001" },
  { name := "generic_function", uses := ["pick"], body := ["int a = @pick(true, 4, 5);", "string b = @pick(false, \"a\", \"b\");"], text := "{a} {b}", expect := "4 b" },
  { name := "generic_explicit", uses := ["pick"], body := ["long a = @pick<long>(true, 4, 5);"], text := "{a}", expect := "4" },
  { name := "generic_struct", uses := ["Cell"], body := ["@Cell<int> c = @Cell<int>{v: 7};", "@Cell<string> d;", "d.v = \"s\";"], text := "{c.v} {c.get()} {d.v}", expect := "7 7 s" },
  { name := "function_pointer", uses := ["plus_one", "apply"], body := ["int*(int) f = @plus_one;", "int a = @apply(@plus_one, 6);", "int b = @apply((int x) => x * 3, 6);"], text := "{f(4)} {a} {b}", expect := "5 7 18" },
  { name := "pointer_variable", uses := ["way"], body := ["int a = @way(4);"], text := "{a}", expect := "5" },
  { name := "pointer_variable_value", uses := ["way", "apply"], body := ["int*(int) f = @way;", "int a = @apply(@way, 6);"], text := "{f(4)} {a}", expect := "5 7" },
  { name := "default_argument", uses := ["with_default"], text := "{@with_default(1)} {@with_default(2, 5)}", expect := "1300 2005" } ]

/-- 書き方と、使う物の組の検査（`@@` は検査ごとの名前、`@` は修飾に置き換える） -/
def useCase (s : Style) (u : Use) : ExecCase :=
  let put := fun (t : String) => (t.replace "@@" u.name).replace "@" s.pre
  { name := s!"use_{s.tag}_{u.name}", imports := s.imports u.uses, decls := u.decls.map put, body := u.body.map put ++ [say (put u.text)], expect := lines [u.expect] }

/-- 修飾した名前では、今の `cm` でコンパイルできない使い方 -/
def brokenUses : List String := ["pointer_variable", "struct_result", "struct_array", "struct_slice", "struct_nested", "static_method", "interface", "enum", "enum_switch", "payload", "payload_match", "union", "typedef", "generic_explicit", "generic_struct"]

def brokenUse (s : Style) (u : Use) : Bool :=
  !s.pre.isEmpty && brokenUses.contains u.name || s.tag == "whole" && u.name == "variable_write" || s.tag == "star" && u.name == "generic_explicit"

/-- 書き方ごとに1つのプログラムにする（今の `cm` でコンパイルできないものは、1つずつ別のプログラムにする） -/
def useBatches : List Batch := styles.flatMap fun s =>
  let modules := [("shop.cm", source shop)]
  { name := s!"use-{s.tag}", modules, cases := (useRows.filter (!brokenUse s ·)).map (useCase s) } ::
    (useRows.filter (brokenUse s)).map fun u => { name := s!"use-{s.tag}-{u.name.replace "_" "-"}", modules, cases := [useCase s u] }

-- 使う名前は、どれも、公開した宣言の中にある
#guard useRows.all fun u => u.uses.all fun n => shop.any fun l => l.startsWith "export " && Str.hasSub l n
-- 使う側の文が名前を挙げた物は、`uses` に全て書いてある（選んで取り込む書き方で、足りなくならない）
#guard useRows.all fun u => (u.decls ++ u.body ++ [u.text]).all fun l => ((l.replace "@@" "").splitOn "@").drop 1 |>.all fun rest => u.uses.any fun n => rest.startsWith n

end CmVerify.Items.Cm.Call10
