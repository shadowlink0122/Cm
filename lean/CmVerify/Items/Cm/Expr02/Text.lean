import CmVerify.Items.Cm.Expr02.Int

/-!
# 値が `string` の式

どの形の値も `"xy"` である。
-/

namespace CmVerify.Items.Cm.Expr02

private def prelude : List String :=
  [ "int calls_made = 0;",
    "struct Tag { int id; string name; }",
    "struct Page { int k; Tag tag; string[2] list; }",
    "struct Box<T> { T v; }",
    "enum Word { Just(string), Count(int), Empty }",
    "typedef Num = int | string;",
    "interface Joiner { string join_with(string x); }",
    "impl Tag {\n    self(int id, string name) { self.id = id; self.name = name; }\n    string get() { calls_made++; return self.name; }\n    Tag twin() { return self; }\n    string plus(string x) { return self.name + x; }\n    static string word() { calls_made++; return \"xy\"; }\n    static string echo_text(string x) { calls_made++; return x; }\n}",
    "impl Tag for Joiner { string join_with(string x) { return self.name + x; } }",
    "namespace tools { string word() { calls_made++; return \"xy\"; } }",
    "string word() { calls_made++; return \"xy\"; }",
    "string echo_text(string x) { calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    "string stored_text = \"xy\";",
    "const string FIXED_TEXT = \"xy\";" ]

def textForms : List Form :=
  [ { tag := "literal", expr := "\"xy\"", quoted := true },
    { tag := "name", expr := "a", setup := ["string a = \"xy\";"] },
    { tag := "constant", expr := "a", setup := ["const string a = \"xy\";"] },
    { tag := "global", expr := "stored_text" },
    { tag := "global_constant", expr := "FIXED_TEXT" },
    { tag := "paren", expr := "(a)", setup := ["string a = \"xy\";"] },
    { tag := "field", expr := "s.name", setup := ["Tag s = Tag{id: 1, name: \"xy\"};"] },
    { tag := "field_field", expr := "o.tag.name", setup := ["Page o = Page{k: 1, tag: Tag{id: 1, name: \"xy\"}, list: [\"a\", \"b\"]};"] },
    { tag := "field_index", expr := "o.list[1]", setup := ["Page o = Page{k: 1, tag: Tag{id: 1, name: \"n\"}, list: [\"a\", \"xy\"]};"] },
    { tag := "arrow", expr := "p->name", setup := ["Tag s = Tag{id: 1, name: \"xy\"};", "Tag* p = &s;"] },
    { tag := "index", expr := "xs[1]", setup := ["string[3] xs = [\"a\", \"xy\", \"b\"];"] },
    { tag := "index_index", expr := "g[1][0]", setup := ["string[2][2] g = [[\"a\", \"b\"], [\"xy\", \"c\"]];"] },
    { tag := "index_field", expr := "ts[1].name", setup := ["Tag[2] ts = [Tag{id: 1, name: \"a\"}, Tag{id: 2, name: \"xy\"}];"] },
    { tag := "slice_index", expr := "v[1]", setup := ["string[] v = [\"a\", \"xy\", \"b\"];"] },
    { tag := "slice_index_index", expr := "r[1][0]", setup := ["string[][] r = [];", "string[] r0 = [\"a\", \"b\"];", "string[] r1 = [\"xy\", \"c\"];", "r.push(r0);", "r.push(r1);"] },
    { tag := "slice_index_field", expr := "ts[1].name", setup := ["Tag[] ts = [Tag{id: 1, name: \"a\"}, Tag{id: 2, name: \"xy\"}];"] },
    { tag := "pointer_index", expr := "p[1]", setup := ["string[3] xs = [\"a\", \"xy\", \"b\"];", "string* p = &xs[0];"] },
    { tag := "deref", expr := "*p", setup := ["string a = \"xy\";", "string* p = &a;"], level := 1 },
    { tag := "call", expr := "word()", calls := 1 },
    { tag := "call_call", expr := "echo_text(echo_text(a))", setup := ["string a = \"xy\";"], calls := 2 },
    { tag := "generic_call", expr := "same(a)", setup := ["string a = \"xy\";"], calls := 1 },
    { tag := "generic_call_literal", expr := "same<string>(\"xy\")", calls := 1, quoted := true },
    { tag := "namespace_call", expr := "tools::word()", calls := 1 },
    { tag := "static_call", expr := "Tag::word()", calls := 1 },
    { tag := "method", expr := "s.get()", setup := ["Tag s = Tag{id: 1, name: \"xy\"};"], calls := 1 },
    { tag := "method_method", expr := "s.twin().get()", setup := ["Tag s = Tag{id: 1, name: \"xy\"};"], calls := 1 },
    { tag := "pointer_call", expr := "f(a)", setup := ["string a = \"xy\";", "string*(string) f = echo_text;"], calls := 1 },
    { tag := "lambda_call", expr := "h(a)", setup := ["string a = \"xy\";", "auto h = (string x) => { return Tag::echo_text(x); };"], calls := 1 },
    { tag := "unwrap", expr := "w.unwrap()", setup := ["Option<string> w = Option::Some(\"xy\");"] },
    { tag := "unwrap_or", expr := "w.unwrap_or(a)", setup := ["string a = \"xy\";", "Option<string> w = Option::None;"] },
    { tag := "cast", expr := "n as string", setup := ["Num n = \"xy\";"], level := 2 },
    { tag := "concat", expr := "a + b", setup := ["string a = \"x\";", "string b = \"y\";"], level := 3 },
    { tag := "concat_literal", expr := "a + \"y\"", setup := ["string a = \"x\";"], level := 3, quoted := true },
    { tag := "concat_calls", expr := "echo_text(a) + echo_text(b)", setup := ["string a = \"x\";", "string b = \"y\";"], calls := 2, level := 3 },
    { tag := "interpolated", expr := "\"{a}y\"", setup := ["string a = \"x\";"], quoted := true },
    { tag := "interpolated_call", expr := "\"x{echo_text(b)}\"", setup := ["string b = \"y\";"], calls := 1, quoted := true },
    { tag := "substring", expr := "a.substring(1, 3)", setup := ["string a = \"axyb\";"] },
    { tag := "lower", expr := "a.toLowerCase()", setup := ["string a = \"XY\";"] },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", "string a = \"xy\";", "string b = \"no\";"], level := 4 },
    { tag := "ternary_literal", expr := "c ? \"xy\" : \"no\"", setup := ["bool c = true;"], level := 4, quoted := true },
    { tag := "ternary_call", expr := "c ? echo_text(b) : echo_text(a)", setup := ["bool c = false;", "string a = \"xy\";", "string b = \"no\";"], calls := 1, level := 4 },
    { tag := "match", expr := "match (k) { 1 => a, _ => b, }", setup := ["int k = 1;", "string a = \"xy\";", "string b = \"no\";"], level := 4 },
    { tag := "match_literal", expr := "match (k) { 1 => \"xy\", _ => \"no\", }", setup := ["int k = 1;"], level := 4, quoted := true },
    { tag := "match_call", expr := "match (k) { 1 => echo_text(b), _ => echo_text(a), }", setup := ["int k = 2;", "string a = \"xy\";", "string b = \"no\";"], calls := 1, level := 4 } ]

private def one (e : String) : List String := [s!"println(\"\{{e}}\");"]

def textPlaces : List Place :=
  [ -- 宣言と代入
    { tag := "declare", body := ["string result = #E;"] ++ one "result", want := ["xy"] },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ one "result", want := ["xy"] },
    { tag := "declare_const", body := ["const string result = #E;"] ++ one "result", want := ["xy"] },
    { tag := "declare_union", body := ["Num result = #E;"] ++ one "result as string", want := ["xy"] },
    { tag := "assign", body := ["string result = \"\";", "result = #E;"] ++ one "result", want := ["xy"] },
    { tag := "assign_global", decls := ["string kept = \"\";"], body := ["kept = #E;"] ++ one "kept", want := ["xy"] },
    { tag := "assign_add", body := ["string result = \"<\";", "result += #E;"] ++ one "result", want := ["<xy"] },
    { tag := "assign_field", body := ["Tag target = Tag{id: 0, name: \"\"};", "target.name = #E;"] ++ one "target.name", want := ["xy"] },
    { tag := "assign_field_add", body := ["Tag target = Tag{id: 0, name: \"<\"};", "target.name += #E;"] ++ one "target.name", want := ["<xy"] },
    { tag := "assign_arrow", body := ["Tag target = Tag{id: 0, name: \"\"};", "Tag* link = &target;", "link->name = #E;"] ++ one "target.name", want := ["xy"] },
    { tag := "assign_element", body := ["string[2] target = [\"\", \"\"];", "target[1] = #E;"] ++ one "target[1]", want := ["xy"] },
    { tag := "assign_slice_element", body := ["string[] target = [\"\", \"\"];", "target[1] = #E;"] ++ one "target[1]", want := ["xy"] },
    { tag := "assign_deref", body := ["string target = \"\";", "string* link = &target;", "*link = #E;"] ++ one "*link", want := ["xy"] },
    -- 実引数
    { tag := "argument", decls := ["string take_text(string x) { return x; }"], body := ["string result = take_text(#E);"] ++ one "result", want := ["xy"] },
    { tag := "argument_second", decls := ["string pick_text(string x, string y) { return x + y; }"], body := ["string result = pick_text(\"<\", #E);"] ++ one "result", want := ["<xy"] },
    { tag := "argument_method", body := ["Tag target = Tag{id: 0, name: \"<\"};", "string result = target.plus(#E);"] ++ one "result", want := ["<xy"] },
    { tag := "argument_interface", body := ["Joiner target = Tag{id: 0, name: \"<\"};", "string result = target.join_with(#E);"] ++ one "result", want := ["<xy"] },
    { tag := "argument_pointer", decls := ["string take_text(string x) { return x; }"], body := ["string*(string) target = take_text;", "string result = target(#E);"] ++ one "result", want := ["xy"] },
    { tag := "argument_lambda", body := ["auto target = (string x) => { return x + \">\"; };", "string result = target(#E);"] ++ one "result", want := ["xy>"] },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := ["string result = keep(#E);"] ++ one "result", want := ["xy"] },
    { tag := "argument_constructor", body := ["Tag target(1, #E);"] ++ one "target.name", want := ["xy"] },
    { tag := "argument_literal", decls := ["string joined(string[] list) { string sum = \"\"; for (x in list) { sum = sum + x; } return sum; }"], body := ["string result = joined([\"<\", #E]);"] ++ one "result", want := ["<xy"] },
    { tag := "argument_struct", decls := ["string tag_name(Tag x) { return x.name; }"], body := ["string result = tag_name(Tag{id: 1, name: #E});"] ++ one "result", want := ["xy"] },
    { tag := "argument_push", body := ["string[] target = [\"<\"];", "target.push(#E);"] ++ one "target[1]", want := ["xy"] },
    { tag := "argument_print", body := ["println(#E);"], want := ["xy"] },
    { tag := "argument_builtin", body := ["string hay = \"axyb\";", "int result = hay.indexOf(#E) as int;"] ++ one "result", want := ["1"] },
    -- 値の組み立て
    { tag := "element", body := ["string[2] target = [\"<\", #E];"] ++ one "target[1]", want := ["xy"] },
    { tag := "element_slice", body := ["string[] target = [\"<\", #E];"] ++ one "target[1]", want := ["xy"] },
    { tag := "member", body := ["Tag target = Tag{id: 1, name: #E};"] ++ one "target.name", want := ["xy"] },
    { tag := "member_member", body := ["Page target = Page{k: 1, tag: Tag{id: 1, name: #E}, list: [\"a\", \"b\"]};"] ++ one "target.tag.name", want := ["xy"] },
    { tag := "member_element", body := ["Page target = Page{k: 1, tag: Tag{id: 1, name: \"n\"}, list: [\"a\", #E]};"] ++ one "target.list[1]", want := ["xy"] },
    { tag := "member_generic", body := ["Box<string> target = Box<string>{v: #E};"] ++ one "target.v", want := ["xy"] },
    { tag := "payload", body := ["Word target = Word::Just(#E);", "match (target) { Word::Just(x) => { println(\"{x}\"); } _ => { println(\"other\"); } }"], want := ["xy"] },
    { tag := "payload_option", body := ["Option<string> target = Option::Some(#E);", "string none = \"none\";"] ++ one "target.unwrap_or(none)", want := ["xy"] },
    { tag := "payload_err", body := ["Result<int, string> target = Result::Err(#E);", "match (target) { Result::Ok(x) => { println(\"{x}\"); } Result::Err(x) => { println(\"{x}\"); } }"], want := ["xy"] },
    -- 演算と、値そのものの使い方
    { tag := "operand_left", body := ["string result = #P + \">\";"] ++ one "result", want := ["xy>"] },
    { tag := "operand_right", body := ["string result = \"<\" + #P;"] ++ one "result", want := ["<xy"] },
    { tag := "operand_middle", body := ["string result = \"<\" + #P + \">\";"] ++ one "result", want := ["<xy>"] },
    { tag := "operand_equal", body := ["bool result = #P == \"xy\";"] ++ one "result", want := ["true"] },
    { tag := "operand_differ", body := ["bool result = \"xz\" != #P;"] ++ one "result", want := ["true"] },
    { tag := "operand_less", body := ["bool result = \"xa\" < #P;"] ++ one "result", want := ["true"] },
    { tag := "operand_and", body := ["bool yes = true;", "bool result = yes && #P == \"xy\";"] ++ one "result", want := ["true"] },
    { tag := "operand_skipped", body := ["bool no = false;", "bool result = no && #P == \"xy\";"] ++ one "result", want := ["false"], times := 0 },
    { tag := "receiver", body := ["int result = #P.len() as int;"] ++ one "result", want := ["2"] },
    { tag := "receiver_text", body := ["string result = #P.toUpperCase();"] ++ one "result", want := ["XY"] },
    { tag := "receiver_receiver", body := ["string result = #P.toUpperCase().substring(1, 2);"] ++ one "result", want := ["Y"] },
    { tag := "subscript", body := ["char result = #P[1];"] ++ one "result", want := ["y"] },
    { tag := "branch_then", body := ["bool yes = true;", "string result = yes ? #T : \"no\";"] ++ one "result", want := ["xy"] },
    { tag := "branch_else", body := ["bool no = false;", "string result = no ? \"no\" : #T;"] ++ one "result", want := ["xy"] },
    { tag := "branch_skipped", body := ["bool yes = true;", "string result = yes ? \"yes\" : #T;"] ++ one "result", want := ["yes"], times := 0 },
    { tag := "branch_condition", body := ["int result = #P == \"xy\" ? 1 : 2;"] ++ one "result", want := ["1"] },
    -- 制御の構文
    { tag := "if", body := ["if (#P == \"xy\") { println(\"yes\"); } else { println(\"no\"); }"], want := ["yes"] },
    { tag := "for_in", body := ["for (char ch in #E) { println(\"{ch}\"); }"], want := ["x", "y"] },
    { tag := "for_in_list", body := ["for (x in [\"<\", #E]) { println(\"{x}\"); }"], want := ["<", "xy"] },
    { tag := "switch", body := ["switch (#E) { case (\"xy\") { println(\"xy\"); } else { println(\"other\"); } }"], want := ["xy"] },
    { tag := "match_guard", body := ["int key = 1;", "match (key) { x if #P == \"xy\" => { println(\"yes\"); } _ => { println(\"no\"); } }"], want := ["yes"] },
    { tag := "match_arm", body := ["int key = 1;", "string result = match (key) { 1 => #E, _ => \"no\", };"] ++ one "result", want := ["xy"] },
    { tag := "match_arm_skipped", body := ["int key = 1;", "string result = match (key) { 1 => \"yes\", _ => #E, };"] ++ one "result", want := ["yes"], times := 0 },
    { tag := "block", body := ["string result = \"\";", "{ string inner = #E; result = inner; }"] ++ one "result", want := ["xy"] },
    { tag := "defer", body := ["string result = \"\";", "{ defer { result = #E; } result = \"no\"; }"] ++ one "result", want := ["xy"] },
    -- 戻り値と文字列の補間
    { tag := "return", inside := some ("string", ["return #E;"]), body := ["string result = #R();"] ++ one "result", want := ["xy"] },
    { tag := "return_union", inside := some ("Num", ["return #E;"]), body := ["Num result = #R();"] ++ one "result as string", want := ["xy"] },
    { tag := "text", body := ["println(\"[{#E}]\");"], want := ["[xy]"], inText := true },
    { tag := "text_format", body := ["println(\"[{#P:*>4}]\");"], want := ["[**xy]"], inText := true } ]

def textKind : Kind := { tag := "text", prelude, forms := textForms, places := textPlaces }

def textGroups : List (String × List ExecCase) := [group textKind]

end CmVerify.Items.Cm.Expr02
