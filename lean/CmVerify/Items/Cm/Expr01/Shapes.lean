import CmVerify.Items.Cm.Expr01.Pairs

/-!
# CM-EXPR-01 の、後置の式、代入、増減、`is` を含む式

- `near_`: 後置の式（`xs[1]`、`s.n`、`s.get()`、`twice(3)` など）と、間接参照（`*p`）を、括弧なしで演算子の隣に置いた式
- `first_`: 三項演算子の真の枝（`?` の直後）に、括弧なしで置いた式
- `set_`: 複合代入の右辺に、括弧なしで演算を書いた文（`a -= b - c;` は、`a - (b - c)` を入れる）
- `write_`: 値を手で書いた式（代入の連鎖、`++` と `--`、`is`、入れ子の添字と呼び出し）
- `plus_`: 単項の `+`

`near_` の値は、後置の式の値を葉にした木から求める。
後置の式の値は、関数の先頭で宣言した変数の値から、手で求めて書く。
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Gen.Constant (litLeaf lineOf printOf)
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/-- 後置の式の検査で使う型と関数 -/
def nearDecls : List String := [
  "struct Cell { int n; bool on; int[3] xs; bool[2] fs; int* p; }",
  "impl Cell {\n    int get() { return self.n; }\n    int more(int k) { return self.n + k; }\n    bool even() { return self.n % 2 == 0; }\n}",
  "int twice(int v) { return v * 2; }",
  "bool flip(bool v) { return !v; }" ]

/-- 後置の式の検査で使う変数 -/
def nearSetup : List String := [
  "int[3] xs = [10, 20, 30];",
  "bool[2] fs = [true, false];",
  "Cell s = Cell{n: 6, on: true, xs: [1, 2, 3], fs: [false, true], p: &xs[0]};",
  "Cell* q = &s;",
  "int* p = &xs[1];",
  "int** pp = &p;",
  "bool* g = &fs[0];" ]

/-- `int` の後置の式と間接参照（名前、書き方、値） -/
def nearInts : List (String × String × Int) := [
  ("index", "xs[1]", 20), ("field", "s.n", 6), ("field_index", "s.xs[2]", 3), ("arrow", "q->n", 6), ("arrow_index", "q->xs[1]", 2),
  ("call", "twice(3)", 6), ("method", "s.get()", 6), ("method_arg", "s.more(4)", 10), ("arrow_method", "q->get()", 6),
  ("deref", "*p", 20), ("deref_deref", "**pp", 20), ("deref_field", "*s.p", 10), ("deref_arrow", "*q->p", 10), ("deref_address", "*&xs[2]", 30),
  ("index_expr", "xs[4 - 1 * 2]", 30), ("call_expr", "twice(1 + 2)", 6), ("call_if", "twice(true ? 3 : 4)", 6) ]

/-- `bool` の後置の式と間接参照 -/
def nearBools : List (String × String × Bool) := [
  ("index", "fs[1]", false), ("field", "s.on", true), ("field_index", "s.fs[1]", true), ("arrow", "q->on", true),
  ("call", "flip(true)", false), ("method", "s.even()", true), ("arrow_method", "q->even()", true), ("deref", "*g", true) ]

/-- `int` の後置の式を置く場所（`a` と `b` は `int`、`c` は `bool` の仮引数） -/
def intPlaces : List (Tok → List Tok) :=
  (Infix.ariths ++ Infix.cmps).flatMap (fun o => [fun x => [x, op o, var "a"], fun x => [var "a", op o, x]]) ++ [
    fun x => [.sym "-", x], fun x => [.sym "~", x], fun x => [.sym "-", x, .sym "*", var "a"],
    fun x => [x, .asTy (.int .long), .sym "+", var "a"], fun x => [.sym "-", x, .asTy (.int .long)],
    fun x => [var "c", .sym "?", var "b", .sym ":", x] ]

/-- `bool` の後置の式を置く場所 -/
def boolPlaces : List (Tok → List Tok) :=
  ([.land, .lor, .cmp .eq, .cmp .ne] : List Infix).flatMap (fun o => [fun x => [x, op o, var "c"], fun x => [var "c", op o, x]]) ++ [
    fun x => [.sym "!", x], fun x => [.sym "!", x, .sym "&&", var "c"],
    fun x => [x, .sym "?", var "a", .sym ":", var "b"], fun x => [.sym "!", x, .asTy (.int .int)] ]

/-- `a`、`b`、`c` に入れる値 -/
def nearArgs : List (List Expr) := [[i 3, i 4, .bool true], [i (-5), i 2, .bool false]]

/-- 1つの後置の式を全ての場所に置いた値を、順に出力する検査 -/
def nearCase (name : String) (x : Tok) (places : List (Tok → List Tok)) : ExecCase :=
  let trees := places.map fun toks => (text (toks x), parse (toks x))
  let rowTy := fun (e : Option Expr) => (nearArgs.findSome? fun as => match Form.valueOf e as with | .val v => tyOf v | _ => none).getD (.int .int)
  let shown := trees.zipIdx.flatMap fun ((src, e), k) => [s!"{(rowTy e).name} r{k} = {src};", printOf (rowTy e) s!"r{k}"]
  { name
    decls := nearDecls ++ [s!"void {name}(int a, int b, bool c) \{\n" ++ String.join ((nearSetup ++ shown).map fun l => s!"    {l}\n") ++ "}"]
    body := nearArgs.map fun as => s!"{name}({", ".intercalate (as.map litLeaf)});"
    expect := nearArgs.flatMap fun as => trees.map fun (src, e) => lineOf (rowTy e) s!"`{src}`（{", ".intercalate (as.map litLeaf)}）" (Form.valueOf e as) }

def nearCases : List ExecCase :=
  nearInts.map (fun (n, s, v) => nearCase s!"near_int_{n}" (.atom s (i v)) intPlaces) ++
  nearBools.map (fun (n, s, v) => nearCase s!"near_bool_{n}" (.atom s (.bool v)) boolPlaces)

/-- `?` の直後に置いた、後置の式と間接参照 -/
def firstCases : List ExecCase :=
  nearInts.map (fun (n, s, v) => nearCase s!"first_int_{n}" (.atom s (i v)) [fun x => [var "c", .sym "?", x, .sym ":", var "b"]]) ++
  nearBools.map (fun (n, s, v) => nearCase s!"first_bool_{n}" (.atom s (.bool v)) [fun x => [var "c", .sym "?", x, .sym ":", var "c"]])

/-- `?` の直後に置いた、アドレスを取る式、前置の `++`、`sizeof`、`self`（名前、トップレベルの宣言、文、出力する文字列、期待する行） -/
def firstWritten : List ExecCase := [
  ("address", [], ["int* r = t ? &a : &b;"], "{*r}", "7"),
  ("before", [], ["int r = t ? ++a : b;"], "{r} {a}", "8 8"),
  ("sizeof", [], ["int r = (t ? sizeof(a) : 0) as int;"], "{r}", "4"),
  ("self", ["struct Pick { int n; }", "impl Pick {\n    int get(bool c) { return c ? self.n : 0; }\n}"], ["Pick v = Pick{n: 6};", "int r = v.get(t);"], "{r}", "6")
].map fun (n, decls, stmts, shown, want) =>
  { name := s!"first_{n}", decls, body := ["int a = 7;", "int b = 3;", "bool t = true;"] ++ stmts ++ [s!"println(\"{shown}\");"], expect := [.exact want (" ".intercalate stmts)] }

/-- 複合代入の右辺に書く式（名前、変数の型、字句） -/
def rights : List (String × List Kind × List Tok) :=
  Infix.ariths.map (fun o => (o.name, [int, int], [var "b", op o, var "c"])) ++ [
    ("neg", [int], [.sym "-", var "b"]), ("cast", [big], [var "b", .asTy (.int .utiny)]),
    ("if", [bool, int, int], [var "b", .sym "?", var "c", .sym ":", var "d"]) ]

/-- `a op= 右辺;` の後の `a` の値を返す関数 -/
def setForm (o : Infix) (right : String × List Kind × List Tok) : Option Form :=
  (parse right.2.2).map fun r =>
    { name := s!"set_{o.name}_{right.1}", kinds := int :: right.2.1, toks := [var "a"]
      setup := [s!"a {o.symbol}= {text right.2.2};"], meaning := some (o.join (.ref "a") r)
      other := match r with
        | .bin p b c => some (.bin p (o.join (.ref "a") b) c)
        | _ => none }

/-- 複合代入の検査 -/
def setCases : List ExecCase := Infix.ariths.map fun o => formCase s!"set_{o.name}" (rights.filterMap (setForm o))

/-- 値を手で書いた式（名前、式の前に置く文、出力する文字列、期待する行） -/
def written : List (String × List String × String × String) := [
  ("chain", ["int m = 0;", "int n = 0;", "int k = 0;", "k = m = n = a + 1;"], "{m} {n} {k}", "8 8 8"),
  ("chain_add", ["int m = 1;", "int n = 2;", "m += n -= a;"], "{m} {n}", "-4 -5"),
  ("chain_set", ["int m = 3;", "int n = 2;", "m = n *= a - 1;"], "{m} {n}", "12 12"),
  ("set_or", ["bool m = false;", "m = a > b || t && !t;"], "{m}", "true"),
  ("set_if", ["int m = 0;", "m = a < b ? 4 : 5;"], "{m}", "5"),
  ("set_if_chain", ["int m = 0;", "m = a < b ? 4 : a == 7 ? 6 : 5;"], "{m}", "6"),
  ("before_add", ["int m = 1;", "int r = ++m + 1;"], "{r} {m}", "3 2"),
  ("after_add", ["int m = 1;", "int r = m++ + 1;"], "{r} {m}", "2 2"),
  ("before_mul", ["int m = 3;", "int r = --m * 2;"], "{r} {m}", "4 2"),
  ("after_mul", ["int m = 3;", "int r = m-- * 2;"], "{r} {m}", "6 2"),
  ("neg_after", ["int m = 3;", "int r = -m++;"], "{r} {m}", "-3 4"),
  ("neg_before", ["int m = 3;", "int r = -++m;"], "{r} {m}", "-4 4"),
  ("bnot_after", ["int m = 3;", "int r = ~m--;"], "{r} {m}", "-4 2"),
  ("after_eq", ["int m = 3;", "bool r = m++ == 3;"], "{r} {m}", "true 4"),
  ("after_cast", ["int m = 300;", "utiny r = m++ as utiny;"], "{r} {m}", "44 301"),
  ("sub_before", ["int m = 3;", "int r = a - --m;"], "{r} {m}", "5 2"),
  ("sub_neg", ["int r = a - -b;"], "{r}", "10"),
  ("after_index", ["int m = 1;", "int r = xs[m++];"], "{r} {m}", "20 2"),
  ("before_index", ["int m = 1;", "int r = xs[++m];"], "{r} {m}", "30 2"),
  ("index_before", ["int r = ++xs[1];"], "{r} {xs[1]}", "21 21"),
  ("index_after", ["int r = xs[1]-- * 2;"], "{r} {xs[1]}", "40 19"),
  ("field_before", ["int r = ++s.n;"], "{r} {s.n}", "7 7"),
  ("field_after", ["int r = s.n++ * 2;"], "{r} {s.n}", "12 7"),
  ("arrow_before", ["int r = -++q->n;"], "{r} {s.n}", "-7 7"),
  ("deref_before", ["int r = ++*p * 2;"], "{r} {xs[1]}", "42 21"),
  ("deref_set", ["*p = *p * 2 + 1;"], "{xs[1]}", "41"),
  ("deref_add", ["*p += *p * 2;"], "{xs[1]}", "60"),
  ("deref_index", ["int r = *(p + 1);"], "{r}", "30"),
  ("index_index", ["int r = xs[s.xs[0]] - xs[s.xs[1]];"], "{r}", "-10"),
  ("call_call", ["int r = twice(twice(b) - 1) + 1;"], "{r}", "11"),
  ("method_method", ["int r = s.more(s.get()) * s.more(-s.n);"], "{r}", "0"),
  ("is_and", ["int | string u = 5;", "bool r = u is int && t;"], "{r}", "true"),
  ("is_not", ["int | string u = 5;", "bool r = !(u is string);"], "{r}", "true"),
  ("is_eq", ["int | string u = 5;", "bool r = u is string == t;"], "{r}", "false"),
  ("is_if", ["int | string u = 5;", "int r = u is string ? 1 : 2;"], "{r}", "2") ]

def writtenCase (w : String × List String × String × String) : ExecCase :=
  { name := s!"write_{w.1}", decls := nearDecls
    body := ["{"] ++ ((["int a = 7;", "int b = 3;", "bool t = true;"] ++ nearSetup ++ w.2.1 ++ [s!"println(\"{w.2.2.1}\");"]).map ("    " ++ ·)) ++ ["}"]
    expect := [.exact w.2.2.2 (" ".intercalate w.2.1)] }

def writtenCases : List ExecCase := written.map writtenCase

/-- 単項の `+` の式 -/
def plusForms : List Form := [
  { name := "plus_var", kinds := [int], toks := [.sym "+", var "a"] },
  { name := "plus_literal", kinds := [], toks := [.sym "+", .atom "5" (i 5)] },
  { name := "plus_front_mul", kinds := [int, int], toks := [.sym "+", var "a", .sym "*", var "b"] },
  { name := "plus_back_sub", kinds := [int, int], toks := [var "a", .sym "-", .sym "+", var "b"] },
  { name := "plus_neg", kinds := [int], toks := [.sym "-", .sym "+", var "a"] } ]

def plusCases : List ExecCase := plusForms.map fun f => formCase f.name [f]

/-- 1件だけのまとまりにする検査（今のコンパイラがコンパイルできない式を含む） -/
def lonelyCases : List ExecCase := firstCases ++ firstWritten ++ plusCases

end CmVerify.Items.Cm.Expr01
