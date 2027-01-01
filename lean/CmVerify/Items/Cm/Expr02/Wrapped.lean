import CmVerify.Items.Cm.Expr02.Truth

/-!
# 値が enum の式

`Option<int>`、`Result<int, string>`、ペイロードのある利用者の enum、ペイロードの無い enum について、同じ形と場所を使う。
どの形の値も、`good` に書いた値である。
-/

namespace CmVerify.Items.Cm.Expr02

/-- 1つの enum の型 -/
structure Sum where
  tag : String
  ty : String
  /-- 型の宣言 -/
  decl : List String
  /-- 値のリテラルと、別の値のリテラル（ローカル変数 `five` を使う形もある） -/
  good : String
  named : String
  bad : String
  /-- 値を表示する文（`#V` が値の式）と、その出力。表示は `match` で行う -/
  view : String
  want : String
  wantBad : String
  /-- 値を受け取る、値の `match` の腕（`good` なら 5、`bad` なら 0 になる） -/
  arms : String
  /-- 型引数のある型（グローバル変数を、この型の名前で宣言できない） -/
  generic : Bool := false
  /-- 式だけでは型引数が決まらない形 -/
  vague : List String := []
  /-- 求められる型の無い場所 -/
  loose : List String := []

private def prelude (k : Sum) : List String :=
  k.decl ++
  [ "int calls_made = 0;",
    s!"struct Slot \{ int k; {k.ty} held; }",
    s!"struct Case \{ int k; Slot slot; {k.ty}[2] list; }",
    "struct Box<T> { T v; }",
    s!"impl Slot \{\n    {k.ty} get() \{ calls_made++; return self.held; }\n    Slot twin() \{ return self; }\n    void look({k.ty} x) \{ {(k.view.replace "#V" "x")} }\n    static {k.ty} made() \{ calls_made++; return {k.good}; }\n    static {k.ty} echo_sum({k.ty} x) \{ calls_made++; return x; }\n}",
    s!"namespace tools \{ {k.ty} made() \{ calls_made++; return {k.good}; } }",
    s!"{k.ty} made() \{ calls_made++; return {k.good}; }",
    s!"{k.ty} echo_sum({k.ty} x) \{ calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    s!"typedef Change = {k.ty}*({k.ty});",
    s!"typedef Look = void*({k.ty});" ] ++ (if k.generic then [] else [s!"{k.ty} stored_sum = {k.good};"])

private def sumForms (k : Sum) : List Form :=
  let ty := k.ty; let good := k.good; let bad := k.bad
  [ { tag := "literal", expr := good },
    { tag := "name", expr := "a", setup := [s!"{ty} a = {good};"] },
    { tag := "constant", expr := "a", setup := [s!"const {ty} a = {good};"] },
    { tag := "paren", expr := "(a)", setup := [s!"{ty} a = {good};"] },
    { tag := "field", expr := "s.held", setup := [s!"Slot s = Slot\{k: 1, held: {good}};"] },
    { tag := "field_field", expr := "o.slot.held", setup := [s!"Case o = Case\{k: 1, slot: Slot\{k: 1, held: {good}}, list: [{bad}, {bad}]};"] },
    { tag := "field_index", expr := "o.list[1]", setup := [s!"Case o = Case\{k: 1, slot: Slot\{k: 1, held: {bad}}, list: [{bad}, {good}]};"] },
    { tag := "field_generic", expr := "b.v", setup := [s!"Box<{ty}> b = Box<{ty}>\{v: {good}};"] },
    { tag := "arrow", expr := "p->held", setup := [s!"Slot s = Slot\{k: 1, held: {good}};", "Slot* p = &s;"] },
    { tag := "index", expr := "xs[1]", setup := [s!"{ty}[3] xs = [{bad}, {good}, {bad}];"] },
    { tag := "index_index", expr := "g[1][0]", setup := [s!"{ty}[2][2] g = [[{bad}, {bad}], [{good}, {bad}]];"] },
    { tag := "slice_index", expr := "v[1]", setup := [s!"{ty}[] v = [{bad}, {good}, {bad}];"] },
    { tag := "deref", expr := "*p", setup := [s!"{ty} a = {good};", s!"{ty}* p = &a;"], level := 1 },
    { tag := "call", expr := "made()", calls := 1 },
    { tag := "call_call", expr := "echo_sum(echo_sum(a))", setup := [s!"{ty} a = {good};"], calls := 2 },
    { tag := "call_literal", expr := s!"echo_sum({good})", calls := 1 },
    { tag := "generic_call", expr := "same(a)", setup := [s!"{ty} a = {good};"], calls := 1 },
    { tag := "namespace_call", expr := "tools::made()", calls := 1 },
    { tag := "static_call", expr := "Slot::made()", calls := 1 },
    { tag := "method", expr := "s.get()", setup := [s!"Slot s = Slot\{k: 1, held: {good}};"], calls := 1 },
    { tag := "method_method", expr := "s.twin().get()", setup := [s!"Slot s = Slot\{k: 1, held: {good}};"], calls := 1 },
    { tag := "pointer_call", expr := "f(a)", setup := [s!"{ty} a = {good};", "Change f = echo_sum;"], calls := 1 },
    { tag := "lambda_call", expr := "h(a)", setup := [s!"{ty} a = {good};", s!"auto h = ({ty} x) => \{ return Slot::echo_sum(x); };"], calls := 1 },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], level := 4 },
    { tag := "ternary_literal", expr := s!"c ? {good} : {bad}", setup := ["bool c = true;"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_sum(b) : echo_sum(a)", setup := ["bool c = false;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], calls := 1, level := 4 },
    { tag := "match", expr := "match (k) { 1 => a, _ => b, }", setup := ["int k = 1;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], level := 4 },
    { tag := "match_literal", expr := s!"match (k) \{ 1 => {good}, _ => {bad}, }", setup := ["int k = 1;"], level := 4 },
    { tag := "match_call", expr := "match (k) { 1 => echo_sum(b), _ => echo_sum(a), }", setup := ["int k = 2;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], calls := 1, level := 4 } ] ++
  (if k.generic then [] else [{ tag := "global", expr := "stored_sum" }]) ++
  (if k.named == good then [] else [{ tag := "literal_name", expr := k.named, setup := ["int five = 5;"] }])

private def sumPlaces (k : Sum) : List Place :=
  let ty := k.ty; let bad := k.bad; let see := fun (e : String) => [k.view.replace "#V" e]; let want := [k.want]
  [ { tag := "declare", body := [s!"{ty} result = #E;"] ++ see "result", want },
    { tag := "declare_const", body := [s!"const {ty} result = #E;"] ++ see "result", want },
    { tag := "assign", body := [s!"{ty} result = {bad};", "result = #E;"] ++ see "result", want },
    { tag := "assign_field", body := [s!"Slot target = Slot\{k: 1, held: {bad}};", "target.held = #E;"] ++ see "target.held", want },
    { tag := "assign_arrow", body := [s!"Slot target = Slot\{k: 1, held: {bad}};", "Slot* link = &target;", "link->held = #E;"] ++ see "target.held", want },
    { tag := "assign_element", body := [s!"{ty}[2] target = [{bad}, {bad}];", "target[1] = #E;"] ++ see "target[1]", want },
    { tag := "assign_slice_element", body := [s!"{ty}[] target = [{bad}, {bad}];", "target[1] = #E;"] ++ see "target[1]", want },
    { tag := "assign_deref", body := [s!"{ty} target = {bad};", s!"{ty}* link = &target;", "*link = #E;"] ++ see "target", want },
    { tag := "argument", decls := [s!"void look_at({ty} x) \{ {k.view.replace "#V" "x"} }"], body := ["look_at(#E);"], want },
    { tag := "argument_method", body := [s!"Slot target = Slot\{k: 1, held: {bad}};", "target.look(#E);"], want },
    { tag := "argument_pointer", decls := [s!"void look_at({ty} x) \{ {k.view.replace "#V" "x"} }"], body := ["Look target = look_at;", "target(#E);"], want },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := [s!"{ty} result = keep(#E);"] ++ see "result", want },
    { tag := "argument_push", body := [s!"{ty}[] target = [{bad}];", "target.push(#E);"] ++ see "target[1]", want },
    { tag := "element", body := [s!"{ty}[2] target = [{bad}, #E];"] ++ see "target[1]", want },
    { tag := "element_slice", body := [s!"{ty}[] target = [{bad}, #E];"] ++ see "target[1]", want },
    { tag := "member", body := ["Slot target = Slot{k: 1, held: #E};"] ++ see "target.held", want },
    { tag := "member_generic", body := [s!"Box<{ty}> target = Box<{ty}>\{v: #E};"] ++ see "target.v", want },
    { tag := "match", body := [k.view.replace "#V" "#E"], want },
    { tag := "match_value", body := ["int result = match (#E) { " ++ k.arms ++ " };", "println(\"{result}\");"], want := ["5"] },
    { tag := "match_argument", decls := ["int keep_int(int x) { return x; }"], body := ["int result = keep_int(match (#E) { " ++ k.arms ++ " });", "println(\"{result}\");"], want := ["5"] },
    { tag := "branch_then", body := ["bool yes = true;", s!"{ty} nothing = {bad};", s!"{ty} result = yes ? #T : nothing;"] ++ see "result", want },
    { tag := "branch_else", body := ["bool no = false;", s!"{ty} nothing = {bad};", s!"{ty} result = no ? nothing : #T;"] ++ see "result", want },
    { tag := "branch_skipped", body := ["bool yes = true;", s!"{ty} nothing = {bad};", s!"{ty} result = yes ? nothing : #T;"] ++ see "result", want := [k.wantBad], times := 0 },
    { tag := "match_arm", body := ["int key = 1;", s!"{ty} nothing = {bad};", s!"{ty} result = match (key) \{ 1 => #E, _ => nothing, };"] ++ see "result", want },
    { tag := "match_arm_skipped", body := ["int key = 1;", s!"{ty} nothing = {bad};", s!"{ty} result = match (key) \{ 1 => nothing, _ => #E, };"] ++ see "result", want := [k.wantBad], times := 0 },
    { tag := "for_in", body := [s!"{ty} spare = {bad};", s!"for (x in [spare, #E]) \{ {k.view.replace "#V" "x"} }"], want := [k.wantBad, k.want] },
    { tag := "return", inside := some (ty, ["return #E;"]), body := [s!"{ty} result = #R();"] ++ see "result", want } ] ++
  (if k.generic then [] else [{ tag := "assign_global", decls := [s!"{ty} kept = {bad};"], body := ["kept = #E;"] ++ see "kept", want }])

private def one (e : String) : List String := [s!"println(\"\{{e}}\");"]

private def optionPlaces : List Place :=
  [ { tag := "receiver_unwrap", body := ["int result = #P.unwrap();"] ++ one "result", want := ["5"] },
    { tag := "receiver_unwrap_or", body := ["int result = #P.unwrap_or(7);"] ++ one "result", want := ["5"] },
    { tag := "receiver_is_some", body := ["bool result = #P.is_some();"] ++ one "result", want := ["true"] },
    { tag := "receiver_is_none", body := ["bool result = #P.is_none();"] ++ one "result", want := ["false"] },
    { tag := "question", inside := some ("Option<int>", ["int got = #P?;", "return Option::Some(got + 1);"]), body := ["Option<int> result = #R();"] ++ one "result.unwrap_or(0)", want := ["6"] },
    { tag := "text_unwrap", body := ["println(\"[{#P.unwrap_or(7)}]\");"], want := ["[5]"], inText := true } ]

private def resultPlaces : List Place :=
  [ { tag := "receiver_unwrap", body := ["int result = #P.unwrap();"] ++ one "result", want := ["5"] },
    { tag := "receiver_unwrap_or", body := ["int result = #P.unwrap_or(7);"] ++ one "result", want := ["5"] },
    { tag := "receiver_is_ok", body := ["bool result = #P.is_ok();"] ++ one "result", want := ["true"] },
    { tag := "receiver_is_err", body := ["bool result = #P.is_err();"] ++ one "result", want := ["false"] },
    { tag := "question", inside := some ("Result<int, string>", ["int got = #P?;", "return Result::Ok(got + 1);"]), body := ["Result<int, string> result = #R();"] ++ one "result.unwrap_or(0)", want := ["6"] } ]

private def levelPlaces : List Place :=
  [ { tag := "operand_equal", body := ["bool result = #P == Level::High;"] ++ one "result", want := ["true"] },
    { tag := "operand_differ", body := ["bool result = Level::Low != #P;"] ++ one "result", want := ["true"] },
    { tag := "operand_cast", body := ["int result = #P as int;"] ++ one "result", want := ["5"] },
    { tag := "switch", body := ["switch (#E) { case (Level::High) { println(\"high\"); } else { println(\"other\"); } }"], want := ["high"] },
    { tag := "text", body := ["println(\"[{#P as int}]\");"], want := ["[5]"], inText := true } ]

def optionSum : Sum :=
  { tag := "option", ty := "Option<int>", decl := [], good := "Option::Some(5)", named := "Option::Some(five)", bad := "Option::None"
    view := "match (#V) { Option::Some(y) => { println(\"some {y}\"); } Option::None => { println(\"none\"); } }", want := "some 5", wantBad := "none"
    arms := "Option::Some(y) => y, Option::None => 0,", generic := true
    -- `Option::None` は、バリアントの名前だけでは型引数が決まらない（`docs/tutorials/ja/types/enums.md`）
    vague := ["ternary_literal", "match_literal"]
    loose := ["argument_generic", "match", "match_value", "match_argument", "for_in", "receiver_unwrap", "receiver_unwrap_or", "receiver_is_some", "receiver_is_none", "question", "text_unwrap"] }

def resultSum : Sum :=
  { tag := "result", ty := "Result<int, string>", decl := [], good := "Result::Ok(5)", named := "Result::Ok(five)", bad := "Result::Err(word_no)"
    view := "match (#V) { Result::Ok(y) => { println(\"ok {y}\"); } Result::Err(y) => { println(\"err {y}\"); } }", want := "ok 5", wantBad := "err no"
    arms := "Result::Ok(y) => y, Result::Err(y) => 0,", generic := true
    -- `Result::Ok(5)` だけでは、エラーの型が決まらない
    vague := ["literal", "literal_name", "ternary_literal", "match_literal"]
    loose := ["match", "match_value", "match_argument", "receiver_unwrap", "receiver_unwrap_or", "receiver_is_ok", "receiver_is_err"] }

def shapeSum : Sum :=
  { tag := "enum", ty := "Shape", decl := ["enum Shape { Dot(int), Word(string), Empty }"], good := "Shape::Dot(5)", named := "Shape::Dot(five)", bad := "Shape::Empty"
    view := "match (#V) { Shape::Dot(y) => { println(\"dot {y}\"); } Shape::Word(y) => { println(\"word {y}\"); } Shape::Empty => { println(\"empty\"); } }", want := "dot 5", wantBad := "empty"
    arms := "Shape::Dot(y) => y, Shape::Word(y) => 1, Shape::Empty => 0," }

def levelSum : Sum :=
  { tag := "level", ty := "Level", decl := ["enum Level { Low = 1, High = 5 }"], good := "Level::High", named := "Level::High", bad := "Level::Low"
    view := "match (#V) { Level::High => { println(\"high\"); } Level::Low => { println(\"low\"); } }", want := "high", wantBad := "low"
    arms := "Level::High => 5, Level::Low => 0," }

/-- 今の `cm` で、初期化していないメモリを読んで、正しい結果になることも、ならないこともある組（値の型、式の形、場所） -/
private def unsteady : List (String × String × String) :=
  [("option", "field_generic", "question"), ("option", "ternary", "receiver_is_some"), ("option", "ternary", "receiver_is_none"), ("result", "field_generic", "question"), ("result", "ternary", "receiver_is_ok"), ("result", "ternary", "receiver_is_err")]

private def kindOf (k : Sum) (own : List Place) : Kind :=
  { tag := k.tag, prelude := prelude k, forms := sumForms k, places := sumPlaces k ++ own
    skip := fun f p => (k.vague.contains f && k.loose.contains p) || unsteady.contains (k.tag, f, p) }

def wrappedGroups : List (String × List ExecCase) :=
  [ group (kindOf optionSum optionPlaces), group (kindOf { resultSum with decl := ["const string word_no = \"no\";"] } resultPlaces),
    group (kindOf shapeSum []), group (kindOf levelSum levelPlaces) ]

end CmVerify.Items.Cm.Expr02
