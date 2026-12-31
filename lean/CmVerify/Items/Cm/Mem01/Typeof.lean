import CmVerify.Item

/-!
# CM-MEM-01 のうち、`typeof(式)` を型として書く検査

`docs/design/cm_grammar.md` は、`typeof(式)`（式の型）を、型の書き方の1つにしている。
型を書ける場所のそれぞれに `typeof` を書き、式の型を直接書いたときと同じ大きさで、値が読み書きされることを確かめる。

- `typeof_<場所>_<型>`: 型を書く場所と、式の型
- `typeof_from_<式>`: `typeof` の中に書く式
-/

namespace CmVerify.Items.Cm.Mem01

/-- 式の型と、その型のグローバル変数、入れる値、出力する文字列 -/
structure Origin where
  tag : String
  type : String
  decls : List String
  /-- `typeof` の中に書く変数 -/
  name : String
  value : String × String
  /-- 値 `#` を文字列の補間に書く形 -/
  shown : String := "{#}"

def spotDecl := "struct Spot { int x; long y; }"

def origins : List Origin := [
  { tag := "utiny", type := "utiny", decls := ["utiny of_utiny = 1;"], name := "of_utiny", value := ("200", "200") },
  { tag := "long", type := "long", decls := ["long of_long = 1;"], name := "of_long", value := ("5000000009", "5000000009") },
  { tag := "double", type := "double", decls := ["double of_double = 1.5;"], name := "of_double", value := ("2.25", "2.25") },
  { tag := "string", type := "string", decls := ["string of_string = \"a\";"], name := "of_string", value := ("\"xyz\"", "xyz") },
  { tag := "struct", type := "Spot", decls := [spotDecl, "Spot of_struct = Spot{x: 1, y: 2};"], name := "of_struct", value := ("Spot{x: 3, y: 5000000009}", "3 5000000009"), shown := "{#.x} {#.y}" } ]

/-- 型を書く場所。`#T` は `typeof(…)`、`#R` は式の型、`#V` は値、`#N` は検査ごとの名前、`#S<式>` は値の出力 -/
structure TypePlace where
  name : String
  /-- 型を5つとも確かめる（偽なら `long` と `string` だけ） -/
  every : Bool := false
  decls : List String := []
  body : List String

def typePlaces : List TypePlace := [
  { name := "local", every := true, body := ["#T a = #V;", "#S<a>;"] },
  { name := "const", every := true, body := ["const #T a = #V;", "#S<a>;"] },
  { name := "static", body := ["static #T a = #V;", "#S<a>;"] },
  { name := "global", decls := ["#T g_#N = #V;"], body := ["#S<g_#N>;"] },
  { name := "slice", every := true, body := ["#T[] a = [];", "a.push(#V);", "#S<a[0]>;"] },
  { name := "array", body := ["#T[2] a = [#V, #V];", "#S<a[1]>;"] },
  { name := "pointer", every := true, body := ["#R x = #V;", "#T* p = &x;", "#S<(*p)>;"] },
  { name := "cast", every := true, body := ["#R x = #V;", "#S<(x as #T)>;"] },
  { name := "field", every := true, decls := ["struct Row_#N { int k; #T item; }"], body := ["Row_#N r = Row_#N{k: 1, item: #V};", "#S<r.item>;"] },
  { name := "option", every := true, body := ["Option<#T> o = Option::Some(#V);", "match (o) {", "    Option::Some(x) => #S<x>,", "    Option::None => println(\"none\"),", "}"] },
  { name := "generic", decls := ["struct Crate<T> { int k; T item; }"], body := ["Crate<#T> c;", "c.k = 1;", "c.item = #V;", "#S<c.item>;"] },
  { name := "type_argument", decls := ["<T> T same_value(T x) { return x; }"], body := ["#R a = same_value<#T>(#V);", "#S<a>;"] },
  { name := "parameter", decls := ["void take_#N(#T x) { #S<x>; }"], body := ["take_#N(#V);"] },
  { name := "result", decls := ["#T make_#N() { return #V; }"], body := ["#S<make_#N()>;"] },
  { name := "method", decls := ["struct Tool_#N { int k; }", "impl Tool_#N {\n    #T pass(#T x) { return x; }\n}"], body := ["Tool_#N t;", "#R a = t.pass(#V);", "#S<a>;"] },
  { name := "typedef", decls := ["typedef Named#N = #T;"], body := ["Named#N a = #V;", "#S<a>;"] },
  { name := "payload", decls := ["enum Pack_#N { Empty, Full(#T) }"], body := ["Pack_#N p = Pack_#N::Full(#V);", "match (p) {", "    Pack_#N::Full(x) => #S<x>,", "    Pack_#N::Empty => println(\"empty\"),", "}"] },
  { name := "lambda", body := ["void*(#R) f = (#T x) => { #S<x>; };", "f(#V);"] } ]

/-- `#S<式>` を、値を出力する補間に置き換える -/
def printed (o : Origin) (s : String) : String :=
  match s.splitOn "#S<" with
  | [head, rest] => match rest.splitOn ">" with
    | expr :: more => head ++ "println(\"" ++ o.shown.replace "#" expr ++ "\")" ++ ">".intercalate more
    | [] => s
  | _ => s

def typeofCase (p : TypePlace) (o : Origin) : ExecCase :=
  let id := s!"{p.name}_{o.tag}"
  let put (s : String) := ((((printed o s).replace "#T" s!"typeof({o.name})").replace "#R" o.type).replace "#V" o.value.1).replace "#N" id
  { name := s!"typeof_{id}", decls := o.decls ++ p.decls.map put, body := p.body.map put, expect := [.exact o.value.2 "書いた値"] }

/-- `typeof` の中に書く式（どれも `long` になる） -/
def fromCases : List ExecCase :=
  let one (name expr : String) (decls : List String := []) (before : List String := []) : ExecCase :=
    { name := s!"typeof_from_{name}", decls, body := before ++ [s!"typeof({expr}) a = 5000000009;", "a = a + 1;", "println(\"{a} {__sizeof__(a)}\");"], expect := [.exact "5000000010 8" "`long` の値と大きさ"] }
  [ one "local" "x" [] ["long x = 1;"],
    one "field" "s.y" [spotDecl] ["Spot s = Spot{x: 1, y: 2};"],
    one "element" "xs[0]" [] ["long[2] xs = [1, 2];"],
    one "slice_element" "xs[0]" [] ["long[] xs = [1, 2];"],
    one "pointed" "*p" [] ["long x = 1;", "long* p = &x;"],
    one "call" "from_call()" ["long from_call() { println(\"called\"); return 1; }"],
    one "add" "x + 1" [] ["long x = 1;"],
    one "mixed" "k + x" [] ["int k = 1;", "long x = 1;"],
    one "cast" "k as long" [] ["int k = 1;"],
    one "method" "t.wide()" ["struct FromTool { int k; }", "impl FromTool {\n    long wide() { return 1; }\n}"] ["FromTool t;"] ]

/-- 今の `cm` で、同じプログラムの他の検査を巻き込む（コンパイルできない）形 -/
def typeofAlone (c : ExecCase) : Bool :=
  ["array", "generic", "global", "lambda", "method", "parameter", "payload", "result", "static", "type_argument", "typedef"].any (fun p => c.name.startsWith s!"typeof_{p}_") ||
  ["field", "option"].any fun p => c.name == s!"typeof_{p}_struct"

def typeofCases : List ExecCase := typePlaces.flatMap (fun p => (origins.filter fun o => p.every || ["long", "string"].contains o.tag).map (typeofCase p)) ++ fromCases

end CmVerify.Items.Cm.Mem01
