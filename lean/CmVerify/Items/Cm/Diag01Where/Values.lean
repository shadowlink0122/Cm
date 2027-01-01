import CmVerify.Gen.Lines

/-!
# CM-DIAG-01 の診断の行の検査のうち、型の合わない値を、いろいろな形の式で書いたもの

- `where_value_<誤りの種類>_<式の形>`: 数の場所に文字列を、文字列の場所に数を書く。式の形によらず、診断は式を書いた文の行を指す
- `open_value_<誤りの種類>`: 同じ文に、型の合う値を書く。受理されて動く（ほかの理由で拒否される文で、型の誤りを確かめないようにするため）
-/

namespace CmVerify.Items.Cm.Diag01Where

open CmVerify.Gen.Lines

/-- 整数の値になる式 -/
def numbers : List (String × String) := [
  ("variable", "v"), ("literal", "1"), ("field", "p.n"), ("inner_field", "b.pin.n"), ("arrow", "b.link->n"), ("element", "xs[1]"), ("field_element", "p.cells[1]"), ("pointee", "(*q)"),
  ("sum", "(v + 1)"), ("negative", "(-v)"), ("call", "one()"), ("method", "p.size()"), ("static_method", "Pin::zero()"), ("ternary", "(yes ? v : 1)"), ("cast", "(c as int)"), ("size", "ss.len()")]

/-- 文字列の値になる式 -/
def texts : List (String × String) := [
  ("variable", "t"), ("literal", "\"x\""), ("field", "p.s"), ("inner_field", "b.pin.s"), ("arrow", "b.link->s"), ("element", "ss[1]"), ("pointee", "(*u)"),
  ("sum", "(t + \"y\")"), ("call", "word()"), ("method", "p.text()"), ("static_method", "Pin::name()"), ("ternary", "(yes ? t : \"z\")"), ("slice", "t[0:1]")]

/-- 誤りの種類 -/
structure Slip where
  name : String
  /-- 合わない値の式 -/
  values : List (String × String)
  /-- 式 `#E` を入れる文 -/
  form : String
  /-- 型の合う文 -/
  right : String
  /-- 型の合う文の出力 -/
  shown : List String := []

def slips : List Slip := [
  { name := "declare", values := texts, form := "int r = #E;", right := "int r = v;" },
  { name := "declare_text", values := numbers, form := "string r = #E;", right := "string r = t;" },
  { name := "assign", values := texts, form := "w = #E;", right := "w = v;" },
  { name := "assign_field", values := texts, form := "p.n = #E;", right := "p.n = v;" },
  { name := "assign_element", values := texts, form := "xs[0] = #E;", right := "xs[0] = v;" },
  { name := "assign_pointee", values := texts, form := "*q = #E;", right := "*q = v;" },
  { name := "add_assign", values := texts, form := "w += #E;", right := "w += v;" },
  { name := "argument", values := texts, form := "take_int(#E);", right := "take_int(v);", shown := ["1"] },
  { name := "argument_text", values := numbers, form := "take_text(#E);", right := "take_text(t);", shown := ["x"] },
  { name := "method_argument", values := texts, form := "p.put(#E);", right := "p.put(v);" },
  { name := "static_argument", values := texts, form := "Pin::keep(#E);", right := "Pin::keep(v);", shown := ["1"] },
  { name := "lambda_argument", values := texts, form := "f(#E);", right := "f(v);" },
  { name := "return", values := texts, form := "return #E;", right := "return v;", shown := ["1"] },
  { name := "condition", values := texts, form := "if (#E) { println(\"a\"); }", right := "if (yes) { println(\"a\"); }", shown := ["a"] },
  { name := "while", values := texts, form := "while (#E) { println(\"a\"); }", right := "while (!yes) { println(\"a\"); }" },
  { name := "ternary_condition", values := texts, form := "int r = #E ? 1 : 2;", right := "int r = yes ? 1 : 2;" },
  { name := "not", values := texts, form := "bool r = !#E;", right := "bool r = !yes;" },
  { name := "and", values := texts, form := "bool r = #E && true;", right := "bool r = yes && true;" },
  { name := "or_right", values := texts, form := "bool r = yes || #E;", right := "bool r = yes || yes;" },
  { name := "minus", values := texts, form := "int r = -#E;", right := "int r = -v;" },
  { name := "subtract", values := texts, form := "int r = #E - 1;", right := "int r = v - 1;" },
  { name := "multiply_right", values := texts, form := "int r = 2 * #E;", right := "int r = 2 * v;" },
  { name := "shift", values := texts, form := "int r = #E << 1;", right := "int r = v << 1;" },
  { name := "index", values := texts, form := "int r = xs[#E];", right := "int r = xs[v];" },
  { name := "index_base", values := numbers, form := "int r = #E[0];", right := "int r = xs[0];" },
  { name := "call_value", values := numbers, form := "int r = #E(1);", right := "int r = f(1);" },
  { name := "for_in", values := numbers, form := "for (k in #E) { println(\"{k}\"); }", right := "for (k in xs) { println(\"{k}\"); }", shown := ["1", "2"] },
  { name := "field_of", values := numbers, form := "int r = #E.zz;", right := "int r = p.n;" },
  { name := "method_of", values := numbers, form := "int r = #E.zz();", right := "int r = p.size();" },
  { name := "pointee_of", values := numbers, form := "int r = *#E;", right := "int r = *q;" },
  { name := "cast_text", values := numbers, form := "string r = #E as string;", right := "string r = t as string;" },
  { name := "cast_interface", values := numbers, form := "Say r = #E as Say;", right := "Say r = p as Say;" },
  { name := "element_literal", values := texts, form := "int[2] r = [1, #E];", right := "int[2] r = [1, v];" },
  { name := "slice_literal", values := texts, form := "int[] r = [#E, 1];", right := "int[] r = [v, 1];" },
  { name := "text_element", values := numbers, form := "string[2] r = [\"a\", #E];", right := "string[2] r = [\"a\", t];" } ]

def pinDecls : List String := [
  "struct Pin { int n; string s; int[3] cells; }", "struct Crate { Pin pin; Pin* link; }", "interface Say { void say(); }",
  "impl Pin {\n    int size() { return self.n; }\n    string text() { return self.s; }\n    static int zero() { return 0; }\n    static string name() { return \"pin\"; }\n    void put(int v) { self.n = v; }\n    static void keep(int v) { println(\"{v}\"); }\n}",
  "impl Pin for Say { void say() { println(self.s); } }",
  "int one() { return 1; }", "string word() { return \"w\"; }", "void take_int(int v) { println(\"{v}\"); }", "void take_text(string v) { println(v); }"]

def pinBody : List String := [
  "Pin p = Pin{n: 1, s: \"a\", cells: [1, 2, 3]};", "Crate b = Crate{pin: p, link: null as Pin*};", "int v = 1;", "int w = 1;", "char c = 'c';", "bool yes = true;", "string t = \"x\";", "int* q = &v;", "string* u = &t;",
  "int[] xs = [1, 2];", "string[] ss = [\"a\", \"b\"];", "int*(int) f = (int n) => n + 1;"]

/-- 1つの文 `line` を入れたプログラム -/
def valueCase (name kind line : String) (shown : List String) : ExecCase :=
  -- `return` は、値を返す関数の中に書く
  if kind == "return" then { name, decls := pinDecls ++ ["int give() {\n" ++ "\n".intercalate (pinBody ++ [line]) ++ "\n}"], body := ["println(\"{give()}\");"], expect := shown.map (Line.exact ·) }
  else { name, decls := pinDecls, body := pinBody ++ [line, "println(\"end\");"], expect := (shown ++ ["end"]).map (Line.exact ·) }

def valueCases : List ExecCase := slips.flatMap fun s => s.values.map fun (tag, e) =>
  let line := s.form.replace "#E" e
  let name := s!"where_value_{s.name}_{tag}"
  let c := valueCase name s.name line []
  pointing name c (lineOf c fun l => l.trimAscii.toString == line)

def openValueCases : List ExecCase := slips.map fun s => valueCase s!"open_value_{s.name}" s.name s.right s.shown

end CmVerify.Items.Cm.Diag01Where
