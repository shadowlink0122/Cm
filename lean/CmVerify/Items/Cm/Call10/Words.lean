import CmVerify.Items.Cm.Call10.Base

/-!
# CM-CALL-10: 名前の重なりと、行の書き方の検査

- `word_` — 公開していない関数と同じ名前の、メソッド、フィールド、enumの値、文字列の中の語、別のモジュールの関数
- `layout_` — 取り込まれるファイルと、取り込む側の、改行、空白、コメントの入れ方

どちらも、1つのファイルに書いた場合と同じ値になることを確かめる。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- 取り込みの書き方（名前、使う名前から `import` の右側を作る関数、名前の前に付ける修飾） -/
def ways : List (String × (List String → String) × String) := [
  ("select", fun names => "./shop::{" ++ ", ".intercalate names ++ "}", ""),
  ("star", fun _ => "./shop::*", ""),
  ("plain", fun _ => "./shop", ""),
  ("whole", fun _ => "./shop", "shop::"),
  ("alias", fun _ => "./shop as s", "s::") ]

/-! ## 名前の重なり -/

/-- 名前の重なりの検査（文の `@` は、書き方ごとの修飾に置き換える） -/
structure Word where
  name : String
  shop : List String
  uses : List String
  decls : List String := []
  body : List String
  expect : String
  /-- `shop` が取り込むモジュール -/
  others : List (String × List String) := []
  /-- 確かめる書き方（型の名前を使う形は、修飾しない書き方だけにする） -/
  tags : List String := ["select", "star", "whole", "alias"]

/-- 公開していない関数 `total` と、それを使う関数 -/
def totals : List String := ["int total() { return 7; }", "export int code() { return total(); }"]
/-- 公開した `total` と、フィールド `total` のある構造体を持つ、別のモジュール -/
def otherFile : String × List String := ("other", ["export int total() { return 9; }", "export struct Bill { int total; }", "export Bill bill() { return Bill{total: 5}; }"])
def unqualified : List String := ["select", "star", "plain"]

def words : List Word := [
  -- 組み込みのメソッド
  { name := "slice_len", shop := ["int len(int a, int b) { return b - a; }", "export int span(int[] xs) { int n = xs.len() as int; return len(xs[0], xs[n - 1]); }"], uses := ["span"]
    body := ["int[] xs = [3, 5, 9];", "int r = @span(xs);", say "{r}"], expect := "6" },
  { name := "slice_push", shop := ["int push(int n) { return n + 4; }", "export int both() { int[] xs = [1, 2]; xs.push(3); return (xs.len() as int) * 10 + push(3); }"], uses := ["both"], body := ["int r = @both();", say "{r}"], expect := "37" },
  { name := "slice_map", shop := ["int map(int n) { return n + 4; }", "export int both() { int[] xs = [1, 2]; int[] ys = xs.map((int x) => x * 2); return ys[1] * 10 + map(3); }"], uses := ["both"], body := ["int r = @both();", say "{r}"], expect := "47" },
  { name := "string_len", shop := ["int len(int n) { return n + 4; }", "export int both() { string s = \"abc\"; return (s.len() as int) * 10 + len(3); }"], uses := ["both"], body := ["int r = @both();", say "{r}"], expect := "37" },
  -- 別のモジュールの関数とフィールド
  { name := "other_function", others := [otherFile], shop := ["import ./other as o;", "int total() { return 7; }", "export int both() { return o::total() * 10 + total(); }"], uses := ["both"], body := ["int r = @both();", say "{r}"], expect := "97" },
  { name := "other_field", others := [otherFile], shop := ["import ./other::{Bill, bill};", "int total() { return 7; }", "export int both() { Bill b = bill(); return b.total * 10 + total(); }"], uses := ["both"], body := ["int r = @both();", say "{r}"], expect := "57" },
  -- 同じモジュールの型のメンバー
  { name := "field", shop := totals ++ ["export struct Bill { int total; }", "export Bill make() { return Bill{total: total() + 2}; }"], uses := ["Bill", "make"], body := ["int r = @make().total;", say "{r}"], expect := "9" },
  { name := "field_literal", shop := totals ++ ["export struct Bill { int total; }", "export int read(Bill b) { return b.total + total(); }"], uses := ["Bill", "read"], body := ["Bill b = Bill{total: 9};", "b.total = b.total + 1;", "int r = read(b);", say "{b.total} {r}"], expect := "10 17", tags := unqualified },
  { name := "method", shop := totals ++ ["export struct Sheet { int k; }", "impl Sheet { int total() { return self.k; } }", "export Sheet sheet() { return Sheet{k: total() + 2}; }"], uses := ["Sheet", "sheet"], body := ["int r = @sheet().total();", say "{r}"], expect := "9" },
  { name := "static_method", shop := totals ++ ["export struct Sheet { int k; }", "impl Sheet { static int total() { return 9; } }"], uses := ["Sheet", "code"], body := ["int r = Sheet::total();", say "{r} {code()}"], expect := "9 7", tags := unqualified },
  { name := "enum_value", shop := totals ++ ["export enum Kind { total = 4, other = 5 }"], uses := ["Kind", "code"], body := ["int r = Kind::total as int;", say "{r} {code()}"], expect := "4 7", tags := unqualified },
  { name := "interface", shop := totals ++ ["export interface Summed { int total(); }", "export struct Sheet { int k; }", "impl Sheet for Summed { int total() { return self.k; } }", "export int asked() { Sheet s = Sheet{k: 1234567}; Summed v = s; return v.total(); }"]
    uses := ["asked", "code"], body := ["int a = @code();", "int r = @asked();", say "{a} {r}"], expect := "7 1234567" },
  { name := "implement", shop := totals ++ ["export interface Summed { int total(); }", "export int ask(Summed v) { return v.total() * 3; }"], uses := ["Summed", "ask", "code"]
    decls := ["struct Own { int k; }", "impl Own for Summed { int total() { return self.k; } }"], body := ["Own o = Own{k: 1234567};", "int r = ask(o);", say "{r} {code()}"], expect := "3703701 7", tags := unqualified },
  { name := "debug", shop := totals ++ ["export struct Bill with Debug { int total; }", "export string text() { Bill b = Bill{total: total() + 2}; return b.debug(); }"], uses := ["text"], body := ["string r = @text();", say "{r}"], expect := "Bill { total: 9 }", tags := ["select", "star", "whole"] },
  { name := "namespace", shop := totals ++ ["namespace inner { int total() { return 9; } }", "export int inside() { return inner::total(); }"], uses := ["inside", "code"], body := ["int r = @inside();", "int a = @code();", say "{r} {a}"], expect := "9 7", tags := ["select", "star", "whole"] },
  -- 文字列の中の語
  { name := "text", shop := ["int total() { return 7; }", "export string text() { return \"total {total()} total\"; }", "export string raw() { return `total ${total()}`; }"], uses := ["text", "raw"], body := ["string r = @text();", "string s = @raw();", say "{r}, {s}"], expect := "total 7 total, total 7" },
  { name := "text_brace", shop := ["int total() { return 7; }", "export string text() { return \"{{total}} = {total()}\"; }"], uses := ["text"], body := ["string r = @text();", say "{r}"], expect := "{total} = 7" },
  -- 変数と仮引数
  { name := "variable", shop := totals ++ ["export int local(int n) { int total = n * 2; { int m = total + 1; return m; } }", "export int param(int total) { return total * 2; }", "export int lambda(int n) { int*(int) f = (int total) => total + 1; return f(n); }",
      "export enum Shape { Dot, Circle(int) }", "export int bound(int n) { Shape s = Shape::Circle(n); match (s) { Shape::Circle(total) => { return total; }, _ => { return 0; }, } return 0; }"]
    uses := ["code", "local", "param", "lambda", "bound"], body := ["int a = @local(5);", "int b = @param(7);", "int c = @lambda(8);", "int d = @bound(33);", "int e = @code();", say "{a} {b} {c} {d} {e}"], expect := "11 14 9 33 7" },
  -- 公開していない関数を、値として使う
  { name := "callback", shop := ["int triple(int n) { return n * 3; }", "int apply(int*(int) f, int n) { return f(n) + 1; }", "export int by_variable(int n) { int*(int) f = triple; return f(n); }", "export int by_argument(int n) { return apply(triple, n); }"]
    uses := ["by_variable", "by_argument"], body := ["int a = @by_variable(4);", "int b = @by_argument(4);", say "{a} {b}"], expect := "12 13" } ]

def wordCases : List Program := words.flatMap fun w => (ways.filter fun (tag, _, _) => w.tags.contains tag).map fun (tag, imp, pre) =>
  { name := s!"word_{tag}_{w.name}", files := ("shop", w.shop) :: w.others, imports := [imp w.uses], decls := w.decls, body := w.body.map (·.replace "@" pre), expect := [w.expect] }

/-! ## 行の書き方 -/

/-- 取り込まれるファイルの書き方（`code` だけを選んで取り込む。ほかの宣言は、ファイルの中で `code` の前か、同じ行にある） -/
def fileLayouts : List (String × List String) := [
  ("export_line", ["export", "int first() { return 1; }", "", "export int code() { return 7; }"]),
  ("inline_line", ["inline", "int first() { return 1; }", "", "export int code() { return 7; }"]),
  ("type_line", ["export int", "first() { return 1; }", "", "export", "    int", "    code()", "{", "    return 7;", "}"]),
  ("generic_line", ["<T: Ord>", "T larger(T a, T b) { return a > b ? a : b; }", "", "export <T: Ord>", "T smaller(T a, T b) { return a < b ? a : b; }", "", "export int code() { return 7; }"]),
  ("same_line", ["export int first() { return 1; } export int code() { return 7; }"]),
  ("same_line_variable", ["int base = 7; export int first() { return 1; }", "export int code() { return base; }"]),
  ("same_line_struct", ["export struct Bill { int k; } export int first() { return 1; }", "export int code() { Bill b = Bill{k: 7}; return b.k; }"]),
  ("same_line_interface", ["export interface Shown { int show(); }", "export struct Bill { int k; }", "impl Bill for Shown { int show() { return self.k; } } export int first() { return 1; }", "export int code() { Bill b = Bill{k: 7}; Shown s = b; return s.show(); }"]),
  ("end_line", ["export int first() {", "    return 1;", "} export int code() {", "    return 7;", "}"]),
  ("comment", ["// export int fake() { return 1; } {", "/* import ./nowhere;", "   export int fake() { return 2; } */", "export /* 公開 */ int code(/* 仮引数なし */) { // }", "    return 7; /* } */", "}"]),
  ("text", ["export int first() { string s = \"}\"; char c = '}'; string t = \"import ./nowhere; export int {{\"; return (s.len() + t.len()) as int + (c as int); }", "export int code() { return 7; }"]),
  ("windows", ["export int first() {\r", "    return 1;\r", "}\r", "\r", "export int code() {\r", "    return 7;\r", "}\r"]) ]

/-- 取り込む側の書き方（2つの関数と1つの定数を公開したモジュール `shop` と、`extra` を公開したモジュール `other` を取り込む） -/
def importLayouts : List (String × List String × List String × String × String) := [
  ("lines", ["./shop::{\n    code,\n    area\n}"], [], "{code()} {area(2)}", "7 6"),
  ("spaces", ["  ./shop::{ code ,  area } "], [], "{code()} {area(2)}", "7 6"),
  ("lines_comment", ["./shop::{\n    code, // 値\n    /* 面積 */ area\n}"], [], "{code()} {area(2)}", "7 6"),
  ("end_comment", ["./shop::{code, area}; // 使う関数"], [], "{code()} {area(2)}", "7 6"),
  ("end_block", ["./shop::{code, area}; /* 使う関数 */ //"], [], "{code()} {area(2)}", "7 6"),
  ("alias_lines", ["./shop\n    as s"], [], "{s::code()}", "7"),
  ("one_line", ["./shop::{code}; import ./other::{extra}"], [], "{code()} {extra()}", "7 40"),
  ("same_line", ["./shop::{code}; int own() { return 1; } //"], [], "{code()} {own()}", "7 1"),
  ("after", [], ["int own() { return 1; }", "import ./shop::{code};"], "{code()} {own()}", "7 1"),
  ("commented", ["./shop::{code}", "./other::{extra}; // import ./nowhere;\n/* import ./nowhere; */\n/*\nimport ./nowhere;\n*/ //"], [], "{code()} {extra()}", "7 40"),
  ("mixed", ["./shop::{code, area as wide, LIMIT}"], [], "{code()} {wide(2)} {LIMIT}", "7 6 300"),
  ("twice", ["./shop::{code};\nimport ./shop::{code}", "./shop::{area}"], [], "{code()} {area(2)}", "7 6"),
  ("twice_star", ["./shop::*;\nimport ./shop::*"], [], "{code()} {area(2)}", "7 6"),
  ("twice_whole", ["./shop;\nimport ./shop"], [], "{shop::code()} {shop::area(2)}", "7 6"),
  ("repeated", ["./shop::{code, code}"], [], "{code()}", "7"),
  ("two_names", ["./shop::{code as first, code as second}"], [], "{first()} {second()}", "7 7"),
  ("name_and_alias", ["./shop::{code, code as second}"], [], "{code()} {second()}", "7 7") ]

def layoutCases : List Program :=
  (fileLayouts.flatMap fun (name, shop) => (ways.filter fun (tag, _, _) => ["select", "star", "alias"].contains tag).map fun (tag, imp, pre) =>
    { name := s!"layout_file_{tag}_{name}", files := [("shop", shop)], imports := [imp ["code"]], body := [s!"int r = {pre}code();", say "{r}"], expect := ["7"] }) ++
  -- 同じ行に書いたデストラクタも、消えない
  ((ways.filter fun (tag, _, _) => ["select", "star", "alias"].contains tag).map fun (tag, imp, pre) =>
    { name := s!"layout_file_{tag}_same_line_destructor"
      files := [("shop", ["int closed = 0;", "export struct Door { int id; }", "impl Door { ~self() { closed = closed + self.id; } } export int first() { return 1; }", "export void visit() { Door d = Door{id: 5}; }", "export int count() { return closed; }"])]
      imports := [imp ["visit", "count"]], body := [s!"{pre}visit();", s!"int r = {pre}count();", say "{r}"], expect := ["5"] }) ++
  importLayouts.map fun (name, imports, decls, text, want) =>
    { name := "layout_import_" ++ name, files := [("shop", ["export int code() { return 7; }", "export int area(int n) { return n * 3; }", "export const int LIMIT = 300;"]), ("other", ["export int extra() { return 40; }"])], imports, decls, body := [say text], expect := [want] }

end CmVerify.Items.Cm.Call10
