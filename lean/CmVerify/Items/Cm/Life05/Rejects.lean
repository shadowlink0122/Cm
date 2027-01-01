import CmVerify.Gen.Drop.Forms

/-!
# `CM-LIFE-05` の、`move` の書き方と使い方ごとの、コンパイルエラーの検査

`CmVerify/Items/Cm/Life05/Rules.lean` は、操作の順序と構文の組を確かめる。
ここでは、1つの規則について、`move` の書き方、使い方、ループと `defer` とクロージャの形を変えて確かめる。
どの検査にも、違反は1つだけある。
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 検査で使う型と関数 -/
def common : List String := dedup (Gen.Drop.typeDecls res ++ Gen.Drop.typeDecls slot) ++ [
  "struct Tally { int n; string s; }", "struct Hold { Res r; int k; }", "typedef Mix = int | Tally;", "interface Show { int peek(); }", "impl Tally for Show { int peek() { return self.n; } }",
  "int plus(int v) { return v + 1; }", "void sink(Res v) { println(\"sink\"); }", "void read(Tally v) { println(\"read {v.n}\"); }", "<T> void any(T v) { println(\"any\"); }",
  "struct Desk { int id; }", "impl Desk { void put(Tally v) { println(\"put {v.n}\"); } }"]

/-- 使った宣言だけを残す -/
def needed (body : List String) : List String :=
  let text := "\n".intercalate body
  let has := fun (w : String) => (text.splitOn w).length > 1
  let keep := fun (d : String) =>
    if d.startsWith "struct Res" || d.startsWith "impl Res" then has "Res" || has "Hold" || has "Slot"
    else if d.startsWith "struct Tally" then has "Tally" || has "Mix" || has "Show" || has "desk" || has "read("
    else if d.startsWith "struct Hold" then has "Hold"
    else if d.startsWith "typedef Mix" then has "Mix"
    else if d.startsWith "interface Show" || d.startsWith "impl Tally" then has "Show"
    else if d.startsWith "int plus" then has "plus("
    else if d.startsWith "void sink" then has "sink("
    else if d.startsWith "void read" then has "read("
    else if d.startsWith "<T> void any" then has "any("
    else if d.startsWith "struct Desk" || d.startsWith "impl Desk" then has "Desk"
    else has "Slot"
  common.filter keep

/-- コンパイルエラーになる検査 -/
def bad (name diag : String) (body : List String) (decls : List String := []) : ExecCase :=
  { name := s!"reject_{name}", decls := needed (body ++ decls) ++ decls, body, expect := [], ending := .reject [diag] }

/-- 受理される検査 -/
def good (name : String) (body : List String) (expect : List String) (decls : List String := []) : ExecCase :=
  { name := s!"accept_{name}", decls := needed (body ++ decls) ++ decls ++ [s!"void accept_{name}() \{\n{"\n".intercalate (Gen.Drop.indent body)}\n}"]
    body := [s!"accept_{name}();"], expect := expect.map (.exact ·) }

def usedAfter (x : String) : String := s!"variable '{x}' used after move"
def loopMove (x : String) : String := s!"Cannot move variable '{x}' declared outside the loop"
def deferMove (x : String) : String := s!"Cannot move variable '{x}' while a registered defer uses it"

/-- どの書き方の `move` も、変数を使えなくする -/
def formRejects : List ExecCase :=
  let t := "Tally a = Tally{n: 1, s: \"x\"};"
  let r := "Res a = Res{id: 1};"
  let after := fun (field : String) => s!"println(\"\{a.{field}}\");"
  [ bad "form_init" (usedAfter "a") [t, "Tally b = move a;", after "n"],
    bad "form_auto" (usedAfter "a") [t, "auto b = move a;", after "n"],
    bad "form_assign" (usedAfter "a") [t, "Tally b = Tally{n: 2, s: \"y\"};", "b = move a;", after "n"],
    bad "form_argument" (usedAfter "a") [t, "read(move a);", after "n"],
    bad "form_method" (usedAfter "a") [t, "Desk desk = Desk{id: 1};", "desk.put(move a);", after "n"],
    bad "form_generic" (usedAfter "a") [t, "any(move a);", after "n"],
    bad "form_field" (usedAfter "a") [r, "Hold h = Hold{r: Res{id: 2}, k: 3};", "h.r = move a;", after "id"],
    bad "form_literal" (usedAfter "a") [r, "Hold h = Hold{r: move a, k: 3};", after "id"],
    bad "form_element" (usedAfter "a") [r, "Res[2] xs = [Res{id: 2}, Res{id: 3}];", "xs[1] = move a;", after "id"],
    bad "form_items" (usedAfter "a") [r, "Res[2] xs = [Res{id: 2}, move a];", after "id"],
    bad "form_payload" (usedAfter "a") [r, "Slot s = Slot::Full(move a);", after "id"],
    bad "form_push" (usedAfter "a") [t, "Tally[] xs = [];", "xs.push(move a);", after "n"],
    bad "form_union" (usedAfter "a") [t, "Mix m = move a;", after "n"],
    bad "form_interface" (usedAfter "a") [t, "Show s = move a;", after "n"],
    bad "form_number" (usedAfter "a") ["int a = 7;", "double d = move a;", "println(\"{a}\");"],
    bad "form_operand" (usedAfter "a") ["int a = 7;", "int b = (move a) + 1;", "println(\"{a}\");"],
    bad "form_condition" (usedAfter "a") ["int a = 7;", "if (plus(move a) == 8) {", "    println(\"eight\");", "}", "println(\"{a}\");"],
    bad "form_call_result" (usedAfter "a") ["int a = 7;", "int b = plus(plus(move a));", "println(\"{a}\");"]]

/-- `move` した変数の、どの使い方も拒否する -/
def useRejects : List ExecCase :=
  let int' := ["int a = 7;", "int b = move a;"]
  let t := ["Tally a = Tally{n: 1, s: \"x\"};", "Tally b = move a;"]
  let xs := ["int[3] a = [1, 2, 3];", "int[3] b = move a;"]
  let ys := ["int[] a = [1, 2, 3];", "int[] b = move a;"]
  [ bad "use_argument" (usedAfter "a") (int' ++ ["println(\"{plus(a)}\");"]),
    bad "use_initializer" (usedAfter "a") (int' ++ ["int c = a;"]),
    bad "use_right_side" (usedAfter "a") (int' ++ ["int c = 0;", "c = a;"]),
    bad "use_comparison" (usedAfter "a") (int' ++ ["if (a == 7) {", "    println(\"seven\");", "}"]),
    bad "use_address" (usedAfter "a") (int' ++ ["int* p = &a;"]),
    bad "use_increment" (usedAfter "a") (int' ++ ["a++;"]),
    bad "use_compound" "Cannot assign to moved variable 'a'" (int' ++ ["a += 1;"]),
    bad "use_switch" (usedAfter "a") (int' ++ ["switch (a) {", "    case (7) { println(\"seven\"); }", "    else { println(\"other\"); }", "}"]),
    bad "use_match" (usedAfter "a") (int' ++ ["match (a) {", "    7 => { println(\"seven\"); }", "    _ => { println(\"other\"); }", "}"]),
    bad "use_loop" (usedAfter "a") (int' ++ ["for (int i = 0; i < a; i++) {", "    println(\"{i}\");", "}"]),
    bad "use_return" (usedAfter "a") ["println(\"{twice_moved()}\");"] ["int twice_moved() {\n    int a = 7;\n    int b = move a;\n    return a + b;\n}"],
    bad "use_field" (usedAfter "a") (t ++ ["println(\"{a.n}\");"]),
    bad "use_method" (usedAfter "a") ["Res a = Res{id: 1};", "Res b = move a;", "println(\"{a.first()}\");"],
    bad "use_struct_argument" (usedAfter "a") (t ++ ["read(a);"]),
    bad "use_field_write" (usedAfter "a") (t ++ ["a.n = 3;"]),
    bad "use_whole_write" "Cannot assign to moved variable 'a'" (t ++ ["a = Tally{n: 3, s: \"z\"};"]),
    bad "use_index" (usedAfter "a") (xs ++ ["println(\"{a[0]}\");"]),
    bad "use_index_write" (usedAfter "a") (xs ++ ["a[0] = 5;"]),
    bad "use_length" (usedAfter "a") (ys ++ ["println(\"{a.len()}\");"]),
    bad "use_push" (usedAfter "a") (ys ++ ["a.push(4);"]),
    bad "use_capture" (usedAfter "a") (int' ++ ["auto f = () => { return a; };", "println(\"{f()}\");"]),
    bad "use_parameter" (usedAfter "a") ["spend(3);"] ["void spend(int a) {\n    int b = move a;\n    println(\"{a}\");\n}"]]

/-- ループの中で繰り返し実行する場所の `move` を拒否する -/
def loopRejects : List ExecCase :=
  let r := "Res a = Res{id: 1};"
  [ bad "loop_break" (loopMove "a") [r, "for (int i = 0; i < 2; i++) {", "    sink(move a);", "    break;", "}"],
    bad "loop_if" (loopMove "a") [r, "for (int i = 0; i < 2; i++) {", "    if (i == 1) {", "        sink(move a);", "    }", "}"],
    bad "loop_inner" (loopMove "a") ["for (int i = 0; i < 2; i++) {", "    Res a = Res{id: i};", "    for (int j = 0; j < 2; j++) {", "        sink(move a);", "    }", "}"],
    bad "loop_for_condition" (loopMove "a") ["int a = 1;", "for (int i = 0; i < plus(move a); i++) {", "    println(\"{i}\");", "}"],
    bad "loop_for_update" (loopMove "a") ["int a = 1;", "int i = 0;", "for (int j = 0; i < 2; j = move a) {", "    i++;", "}"],
    bad "loop_parameter" (loopMove "a") ["spin(Res{id: 1});"] ["void spin(Res a) {\n    for (int i = 0; i < 2; i++) {\n        sink(move a);\n    }\n}"],
    bad "loop_return" (loopMove "a") ["Res b = pick(1);", "println(\"{b.id}\");"] ["Res pick(int n) {\n    Res a = Res{id: 1};\n    for (int i = 0; i < 2; i++) {\n        if (i == n) {\n            return move a;\n        }\n    }\n    return Res{id: 9};\n}"],
    bad "loop_switch" (loopMove "a") [r, "for (int i = 0; i < 2; i++) {", "    switch (i) {", "        case (1) { sink(move a); }", "        else { println(\"other\"); }", "    }", "}"],
    good "loop_every_time" ["for (int i = 0; i < 2; i++) {", "    Res a = Res{id: i};", "    sink(move a);", "}"] ["sink", "D0", "sink", "D1"],
    good "loop_head_expression" ["int[3] a = [4, 5, 6];", "for (int x in a) {", "    println(\"{x}\");", "}", "int[3] b = move a;", "println(\"b{b[2]}\");"] ["4", "5", "6", "b6"]]

/-- 登録済みの `defer` が参照する変数の `move` を拒否する -/
def deferRejects : List ExecCase :=
  let r := "Res a = Res{id: 1};"
  let d := "defer println(\"d{a.id}\");"
  [ bad "defer_argument" (deferMove "a") [r, d, "sink(move a);"],
    bad "defer_return" (deferMove "a") ["Res b = give();", "println(\"{b.id}\");"] ["Res give() {\n    Res a = Res{id: 1};\n    defer println(\"d{a.id}\");\n    return move a;\n}"],
    bad "defer_assign" (deferMove "a") [r, "Res b = Res{id: 2};", d, "b = move a;"],
    bad "defer_call" (deferMove "a") ["int a = 1;", "defer plus(a);", "int b = move a;", "println(\"{b}\");"],
    bad "defer_block_body" (deferMove "a") [r, "defer {", "    println(\"first\");", "    println(\"d{a.id}\");", "}", "sink(move a);"],
    bad "defer_loop_local" (deferMove "a") ["for (int i = 0; i < 2; i++) {", "    Res a = Res{id: i};", "    defer println(\"d{a.id}\");", "    sink(move a);", "}"],
    good "defer_other" [r, "Res b = Res{id: 2};", "defer println(\"d{b.id}\");", "sink(move a);", "println(\"last\");"] ["sink", "D1", "last", "d2", "D2"],
    good "defer_branch" [r, "if (a.id == 1) {", "    defer println(\"d{a.id}\");", "    println(\"in\");", "}", "sink(move a);", "println(\"last\");"] ["in", "d1", "sink", "D1", "last"]]

/-- クロージャの本体での、捕まえた変数の `move` を拒否する -/
def closureRejects : List ExecCase := [
  bad "closure_capture" "Cannot move captured variable 'n'" ["int n = 1;", "auto f = () => {", "    int m = move n;", "    return m;", "};", "println(\"{f()}\");"],
  bad "closure_capture_string" "Cannot move captured variable 's'" ["string s = \"abc\";", "auto f = () => {", "    string t = move s;", "    return t;", "};", "println(\"{f()}\");"],
  good "closure_parameter" ["auto f = (int k) => {", "    int m = move k;", "    return m + 1;", "};", "println(\"{f(3)}\");"] ["4"],
  good "closure_local" ["auto f = () => {", "    int k = 4;", "    int m = move k;", "    return m + 1;", "};", "println(\"{f()}\");"] ["5"],
  good "closure_before" ["int n = 5;", "auto f = () => { return n + 1; };", "println(\"{f()}\");", "int m = move n;", "println(\"m{m}\");"] ["6", "m5"]]

def rejectBatches : List Batch :=
  let all := formRejects ++ useRejects ++ loopRejects ++ deferRejects ++ closureRejects
  [{ name := "accept", cases := all.filter (·.name.startsWith "accept_") }, { name := "reject", cases := all.filter (·.name.startsWith "reject_") }]

end CmVerify.Items.Cm.Life05
