import CmVerify.Items.Cm.Call09.Structs

/-!
# CM-CALL-09 の、enumを宣言する場所と、使い方の検査

- `enum_` — 名前空間の中と、構造体やenumの中に宣言した、値だけのenumとペイロード付きenumを、値、`match`、`switch`、引数、フィールドで使う
- `slot_` — ネストした宣言が、外側のenumの値のスロットを消費しないこと
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-! ## 宣言する場所と使い方 -/

/-- 値だけのenumのメンバ -/
def modeItems : List EnumItem := [.variant "LOW" (some 10), .variant "HIGH" none, .variant "NEG" (some (-4)), .variant "LAST" none]

/-- enumの本体のソース -/
def EnumItem.text : EnumItem → String
  | .nested d => d
  | .variant n v => n ++ v.elim "" fun x => s!" = {x}"

def enumDecl (name : String) (items : List EnumItem) : String := s!"enum {name} \{ {", ".intercalate (items.map EnumItem.text)} }"

/-- メンバの値 -/
def slot (items : List EnumItem) (n : String) : String := ((number 0 items).lookup n).elim "?" toString

/-- enumの使い方（`q` は型の書き方、`rel` は `impl` を書く場所での型の名前、`i` は名前の末尾） -/
structure EnumUse where
  name : String
  /-- ペイロード付きのenumを使うか -/
  payload : Bool := false
  impls : (rel i : String) → List String := fun _ _ => []
  parts : (q i : String) → Parts

/-- 値だけのenumの値を、名前にして出力する文 -/
def modeMatch (q v : String) : String := block s!"match ({v})" ((number 0 modeItems).map fun (n, _) => q ++ "::" ++ n ++ " => { println(\"" ++ n ++ "\"); }")

/-- ペイロード付きenumの値を、文字列にする関数 -/
def tellDecl (q i : String) : String :=
  block s!"string tell{i}({q} s)" ["string r = \"\";", block "match (s)" [q ++ "::Dot => { r = \"dot\"; }", q ++ "::Circle(n) => { r = \"circle {n}\"; }", q ++ "::Named(t) => { r = \"named {t}\"; }", q ++ "::Wide(w) => { r = \"wide {w}\"; }"], "return r;"]

def enumUses : List EnumUse := [
  { name := "values", parts := fun q _ => { body := [say (" ".intercalate ((number 0 modeItems).map fun (n, _) => hole s!"{q}::{n} as int"))], out := [" ".intercalate ((number 0 modeItems).map fun (_, v) => toString v)] } },
  { name := "match", parts := fun q _ => { body := [s!"{q} m = {q}::NEG;", modeMatch q "m", s!"m = {q}::HIGH;", modeMatch q "m"], out := ["NEG", "HIGH"] } },
  { name := "switch", parts := fun q _ =>
    { body := [s!"{q} m = {q}::HIGH;", block "switch (m)" [s!"case({q}::LOW) \{ println(\"low\"); }", s!"case({q}::HIGH) \{ println(\"high\"); }", "else { println(\"else\"); }"]], out := ["high"] } },
  { name := "pass", parts := fun q i =>
    { helpers := [block s!"{q} turn{i}({q} m, int n)" ["if (n > 99) { return turn" ++ i ++ "(m, n - 100); }", "if (m == " ++ q ++ "::LOW) { return " ++ q ++ "::LAST; }", s!"return {q}::LOW;"]]
      body := [s!"{q} a = turn{i}({q}::LOW, 1);", s!"{q} b = turn{i}({q}::HIGH, 1);", s!"bool same = a == {q}::LAST;", "bool other = a == b;", say "{a as int} {b as int} {same} {other}"], out := [s!"{slot modeItems "LAST"} {slot modeItems "LOW"} true false"] } },
  { name := "field", parts := fun q i =>
    { helpers := [s!"struct Hold{i} \{ int before; {q} m; {q}[2] ms; int after; }"]
      body := [s!"Hold{i} h = Hold{i}\{before: 8, m: {q}::NEG, ms: [{q}::HIGH, {q}::LOW], after: 9};", say "{h.before} {h.m as int} {h.ms[0] as int} {h.ms[1] as int} {h.after}", s!"h.m = {q}::HIGH;", s!"h.ms[1] = {q}::LAST;", say "{h.before} {h.m as int} {h.ms[0] as int} {h.ms[1] as int} {h.after}"]
      out := [s!"8 {slot modeItems "NEG"} {slot modeItems "HIGH"} {slot modeItems "LOW"} 9", s!"8 {slot modeItems "HIGH"} {slot modeItems "HIGH"} {slot modeItems "LAST"} 9"] } },
  { name := "method", impls := fun rel _ => [block s!"impl {rel}" [block "int score(int n)" ["if (n > 99) { return self.score(n - 100); }", "return (self as int) * 10 + n;"], block "static int limit()" ["return 77;"]]]
    parts := fun q _ => { body := [s!"{q} m = {q}::HIGH;", "int r = m.score(3);", s!"int n = {q}::limit();", say "{r} {n}"], out := ["113 77"] } },
  { name := "payload", payload := true, parts := fun q i => { helpers := [tellDecl q i], body := [s!"println(tell{i}({q}::Dot));", s!"println(tell{i}({q}::Circle(5)));", s!"println(tell{i}({q}::Named(\"n\")));", s!"println(tell{i}({q}::Wide(5000000000)));"], out := ["dot", "circle 5", "named n", "wide 5000000000"] } },
  { name := "payload_pass", payload := true, parts := fun q i =>
    { helpers := [tellDecl q i, block s!"{q} grow{i}({q} s, int n)" ["if (n > 99) { return grow" ++ i ++ "(s, n - 100); }", block "match (s)" [q ++ "::Circle(k) => { return " ++ q ++ "::Wide((k as long) + 5000000000); }", "_ => { }"], s!"return {q}::Dot;"]]
      body := [s!"{q} a = grow{i}({q}::Circle(7), 1);", s!"{q} b = grow{i}(a, 1);", s!"println(tell{i}(a));", s!"println(tell{i}(b));"], out := ["wide 5000000007", "dot"] } },
  { name := "payload_field", payload := true, parts := fun q i =>
    { helpers := [tellDecl q i, s!"struct Hold{i} \{ int before; {q} s; int after; }"]
      body := [s!"Hold{i} h = Hold{i}\{before: 8, s: {q}::Named(\"in\"), after: 9};", s!"println(tell{i}(h.s));", s!"h.s = {q}::Wide(-5000000001);", s!"println(tell{i}(h.s));", say "{h.before} {h.after}"], out := ["named in", "wide -5000000001", "8 9"] } },
  -- アームの番号も出力するのは、ペイロードが初期化していない値になっても、必ず期待と違う行になるようにするため
  { name := "payload_method", payload := true
    impls := fun rel _ => [block s!"impl {rel}" [
      block "int kind()" ["int r = 0;", block "match (self)" [rel ++ "::Circle(n) => { r = 1; }", rel ++ "::Wide(w) => { r = 2; }", "_ => { r = 3; }"], "return r;"],
      block "long size()" ["long r = 0;", block "match (self)" [rel ++ "::Circle(n) => { r = n as long; }", rel ++ "::Wide(w) => { r = w; }", "_ => { r = -1; }"], "return r;"]]]
    parts := fun q _ =>
      { body := [s!"{q} a = {q}::Circle(5);", s!"{q} b = {q}::Wide(5000000000);", s!"{q} c = {q}::Dot;", "int i = a.kind();", "int j = b.kind();", "int k = c.kind();", "long x = a.size();", "long y = b.size();", "long z = c.size();", say "{i} {j} {k} {x} {y} {z}"]
        out := ["1 2 3 5 5000000000 -1"] } } ]

def enumCase (site : Site) (n : Nat) (u : EnumUse) (mark : String) : ExecCase :=
  let i := idOf mark n
  let name := (if u.payload then "Form" else "Mode") ++ i
  let decl := if u.payload then s!"enum {name} \{ Dot, Circle(int), Named(string), Wide(long) }" else enumDecl name modeItems
  siteCase site s!"enum_{u.name}" i decl (u.impls (Path.text (site.shellNames i ++ [name])) i) (u.parts (Path.text (site.written i name)) i)

def enumSites : List (Site × String) := [(siteSpace, "s"), (siteSpaceIn, "t"), (siteStruct, "u"), (siteEnum, "v"), (siteTwice, "w"), (siteBoth, "y")]

def enumCases : List ExecCase := enumSites.flatMap fun (s, mark) => (List.range enumUses.length).filterMap fun (n : Nat) => (enumUses[n]?).bind fun u =>
  if s.tag == "both" && !["values", "payload"].contains u.name then none else some (enumCase s n u mark)

#guard enumSites.all fun (s, mark) => s.resolves (idOf mark 0) s!"Mode{idOf mark 0}"
#guard number 0 modeItems == [("LOW", 10), ("HIGH", 11), ("NEG", -4), ("LAST", -3)]

/-! ## 値のスロット -/

/-- ネストした宣言を `nested` の位置に持つenumの、全てのメンバの値を出力する検査（`more` は、ネストしたenumのメンバの値の式と値） -/
def slotCase (name id : String) (items : List EnumItem) (more : List (String × String)) : ExecCase :=
  let vs := number 0 items
  { name := s!"slot_{name}", decls := [enumDecl s!"Level{id}" items], body := [say (" ".intercalate (vs.map (fun (n, _) => hole s!"Level{id}::{n} as int") ++ more.map fun (e, _) => hole s!"Level{id}::{e} as int"))]
    expect := lines [" ".intercalate (vs.map (fun (_, v) => toString v) ++ more.map (·.2))] }

def slotCases : List ExecCase := [
  slotCase "first" "_z01" [.nested "enum Sub { MEM = 10, REG }", .variant "A" (some 5), .variant "B" none] [("Sub::MEM", "10"), ("Sub::REG", "11")],
  slotCase "between" "_z02" [.variant "A" none, .nested "enum Sub { X, Y }", .variant "B" none, .nested "struct Data { int n; }", .variant "C" none] [("Sub::X", "0"), ("Sub::Y", "1")],
  slotCase "after_value" "_z03" [.variant "A" (some 7), .nested "enum Sub { X = 3, Y }", .variant "B" none, .variant "C" (some (-2)), .nested "enum More { Z }", .variant "D" none] [("Sub::Y", "4"), ("More::Z", "0")],
  slotCase "last" "_z04" [.variant "A" none, .variant "B" (some 9), .nested "enum Sub { X = 100, Y }"] [("Sub::Y", "101")],
  slotCase "many" "_z05" [.nested "enum One { X = 1 }", .nested "enum Two { X = 2 }", .variant "A" none, .nested "enum Three { X = 3 }", .variant "B" none] [("One::X", "1"), ("Two::X", "2"), ("Three::X", "3")],
  slotCase "deep" "_z06" [.nested "enum Sub { enum Low { X = 20, Y }, P, Q = 6, R }", .variant "A" none, .variant "B" none] [("Sub::P", "0"), ("Sub::R", "7"), ("Sub::Low::Y", "21")] ]

end CmVerify.Items.Cm.Call09
