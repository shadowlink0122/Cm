import CmVerify.Items.Cm.Expr02.Text

/-!
# 値が構造体の式

どの形の値も、`n` が `5`、`word` が `"xy"` の `Pair` である。
-/

namespace CmVerify.Items.Cm.Expr02

private def prelude : List String :=
  [ "int calls_made = 0;",
    "struct Pair with Eq { int n; string word; }",
    "struct Outer { int k; Pair inner; Pair[2] items; }",
    "struct Box<T> { T v; }",
    "typedef Change = Pair*(Pair);",
    "enum Parcel { Filled(Pair), Count(int), Empty }",
    "interface Shower { string shown(); }",
    "impl Pair {\n    self(int n, string word) { self.n = n; self.word = word; }\n    string line() { return \"{self.n} {self.word}\"; }\n    int get() { return self.n; }\n    Pair twin() { calls_made++; return self; }\n    string with_pair(Pair x) { return \"{self.n} {x.n} {x.word}\"; }\n    static Pair made() { calls_made++; return Pair{n: 5, word: \"xy\"}; }\n    static Pair echo_pair(Pair x) { calls_made++; return x; }\n    operator Pair +(Pair x) { return Pair{n: self.n + x.n, word: self.word + x.word}; }\n}",
    "impl Pair for Shower { string shown() { return \"{self.n} {self.word}\"; } }",
    "namespace tools { Pair made() { calls_made++; return Pair{n: 5, word: \"xy\"}; } }",
    "Pair made() { calls_made++; return Pair{n: 5, word: \"xy\"}; }",
    "Pair echo_pair(Pair x) { calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    "Pair stored_pair = Pair{n: 5, word: \"xy\"};",
    "const Pair FIXED_PAIR = Pair{n: 5, word: \"xy\"};" ]

private def good : String := "Pair{n: 5, word: \"xy\"}"
private def other : String := "Pair{n: 1, word: \"no\"}"

def pairForms : List Form :=
  [ { tag := "literal", expr := good, quoted := true },
    { tag := "literal_names", expr := "Pair{word: b, n: a}", setup := ["int a = 5;", "string b = \"xy\";"] },
    { tag := "name", expr := "a", setup := [s!"Pair a = {good};"] },
    { tag := "constant", expr := "a", setup := [s!"const Pair a = {good};"] },
    { tag := "global", expr := "stored_pair" },
    { tag := "global_constant", expr := "FIXED_PAIR" },
    { tag := "paren", expr := "(a)", setup := [s!"Pair a = {good};"] },
    { tag := "field", expr := "o.inner", setup := [s!"Outer o = Outer\{k: 1, inner: {good}, items: [{other}, {other}]};"] },
    { tag := "field_index", expr := "o.items[1]", setup := [s!"Outer o = Outer\{k: 1, inner: {other}, items: [{other}, {good}]};"] },
    { tag := "field_generic", expr := "b.v", setup := [s!"Box<Pair> b = Box<Pair>\{v: {good}};"] },
    { tag := "arrow", expr := "p->inner", setup := [s!"Outer o = Outer\{k: 1, inner: {good}, items: [{other}, {other}]};", "Outer* p = &o;"] },
    { tag := "index", expr := "xs[1]", setup := [s!"Pair[3] xs = [{other}, {good}, {other}];"] },
    { tag := "index_index", expr := "g[1][0]", setup := [s!"Pair[2][2] g = [[{other}, {other}], [{good}, {other}]];"] },
    { tag := "slice_index", expr := "v[1]", setup := [s!"Pair[] v = [{other}, {good}, {other}];"] },
    { tag := "slice_index_index", expr := "r[1][0]", setup := ["Pair[][] r = [];", s!"Pair[] r0 = [{other}, {other}];", s!"Pair[] r1 = [{good}, {other}];", "r.push(r0);", "r.push(r1);"] },
    { tag := "pointer_index", expr := "p[1]", setup := [s!"Pair[3] xs = [{other}, {good}, {other}];", "Pair* p = &xs[0];"] },
    { tag := "deref", expr := "*p", setup := [s!"Pair a = {good};", "Pair* p = &a;"], level := 1 },
    { tag := "deref_deref", expr := "**q", setup := [s!"Pair a = {good};", "Pair* p = &a;", "auto q = &p;"], level := 1 },
    { tag := "call", expr := "made()", calls := 1 },
    { tag := "call_call", expr := "echo_pair(echo_pair(a))", setup := [s!"Pair a = {good};"], calls := 2 },
    { tag := "generic_call", expr := "same(a)", setup := [s!"Pair a = {good};"], calls := 1 },
    { tag := "generic_call_literal", expr := s!"same<Pair>({good})", calls := 1, quoted := true },
    { tag := "namespace_call", expr := "tools::made()", calls := 1 },
    { tag := "static_call", expr := "Pair::made()", calls := 1 },
    { tag := "method", expr := "a.twin()", setup := [s!"Pair a = {good};"], calls := 1 },
    { tag := "method_method", expr := "a.twin().twin()", setup := [s!"Pair a = {good};"], calls := 2 },
    { tag := "call_method", expr := "made().twin()", calls := 2 },
    { tag := "pointer_call", expr := "f(a)", setup := [s!"Pair a = {good};", "Change f = echo_pair;"], calls := 1 },
    { tag := "lambda_call", expr := "h(a)", setup := [s!"Pair a = {good};", "auto h = (Pair x) => { return Pair::echo_pair(x); };"], calls := 1 },
    { tag := "unwrap", expr := "w.unwrap()", setup := [s!"Option<Pair> w = Option::Some({good});"] },
    { tag := "unwrap_or", expr := "w.unwrap_or(a)", setup := [s!"Pair a = {good};", "Option<Pair> w = Option::None;"] },
    { tag := "operator", expr := "a + b", setup := ["Pair a = Pair{n: 2, word: \"x\"};", "Pair b = Pair{n: 3, word: \"y\"};"], level := 3 },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", s!"Pair a = {good};", s!"Pair b = {other};"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_pair(b) : echo_pair(a)", setup := ["bool c = false;", s!"Pair a = {good};", s!"Pair b = {other};"], calls := 1, level := 4 },
    { tag := "ternary_literal", expr := s!"c ? {good} : {other}", setup := ["bool c = true;"], level := 4, quoted := true },
    { tag := "match", expr := "match (k) { 1 => a, _ => b, }", setup := ["int k = 1;", s!"Pair a = {good};", s!"Pair b = {other};"], level := 4 },
    { tag := "match_call", expr := "match (k) { 1 => echo_pair(b), _ => echo_pair(a), }", setup := ["int k = 2;", s!"Pair a = {good};", s!"Pair b = {other};"], calls := 1, level := 4 },
    { tag := "match_literal", expr := s!"match (k) \{ 1 => {good}, _ => {other}, }", setup := ["int k = 1;"], level := 4, quoted := true } ]

private def show1 (e : String) : List String := ["println(\"{" ++ e ++ ".n} {" ++ e ++ ".word}\");"]
private def zero : String := "Pair{n: 0, word: \"\"}"

def pairPlaces : List Place :=
  [ -- 宣言と代入
    { tag := "declare", body := ["Pair result = #E;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "declare_const", body := ["const Pair result = #E;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "declare_interface", body := ["Shower result = #E;", "println(result.shown());"], want := ["5 xy"] },
    { tag := "assign", body := [s!"Pair result = {zero};", "result = #E;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "assign_global", decls := [s!"Pair kept = {zero};"], body := ["kept = #E;"] ++ show1 "kept", want := ["5 xy"] },
    { tag := "assign_field", body := [s!"Outer target = Outer\{k: 1, inner: {zero}, items: [{zero}, {zero}]};", "target.inner = #E;"] ++ show1 "target.inner", want := ["5 xy"] },
    { tag := "assign_arrow", body := [s!"Outer target = Outer\{k: 1, inner: {zero}, items: [{zero}, {zero}]};", "Outer* link = &target;", "link->inner = #E;"] ++ show1 "target.inner", want := ["5 xy"] },
    { tag := "assign_element", body := [s!"Pair[2] target = [{zero}, {zero}];", "target[1] = #E;"] ++ show1 "target[1]", want := ["5 xy"] },
    { tag := "assign_slice_element", body := [s!"Pair[] target = [{zero}, {zero}];", "target[1] = #E;"] ++ show1 "target[1]", want := ["5 xy"] },
    { tag := "assign_deref", body := [s!"Pair target = {zero};", "Pair* link = &target;", "*link = #E;"] ++ show1 "target", want := ["5 xy"] },
    { tag := "assign_interface", body := [s!"Shower target = {zero};", "target = #E;", "println(target.shown());"], want := ["5 xy"] },
    -- 実引数
    { tag := "argument", decls := ["string line_of(Pair x) { return \"{x.n} {x.word}\"; }"], body := ["string result = line_of(#E);", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "argument_second", decls := ["string second_line(int y, Pair x) { return \"{x.n} {x.word} {y}\"; }"], body := ["string result = second_line(1, #E);", "println(\"{result}\");"], want := ["5 xy 1"] },
    { tag := "argument_show", decls := ["string show_of(Shower x) { return x.shown(); }"], body := ["string result = show_of(#E);", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "argument_method", body := [s!"Pair target = {other};", "string result = target.with_pair(#E);", "println(\"{result}\");"], want := ["1 5 xy"] },
    { tag := "argument_pointer", decls := ["string line_of(Pair x) { return \"{x.n} {x.word}\"; }"], body := ["string*(Pair) target = line_of;", "string result = target(#E);", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "argument_lambda", body := ["auto target = (Pair x) => { return x.n + 1; };", "int result = target(#E);", "println(\"{result}\");"], want := ["6"] },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := ["Pair result = keep(#E);"] ++ show1 "result", want := ["5 xy"] },
    { tag := "argument_bound", decls := ["<T: Shower> string bound_line(T x) { return x.shown(); }"], body := ["string result = bound_line(#E);", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "argument_literal", decls := ["int sum_of(Pair[] list) { int sum = 0; for (x in list) { sum += x.n; } return sum; }"], body := [s!"int result = sum_of([{other}, #E]);", "println(\"{result}\");"], want := ["6"] },
    { tag := "argument_push", body := [s!"Pair[] target = [{other}];", "target.push(#E);"] ++ show1 "target[1]", want := ["5 xy"] },
    -- 値の組み立て
    { tag := "element", body := [s!"Pair[2] target = [{other}, #E];"] ++ show1 "target[1]", want := ["5 xy"] },
    { tag := "element_slice", body := [s!"Pair[] target = [{other}, #E];"] ++ show1 "target[1]", want := ["5 xy"] },
    { tag := "member", body := [s!"Outer target = Outer\{k: 1, inner: #E, items: [{zero}, {zero}]};"] ++ show1 "target.inner", want := ["5 xy"] },
    { tag := "member_element", body := [s!"Outer target = Outer\{k: 1, inner: {zero}, items: [{zero}, #E]};"] ++ show1 "target.items[1]", want := ["5 xy"] },
    { tag := "member_generic", body := ["Box<Pair> target = Box<Pair>{v: #E};"] ++ show1 "target.v", want := ["5 xy"] },
    { tag := "payload", body := ["Parcel target = Parcel::Filled(#E);", "match (target) { Parcel::Filled(x) => { println(\"{x.n} {x.word}\"); } _ => { println(\"other\"); } }"], want := ["5 xy"] },
    { tag := "payload_option", body := ["Option<Pair> target = Option::Some(#E);", "Pair got = target.unwrap();"] ++ show1 "got", want := ["5 xy"] },
    { tag := "payload_result", body := ["Result<Pair, string> target = Result::Ok(#E);", "Pair got = target.unwrap();"] ++ show1 "got", want := ["5 xy"] },
    -- 値そのものの使い方
    { tag := "receiver", body := ["string result = #P.line();", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "receiver_receiver", body := ["string result = #P.twin().line();", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "receiver_interface", body := ["string result = #P.shown();", "println(\"{result}\");"], want := ["5 xy"] },
    { tag := "receiver_field", body := ["int result = #P.n;", "println(\"{result}\");"], want := ["5"] },
    { tag := "receiver_field_text", body := ["string result = #P.word;", "println(\"{result}\");"], want := ["xy"] },
    { tag := "operand_left", body := [s!"Pair result = #P + {other};"] ++ show1 "result", want := ["6 xyno"] },
    { tag := "operand_right", body := [s!"Pair first = {other};", "Pair result = first + #P;"] ++ show1 "result", want := ["6 noxy"] },
    { tag := "operand_equal", body := [s!"Pair wanted = {good};", "bool result = #P == wanted;", "println(\"{result}\");"], want := ["true"] },
    { tag := "operand_differ", body := [s!"Pair wanted = {good};", "bool result = wanted != #P;", "println(\"{result}\");"], want := ["false"] },
    { tag := "branch_then", body := ["bool yes = true;", s!"Pair nothing = {zero};", "Pair result = yes ? #T : nothing;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "branch_else", body := ["bool no = false;", s!"Pair nothing = {zero};", "Pair result = no ? nothing : #T;"] ++ show1 "result", want := ["5 xy"] },
    { tag := "branch_skipped", body := ["bool yes = true;", s!"Pair nothing = {zero};", "Pair result = yes ? nothing : #T;"] ++ show1 "result", want := ["0 "], times := 0 },
    -- 制御の構文
    { tag := "if", body := ["if (#P.n == 5) { println(\"yes\"); } else { println(\"no\"); }"], want := ["yes"] },
    { tag := "for_in", body := [s!"for (x in [{other}, #E]) \{ println(\"\{x.n} \{x.word}\"); }"], want := ["1 no", "5 xy"] },
    { tag := "match_arm", body := ["int key = 1;", s!"Pair nothing = {zero};", "Pair result = match (key) { 1 => #E, _ => nothing, };"] ++ show1 "result", want := ["5 xy"] },
    { tag := "match_arm_skipped", body := ["int key = 1;", s!"Pair nothing = {zero};", "Pair result = match (key) { 1 => nothing, _ => #E, };"] ++ show1 "result", want := ["0 "], times := 0 },
    { tag := "block", body := [s!"Pair result = {zero};", "{ Pair inner = #E; result = inner; }"] ++ show1 "result", want := ["5 xy"] },
    { tag := "defer", body := [s!"Pair result = {zero};", "{ defer { result = #E; } result.n = 1; }"] ++ show1 "result", want := ["5 xy"] },
    -- 戻り値と文字列の補間
    { tag := "return", inside := some ("Pair", ["return #E;"]), body := ["Pair result = #R();"] ++ show1 "result", want := ["5 xy"] },
    { tag := "return_interface", inside := some ("Shower", ["return #E;"]), body := ["Shower result = #R();", "println(result.shown());"], want := ["5 xy"] },
    { tag := "text", body := ["println(\"[{#P.n} {#P.word}]\");"], want := ["[5 xy]"], inText := true, times := 2 },
    { tag := "text_method", body := ["println(\"[{#P.line()}]\");"], want := ["[5 xy]"], inText := true } ]

def pairKind : Kind := { tag := "pair", prelude, forms := pairForms, places := pairPlaces }

/-- `twin` を呼ぶ場所では、数える回数が1回増える -/
def pairCases : List ExecCase := (cases pairKind).map fun c =>
  if c.name.startsWith "pair_receiver_receiver_" then
    { c with expect := c.expect.mapIdx fun i l => if i == 1 then .exact (toString ((l.text.toNat?.getD 0) + 1)) "関数を呼んだ回数" else l }
  else c

def pairGroups : List (String × List ExecCase) := [(pairKind.tag, pairCases)]

end CmVerify.Items.Cm.Expr02
