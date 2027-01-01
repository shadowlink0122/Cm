import CmVerify.Items.Cm.Expr02.Rows

/-!
# 値が `bool` の式

どの形の値も `true` である。
-/

namespace CmVerify.Items.Cm.Expr02

private def prelude : List String :=
  [ "int calls_made = 0;",
    "struct Flag { int k; bool on; }",
    "struct Panel { int k; Flag flag; bool[2] lamps; }",
    "struct Box<T> { T v; }",
    "enum Signal { Lit(bool), Count(int), Empty }",
    "typedef Num = int | string;",
    "impl Flag {\n    bool get() { calls_made++; return self.on; }\n    Flag twin() { return self; }\n    int pick(bool x) { if (x) { return self.k; } return 0; }\n    static bool yes() { calls_made++; return true; }\n    static bool echo_bool(bool x) { calls_made++; return x; }\n}",
    "namespace tools { bool yes() { calls_made++; return true; } }",
    "bool yes_call() { calls_made++; return true; }",
    "bool echo_bool(bool x) { calls_made++; return x; }",
    "int echo(int x) { calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    "bool stored_bool = true;",
    "const bool FIXED_BOOL = true;" ]

def truthForms : List Form :=
  [ { tag := "literal", expr := "true" },
    { tag := "name", expr := "a", setup := ["bool a = true;"] },
    { tag := "constant", expr := "a", setup := ["const bool a = true;"] },
    { tag := "global", expr := "stored_bool" },
    { tag := "global_constant", expr := "FIXED_BOOL" },
    { tag := "paren", expr := "(a)", setup := ["bool a = true;"] },
    { tag := "field", expr := "s.on", setup := ["Flag s = Flag{k: 1, on: true};"] },
    { tag := "field_field", expr := "o.flag.on", setup := ["Panel o = Panel{k: 1, flag: Flag{k: 1, on: true}, lamps: [false, false]};"] },
    { tag := "field_index", expr := "o.lamps[1]", setup := ["Panel o = Panel{k: 1, flag: Flag{k: 1, on: false}, lamps: [false, true]};"] },
    { tag := "arrow", expr := "p->on", setup := ["Flag s = Flag{k: 1, on: true};", "Flag* p = &s;"] },
    { tag := "index", expr := "xs[1]", setup := ["bool[3] xs = [false, true, false];"] },
    { tag := "index_index", expr := "g[1][0]", setup := ["bool[2][2] g = [[false, false], [true, false]];"] },
    { tag := "slice_index", expr := "v[1]", setup := ["bool[] v = [false, true, false];"] },
    { tag := "deref", expr := "*p", setup := ["bool a = true;", "bool* p = &a;"], level := 1 },
    { tag := "call", expr := "yes_call()", calls := 1 },
    { tag := "call_call", expr := "echo_bool(echo_bool(true))", calls := 2 },
    { tag := "generic_call", expr := "same(true)", calls := 1 },
    { tag := "namespace_call", expr := "tools::yes()", calls := 1 },
    { tag := "static_call", expr := "Flag::yes()", calls := 1 },
    { tag := "method", expr := "s.get()", setup := ["Flag s = Flag{k: 1, on: true};"], calls := 1 },
    { tag := "method_method", expr := "s.twin().get()", setup := ["Flag s = Flag{k: 1, on: true};"], calls := 1 },
    { tag := "pointer_call", expr := "f(true)", setup := ["bool*(bool) f = echo_bool;"], calls := 1 },
    { tag := "lambda_call", expr := "h(true)", setup := ["auto h = (bool x) => { return Flag::echo_bool(x); };"], calls := 1 },
    { tag := "unwrap", expr := "w.unwrap()", setup := ["Option<bool> w = Option::Some(true);"] },
    { tag := "is_some", expr := "w.is_some()", setup := ["Option<int> w = Option::Some(5);"] },
    { tag := "contains", expr := "v.contains(6)", setup := ["int[] v = [5, 6];"] },
    { tag := "some", expr := "v.some((int x) => x == 6)", setup := ["int[] v = [5, 6];"] },
    { tag := "starts", expr := "t.startsWith(u)", setup := ["string t = \"abc\";", "string u = \"ab\";"] },
    { tag := "not", expr := "!a", setup := ["bool a = false;"], level := 1 },
    { tag := "not_call", expr := "!echo_bool(false)", calls := 1, level := 1 },
    { tag := "not_paren", expr := "!(a == 6)", setup := ["int a = 5;"], level := 1 },
    { tag := "cast", expr := "a as bool", setup := ["int a = 5;"], level := 2 },
    { tag := "is", expr := "n is int", setup := ["Num n = 5;"], level := 2 },
    { tag := "equal", expr := "a == 5", setup := ["int a = 5;"], level := 3 },
    { tag := "equal_text", expr := "t == u", setup := ["string t = \"ab\";", "string u = \"ab\";"], level := 3 },
    { tag := "equal_call", expr := "echo(5) == echo(5)", calls := 2, level := 3 },
    { tag := "less", expr := "a < 6", setup := ["int a = 5;"], level := 3 },
    { tag := "and", expr := "a && b", setup := ["bool a = true;", "bool b = true;"], level := 3 },
    { tag := "and_calls", expr := "echo_bool(true) && echo_bool(true)", calls := 2, level := 3 },
    { tag := "or", expr := "a || b", setup := ["bool a = false;", "bool b = true;"], level := 3 },
    { tag := "or_calls", expr := "echo_bool(true) || echo_bool(true)", calls := 1, level := 3 },
    { tag := "and_or", expr := "a && b || c", setup := ["bool a = false;", "bool b = true;", "bool c = true;"], level := 3 },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", "bool a = true;", "bool b = false;"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_bool(false) : echo_bool(true)", setup := ["bool c = false;"], calls := 1, level := 4 },
    { tag := "match", expr := "match (k) { 1 => true, _ => false, }", setup := ["int k = 1;"], level := 4 },
    { tag := "match_call", expr := "match (k) { 1 => echo_bool(false), _ => echo_bool(true), }", setup := ["int k = 2;"], calls := 1, level := 4 } ]

private def one (e : String) : List String := [s!"println(\"\{{e}}\");"]

def truthPlaces : List Place :=
  [ { tag := "declare", body := ["bool result = #E;"] ++ one "result", want := ["true"] },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ one "result", want := ["true"] },
    { tag := "declare_const", body := ["const bool result = #E;"] ++ one "result", want := ["true"] },
    { tag := "assign", body := ["bool result = false;", "result = #E;"] ++ one "result", want := ["true"] },
    { tag := "assign_global", decls := ["bool kept = false;"], body := ["kept = #E;"] ++ one "kept", want := ["true"] },
    { tag := "assign_field", body := ["Flag target = Flag{k: 1, on: false};", "target.on = #E;"] ++ one "target.on", want := ["true"] },
    { tag := "assign_element", body := ["bool[2] target = [false, false];", "target[1] = #E;"] ++ one "target[1]", want := ["true"] },
    { tag := "assign_slice_element", body := ["bool[] target = [false, false];", "target[1] = #E;"] ++ one "target[1]", want := ["true"] },
    { tag := "assign_deref", body := ["bool target = false;", "bool* link = &target;", "*link = #E;"] ++ one "target", want := ["true"] },
    { tag := "argument", decls := ["int chosen(bool x) { return x ? 1 : 2; }"], body := ["int result = chosen(#E);"] ++ one "result", want := ["1"] },
    { tag := "argument_method", body := ["Flag target = Flag{k: 7, on: false};", "int result = target.pick(#E);"] ++ one "result", want := ["7"] },
    { tag := "argument_lambda", body := ["auto target = (bool x) => { return x ? 1 : 2; };", "int result = target(#E);"] ++ one "result", want := ["1"] },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := ["bool result = keep(#E);"] ++ one "result", want := ["true"] },
    { tag := "argument_push", body := ["bool[] target = [false];", "target.push(#E);"] ++ one "target[1]", want := ["true"] },
    { tag := "argument_print", body := ["println(#E);"], want := ["true"] },
    { tag := "element", body := ["bool[2] target = [false, #E];"] ++ one "target[1]", want := ["true"] },
    { tag := "element_slice", body := ["bool[] target = [false, #E];"] ++ one "target[1]", want := ["true"] },
    { tag := "member", body := ["Flag target = Flag{k: 1, on: #E};"] ++ one "target.on", want := ["true"] },
    { tag := "member_generic", body := ["Box<bool> target = Box<bool>{v: #E};"] ++ one "target.v", want := ["true"] },
    { tag := "payload", body := ["Signal target = Signal::Lit(#E);", "match (target) { Signal::Lit(x) => { println(\"{x}\"); } _ => { println(\"other\"); } }"], want := ["true"] },
    { tag := "payload_option", body := ["Option<bool> target = Option::Some(#E);"] ++ one "target.unwrap_or(false)", want := ["true"] },
    -- 条件
    { tag := "if", body := ["if (#E) { println(\"yes\"); } else { println(\"no\"); }"], want := ["yes"] },
    { tag := "else_if", body := ["bool no = false;", "if (no) { println(\"first\"); } else if (#E) { println(\"yes\"); } else { println(\"no\"); }"], want := ["yes"] },
    { tag := "while", body := ["int count = 0;", "while (#P && count < 3) { count = count + 1; }"] ++ one "count", want := ["3"], times := 4 },
    { tag := "while_break", body := ["int count = 0;", "while (#E) { count = count + 1; if (count == 2) { break; } }"] ++ one "count", want := ["2"], times := 2 },
    { tag := "for", body := ["int count = 0;", "for (int i = 0; i < 3 && #P; i++) { count = count + 2; }"] ++ one "count", want := ["6"], times := 3 },
    { tag := "branch_condition", body := ["int result = #P ? 1 : 2;"] ++ one "result", want := ["1"] },
    { tag := "branch_then", body := ["bool yes = true;", "bool result = yes ? #T : false;"] ++ one "result", want := ["true"] },
    { tag := "branch_else", body := ["bool no = false;", "bool result = no ? false : #T;"] ++ one "result", want := ["true"] },
    { tag := "branch_skipped", body := ["bool yes = true;", "bool result = yes ? false : #T;"] ++ one "result", want := ["false"], times := 0 },
    { tag := "match_guard", body := ["int key = 1;", "match (key) { z if #E => { println(\"yes\"); } _ => { println(\"no\"); } }"], want := ["yes"] },
    -- 演算
    { tag := "operand_not", body := ["bool result = !#P;"] ++ one "result", want := ["false"] },
    { tag := "operand_and_left", body := ["bool yes = true;", "bool result = #P && yes;"] ++ one "result", want := ["true"] },
    { tag := "operand_and_right", body := ["bool yes = true;", "bool result = yes && #P;"] ++ one "result", want := ["true"] },
    { tag := "operand_or_left", body := ["bool no = false;", "bool result = #P || no;"] ++ one "result", want := ["true"] },
    { tag := "operand_or_right", body := ["bool no = false;", "bool result = no || #P;"] ++ one "result", want := ["true"] },
    { tag := "operand_and_skipped", body := ["bool no = false;", "bool result = no && #P;"] ++ one "result", want := ["false"], times := 0 },
    { tag := "operand_or_skipped", body := ["bool yes = true;", "bool result = yes || #P;"] ++ one "result", want := ["true"], times := 0 },
    { tag := "operand_equal", body := ["bool yes = true;", "bool result = #P == yes;"] ++ one "result", want := ["true"] },
    { tag := "operand_differ", body := ["bool yes = true;", "bool result = yes != #P;"] ++ one "result", want := ["false"] },
    { tag := "operand_cast", body := ["int result = #P as int;"] ++ one "result", want := ["1"] },
    -- そのほか
    { tag := "match", body := ["match (#E) { true => { println(\"yes\"); } false => { println(\"no\"); } }"], want := ["yes"] },
    { tag := "match_value", body := ["int result = match (#E) { true => 1, false => 2, };"] ++ one "result", want := ["1"] },
    { tag := "match_arm", body := ["int key = 1;", "bool result = match (key) { 1 => #E, _ => false, };"] ++ one "result", want := ["true"] },
    { tag := "match_arm_skipped", body := ["int key = 1;", "bool result = match (key) { 1 => false, _ => #E, };"] ++ one "result", want := ["false"], times := 0 },
    { tag := "return", inside := some ("bool", ["return #E;"]), body := ["bool result = #R();"] ++ one "result", want := ["true"] },
    { tag := "return_early", inside := some ("int", ["if (#E) { return 1; }", "return 2;"]), body := ["int result = #R();"] ++ one "result", want := ["1"] },
    { tag := "text", body := ["println(\"[{#E}]\");"], want := ["[true]"], inText := true } ]

def truthKind : Kind := { tag := "bool", prelude, forms := truthForms, places := truthPlaces }

def truthGroups : List (String × List ExecCase) := [group truthKind]

end CmVerify.Items.Cm.Expr02
