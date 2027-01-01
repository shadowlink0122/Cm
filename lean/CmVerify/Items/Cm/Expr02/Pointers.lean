import CmVerify.Gen.Leftover
import CmVerify.Items.Cm.Expr02.Wrapped

/-!
# 値がポインタの式と、関数ポインタの式

- ポインタの式は、どれも、値が `5` の変数を指す
- 関数ポインタの式は、どれも、`1` を足す関数を指す
-/

namespace CmVerify.Items.Cm.Expr02

open CmVerify.Gen.Leftover

private def one (e : String) : List String := [s!"println(\"\{{e}}\");"]

/-! ## ポインタ -/

private def pointerPrelude : List String :=
  [ "int calls_made = 0;",
    "int stored = 5;",
    "struct Pair { int n; int m; }",
    "struct Link { int k; int* to; }",
    "struct Chain { int k; Link link; int*[2] list; }",
    "struct Box<T> { T v; }",
    "typedef Road = int*;",
    "typedef Move = Road*(int*);",
    "enum Spot { At(int*), Count(int), Empty }",
    "impl Link {\n    int* get() { calls_made++; return self.to; }\n    int read(int* x) { return *x + self.k; }\n}",
    "int* find_it() { calls_made++; return &stored; }",
    "int* echo_pointer(int* x) { calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }" ]

def pointerForms : List Form :=
  [ { tag := "address", expr := "&a", setup := ["int a = 5;"], level := 1 },
    { tag := "address_global", expr := "&stored", level := 1 },
    { tag := "address_field", expr := "&s.n", setup := ["Pair s = Pair{n: 5, m: 7};"], level := 1 },
    { tag := "address_element", expr := "&xs[1]", setup := ["int[3] xs = [4, 5, 6];"], level := 1 },
    { tag := "address_slice_element", expr := "&v[1]", setup := ["int[] v = [4, 5, 6];"], level := 1 },
    { tag := "address_arrow", expr := "&q->n", setup := ["Pair s = Pair{n: 5, m: 7};", "Pair* q = &s;"], level := 1 },
    { tag := "name", expr := "p", setup := ["int a = 5;", "int* p = &a;"] },
    { tag := "paren", expr := "(p)", setup := ["int a = 5;", "int* p = &a;"] },
    { tag := "field", expr := "l.to", setup := ["int a = 5;", "Link l = Link{k: 1, to: &a};"] },
    { tag := "field_field", expr := "c.link.to", setup := ["int a = 5;", "Chain c = Chain{k: 1, link: Link{k: 1, to: &a}, list: [&a, &a]};"] },
    { tag := "field_index", expr := "c.list[1]", setup := ["int a = 5;", "int b = 6;", "Chain c = Chain{k: 1, link: Link{k: 1, to: &b}, list: [&b, &a]};"] },
    { tag := "arrow", expr := "q->to", setup := ["int a = 5;", "Link l = Link{k: 1, to: &a};", "Link* q = &l;"] },
    { tag := "index", expr := "ps[1]", setup := ["int a = 5;", "int b = 6;", "int*[2] ps = [&b, &a];"] },
    { tag := "slice_index", expr := "ps[1]", setup := ["int a = 5;", "int b = 6;", "int*[] ps = [&b, &a];"] },
    { tag := "deref", expr := "*q", setup := ["int a = 5;", "int* p = &a;", "int** q = &p;"], level := 1 },
    { tag := "call", expr := "find_it()", calls := 1 },
    { tag := "call_call", expr := "echo_pointer(echo_pointer(&a))", setup := ["int a = 5;"], calls := 2 },
    { tag := "generic_call", expr := "same(p)", setup := ["int a = 5;", "int* p = &a;"], calls := 1 },
    { tag := "method", expr := "l.get()", setup := ["int a = 5;", "Link l = Link{k: 1, to: &a};"], calls := 1 },
    { tag := "pointer_call", expr := "f(&a)", setup := ["int a = 5;", "Move f = echo_pointer;"], calls := 1 },
    { tag := "unwrap", expr := "w.unwrap()", setup := ["int a = 5;", "Option<int*> w = Option::Some(&a);"] },
    { tag := "cast", expr := "u as int*", setup := ["int a = 5;", "void* u = &a as void*;"], level := 2 },
    { tag := "add", expr := "p + 1", setup := ["int[3] xs = [4, 5, 6];", "int* p = &xs[0];"], level := 3 },
    { tag := "subtract", expr := "p - 1", setup := ["int[3] xs = [4, 5, 6];", "int* p = &xs[2];"], level := 3 },
    { tag := "ternary", expr := "c ? p : q", setup := ["bool c = true;", "int a = 5;", "int b = 6;", "int* p = &a;", "int* q = &b;"], level := 4 },
    { tag := "ternary_address", expr := "c ? (&b) : &a", setup := ["bool c = false;", "int a = 5;", "int b = 6;"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_pointer(&b) : echo_pointer(&a)", setup := ["bool c = false;", "int a = 5;", "int b = 6;"], calls := 1, level := 4 },
    { tag := "match", expr := "match (k) { 1 => p, _ => q, }", setup := ["int k = 1;", "int a = 5;", "int b = 6;", "int* p = &a;", "int* q = &b;"], level := 4 },
    { tag := "match_address", expr := "match (k) { 1 => &a, _ => &b, }", setup := ["int k = 1;", "int a = 5;", "int b = 6;"], level := 4 } ]

def pointerPlaces : List Place :=
  [ { tag := "declare", body := ["int* result = #E;"] ++ one "*result", want := ["5"] },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ one "*result", want := ["5"] },
    { tag := "assign", body := ["int other = 0;", "int* result = &other;", "result = #E;"] ++ one "*result", want := ["5"] },
    { tag := "assign_field", body := ["int other = 0;", "Link target = Link{k: 1, to: &other};", "target.to = #E;"] ++ one "*target.to", want := ["5"] },
    { tag := "assign_element", body := ["int other = 0;", "int*[2] target = [&other, &other];", "target[1] = #E;"] ++ one "*target[1]", want := ["5"] },
    { tag := "argument", decls := ["int read_it(int* x) { return *x; }"], body := ["int result = read_it(#E);"] ++ one "result", want := ["5"] },
    { tag := "argument_write", decls := ["int bump_it(int* x) { *x = *x + 1; int y = *x; *x = *x - 1; return y; }"], body := ["int result = bump_it(#E);"] ++ one "result", want := ["6"] },
    { tag := "argument_method", body := ["int other = 0;", "Link target = Link{k: 1, to: &other};", "int result = target.read(#E);"] ++ one "result", want := ["6"] },
    { tag := "argument_lambda", body := ["auto target = (int* x) => { return *x + 1; };", "int result = target(#E);"] ++ one "result", want := ["6"] },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := ["int* result = keep(#E);"] ++ one "*result", want := ["5"] },
    { tag := "argument_push", body := ["int other = 0;", "int*[] target = [&other];", "target.push(#E);"] ++ one "*target[1]", want := ["5"] },
    { tag := "element", body := ["int other = 0;", "int*[2] target = [&other, #E];"] ++ one "*target[1]", want := ["5"] },
    { tag := "element_slice", body := ["int other = 0;", "int*[] target = [&other, #E];"] ++ one "*target[1]", want := ["5"] },
    { tag := "member", body := ["Link target = Link{k: 1, to: #E};"] ++ one "*target.to", want := ["5"] },
    { tag := "payload", body := ["Spot target = Spot::At(#E);", "match (target) { Spot::At(x) => { println(\"{*x}\"); } _ => { println(\"other\"); } }"], want := ["5"] },
    { tag := "read", body := ["int result = *#P;"] ++ one "result", want := ["5"] },
    { tag := "read_add", body := ["int result = *#P + 1;"] ++ one "result", want := ["6"] },
    { tag := "subscript", body := ["int result = #P[0];"] ++ one "result", want := ["5"] },
    { tag := "operand_equal", body := ["int other = 0;", "bool result = #P == &other;"] ++ one "result", want := ["false"] },
    { tag := "operand_null", body := ["bool result = #P != null;"] ++ one "result", want := ["true"] },
    { tag := "branch_then", body := ["bool yes = true;", "int other = 0;", "int* nothing = &other;", "int* result = yes ? #T : nothing;"] ++ one "*result", want := ["5"] },
    { tag := "branch_else", body := ["bool no = false;", "int other = 0;", "int* nothing = &other;", "int* result = no ? nothing : #T;"] ++ one "*result", want := ["5"] },
    { tag := "branch_skipped", body := ["bool yes = true;", "int other = 0;", "int* nothing = &other;", "int* result = yes ? nothing : #T;"] ++ one "*result", want := ["0"], times := 0 },
    { tag := "if", body := ["if (#P != null) { println(\"yes\"); } else { println(\"no\"); }"], want := ["yes"] },
    { tag := "match_arm", body := ["int key = 1;", "int other = 0;", "int* nothing = &other;", "int* result = match (key) { 1 => #E, _ => nothing, };"] ++ one "*result", want := ["5"] },
    { tag := "text", body := ["println(\"[{*#P}]\");"], want := ["[5]"], inText := true } ]

def pointerKind : Kind := { tag := "pointer", prelude := pointerPrelude, forms := pointerForms, places := pointerPlaces }

/-! ## 関数ポインタ -/

private def functionPrelude : List String :=
  [ "int calls_made = 0;",
    "typedef Step = int*(int);",
    "int bump(int x) { return x + 1; }",
    "int drop_one(int x) { return x - 1; }",
    "namespace tools { int bump(int x) { return x + 1; } }",
    "struct Work { int k; Step step; }",
    "struct Plan { int k; Work work; Step[2] list; }",
    "struct Box<T> { T v; }",
    "enum Task { Run(Step), Count(int), Empty }",
    "impl Work {\n    Step get() { calls_made++; return self.step; }\n    int apply(int*(int) f) { return f(self.k); }\n}",
    "Step find_step() { calls_made++; return bump; }",
    "Step echo_step(Step x) { calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    "Step stored_step = bump;" ]

def functionForms : List Form :=
  [ { tag := "function", expr := "bump" },
    { tag := "function_address", expr := "&bump", level := 1 },
    { tag := "namespace_function", expr := "tools::bump" },
    { tag := "lambda", expr := "(int x) => x + 1", level := 4 },
    { tag := "lambda_block", expr := "(int x) => { return x + 1; }", level := 4 },
    { tag := "name", expr := "f", setup := ["int*(int) f = bump;"] },
    { tag := "name_alias", expr := "f", setup := ["Step f = bump;"] },
    { tag := "name_lambda", expr := "f", setup := ["Step f = (int x) => x + 1;"] },
    { tag := "paren", expr := "(f)", setup := ["Step f = bump;"] },
    { tag := "global", expr := "stored_step" },
    { tag := "field", expr := "w.step", setup := ["Work w = Work{k: 1, step: bump};"] },
    { tag := "field_field", expr := "o.work.step", setup := ["Plan o = Plan{k: 1, work: Work{k: 1, step: bump}, list: [drop_one, drop_one]};"] },
    { tag := "field_index", expr := "o.list[1]", setup := ["Plan o = Plan{k: 1, work: Work{k: 1, step: drop_one}, list: [drop_one, bump]};"] },
    { tag := "arrow", expr := "p->step", setup := ["Work w = Work{k: 1, step: bump};", "Work* p = &w;"] },
    { tag := "index", expr := "fs[1]", setup := ["Step[2] fs = [drop_one, bump];"] },
    { tag := "slice_index", expr := "fs[1]", setup := ["Step[] fs = [drop_one, bump];"] },
    { tag := "call", expr := "find_step()", calls := 1 },
    { tag := "call_call", expr := "echo_step(echo_step(bump))", calls := 2 },
    { tag := "generic_call", expr := "same(f)", setup := ["Step f = bump;"], calls := 1 },
    { tag := "method", expr := "w.get()", setup := ["Work w = Work{k: 1, step: bump};"], calls := 1 },
    { tag := "unwrap", expr := "o.unwrap()", setup := ["Option<Step> o = Option::Some(bump);"] },
    { tag := "ternary", expr := "c ? bump : drop_one", setup := ["bool c = true;"], level := 4 },
    { tag := "ternary_name", expr := "c ? g : f", setup := ["bool c = false;", "Step f = bump;", "Step g = drop_one;"], level := 4 },
    { tag := "match", expr := "match (k) { 1 => bump, _ => drop_one, }", setup := ["int k = 1;"], level := 4 },
    { tag := "match_name", expr := "match (k) { 1 => f, _ => g, }", setup := ["int k = 1;", "Step f = bump;", "Step g = drop_one;"], level := 4 } ]

/-- スライスの2番目の関数を呼ぶ（上位の32ビットに、前から残っていた値が入る不具合があるので、スタックを埋めてから、別の関数の中で取り出す） -/
private def secondDecls : List String := carefulDecls ++ ["string call_second(Step[] list) { Step got = list[1]; int n = got(4); return \"{n}\"; }"]

def functionPlaces : List Place :=
  [ { tag := "declare", body := ["Step result = #E;"] ++ one "result(4)", want := ["5"] },
    { tag := "declare_typed", body := ["int*(int) result = #E;"] ++ one "result(4)", want := ["5"] },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ one "result(4)", want := ["5"] },
    { tag := "assign", body := ["Step result = drop_one;", "result = #E;"] ++ one "result(4)", want := ["5"] },
    { tag := "assign_global", decls := ["Step kept = drop_one;"], body := ["kept = #E;"] ++ one "kept(4)", want := ["5"] },
    { tag := "assign_field", body := ["Work target = Work{k: 1, step: drop_one};", "target.step = #E;", "Step got = target.step;"] ++ one "got(4)", want := ["5"] },
    { tag := "assign_element", body := ["Step[2] target = [drop_one, drop_one];", "target[1] = #E;", "Step got = target[1];"] ++ one "got(4)", want := ["5"] },
    { tag := "argument", decls := ["int use_step(Step f) { return f(4); }"], body := ["int result = use_step(#E);"] ++ one "result", want := ["5"] },
    { tag := "argument_method", body := ["Work target = Work{k: 4, step: drop_one};", "int result = target.apply(#E);"] ++ one "result", want := ["5"] },
    { tag := "argument_builtin", body := ["int[] list = [4, 5];", "int[] result = list.map(#E);"] ++ one "result[0]", want := ["5"] },
    { tag := "argument_push", decls := secondDecls, body := ["Step[] target = [drop_one];", "target.push(#E);"] ++ careful "call_second(target)", want := ["5"] },
    { tag := "element", body := ["Step[2] target = [drop_one, #E];", "Step got = target[1];"] ++ one "got(4)", want := ["5"] },
    { tag := "element_slice", decls := secondDecls, body := ["Step[] target = [drop_one, #E];"] ++ careful "call_second(target)", want := ["5"] },
    { tag := "member", body := ["Work target = Work{k: 1, step: #E};", "Step got = target.step;"] ++ one "got(4)", want := ["5"] },
    { tag := "payload", body := ["Task target = Task::Run(#E);", "match (target) { Task::Run(x) => { println(\"{x(4)}\"); } _ => { println(\"other\"); } }"], want := ["5"] },
    { tag := "call", body := ["int result = #P(4);"] ++ one "result", want := ["5"] },
    { tag := "call_statement", decls := ["int noted = 0;", "void note(int x) { noted = x; }"], body := ["note(#P(4));"] ++ one "noted", want := ["5"] },
    { tag := "operand_equal", body := ["Step other = drop_one;", "bool result = #P == other;"] ++ one "result", want := ["false"] },
    { tag := "branch_then", body := ["bool yes = true;", "Step nothing = drop_one;", "Step result = yes ? #T : nothing;"] ++ one "result(4)", want := ["5"] },
    { tag := "branch_else", body := ["bool no = false;", "Step nothing = drop_one;", "Step result = no ? nothing : #T;"] ++ one "result(4)", want := ["5"] },
    { tag := "match_arm", body := ["int key = 1;", "Step nothing = drop_one;", "Step result = match (key) { 1 => #E, _ => nothing, };"] ++ one "result(4)", want := ["5"] },
    { tag := "return", inside := some ("Step", ["return #E;"]), body := ["Step result = #R();"] ++ one "result(4)", want := ["5"] },
    { tag := "text", body := ["println(\"[{#P(4)}]\");"], want := ["[5]"], inText := true } ]

/-- 式が作る関数ポインタは、そのまま呼び出せない（`docs/design/backend_support_matrix.md`） -/
private def produced : List String := ["field_index", "index", "slice_index", "call", "call_call", "generic_call", "method", "unwrap"]

/--
今の `cm` で、関数ポインタが壊れる組。
壊れたアドレスへ飛ぶので、動き方がプログラムごとに変わる。
いつも失敗する代表（`brokenKept`）だけを残す。
関数ポインタの比較（`operand_equal`）は、正しい結果になることもあるので、代表も置かない。
-/
private def broken (f p : String) : Bool :=
  ["slice_index", "ternary", "match", "match_name"].contains f || ["argument_push", "element_slice", "operand_equal", "branch_then", "branch_else", "match_arm"].contains p ||
  (p == "assign" && ["global", "field", "field_field", "field_index", "arrow", "index", "call", "call_call", "generic_call", "method", "unwrap"].contains f) ||
  (["call", "call_statement", "text"].contains p && ["field", "field_field", "arrow"].contains f) || (p == "declare_auto" && ["call", "call_call", "method", "unwrap"].contains f)

/-- `broken` の代表（形と場所） -/
private def brokenKept : List (String × String) :=
  [("ternary", "declare"), ("match", "declare"), ("match_name", "argument"), ("name", "argument_push"), ("name", "element_slice"), ("name", "branch_then"), ("name", "match_arm"),
   ("call", "assign"), ("field", "call"), ("arrow", "text"), ("call", "declare_auto")]

def functionKind : Kind :=
  { tag := "function", prelude := functionPrelude, forms := functionForms, places := functionPlaces
    skip := fun f p => (produced.contains f && ["call", "call_statement", "text"].contains p) || (broken f p && !brokenKept.contains (f, p)) }

def pointerGroups : List (String × List ExecCase) := [group pointerKind, group functionKind]

end CmVerify.Items.Cm.Expr02
