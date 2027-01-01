import CmVerify.Gen.Lines

/-!
# CM-DIAG-01 の診断の行の検査のうち、型の合わない値を、いろいろな形の式で書いたもの

`where_value_<誤りの種類>_<式の形>` は、数の場所に文字列を、文字列の場所に数を書く。
式の形によらず、診断は式を書いた文の行を指す。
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

/-- 誤りの種類と、式 `#E` を入れる文（数を入れるか、文字列を入れるか） -/
def slips : List (String × List (String × String) × String) := [
  ("declare", texts, "int r = #E;"), ("declare_text", numbers, "string r = #E;"), ("assign", texts, "v = #E;"), ("assign_field", texts, "p.n = #E;"), ("assign_element", texts, "xs[0] = #E;"), ("assign_pointee", texts, "*q = #E;"), ("add_assign", texts, "v += #E;"),
  ("argument", texts, "take_int(#E);"), ("argument_text", numbers, "take_text(#E);"), ("method_argument", texts, "p.put(#E);"), ("static_argument", texts, "Pin::keep(#E);"), ("lambda_argument", texts, "f(#E);"), ("return", texts, "return #E;"),
  ("condition", texts, "if (#E) { println(\"a\"); }"), ("while", texts, "while (#E) { println(\"a\"); }"), ("ternary_condition", texts, "int r = #E ? 1 : 2;"), ("not", texts, "bool r = !#E;"), ("and", texts, "bool r = #E && true;"), ("or_right", texts, "bool r = yes || #E;"),
  ("minus", texts, "int r = -#E;"), ("subtract", texts, "int r = #E - 1;"), ("multiply_right", texts, "int r = 2 * #E;"), ("shift", texts, "int r = #E << 1;"),
  ("index", texts, "int r = xs[#E];"), ("index_base", numbers, "int r = #E[0];"), ("call_value", numbers, "int r = #E(1);"), ("for_in", numbers, "for (k in #E) { println(\"{k}\"); }"),
  ("field_of", numbers, "int r = #E.zz;"), ("method_of", numbers, "int r = #E.zz();"), ("pointee_of", numbers, "int r = *#E;"), ("cast_text", numbers, "string r = #E as string;"), ("cast_interface", numbers, "Say r = #E as Say;"),
  ("element_literal", texts, "int[2] r = [1, #E];"), ("slice_literal", texts, "int[] r = [#E, 1];"), ("text_element", numbers, "string[2] r = [\"a\", #E];") ]

def pinDecls : List String := [
  "struct Pin { int n; string s; int[3] cells; }", "struct Crate { Pin pin; Pin* link; }", "interface Say { void say(); }",
  "impl Pin {\n    int size() { return self.n; }\n    string text() { return self.s; }\n    static int zero() { return 0; }\n    static string name() { return \"pin\"; }\n    void put(int v) { self.n = v; }\n    static void keep(int v) { println(\"{v}\"); }\n}",
  "int one() { return 1; }", "string word() { return \"w\"; }", "void take_int(int v) { println(\"{v}\"); }", "void take_text(string v) { println(v); }"]

def pinBody : List String := [
  "Pin p = Pin{n: 1, s: \"a\", cells: [1, 2, 3]};", "Crate b = Crate{pin: p, link: null as Pin*};", "int v = 1;", "char c = 'c';", "bool yes = true;", "string t = \"x\";", "int* q = &v;", "string* u = &t;",
  "int[] xs = [1, 2];", "string[] ss = [\"a\", \"b\"];", "int*(int) f = (int n) => n + 1;"]

def valueCases : List ExecCase := slips.flatMap fun (kind, values, form) => values.map fun (tag, e) =>
  -- `return` は、値を返す関数の中に書く
  let line := form.replace "#E" e
  let name := s!"where_value_{kind}_{tag}"
  let c : ExecCase := if kind == "return" then { name, decls := pinDecls ++ ["int give() {\n" ++ "\n".intercalate (pinBody ++ [line]) ++ "\n}"], body := ["println(\"{give()}\");"], expect := [] }
    else { name, decls := pinDecls, body := pinBody ++ [line, "println(\"end\");"], expect := [] }
  pointing name c (lineOf c fun l => l.trimAscii.toString == line)

end CmVerify.Items.Cm.Diag01Where
