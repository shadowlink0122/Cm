import CmVerify.Items.Cm.Gen02.Methods

/-!
# CM-GEN-02 の、コンパイルエラーになるプログラムの検査

- `reject_`: 特殊化した型に合わない値、型引数の個数の誤り、無い型や無いメンバの使用
- `accept_`: 同じ宣言と変数を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、文書が形を定めているもの（メソッドの実引数）だけを照合し、そのほかは、型検査がエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 全ての検査で共通の宣言 -/
def judgeDecls : List String := [
  "struct Spot { int x; long y; }", "struct Crate<T> { T v; int n; }", "struct Twin<A, B> { A first; B second; }", "typedef Meters = long;",
  fn "impl<T> Crate<T>" ["T get() { return self.v; }", "void set(T v) { self.v = v; }", "bool holds(Crate<T> other) { return other.n == self.n; }", "static Crate<T> of(T v) { Crate<T> c; c.v = v; return c; }"],
  "long open_long(Crate<long> c) { return c.v; }", "void fill_long(Crate<long>* c) { c->v = 9; }", "Crate<long> give_long(Crate<long> c) { return c; }" ]

/-- 全ての検査で共通の変数 -/
def judgeScope : List String := [
  "int i = 3;", "long l = 40;", "string s = \"six\";", "Spot p = Spot{x: 8, y: 9};",
  "Crate<int> ci;", "ci.set(14);", "Crate<long> cl;", "cl.set(15);", "Crate<string> cs;", "cs.set(\"ab\");", "Crate<Spot> cp;", "cp.set(p);",
  "Twin<int, string> t;", "t.first = 16;", "t.second = \"cd\";", "Crate<Meters> cm;", "cm.v = 17;" ]

/-- 型検査の診断（ソースの位置の行を含むので、リンクエラーやコード生成の失敗とは一致しない） -/
def typeError : List String := ["error: ", " --> "]

/-- 拒否される文（名前、文、診断に含まれる文字列） -/
def rejected : List (String × String × List String) :=
  let argument := typeError ++ ["Argument type mismatch in method call"]
  [ ("set_string", "ci.set(s);", argument), ("set_text", "ci.set(\"two\");", argument), ("set_struct", "ci.set(p);", argument), ("set_int_for_string", "cs.set(i);", argument), ("set_int_for_struct", "cp.set(i);", argument),
    ("set_other", "cl.set(cs);", argument), ("method_other", "bool r = ci.holds(cl);", argument), ("static_string", "Crate<int> r = Crate<int>::of(s);", typeError),
    ("set_none", "ci.set();", typeError), ("set_two", "ci.set(1, 2);", typeError), ("get_argument", "int r = ci.get(1);", typeError),
    ("result", "string r = ci.get();", typeError), ("result_struct", "int r = cp.get();", typeError),
    ("field_string", "ci.v = s;", typeError), ("field_int_for_string", "cs.v = i;", typeError), ("field_struct", "ci.v = p;", typeError), ("field_second", "t.second = i;", typeError), ("field_read", "string r = t.first;", typeError),
    ("literal_string", "Crate<int> r = Crate{v: s, n: 1};", typeError), ("literal_bare", "Crate<int> r = {v: s, n: 1};", typeError), ("literal_given", "Crate<int> r = Crate<int>{v: s, n: 1};", typeError),
    ("literal_int_for_string", "Crate<string> r = Crate{v: i, n: 1};", typeError), ("literal_second", "Twin<int, string> r = Twin{first: 1, second: i};", typeError), ("literal_field", "Crate<int> r = Crate{v: 1, m: 1};", typeError),
    ("literal_other", "Crate<int> r = Crate<string>{v: s, n: 1};", typeError),
    ("assign_other", "cl = ci;", typeError), ("init_other", "Crate<long> r = ci;", typeError), ("init_template", "Twin<int, long> r = ci;", typeError), ("init_swapped", "Twin<string, int> r = t;", typeError),
    ("pass_other", "long r = open_long(ci);", typeError), ("pass_string", "long r = open_long(cs);", typeError), ("pass_value", "long r = open_long(l);", typeError), ("pointer_other", "fill_long(&ci);", typeError),
    ("pointer_init", "Crate<long>* r = &ci;", typeError), ("return_other", "Crate<int> r = give_long(cl);", typeError), ("slice_other", "Crate<long>[] r; r.push(ci);", typeError),
    ("few", "Twin<int> r;", typeError), ("many", "Crate<int, int> r;", typeError), ("without", "Twin r;", typeError), ("unknown", "Twin<int, Nope> r;", typeError), ("unknown_only", "Crate<Nope> r;", typeError),
    ("unknown_inner", "Crate<Twin<int, Nope> > r;", typeError), ("few_inner", "Crate<Twin<int> > r;", typeError), ("not_generic", "Spot<int> r;", typeError),
    ("no_method", "ci.nope();", typeError), ("no_field", "ci.nope = 1;", typeError), ("no_field_read", "int r = ci.nope;", typeError), ("no_static", "int r = Crate<int>::nope(1);", typeError),
    ("alias_string", "cm.set(s);", typeError), ("alias_field", "cm.v = s;", typeError), ("alias_other", "Crate<Meters> r = ci;", typeError) ]

/-- 受け付ける文（名前、文、出力する式、出力） -/
def accepted : List (String × List String × String × String) := [
  ("set", ["ci.set(i);", "cs.set(s);", "cp.set(p);", "cl.set(l);"], "{ci.v} {cs.v} {cp.v.x} {cp.v.y} {cl.v}", "3 six 8 9 40"),
  ("holds", ["ci.n = 4;", "Crate<int> o;", "o.n = 4;", "bool r = ci.holds(o);"], "{r}", "true"),
  ("static", ["Crate<int> r = Crate<int>::of(i);", "Crate<string> q = Crate<string>::of(s);"], "{r.v} {r.n} {q.v} {q.n}", "3 0 six 0"),
  ("result", ["int r = ci.get();", "string q = cs.get();", "Spot o = cp.get();"], "{r} {q} {o.x} {o.y}", "14 ab 8 9"),
  ("field", ["ci.v = i;", "cs.v = s;", "t.second = s;", "string r = t.second;", "int q = t.first;"], "{ci.v} {cs.v} {r} {q}", "3 six six 16"),
  ("literal", ["Crate<int> a = Crate{v: i, n: 1};", "Crate<string> b = {v: s, n: 2};", "Crate<Spot> c = Crate<Spot>{v: p, n: 3};", "Twin<int, string> d = Twin{first: 1, second: s};"], "{a.v} {a.n} {b.v} {b.n} {c.v.y} {c.n} {d.first} {d.second}", "3 1 six 2 9 3 1 six"),
  ("assign", ["Crate<long> r = cl;", "r.v = 5;", "cl = r;", "Twin<int, string> q = t;"], "{cl.v} {q.first} {q.second}", "5 16 cd"),
  ("pass", ["long r = open_long(cl);", "fill_long(&cl);", "Crate<long> q = give_long(cl);", "Crate<long>* o = &cl;"], "{r} {cl.v} {q.v} {o->v}", "15 9 9 9"),
  ("slice", ["Crate<long>[] r;", "r.push(cl);"], "{r.len()} {r[0].v}", "1 15"),
  ("types", ["Twin<int, Spot> r;", "Crate<Twin<int, string> > q;", "q.v = t;"], "{r.first} {r.second.y} {q.v.first} {q.v.second}", "0 0 16 cd"),
  ("alias", ["cm.v = l;", "Crate<long> r = cm;"], "{cm.v} {r.v}", "40 40") ]

def rejectCases : List ExecCase := rejected.map fun (n, line, diags) => { name := s!"reject_{n}", decls := judgeDecls, body := judgeScope ++ [line], expect := [], ending := .reject diags }

def acceptCases : List ExecCase := accepted.map fun (n, ls, view, out) => { name := s!"accept_{n}", decls := judgeDecls, body := judgeScope ++ ls ++ [say view], expect := lines [out] }

end CmVerify.Items.Cm.Gen02
