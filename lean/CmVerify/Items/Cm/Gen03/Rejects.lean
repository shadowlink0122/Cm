import CmVerify.Items.Cm.Gen03.Machine

/-!
# CM-GEN-03 の、コンパイルエラーになるプログラムの検査

- `reject_`: 入れ子の内側の型引数が合わない値、入れ子の段数の違い、型引数の個数の誤り
  - `reject_bare_`: 型引数を書き忘れた型を、宣言の場所ごとに書く
- `accept_`: 同じ宣言と変数を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、文書が形を定めていないので、型検査がエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 全ての検査で共通の宣言 -/
def judgeDecls : List String := [source cellForm, cellImpl, source bothForm, bothImpl, "long open_cells(Cell<Cell<int>> c) { return c.v.n; }", "void fill_cells(Cell<Cell<int> >* c) { c->n = 9; }"]

/-- 全ての検査で共通の変数 -/
def judgeScope : List String := [
  "int i = 3;", "string s = \"six\";", "Cell<int> c1;", "Cell<string> cs;", "Cell<Cell<int>> c2;", "Cell<Cell<string>> c2s;", "Cell<Cell<long>> c2l;", "Cell<Cell<Cell<int>>> c3;",
  "Both<Cell<int>, Cell<string>> p;", "Option<int> oi = Option::Some(4);", "Option<string> os = Option::Some(s);", "Option<Option<int>> ooi = Option::Some(oi);" ]

/-- 型検査の診断（ソースの位置の行を含むので、リンクエラーやコード生成の失敗とは一致しない） -/
def typeError : List String := ["error: ", " --> "]

/-- 拒否される文 -/
def rejected : List (String × String) := [
  ("init_inner", "Cell<Cell<int>> r = c2s;"), ("init_numeric", "Cell<Cell<int>> r = c2l;"), ("init_shallow", "Cell<Cell<int>> r = c1;"), ("init_deep", "Cell<Cell<int>> r = c3;"),
  ("init_swapped", "Both<Cell<string>, Cell<int>> r = p;"), ("init_template", "Cell<Cell<int>> r = p;"),
  ("assign_inner", "c2 = c2s;"), ("assign_shallow", "c2 = c1;"), ("field_inner", "c2.v = cs;"), ("field_leaf", "c2.v.v = s;"), ("field_whole", "c2.v = i;"), ("field_right", "p.b = c1;"),
  ("pass_inner", "long r = open_cells(c2s);"), ("pass_shallow", "long r = open_cells(c1);"), ("pointer_inner", "fill_cells(&c2s);"),
  ("set_inner", "c2.set(cs);"), ("set_leaf", "c2.set(i);"), ("chain", "string r = c2.get().get();"), ("result", "Cell<string> r = c2.get();"),
  ("literal_inner", "Cell<Cell<int>> r = Cell{n: 1, v: Cell{n: 2, v: s, z: 3}, z: 4};"), ("literal_flat", "Cell<Cell<int>> r = Cell{n: 1, v: 2, z: 3};"), ("literal_given", "Cell<Cell<int>> r = Cell<Cell<string>>{n: 1, v: cs, z: 3};"),
  ("few_inner", "Cell<Both<int>> r;"), ("many_inner", "Cell<Cell<int, int>> r;"), ("unknown_inner", "Both<int, Cell<Nope>> r;"),
  ("no_field", "c2.v.nope = 1;"), ("no_method", "c2.get().nope();"),
  ("payload_init", "Option<Option<string>> r = ooi;"), ("payload_inner", "Option<Option<string>> r = Option::Some(oi);"), ("payload_flat", "Option<Option<int>> r = Option::Some(i);"), ("payload_result", "Result<Option<int>, string> r = Result::Ok(os);") ]

/-- 型引数を書き忘れたか、個数を誤った型の宣言（名前、関数の外の宣言、本体の文。関数は呼ばずに、宣言だけで判定する） -/
def miscounted : List (String × List String × List String) :=
  let maybe := "enum Maybe<T> { Just(T), Nothing }"
  [ ("bare_local", [], ["Both r;"]), ("bare_enum", [], ["Option r = Option::Some(i);"]), ("bare_own_enum", [maybe], ["Maybe r = Maybe::Just(i);"]),
    ("bare_field", ["struct Holds { Both p; int n; }"], ["Holds r;"]), ("bare_enum_field", ["struct Holds { Option o; int n; }"], ["Holds r;"]),
    ("bare_parameter", ["int first_of(Both p) { return 1; }"], []), ("bare_enum_parameter", ["bool has(Option o) { return true; }"], []),
    ("bare_result", ["Cell made(int n) { return Cell<int>{n: n, v: 2, z: 3}; }"], []), ("bare_enum_result", ["Option find(int n) { return Option::Some(n); }"], []),
    ("bare_inner", [], ["Cell<Both> r;"]), ("bare_enum_inner", [], ["Cell<Option> r;"]), ("bare_elements", [], ["Cell[] r;"]), ("bare_enum_elements", [], ["Option[2] r;"]),
    ("many_enum", [], ["Option<int, string> r = Option::Some(i);"]), ("few_enum", [], ["Result<int> r = Result::Ok(i);"]), ("many_enum_result", ["Option<int, string> find(int n) { return Option::Some(n); }"], []),
    ("few_enum_inner", [], ["Cell<Result<int>> r;"]) ]

/-- 受け付ける文（名前、文、出力する式、出力） -/
def accepted : List (String × List String × String × String) := [
  ("init", ["Cell<Cell<int>> r = c2;", "r.v.v = 5;", "Both<Cell<int>, Cell<string>> q = p;"], "{r.v.v} {c2.v.v} {q.a.v}", "5 0 0"),
  ("assign", ["cs.v = s;", "c1.v = i;", "c2.v = c1;", "c2s.v = cs;", "p.b = cs;", "c3.v = c2;"], "{c2.v.v} {c2s.v.v} {p.b.v} {c3.v.v.v}", "3 six six 3"),
  ("pass", ["c2.v.n = 8;", "long r = open_cells(c2);", "fill_cells(&c2);"], "{r} {c2.n}", "8 9"),
  ("method", ["c1.set(i);", "c2.set(c1);", "int r = c2.get().get();", "Cell<int> q = c2.get();"], "{r} {q.v}", "3 3"),
  ("literal", ["Cell<Cell<int>> r = Cell{n: 1, v: Cell{n: 2, v: i, z: 3}, z: 4};", "Cell<Cell<string>> q = Cell<Cell<string>>{n: 1, v: cs, z: 3};"], "{r.v.v} {r.z} {q.z}", "3 4 3"),
  ("types", ["Cell<Both<int, string>> r;", "Both<int, Cell<long>> q;", "r.v.b = s;"], "{r.v.b} {q.b.v}", "six 0"),
  ("payload", ["Option<Option<int>> r = ooi;", "Option<Option<string>> q = Option::Some(os);", "Result<Option<int>, string> e = Result::Ok(oi);"], "{r.is_some()} {q.is_some()} {e.is_ok()}", "true true true") ]

def rejectCases : List ExecCase :=
  let mk (n : String) (decls ls : List String) : ExecCase := { name := s!"reject_{n}", decls := judgeDecls ++ decls, body := judgeScope ++ ls, expect := [], ending := .reject typeError }
  rejected.map (fun (n, line) => mk n [] [line]) ++ miscounted.map fun (n, decls, ls) => mk n decls ls

def acceptCases : List ExecCase := accepted.map fun (n, ls, view, out) => { name := s!"accept_{n}", decls := judgeDecls, body := judgeScope ++ ls ++ [say view], expect := lines [out] }

end CmVerify.Items.Cm.Gen03
