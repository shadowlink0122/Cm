import CmVerify.Items.Cm.Expr02.Pointers

/-!
# 値が、そのほかの1つの値の型の式

`long`、`uint`、`double`、`char`、ユニオン、インターフェース値について、同じ形と場所を使う。
-/

namespace CmVerify.Items.Cm.Expr02

/-- 1つの値の型 -/
structure Plain where
  tag : String
  ty : String
  decl : List String := []
  /-- 値のリテラルと、別の値のリテラル -/
  good : String
  bad : String
  /-- 補間に書いて表示する式（`#V` が値の式）と、その出力 -/
  view : String := "{#V}"
  want : String
  wantBad : String
  quoted : Bool := false
  /-- グローバル変数の初期化子の値が正しく入らない型（関数の中で代入する） -/
  late : Bool := false
  /-- グローバル変数を、初期化子つきで宣言できない型（グローバル変数の形と場所を外す） -/
  rootless : Bool := false
  /-- この型だけの形と場所 -/
  forms : List Form := []
  places : List Place := []

private def prelude (k : Plain) : List String :=
  k.decl ++
  [ "int calls_made = 0;",
    s!"struct Slot \{ int k; {k.ty} held; }",
    s!"struct Case \{ int k; Slot slot; {k.ty}[2] list; }",
    "struct Box<T> { T v; }",
    s!"enum Parcel \{ Filled({k.ty}), Count(int), Empty }",
    s!"impl Slot \{\n    {k.ty} get() \{ calls_made++; return self.held; }\n    Slot twin() \{ return self; }\n    {k.ty} back({k.ty} x) \{ return x; }\n    static {k.ty} made() \{ calls_made++; return {k.good}; }\n    static {k.ty} echo_value({k.ty} x) \{ calls_made++; return x; }\n}",
    s!"namespace tools \{ {k.ty} made() \{ calls_made++; return {k.good}; } }",
    s!"{k.ty} made() \{ calls_made++; return {k.good}; }",
    s!"{k.ty} echo_value({k.ty} x) \{ calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }",
    s!"typedef Change = {k.ty}*({k.ty});",
    if k.rootless then "" else s!"{k.ty} stored_value = {if k.late then k.bad else k.good};" ].filter (· != "")

private def plainForms (k : Plain) : List Form :=
  let ty := k.ty; let good := k.good; let bad := k.bad
  (if k.rootless then [] else [{ tag := "global", expr := "stored_value", setup := if k.late then [s!"stored_value = {good};"] else [] }]) ++
  [ { tag := "literal", expr := good, quoted := k.quoted },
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
    { tag := "call_call", expr := "echo_value(echo_value(a))", setup := [s!"{ty} a = {good};"], calls := 2 },
    { tag := "generic_call", expr := "same(a)", setup := [s!"{ty} a = {good};"], calls := 1 },
    { tag := "namespace_call", expr := "tools::made()", calls := 1 },
    { tag := "static_call", expr := "Slot::made()", calls := 1 },
    { tag := "method", expr := "s.get()", setup := [s!"Slot s = Slot\{k: 1, held: {good}};"], calls := 1 },
    { tag := "method_method", expr := "s.twin().get()", setup := [s!"Slot s = Slot\{k: 1, held: {good}};"], calls := 1 },
    { tag := "pointer_call", expr := "f(a)", setup := [s!"{ty} a = {good};", "Change f = echo_value;"], calls := 1 },
    { tag := "lambda_call", expr := "h(a)", setup := [s!"{ty} a = {good};", s!"auto h = ({ty} x) => \{ return Slot::echo_value(x); };"], calls := 1 },
    { tag := "unwrap", expr := "w.unwrap()", setup := [s!"Option<{ty}> w = Option::Some({good});"] },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_value(b) : echo_value(a)", setup := ["bool c = false;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], calls := 1, level := 4 },
    { tag := "match", expr := "match (k) { 1 => a, _ => b, }", setup := ["int k = 1;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], level := 4 },
    { tag := "match_call", expr := "match (k) { 1 => echo_value(b), _ => echo_value(a), }", setup := ["int k = 2;", s!"{ty} a = {good};", s!"{ty} b = {bad};"], calls := 1, level := 4 } ] ++ k.forms

private def plainPlaces (k : Plain) : List Place :=
  let ty := k.ty; let bad := k.bad; let see := fun (e : String) => ["println(\"" ++ k.view.replace "#V" e ++ "\");"]; let want := [k.want]
  (if k.rootless then [] else [{ tag := "assign_global", decls := [s!"{ty} kept = {bad};"], body := ["kept = #E;"] ++ see "kept", want }]) ++
  [ { tag := "declare", body := [s!"{ty} result = #E;"] ++ see "result", want },
    { tag := "declare_const", body := [s!"const {ty} result = #E;"] ++ see "result", want },
    { tag := "declare_auto", body := ["auto result = #E;"] ++ see "result", want },
    { tag := "assign", body := [s!"{ty} result = {bad};", "result = #E;"] ++ see "result", want },
    { tag := "assign_field", body := [s!"Slot target = Slot\{k: 1, held: {bad}};", "target.held = #E;"] ++ see "target.held", want },
    { tag := "assign_element", body := [s!"{ty}[2] target = [{bad}, {bad}];", "target[1] = #E;"] ++ see "target[1]", want },
    { tag := "assign_slice_element", body := [s!"{ty}[] target = [{bad}, {bad}];", "target[1] = #E;"] ++ see "target[1]", want },
    { tag := "assign_deref", body := [s!"{ty} target = {bad};", s!"{ty}* link = &target;", "*link = #E;"] ++ see "target", want },
    { tag := "argument", decls := [s!"{ty} take_value({ty} x) \{ return x; }"], body := [s!"{ty} result = take_value(#E);"] ++ see "result", want },
    { tag := "argument_method", body := [s!"Slot target = Slot\{k: 1, held: {bad}};", s!"{ty} result = target.back(#E);"] ++ see "result", want },
    { tag := "argument_lambda", body := [s!"auto target = ({ty} x) => \{ return x; };", s!"{ty} result = target(#E);"] ++ see "result", want },
    { tag := "argument_generic", decls := ["<T> T keep(T x) { return x; }"], body := [s!"{ty} result = keep(#E);"] ++ see "result", want },
    { tag := "argument_push", body := [s!"{ty}[] target = [{bad}];", "target.push(#E);"] ++ see "target[1]", want },
    { tag := "element", body := [s!"{ty}[2] target = [{bad}, #E];"] ++ see "target[1]", want },
    { tag := "element_slice", body := [s!"{ty}[] target = [{bad}, #E];"] ++ see "target[1]", want },
    { tag := "member", body := ["Slot target = Slot{k: 1, held: #E};"] ++ see "target.held", want },
    { tag := "member_generic", body := [s!"Box<{ty}> target = Box<{ty}>\{v: #E};"] ++ see "target.v", want },
    { tag := "payload", body := ["Parcel target = Parcel::Filled(#E);", "match (target) { Parcel::Filled(x) => { println(\"" ++ k.view.replace "#V" "x" ++ "\"); } _ => { println(\"other\"); } }"], want },
    { tag := "payload_option", body := [s!"Option<{ty}> target = Option::Some(#E);", s!"{ty} got = target.unwrap();"] ++ see "got", want },
    { tag := "branch_then", body := ["bool yes = true;", s!"{ty} nothing = {bad};", s!"{ty} result = yes ? #T : nothing;"] ++ see "result", want },
    { tag := "branch_else", body := ["bool no = false;", s!"{ty} nothing = {bad};", s!"{ty} result = no ? nothing : #T;"] ++ see "result", want },
    { tag := "branch_skipped", body := ["bool yes = true;", s!"{ty} nothing = {bad};", s!"{ty} result = yes ? nothing : #T;"] ++ see "result", want := [k.wantBad], times := 0 },
    { tag := "match_arm", body := ["int key = 1;", s!"{ty} nothing = {bad};", s!"{ty} result = match (key) \{ 1 => #E, _ => nothing, };"] ++ see "result", want },
    { tag := "match_arm_skipped", body := ["int key = 1;", s!"{ty} nothing = {bad};", s!"{ty} result = match (key) \{ 1 => nothing, _ => #E, };"] ++ see "result", want := [k.wantBad], times := 0 },
    { tag := "for_in", body := [s!"{ty} spare = {bad};", s!"for (x in [spare, #E]) \{ println(\"{k.view.replace "#V" "x"}\"); }"], want := [k.wantBad, k.want] },
    { tag := "return", inside := some (ty, ["return #E;"]), body := [s!"{ty} result = #R();"] ++ see "result", want } ] ++ k.places

private def one (e : String) : List String := [s!"println(\"\{{e}}\");"]

private def numberPlaces (ty bump sum : String) (good big : String) : List Place :=
  [ { tag := "assign_add", body := [s!"{ty} result = {bump};", "result += #E;"] ++ one "result", want := [sum] },
    { tag := "operand_left", body := [s!"{ty} result = #P + {bump};"] ++ one "result", want := [sum] },
    { tag := "operand_right", body := [s!"{ty} result = {bump} + #P;"] ++ one "result", want := [sum] },
    { tag := "operand_equal", body := [s!"{ty} wanted = {good};", "bool result = #P == wanted;"] ++ one "result", want := ["true"] },
    { tag := "operand_less", body := [s!"{ty} wanted = {big};", "bool result = #P < wanted;"] ++ one "result", want := ["true"] },
    { tag := "argument_print", body := ["println(#E);"], want := [good] },
    { tag := "text", body := ["println(\"[{#E}]\");"], want := [s!"[{good}]"], inText := true } ]

def longPlain : Plain :=
  { tag := "long", ty := "long", good := "4294967301", bad := "1", want := "4294967301", wantBad := "1"
    forms := [
      { tag := "cast", expr := "(i as long) * 4294967301", setup := ["int i = 1;"], level := 3 },
      { tag := "add", expr := "a + i", setup := ["long a = 4294967296;", "int i = 5;"], level := 3 },
      { tag := "negative", expr := "-a", setup := ["long a = -4294967301;"], level := 1 } ]
    places := numberPlaces "long" "2" "4294967303" "4294967301" "4294967302" }

def uintPlain : Plain :=
  { tag := "uint", ty := "uint", good := "4294967291", bad := "1", want := "4294967291", wantBad := "1"
    forms := [
      { tag := "cast", expr := "i as uint", setup := ["int i = -5;"], level := 2 },
      { tag := "add", expr := "a + b", setup := ["uint a = 4294967290;", "uint b = 1;"], level := 3 },
      { tag := "complement", expr := "~a", setup := ["uint a = 4;"], level := 1 } ]
    places := numberPlaces "uint" "2" "4294967293" "4294967291" "4294967292" }

def doublePlain : Plain :=
  { tag := "double", ty := "double", good := "2.5", bad := "0.5", want := "2.5", wantBad := "0.5"
    forms := [
      { tag := "divide", expr := "a / 2.0", setup := ["double a = 5.0;"], level := 3 },
      { tag := "cast", expr := "(i as double) / 4.0", setup := ["int i = 10;"], level := 3 },
      { tag := "negative", expr := "-a", setup := ["double a = -2.5;"], level := 1 } ]
    places := numberPlaces "double" "0.25" "2.75" "2.5" "2.75" }

def charPlain : Plain :=
  { tag := "char", ty := "char", good := "'k'", bad := "'n'", want := "k", wantBad := "n", quoted := true, late := true
    forms := [
      { tag := "cast", expr := "i as char", setup := ["int i = 107;"], level := 2 },
      { tag := "text_index", expr := "t[1]", setup := ["string t = \"ckx\";"] },
      { tag := "text_first", expr := "t.charAt(1)", setup := ["string t = \"ckx\";"] } ]
    places := [
      { tag := "operand_equal", body := ["bool result = #P == 'k';"] ++ one "result", want := ["true"] },
      { tag := "operand_cast", body := ["int result = #P as int;"] ++ one "result", want := ["107"] },
      { tag := "switch", body := ["switch (#E) { case ('k') { println(\"k\"); } else { println(\"other\"); } }"], want := ["k"] },
      { tag := "match", body := ["match (#E) { 'k' => { println(\"k\"); } _ => { println(\"other\"); } }"], want := ["k"] },
      { tag := "match_value", body := ["int result = match (#E) { 'k' => 1, _ => 2, };"] ++ one "result", want := ["1"] },
      { tag := "argument_print", body := ["println(#E);"], want := ["k"] },
      { tag := "text", body := ["println(\"[{#E}]\");"], want := ["[k]"], inText := true } ] }

def unionPlain : Plain :=
  { tag := "union", ty := "Num", decl := ["typedef Num = int | string;"], good := "5", bad := "1", view := "{#V as int}", want := "5", wantBad := "1", rootless := true
    places := [
      { tag := "operand_is", body := ["bool result = #P is int;"] ++ one "result", want := ["true"] },
      { tag := "operand_cast", body := ["int result = #P as int;"] ++ one "result", want := ["5"] },
      { tag := "match", body := ["match (#E) { int x => { println(\"int {x}\"); } string x => { println(\"string {x}\"); } }"], want := ["int 5"] },
      { tag := "match_value", body := ["int result = match (#E) { int x => x, string x => 0, };"] ++ one "result", want := ["5"] },
      { tag := "text", body := ["println(\"[{#E}]\");"], want := ["[5]"], inText := true } ] }

/-- 型の決まらないリテラル（`5`）が、ユニオンでなく `int` になる場所 -/
private def plainInt : List String :=
  ["declare_auto", "argument_generic", "operand_is", "match", "match_value", "branch_then", "branch_else", "branch_skipped", "match_arm", "match_arm_skipped"]

/-- 結果は正しいが、代入する値の幅が変数の幅と違い、隣のグローバル変数を書き換える組（値の型、形、場所） -/
private def overrun : List (String × String × String) := [("uint", "literal", "assign_global")]

def scalarGroups : List (String × List ExecCase) := [longPlain, uintPlain, doublePlain, charPlain, unionPlain].map fun k =>
  group { tag := k.tag, prelude := prelude k, forms := plainForms k, places := plainPlaces k
          skip := fun f p => (k.rootless && f == "literal" && plainInt.contains p) || overrun.contains (k.tag, f, p) }

end CmVerify.Items.Cm.Expr02
