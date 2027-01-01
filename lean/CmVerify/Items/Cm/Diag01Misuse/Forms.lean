import CmVerify.Items.Cm.Diag01Misuse.Methods

/-!
# CM-DIAG-01 の誤った使い方の検査のうち、文と式

同じ変数を使う、正しい文と誤った文を対にして、1つのプログラムに1つだけ書く。

- `accept_form_<形>`: 正しい文（文の後に、変わった値か結果の値を出力して確かめる）
- `reject_form_<形>`: 誤った文（誤りは1か所だけで、診断はその文の行を指す）
- `undecided_form_<形>`: 受理するかどうかを文書が決めていない文（拒否するか、受理するなら決めた値になる）
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen.Lines

/-- 形の名前、正しい文、正しい文の後に出力する値、その値、誤った文 -/
abbrev Form := String × String × String × String × String

def formDecls : List String := [
  spot, "impl Spot { int size() { return self.x; } }", "struct Wide { double x; }", "enum Hue { Red, Blue }", "enum Lamp { Off, On }", "enum Opt { None, Some(int) }", "void act() { }", "int take(int k) { return k; }", "macro int KEPT = 7;", "const string NOTE = \"q\";"]

def formBody : List String := [
  "Spot z = Spot{x: 2};", "Spot y = Spot{x: 8};", "Spot* p = &y;", "int v = 1;", "int w = 7;", "int* q = &w;", "double d = 1.5;", "char c = 'c';", "string s = \"abc\";", "bool yes = true;",
  "int[] a = [3, 1, 2];", "int[3] f = [3, 1, 2];", "Hue h = Hue::Red;", "Opt o = Opt::Some(3);", "Option<int> t = Option::Some(4);", "int*(int) g = (int k) => k + 1;", "const int kept = 5;"]

/-- ポインタ（`docs/tutorials/ja/basics/pointers.md`）。`->` は、`docs/architecture/codegen/pointers-ffi/pointers.md` の「フィールドアクセス」による -/
def pointerForms : List Form :=
  let number := "int r = *q;"
  [ ("deref_struct", "Spot r = *p;", "{r.x}", "8", "Spot r = *z;"), ("deref_text", number, "{r}", "7", "int r = *s;"), ("deref_slice", number, "{r}", "7", "int r = *a;"),
    ("deref_twice", number, "{r}", "7", "int r = **q;"), ("deref_function", number, "{r}", "7", "int r = *g;"), ("deref_write", "*q = 5;", "{w}", "5", "*v = 5;"), ("deref_add", "*q += 5;", "{w}", "12", "*v += 5;"),
    ("dot_field", "int r = p->x;", "{r}", "8", "int r = p.x;"), ("dot_method", "int r = p->size();", "{r}", "8", "int r = p.size();"), ("dot_write", "p->x = 5;", "{y.x}", "5", "p.x = 5;"),
    ("arrow_field", "int r = z.x;", "{r}", "2", "int r = z->x;"), ("arrow_method", "int r = z.size();", "{r}", "2", "int r = z->size();"), ("arrow_write", "z.x = 5;", "{z.x}", "5", "z->x = 5;"),
    ("to_number", number, "{r}", "7", "int r = q;"), ("from_number", "int* r = q;", "{*r}", "7", "int* r = 5;"), ("other_struct", "Spot* r = p;", "{r->x}", "8", "Spot* r = q;"), ("other_number", "int* r = q;", "{*r}", "7", "double* r = q;"),
    ("other_width", "int* r = q;", "{*r}", "7", "long* r = q;"), ("sum", "int* r = q + 0;", "{*r}", "7", "int* r = q + q;"), ("product", "int* r = q + 0;", "{*r}", "7", "int* r = q * 2;"), ("constant", "int* r = q; *r = 5;", "{w}", "5", "const int* r = q; *r = 5;") ]

/-- ループの外の `break` と `continue`（`docs/tutorials/ja/basics/control-flow.md` の「break/continue」は、ループを抜ける文と、次の繰り返しに進む文としている） -/
def jumpForms : List Form :=
  let loop := fun (body : String) => "while (true) { v += 4; " ++ body ++ " }"
  let twice := fun (body : String) => "for (int i = 0; i < 2; i++) { v += 2; " ++ body ++ " }"
  [ ("break_plain", loop "break;", "{v}", "5", "break;"), ("continue_plain", twice "continue;", "{v}", "5", "continue;"), ("break_if", loop "if (yes) { break; }", "{v}", "5", "if (yes) { break; }"),
    ("continue_if", twice "if (yes) { continue; }", "{v}", "5", "if (yes) { continue; }"), ("break_else", loop "if (v == 9) { } else { break; }", "{v}", "5", "if (v == 9) { } else { break; }"), ("break_block", loop "{ break; }", "{v}", "5", "{ break; }"),
    ("break_switch", "switch (w) { case(7) { v = 5; } else { } }", "{v}", "5", "switch (w) { case(7) { break; } else { } }"), ("continue_switch", twice "switch (w) { case(7) { continue; } else { } }", "{v}", "5", "switch (w) { case(7) { continue; } else { } }"),
    ("break_match", loop "match (w) { 7 => { break; }, _ => { } }", "{v}", "5", "match (w) { 7 => { break; }, _ => { } }"), ("continue_match", twice "match (w) { 7 => { continue; }, _ => { } }", "{v}", "5", "match (w) { 7 => { continue; }, _ => { } }"),
    ("break_after", "for (int i = 0; i < 9; i++) { v += 4; break; }", "{v}", "5", "for (int i = 0; i < 9; i++) { v += 4; } break;"), ("break_lambda", loop "break;", "{v}", "5", loop "auto j = (int k) => { if (k == 1) { break; } return k; }; v = j(2); break;"),
    ("continue_lambda", twice "continue;", "{v}", "5", twice "auto j = (int k) => { if (k == 1) { continue; } return k; }; v = j(2);") ]

/-- 添字と範囲の位置（`docs/tutorials/ja/basics/arrays.md`、`docs/tutorials/ja/advanced/slices.md`） -/
def placeForms : List Form :=
  let part := ("int[] r = a[1:3];", "{r.len()} {r[0]}", "2 1")
  let array := ("int[] r = f[1:3];", "{r.len()} {r[0]}", "2 1")
  let text := ("string r = s[1:3];", "{r}", "bc")
  let item := ("int r = a[1];", "{r}", "1")
  let wrong := [("text", "\"q\""), ("bool", "yes"), ("struct", "z"), ("option", "t"), ("payload", "o"), ("slice", "a"), ("pointer", "q")]
  (wrong.flatMap fun (tag, e) => [
    (s!"start_{tag}", part.1, part.2.1, part.2.2, s!"int[] r = a[{e}:3];"), (s!"end_{tag}", part.1, part.2.1, part.2.2, s!"int[] r = a[1:{e}];"), (s!"array_start_{tag}", array.1, array.2.1, array.2.2, s!"int[] r = f[{e}:3];"),
    (s!"string_end_{tag}", text.1, text.2.1, text.2.2, s!"string r = s[1:{e}];"), (s!"index_{tag}", item.1, item.2.1, item.2.2, s!"int r = a[{e}];"), (s!"index_array_{tag}", "int r = f[1];", "{r}", "1", s!"int r = f[{e}];"),
    (s!"index_string_{tag}", "char r = s[1];", "{r}", "b", s!"char r = s[{e}];"), (s!"index_write_{tag}", "a[1] = 5;", "{a[1]}", "5", s!"a[{e}] = 5;")]) ++
  [ ("base_struct", item.1, item.2.1, item.2.2, "int r = z[1];"), ("base_bool", item.1, item.2.1, item.2.2, "int r = yes[1];"), ("base_option", item.1, item.2.1, item.2.2, "int r = t[1];"), ("base_double", item.1, item.2.1, item.2.2, "int r = d[1];"),
    ("base_write", "a[1] = 5;", "{a[1]}", "5", "z[1] = 5;"), ("part_struct", part.1, part.2.1, part.2.2, "int[] r = z[1:3];"), ("part_option", part.1, part.2.1, part.2.2, "int[] r = t[1:3];"),
    ("step_text", part.1, part.2.1, part.2.2, "int[] r = a[0:3:s];") ]

/-- `match` のパターン（`docs/tutorials/ja/advanced/match.md`） -/
def matchForms : List Form :=
  let to := fun (name subject pattern wrong : String) => (name, "int r = match (" ++ subject ++ ") { " ++ pattern ++ " => 5, _ => 6 };", "{r}", "5", "int r = match (" ++ subject ++ ") { " ++ wrong ++ " => 5, _ => 6 };")
  let range := fun (name subject : String) => (name, "int r = match (v) { 1...3 => 5, _ => 6 };", "{r}", "5", "int r = match (" ++ subject ++ ") { 1...3 => 5, _ => 6 };")
  [ to "text_number" "s" "\"abc\"" "1", to "text_bool" "s" "\"abc\"" "true", to "number_text" "v" "1" "\"q\"", to "number_bool" "v" "1" "true", to "number_char" "v" "1" "'a'", to "bool_number" "yes" "true" "1", to "bool_text" "yes" "true" "\"q\"",
    to "char_text" "c" "'c'" "\"c\"", to "char_number" "c" "'c'" "99", to "char_bool" "c" "'c'" "true", to "enum_text" "h" "Hue::Red" "\"q\"", to "struct_number" "v" "1" "1 | \"q\"",
    range "range_text" "s", range "range_bool" "yes", range "range_struct" "z", range "range_slice" "a", ("subject_struct", "int r = match (v) { 1 => 5, _ => 6 };", "{r}", "5", "int r = match (z) { 1 => 5, _ => 6 };"),
    ("subject_slice", "int r = match (v) { 1 => 5, _ => 6 };", "{r}", "5", "int r = match (a) { 1 => 5, _ => 6 };"), ("arms_text", "int r = match (v) { 1 => 5, _ => 6 };", "{r}", "5", "int r = match (v) { 1 => 5, _ => \"q\" };"),
    ("arms_struct", "int r = match (v) { 1 => 5, _ => 6 };", "{r}", "5", "int r = match (v) { 1 => z, _ => 6 };"), ("empty", "match (v) { _ => { v = 5; } }", "{v}", "5", "match (v) { }"), ("no_braces", "match (v) { _ => { v = 5; } }", "{v}", "5", "int match = 5;"), ("no_arms", "int r = match (v) { 1 => 5, _ => 6 };", "{r}", "5", "int r = match (v);"),
    ("no_pattern", "match (v) { 1 => { v = 5; }, _ => { } }", "{v}", "5", "match (v) { => { v = 5; }, _ => { } }"), ("payload_many", "int r = match (o) { Opt::Some(k) => k, _ => 6 };", "{r}", "3", "int r = match (o) { Opt::Some(k, j) => k, _ => 6 };") ]

/-- `switch` の判別式と `case`（`docs/tutorials/ja/basics/control-flow.md` の「switch文」） -/
def switchForms : List Form :=
  let one := "switch (v) { case(1) { v = 5; } else { v = 6; } }"
  let to := fun (name subject value wrong : String) => (name, "switch (" ++ subject ++ ") { case(" ++ value ++ ") { v = 5; } else { v = 6; } }", "{v}", "5", "switch (" ++ subject ++ ") { case(" ++ wrong ++ ") { v = 5; } else { v = 6; } }")
  [ to "case_text" "v" "1" "\"q\"", to "case_bool" "v" "1" "true", to "case_text_number" "s" "\"abc\"" "1", to "case_text_char" "s" "\"abc\"" "'a'", to "case_char_number" "c" "'c'" "99", to "case_char_text" "c" "'c'" "\"c\"",
    to "case_enum_other" "h" "Hue::Red" "Lamp::Off", to "case_enum_text" "h" "Hue::Red" "\"q\"", ("case_plain", one, "{v}", "5", "switch (v) { case 1: v = 5; }"), ("default", one, "{v}", "5", "switch (v) { case(1) { v = 5; } default: v = 6; }"), ("else_twice", one, "{v}", "5", "switch (v) { case(1) { v = 5; } else { v = 6; } else { v = 7; } }") ] ++
  ([("struct", "z"), ("double", "d"), ("payload", "o"), ("option", "t"), ("slice", "a"), ("array", "f"), ("pointer", "q"), ("function", "g")].map fun (tag, e) => (s!"subject_{tag}", one, "{v}", "5", "switch (" ++ e ++ ") { case(1) { v = 5; } else { v = 6; } }"))

/-- `bool` でない条件（定めた文書は無く、どの構文でも `bool` に限るとした。数を条件にした三項演算子は、`CM-OP-11` で、拒否しても受理してもよいとしている） -/
def conditionForms : List Form :=
  let forms := [("if", "if (#) { v = 5; }"), ("else_if", "if (v == 9) { } else if (#) { v = 5; }"), ("while", "while (#) { v = 5; break; }"), ("for", "for (; #; ) { v = 5; break; }"), ("ternary", "v = # ? 5 : 6;"),
    ("not", "if (!(!#)) { v = 5; }"), ("and", "if (# && yes) { v = 5; }"), ("and_right", "if (yes && #) { v = 5; }"), ("or", "if (# || yes) { v = 5; }"), ("or_right", "if (!yes || #) { v = 5; }"), ("guard", "match (w) { k if # => { v = 5; }, _ => { } }")]
  let wrong := [("int", "v"), ("double", "d"), ("char", "c"), ("struct", "z"), ("pointer", "q"), ("slice", "a"), ("enum", "h"), ("option", "t"), ("text", "s")]
  forms.flatMap fun (name, form) => (wrong.filter fun (tag, _) => !(name == "ternary" && ["int", "double", "char", "enum"].contains tag)).map fun (tag, e) => (s!"{name}_{tag}", form.replace "#" "yes", "{v}", "5", form.replace "#" e)

/-- `for-in` で反復できない値 -/
def eachForms : List Form :=
  [("int", "v"), ("double", "d"), ("bool", "yes"), ("struct", "z"), ("option", "t"), ("payload", "o"), ("enum", "h"), ("pointer", "q"), ("function", "g")].map fun (tag, e) => (tag, "for (k in a) { v += k; }", "{v}", "7", "for (k in " ++ e ++ ") { v += 1; }")

/-- 演算を定義していない型の値（`docs/tutorials/ja/basics/operators.md`。`bool` の `&` と `|` と `^`、`string` の `+`、`enum` の演算は含めない）。配列に整数を足した値はポインタなので、`int` の変数には入れられない -/
def operatorForms : List Form :=
  let binary := [("add", "+", "9"), ("sub", "-", "5"), ("mul", "*", "14"), ("div", "/", "3"), ("rem", "%", "1"), ("shl", "<<", "28"), ("shr", ">>", "1"), ("and", "&", "2"), ("or", "|", "7"), ("xor", "^", "5")]
  let types := [("bool", "bool", "yes"), ("text", "string", "s"), ("struct", "Spot", "z"), ("payload", "Opt", "o"), ("option", "Option<int>", "t"), ("slice", "int[]", "a"), ("array", "int[3]", "f"), ("pointer", "int*", "q"), ("function", "int*(int)", "g")]
  let allowed := [("and", "bool"), ("or", "bool"), ("xor", "bool"), ("add", "text"), ("sub", "pointer")]
  (binary.flatMap fun (name, op, value) => (types.filter fun (tag, _) => !allowed.contains (name, tag)).map fun (tag, type, e) => (s!"{name}_{tag}", s!"int r = w {op} 2;", "{r}", value, s!"{type} r = {e} {op} {e};")) ++
  (binary.flatMap fun (name, op, value) => ((types.filter fun (tag, _) => !["pointer", "text"].contains tag).map fun (tag, _, e) => (s!"{name}_{tag}_int", s!"int r = w {op} 2;", "{r}", value, s!"int r = {e} {op} 2;"))) ++
  (types.flatMap fun (tag, type, e) => [(s!"minus_{tag}", "int r = -w;", "{r}", "-7", s!"{type} r = -{e};"), (s!"tilde_{tag}", "int r = ~w;", "{r}", "-8", s!"{type} r = ~{e};")]) ++
  ((types.filter fun (tag, _) => tag != "pointer").flatMap fun (tag, _, e) => [(s!"increment_{tag}", "v++;", "{v}", "2", s!"{e}++;"), (s!"decrement_{tag}", "--v;", "{v}", "0", s!"--{e};")]) ++ [("tilde_double", "int r = ~w;", "{r}", "-8", "double r = ~d;")]

/-- 左辺に書けない式への代入と `++` -/
def assignForms : List Form :=
  let to := fun (name wrong : String) => (name, "v = 5;", "{v}", "5", wrong)
  let next := fun (name wrong : String) => (name, "v++;", "{v}", "2", wrong)
  [ to "literal" "5 = v;", to "text" "\"q\" = s;", to "sum" "v + 1 = 5;", to "negative" "-v = 5;", to "call" "take(1) = 5;", to "method" "z.size() = 5;", to "builtin" "a.len() = 5;", to "ternary" "(yes ? v : w) = 5;", to "cast" "(v as long) = 5;", to "type" "Spot = z;", to "function" "take = take;",
    to "variant" "Hue::Red = h;", ("add_literal", "v += 4;", "{v}", "5", "5 += v;"), ("add_call", "v += 4;", "{v}", "5", "take(1) += 4;"), next "next_literal" "5++;", next "next_call" "take(1)++;", next "next_sum" "(v + 1)++;", ("before_literal", "--v;", "{v}", "0", "--5;") ]

/-- 呼び出せない式の呼び出しと、インスタンスの要るメソッド -/
def calleeForms : List Form :=
  let to := fun (name wrong : String) => (name, "int r = take(3);", "{r}", "3", wrong)
  [ to "int" "int r = v(3);", to "struct" "int r = z(3);", to "text" "int r = s(3);", to "text_literal" "int r = \"q\"(3);", to "bool" "int r = yes(3);", to "option" "int r = t(3);", to "slice" "int r = a(3);", to "pointer" "int r = q(3);", to "enum" "int r = Hue(3);", to "variant" "int r = Hue::Red(3);",
    to "field" "int r = z.x(3);", to "pointer_field" "int r = p->x(3);", ("static_instance", "int r = z.size();", "{r}", "2", "int r = Spot::size();") ]

/-- 戻り値の無い関数の呼び出しを、値として使う -/
def voidForms : List Form :=
  [ ("declare", "int r = take(3);", "{r}", "3", "int r = act();"), ("assign", "v = take(3);", "{v}", "3", "v = act();"), ("argument", "int r = take(take(3));", "{r}", "3", "int r = take(act());"), ("operand", "int r = take(3) + 1;", "{r}", "4", "int r = act() + 1;"),
    ("operand_right", "int r = 1 + take(3);", "{r}", "4", "int r = 1 + act();"), ("minus", "int r = -take(3);", "{r}", "-3", "int r = -act();"), ("index", "int r = a[take(1)];", "{r}", "1", "int r = a[act()];"), ("element", "a[0] = take(3);", "{a[0]}", "3", "a[0] = act();"), ("field", "z.x = take(3);", "{z.x}", "3", "z.x = act();"),
    ("push", "a.push(take(3));", "{a[3]}", "3", "a.push(act());"), ("array_literal", "int[2] r = [take(3), 1];", "{r[0]}", "3", "int[2] r = [act(), 1];"), ("struct_literal", "Spot r = Spot{x: take(3)};", "{r.x}", "3", "Spot r = Spot{x: act()};"), ("condition", "if (take(3) == 3) { v = 5; }", "{v}", "5", "if (act()) { v = 5; }"),
    ("ternary", "int r = yes ? take(3) : 1;", "{r}", "3", "int r = yes ? act() : 1;"), ("compare", "bool r = take(3) == 3;", "{r}", "true", "bool r = act() == 3;"), ("each", "for (k in a) { v += k; }", "{v}", "7", "for (k in act()) { v += 1; }"), ("payload", "Opt r = Opt::Some(take(3));", "{r == Opt::Some(3)}", "true", "Opt r = Opt::Some(act());") ]

/-- `__asm__` のオペランド（`docs/design/CANONICAL_SPEC.md` の10.20節）。`//` の後はアセンブラの注釈なので、正しい文は、どのCPUでも変数を変えない -/
def assemblyForms : List Form :=
  let asm := fun (operand : String) => "__asm__(\"nop // " ++ operand ++ "\");"
  let to := fun (name right wrong : String) => (name, asm right, "{v}", "1", asm wrong)
  let inside := fun (body : String) => "auto j = (int k) => { " ++ body ++ " return k; }; v = j(5);"
  let lambda := fun (name right wrong : String) => (name, inside right, "{v}", "5", inside wrong)
  [ ("none", "__asm__(\"nop\");", "{v}", "1", "__asm__();"), ("two", "__asm__(\"nop\");", "{v}", "1", "__asm__(\"nop\", \"nop\");"), ("variable", "__asm__(\"nop\");", "{v}", "1", "__asm__(s);"), ("number", "__asm__(\"nop\");", "{v}", "1", "__asm__(5);"),
    to "unknown" "${r:v}" "${r:nope}", to "function" "${r:v}" "${r:take}", to "type" "${r:v}" "${r:Spot}", to "field" "${r:v}" "${r:z.x}", to "element" "${r:v}" "${r:a[0]}", to "sum" "${r:v}" "${r:v + 1}", to "no_constraint" "${r:v}" "${:v}",
    to "embed_variable" "${KEPT}" "${v}", to "embed_unknown" "${KEPT}" "${nope}", to "embed_function" "${KEPT}" "${take}", to "embed_text" "${KEPT}" "${NOTE}", to "immediate" "${i:KEPT}" "${i:v}",
    to "write_const" "${+r:v}" "${+r:kept}", to "write_only_const" "${+r:v}" "${=r:kept}", to "write_macro" "${+r:v}" "${+r:KEPT}",
    ("later", asm "${r:v}", "{v}", "1", asm "${r:late}" ++ " int late = 1;"), ("outside", "{ int inner = 1; " ++ asm "${r:inner}" ++ " }", "{v}", "1", "{ int inner = 1; } " ++ asm "${r:inner}"),
    lambda "lambda_write" (asm "${r:v}") (asm "${+r:v}"), lambda "lambda_write_only" (asm "${r:v}") (asm "${=r:v}"), lambda "lambda_immediate" ("const int own = 3; " ++ asm "${i:own}") (asm "${i:kept}"), lambda "lambda_embed" ("const int own = 3; " ++ asm "${own}") (asm "${kept}"), lambda "lambda_unknown" (asm "${r:k}") (asm "${r:nope}") ]

/-- 構文に無い文（`docs/bnf/common/stmt.bnf`）と、文に付けられない属性 -/
def absentForms : List Form :=
  [ ("new", "Spot r = Spot{x: 4};", "{r.x}", "4", "Spot r = new Spot();"), ("throw", "if (v == 9) { exit(1); }", "{v}", "1", "if (v == 9) { throw 1; }"), ("do_while", "while (v < 5) { v = 5; }", "{v}", "5", "do { v = 5; } while (v < 5);"),
    ("label", "while (yes) { v = 5; break; }", "{v}", "5", "outer: while (yes) { v = 5; break; }"), ("break_label", "while (yes) { v = 5; break; }", "{v}", "5", "while (yes) { v = 5; break outer; }"), ("range", "for (k in a) { v += k; }", "{v}", "7", "for (k in 0..3) { v += k; }"), ("each_colon", "for (int k in a) { v += k; }", "{v}", "7", "for (int k : a) { v += k; }"),
    ("each_two", "for (k in a) { v += k; }", "{v}", "7", "for (k, j in a) { v += k; }"), ("attribute", "v = 5;", "{v}", "5", "#[inline] v = 5;"), ("attribute_test", "v = 5;", "{v}", "5", "#[test] v = 5;"), ("pointer_const", "int* r = q;", "{*r}", "7", "int* const r = q;"),
    ("lambda_itself", "auto j = (int k) => k; v = j(5);", "{v}", "5", "auto j = (int k) => j(k); v = j(5);"), ("function_inside", "int*(int) j = (int k) => k; v = j(5);", "{v}", "5", "int j(int k) { return k; } v = j(5);"), ("struct_inside", "Spot r = Spot{x: 4};", "{r.x}", "4", "struct Near { int x; } Near r = Near{x: 4};") ]

/-- `null` を、ポインタでない型の変数に入れる -/
def nullForms : List Form :=
  [ ("int", "int r = 4;", "{r}", "4", "int r = null;"), ("double", "double r = 1.5;", "{r}", "1.5", "double r = null;"), ("bool", "bool r = true;", "{r}", "true", "bool r = null;"), ("text", "string r = \"q\";", "{r}", "q", "string r = null;"), ("struct", "Spot r = z;", "{r.x}", "2", "Spot r = null;"),
    ("slice", "int[] r = a;", "{r.len()}", "3", "int[] r = null;"), ("option", "Option<int> r = Option::None;", "{r.is_none()}", "true", "Option<int> r = null;"), ("enum", "Hue r = Hue::Red;", "{r == Hue::Red}", "true", "Hue r = null;"), ("assign", "v = 5;", "{v}", "5", "v = null;") ]

/-- `exit`、配列の要素数、ラムダ、組、`volatile` など -/
def otherForms : List Form :=
  let stop := fun (name args : String) => (s!"exit_{name}", "if (v == 9) { exit(1); }", "{v}", "1", "if (v == 9) { exit(" ++ args ++ "); }")
  let size := fun (name n : String) => (s!"size_{name}", "int[2] r = [1, 2];", "{r[1]}", "2", s!"int[{n}] r = [1, 2];")
  let lambda := fun (name wrong : String) => (s!"lambda_{name}", "int*(int) r = (int k) => k;", "{r(4)}", "4", s!"int*(int) r = {wrong};")
  [ stop "none" "", stop "text" "\"q\"", stop "struct" "z", stop "two" "1, 2", size "negative" "-2", size "variable" "v", size "text" "\"q\"", size "double" "1.5", size "call" "take(2)",
    lambda "result" "(int k) => \"q\"", lambda "more" "(int k, int j) => k", lambda "fewer" "() => 1", lambda "parameter" "(string k) => 1", lambda "untyped" "(k) => k", lambda "value" "5",
    ("cast_array", "int[] r = f;", "{r.len()}", "3", "int[3] r = a as int[3];"), ("tuple", "int r = 4;", "{r}", "4", "(int, int) r = (4, 5);"), ("volatile", "int r = 4;", "{r}", "4", "volatile int r = 4;"), ("empty_parens", "int r = (4);", "{r}", "4", "int r = ();"), ("missing_value", "int r = 4;", "{r}", "4", "int r = ;"),
    ("colon", "Spot r = Spot{x: 4};", "{r.x}", "4", "Spot r = Spot{x 4};"), ("variant_name", "Hue r = Hue::Red;", "{r == Hue::Red}", "true", "Hue r = Hue::;"), ("wide_char", "char r = 'a';", "{r}", "a", "char r = '\\u3042';"), ("long_char", "char r = 'a';", "{r}", "a", "char r = 'ab';"),
    ("void_local", "int r = 4;", "{r}", "4", "void r;"), ("void_static", "static int r = 4;", "{r}", "4", "static void r;"),
    ("else_twice", "if (yes) { v = 5; } else { v = 6; }", "{v}", "5", "if (yes) { v = 5; } else { v = 6; } else { v = 7; }"), ("else_if_last", "if (yes) { v = 5; } else if (v == 2) { v = 6; }", "{v}", "5", "if (yes) { v = 5; } else { v = 6; } else if (v == 2) { v = 7; }") ]

def forms : List Form :=
  let named (group : String) (fs : List Form) : List Form := fs.map fun (name, rest) => (s!"{group}_{name}", rest)
  named "pointer" pointerForms ++ named "jump" jumpForms ++ named "place" placeForms ++ named "match" matchForms ++ named "switch" switchForms ++ named "condition" conditionForms ++ named "each" eachForms ++ named "operator" operatorForms ++
  named "assign" assignForms ++ named "callee" calleeForms ++ named "void" voidForms ++ named "asm" assemblyForms ++ named "absent" absentForms ++ named "null" nullForms ++ named "other" otherForms

/-- 正しい文は、同じものを1回だけ確かめる -/
def formAccepted : List ExecCase :=
  let firsts := forms.foldl (init := ([] : List Form)) fun acc f => if acc.any fun g => g.2.1 == f.2.1 && g.2.2.1 == f.2.2.1 then acc else acc ++ [f]
  firsts.map fun (name, right, shown, want, _) => { name := s!"accept_form_{name}", decls := formDecls, body := formBody ++ [right, s!"println(\"{shown}\");"], expect := [.exact want "文の後の値"] }

def formRefused : List ExecCase := forms.map fun (name, _, _, _, wrong) => refused s!"reject_form_{name}" formDecls (formBody ++ [wrong, "println(\"end\");"]) wrong

/--
受理するかどうかを文書が決めていない文。

- 配列は自動的にポインタに変換される（`docs/tutorials/ja/basics/pointers.md` の「Array Decay」）ので、配列の `*` は、最初の要素とも読める
- 範囲の3つ目の式は、構文（`docs/bnf/common/expr.bnf`）にあるが、意味の説明が無い（受理するなら、間隔とする）
- 三項演算子の条件のenumは、`CM-OP-11` の数の条件と同じく、受理するなら、`0` でない値を真とする
-/
def formUndecided : List ExecCase :=
  let one := fun (name line shown want what : String) => ExecCase.undecided s!"form_{name}" formDecls (formBody ++ [line, s!"println(\"{shown}\");"]) [.exact want what]
  [ one "pointer_deref_array" "int r = *f;" "{r}" "3" "配列の最初の要素", one "place_step" "int[] r = a[0:3:2];" "{r.len()} {r[0]} {r[r.len() - 1]}" "2 3 2" "1つおきの要素",
    one "place_array_step" "int[] r = f[0:3:2];" "{r.len()} {r[0]} {r[r.len() - 1]}" "2 3 2" "1つおきの要素", one "place_string_step" "string r = s[0:3:2];" "{r}" "ac" "1つおきの文字",
    .undecided "form_condition_ternary_enum" ["enum Level { Low = 1, High = 2 }"] ["Level top = Level::High;", "int r = top ? 5 : 6;", "println(\"{r}\");"] [.exact "5" "`0` でない値のenumの条件"] ]

end CmVerify.Items.Cm.Diag01Misuse
