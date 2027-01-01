import CmVerify.Item

/-!
# CM-MEM-08 のうち、ローカル変数のアドレスを、その変数より長く生きる場所へ持ち出す形の検査

`docs/tutorials/ja/types/lifetimes.md` の「スコープルール」は、ローカル変数のアドレスを、その変数より長く生きる場所へ持ち出すコードを、コンパイルエラーとしている。
変数を宣言する場所だけが違う2つの形を、対にして確かめる。

- `reject_escape_<入れる先>`、`accept_escape_<入れる先>`: 内側のブロックの変数のアドレスを外側の入れ物へ入れたものと、変数を外側で宣言したもの（入れ物がグローバル変数か `static` 変数なら、外側で宣言しても足りないので、作らない）
- `accept_static_<入れる先>`: 内側のブロックの変数を、`static` にしたもの（ブロックを抜けても破棄されない）
- `reject_carry_<返す値>`、`accept_carry_<返す値>`: ローカル変数のアドレスを包んだ値を返すものと、`static` の変数にしたもの（同じ文書は、`static` 変数のアドレスを `return` できるとしている）
-/

namespace CmVerify.Items.Cm.Mem08

/-- アドレスを入れる先。`#N` は検査ごとの名前 -/
structure Sink where
  name : String
  /-- 関数の外の宣言 -/
  decls : List String := []
  /-- 入れ物の宣言 -/
  outer : List String
  /-- アドレスを入れる文 -/
  store : List String
  /-- 入れたアドレスの先の値を読む式 -/
  read : String
  /-- アドレスを取る変数の宣言 -/
  value : String := "int x = 5;"
  /-- 入れ先が関数より長く生きる（変数を外側で宣言しても、入れ先のほうが長く生きる） -/
  lasting : Bool := false

def holderDecl := "struct Holder { int* p; int k; }"
def outerDecl := "struct Shell { int k; Holder h; }"
def partDecl := "struct Part { int k; int n; }"
def packDecl := "enum Pack { Empty, Full(int*) }"
def emptyHolder := "Holder h = Holder{p: null as int*, k: 1};"
def twoPointers := "[null as int*, null as int*]"

def sinks : List Sink := [
  { name := "variable", outer := ["int* r = null as int*;"], store := ["r = &x;"], read := "*r" },
  { name := "variable_field", decls := [partDecl], outer := ["int* r = null as int*;"], store := ["r = &x.n;"], read := "*r", value := "Part x = Part{k: 1, n: 5};" },
  { name := "variable_element", outer := ["int* r = null as int*;"], store := ["r = &x[1];"], read := "*r", value := "int[2] x = [1, 5];" },
  { name := "field", decls := [holderDecl], outer := [emptyHolder], store := ["h.p = &x;"], read := "*h.p" },
  { name := "field_arrow", decls := [holderDecl], outer := [emptyHolder, "Holder* q = &h;"], store := ["q->p = &x;"], read := "*h.p" },
  { name := "field_inner", decls := [holderDecl, outerDecl], outer := ["Shell s = Shell{k: 1, h: Holder{p: null as int*, k: 1}};"], store := ["s.h.p = &x;"], read := "*s.h.p" },
  { name := "element", outer := [s!"int*[2] a = {twoPointers};"], store := ["a[1] = &x;"], read := "*a[1]" },
  { name := "slice_element", outer := [s!"int*[] a = {twoPointers};"], store := ["a[1] = &x;"], read := "*a[1]" },
  { name := "push", outer := ["int*[] a = [];"], store := ["a.push(&x);"], read := "*a[0]" },
  { name := "pointed", outer := ["int* r = null as int*;", "int** out = &r;"], store := ["*out = &x;"], read := "*r" },
  { name := "literal", decls := [holderDecl], outer := [emptyHolder], store := ["h = Holder{p: &x, k: 2};"], read := "*h.p" },
  { name := "array_literal", outer := [s!"int*[2] a = {twoPointers};"], store := ["a = [&x, &x];"], read := "*a[1]" },
  { name := "payload", decls := [packDecl], outer := ["Pack k = Pack::Empty;"], store := ["k = Pack::Full(&x);"], read := "match (k) { Pack::Full(p) => *p, Pack::Empty => -1 }" },
  { name := "part_field", decls := [holderDecl, partDecl], outer := [emptyHolder], store := ["h.p = &x.n;"], read := "*h.p", value := "Part x = Part{k: 1, n: 5};" },
  { name := "part_element", decls := [holderDecl], outer := [emptyHolder], store := ["h.p = &x[1];"], read := "*h.p", value := "int[2] x = [1, 5];" },
  { name := "global", decls := ["int* g_#N = null as int*;"], outer := [], store := ["g_#N = &x;"], read := "*g_#N", lasting := true },
  { name := "global_field", decls := [holderDecl, "Holder g_#N = Holder{p: null as int*, k: 1};"], outer := [], store := ["g_#N.p = &x;"], read := "*g_#N.p", lasting := true },
  { name := "static_field", decls := [holderDecl], outer := ["static Holder h = Holder{p: null as int*, k: 1};"], store := ["h.p = &x;"], read := "*h.p", lasting := true } ]

/-- 変数の宣言の書き方 -/
inductive Origin where
  | inner
  | outer
  | static
  deriving BEq

def Sink.case (s : Sink) (block : String × String) (origin : Origin) : ExecCase :=
  let id := s!"{s.name}{block.1}"
  let put (l : String) := l.replace "#N" id
  let form := match origin with | .inner => "reject_escape" | .outer => "accept_escape" | .static => "accept_static"
  let inside := match origin with | .inner => [s.value] | .outer => [] | .static => ["static " ++ s.value]
  { name := s!"{form}_{id}", decls := s.decls.map put
    body := (s.outer ++ (if origin == .outer then [s.value] else []) ++ [block.2] ++ inside ++ s.store ++ ["}", s!"int seen = {s.read};", "println(\"{seen}\");"]).map put
    expect := if origin == .inner then [] else [.exact "5" "指す先の値"], ending := if origin == .inner then .reject ["error: ", " --> "] else .normal }

def Sink.cases (s : Sink) (block : String × String) : List ExecCase := (if s.lasting then [] else [s.case block .outer]) ++ [s.case block .static, s.case block .inner]

/-- スコープの深さが同じでも、`static` のポインタ変数は、ローカル変数より長く生きる -/
def sameLevel (inner : Bool) : ExecCase :=
  { name := s!"{if inner then "reject" else "accept"}_escape_same_level"
    decls := [s!"int peek_level(bool set) \{\n    static int* r = null as int*;\n    {if inner then "" else "static "}int x = 5;\n    if (set) \{ r = &x; }\n    return *r;\n}"]
    body := ["int seen = peek_level(true);", "println(\"{seen}\");"], expect := if inner then [] else [.exact "5" "指す先の値"], ending := if inner then .reject ["error: ", " --> "] else .normal }

/-- 返す値にアドレスを包む形 -/
def carriers : List Sink := [
  { name := "literal", decls := [holderDecl], outer := ["Holder"], store := ["return Holder{p: &x, k: 1};"], read := "*r.p" },
  { name := "bare_literal", decls := [holderDecl], outer := ["Holder"], store := ["return {p: &x, k: 1};"], read := "*r.p" },
  { name := "inner_literal", decls := [holderDecl, outerDecl], outer := ["Shell"], store := ["return Shell{k: 1, h: Holder{p: &x, k: 1}};"], read := "*r.h.p" },
  { name := "option", outer := ["Option<int*>"], store := ["return Option::Some(&x);"], read := "match (r) { Option::Some(p) => *p, Option::None => -1 }" },
  { name := "payload", decls := [packDecl], outer := ["Pack"], store := ["return Pack::Full(&x);"], read := "match (r) { Pack::Full(p) => *p, Pack::Empty => -1 }" },
  { name := "slice", outer := ["int*[]"], store := ["return [&x, &x];"], read := "*r[1]" },
  { name := "part_field", decls := [holderDecl, partDecl], outer := ["Holder"], store := ["return Holder{p: &x.n, k: 1};"], read := "*r.p", value := "Part x = Part{k: 1, n: 5};" },
  { name := "part_element", decls := [holderDecl], outer := ["Holder"], store := ["return Holder{p: &x[1], k: 1};"], read := "*r.p", value := "int[2] x = [1, 5];" },
  { name := "field_set", decls := [holderDecl], outer := ["Holder"], store := ["Holder h = Holder{p: null as int*, k: 1};", "h.p = &x;", "return h;"], read := "*r.p" } ]

def Sink.carried (s : Sink) (inner : Bool) : ExecCase :=
  let type := s.outer.headD "int"
  { name := s!"{if inner then "reject" else "accept"}_carry_{s.name}"
    decls := s.decls ++ [s!"{type} carry_{s.name}() \{\n    {if inner then "" else "static "}{s.value}\n    " ++ "\n    ".intercalate s.store ++ "\n}"]
    body := [s!"{type} r = carry_{s.name}();", s!"int seen = {s.read};", "println(\"{seen}\");"]
    expect := if inner then [] else [.exact "5" "指す先の値"], ending := if inner then .reject ["error: ", " --> "] else .normal }

/-- 内側のブロックの種類（全ての入れ先は単独のブロックで、代表の3つは、ほかのブロックでも確かめる） -/
def blocks : List (String × String) := [("_if", "if (true) {"), ("_while", "int turn = 0;\nwhile (turn < 1) {\nturn++;"), ("_for", "for (int i = 0; i < 1; i++) {")]

def escapeCases : List ExecCase :=
  sinks.flatMap (·.cases ("", "{")) ++ (sinks.filter fun s => ["variable", "field", "push"].contains s.name).flatMap (fun s => blocks.flatMap s.cases) ++
  [sameLevel false, sameLevel true] ++ carriers.flatMap fun s => [s.carried false, s.carried true]

end CmVerify.Items.Cm.Mem08
