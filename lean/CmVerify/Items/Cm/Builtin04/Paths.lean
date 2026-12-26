import CmVerify.Items.Cm.Builtin04.Script

/-!
# CM-BUILTIN-04 の、値の型と、値の取り出し方の組

プレースホルダの式の型は、式の形ごとに違う道筋で求まるので、値の型（`Script.lean` の表）と、値の取り出し方の全ての組を確かめる。
型を取り違えると、符号や幅が変わったり、文字が数になったりするように、値は、型の端の値を使う。

次の組は、型と取り出し方の組そのものの不具合に当たり、他の項目で確かめているので、除く。

- `isize`、`usize`、`ufloat`、`udouble` を型引数にしたジェネリック構造体（`CM-GEN-02`）と、ラムダの仮引数（`CM-CALL-07`）
- 文字のリテラルで初期化したグローバルの `char`（代わりに、整数からの変換で初期化する）
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 1つの型の、2つの値 -/
structure Twin where
  tag : String
  ty : String
  uses : List String
  a : String
  b : String
  textA : String
  textB : String
  deriving Inhabited

def twins : List Twin := (kinds.filter fun k => k.specs.head? == some {}).filterMap fun k => match k.vals with
  | (a, f) :: (b, g) :: _ => some { tag := k.tag, ty := k.ty, uses := k.uses, a, b, textA := (f {}).getD "?", textB := (g {}).getD "?" }
  | [(a, f)] => some { tag := k.tag, ty := k.ty, uses := k.uses, a, b := a, textA := (f {}).getD "?", textB := (f {}).getD "?" }
  | [] => none

/-- 値の取り出し方（名前、型ごとの宣言、文、出力） -/
structure Way where
  tag : String
  decls : Twin → List String := fun _ => []
  body : Twin → List String
  expect : Twin → List String := fun t => [t.textA ++ "|" ++ t.textB]
  /-- 確かめる型か -/
  covers : Twin → Bool := fun _ => true
  deriving Inhabited

/-- 2つの式を埋め込んで出力する文 -/
def both (x y : String) : String := "println(\"{" ++ x ++ "}|{" ++ y ++ "}\");"

/-- 名前が、型引数とラムダの仮引数に書くと誤る組み込みの型か -/
def Twin.fragile (t : Twin) : Bool := ["isize", "usize", "ufloat", "udouble"].contains t.ty

/-- 型ごとの構造体 -/
def holdDecl (t : Twin) : String := s!"struct Hold_{t.tag} \{ {t.ty} v; int k; {t.ty} w; }"

def ways : List Way := [
  { tag := "field", decls := fun t => [holdDecl t], body := fun t => [s!"Hold_{t.tag} h = Hold_{t.tag}\{v: {t.a}, k: 1, w: {t.b}};", both "h.v" "h.w"] },
  { tag := "arrow", decls := fun t => [holdDecl t], body := fun t => [s!"Hold_{t.tag} h = Hold_{t.tag}\{v: {t.a}, k: 1, w: {t.b}};", s!"Hold_{t.tag}* q = &h;", both "q->v" "(*q).w"] },
  { tag := "array", body := fun t => [s!"{t.ty}[2] row = [{t.a}, {t.b}];", both "row[0]" "row[1]"] },
  { tag := "slice", body := fun t => [s!"{t.ty}[] row = [{t.a}, {t.b}];", "int last = 1;", both "row[last - 1]" "row[last]"] },
  { tag := "deref", body := fun t => [s!"{t.ty} x = {t.a};", s!"{t.ty} y = {t.b};", s!"{t.ty}* p = &x;", s!"{t.ty}* q = &y;", both "*p" "*q"] },
  { tag := "call", decls := fun t => [s!"{t.ty} made_{t.tag}(bool first) \{\n    if (first) \{\n        return {t.a};\n    }\n    return {t.b};\n}"], body := fun t => [both s!"made_{t.tag}(true)" s!"made_{t.tag}(false)"] },
  { tag := "method", decls := fun t => [holdDecl t, s!"impl Hold_{t.tag} \{\n    {t.ty} first() \{ return self.v; }\n    string text() \{ return \"\{self.w}\"; }\n}"], body := fun t => [s!"Hold_{t.tag} h = Hold_{t.tag}\{v: {t.a}, k: 1, w: {t.b}};", both "h.first()" "h.text()"] },
  { tag := "ternary", body := fun t => [s!"{t.ty} x = {t.a};", s!"{t.ty} y = {t.b};", "bool yes = true;", both "yes ? x : y" "!yes ? x : y"] },
  { tag := "loop", body := fun t => [s!"{t.ty}[2] row = [{t.a}, {t.b}];", s!"for ({t.ty} x in row) \{", "    println(\"{x}|{x}\");", "}"], expect := fun t => [t.textA ++ "|" ++ t.textA, t.textB ++ "|" ++ t.textB] },
  { tag := "match", body := fun t => [s!"Option<{t.ty}> some = Option::Some({t.b});", "match (some) {", "    Option::Some(x) => { println(\"{x}|{x}\"); }", "    Option::None => { println(\"none\"); }", "}"], expect := fun t => [t.textB ++ "|" ++ t.textB] },
  { tag := "generic", decls := fun _ => ["<T> string text_of(T x, T y) {\n    return \"{x}|{y}\";\n}"], body := fun t => [s!"{t.ty} x = {t.a};", s!"{t.ty} y = {t.b};", "println(text_of(x, y));"] },
  { tag := "generic_struct", decls := fun _ => ["struct Crate<T> { T v; T w; }", "impl<T> Crate<T> {\n    string text() { return \"{self.v}|{self.w}\"; }\n}"], body := fun t => [s!"Crate<{t.ty}> c;", s!"c.v = {t.a};", s!"c.w = {t.b};", "println(c.text());", both "c.v" "c.w"], expect := fun t => [t.textA ++ "|" ++ t.textB, t.textA ++ "|" ++ t.textB], covers := (!·.fragile) },
  { tag := "lambda", body := fun t => [s!"{t.ty} kept = {t.a};", s!"auto text = ({t.ty} x) => \"\{x}|\{kept}\";", s!"println(text({t.b}));", "println(text(kept));"], expect := fun t => [t.textB ++ "|" ++ t.textA, t.textA ++ "|" ++ t.textA], covers := (!·.fragile) },
  { tag := "static", decls := fun _ => [], body := fun t => [s!"static {t.ty} x = {t.a};", s!"const {t.ty} y = {t.b};", both "x" "y"] },
  { tag := "global", decls := fun t => if t.ty == "char" then ["char g_char = (65 as char);", "const char G_char = (32 as char);"] else [s!"{t.ty} g_{t.tag} = {t.a};", s!"const {t.ty} G_{t.tag} = {t.b};"], body := fun t => [both s!"g_{t.tag}" s!"G_{t.tag}"] } ]

def pathCases (w : Way) : List ExecCase := (twins.filter w.covers).map fun t => written s!"path_{w.tag}_{t.tag}" (t.uses ++ w.decls t) (w.body t) (w.expect t)

def pathBatches : List Batch := chunked "paths" 3 ways pathCases

end CmVerify.Items.Cm.Builtin04
