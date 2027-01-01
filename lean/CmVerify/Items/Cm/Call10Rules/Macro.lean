import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 公開したマクロと、公開していないマクロの検査

- `macro_use_` — `export macro` で公開した定数マクロと関数マクロを、取り込んで使う
- `macro_own_` — 取り込んだ関数の中では、モジュールのマクロの値が使われる
- `macro_hidden_` — モジュールの公開していないマクロの名前が、取り込む側の同じ名前の物に影響しない
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

def conf : String × List String := ("conf", ["macro int SCALE = 7;", "export macro int VERSION = 13;", "export macro string TITLE = \"CmApp\";", "export macro bool READY = true;",
  "export macro int*() get_version = () => VERSION;", "export macro int*(int, int) add = (int a, int b) => (a + b) * SCALE;", "export int scaled(int n) { return n * SCALE; }"])

/-- 公開したマクロの名前、使う文（`@` が、取り込む側で使う名前になる）、期待する出力 -/
def macroUses : List (String × String × List String × List String) := [
  ("number", "VERSION", [say "{@}"], ["13"]),
  ("expression", "VERSION", ["int next = @ + 1;", "long wide = @ * 2;", say "{next} {wide}"], ["14 26"]),
  ("size", "VERSION", ["int[@] xs;", say "{xs.len()}"], ["13"]),
  ("branch", "READY", ["int n = 0;", "if (@) { n = 5; }", say "{n} {@}"], ["5 true"]),
  ("text", "TITLE", ["string s = @ + \"!\";", say "{@} {s}"], ["CmApp CmApp!"]),
  ("function", "get_version", [say "{@()}"], ["13"]),
  ("arguments", "add", ["int n = @(1, 2);", say "{n}"], ["21"]) ]

def useMacros : List Probe := macroUses.flatMap fun (n, word, b, e) =>
  (("single", s!"./conf::{word}", "") :: styles "./conf" [word]).map fun (tag, imp, pre) => { name := s!"macro_use_{n}_{tag}", files := [conf], imports := [imp], body := b.map (·.replace "@" (pre ++ word)), expect := e }

def ownMacros : List Probe :=
  ((styles "./conf" ["scaled"]).map fun (tag, imp, pre) => { name := s!"macro_own_{tag}", files := [conf], imports := [imp], body := [say ("{" ++ pre ++ "scaled(3)}")], expect := ["21"] }) ++ [
  { name := "macro_own_chain", files := [conf, ("user", ["import ./conf::{VERSION, add};", "export int both() { return VERSION * 100 + add(1, 2); }"])], imports := ["./user::{both}"], body := [say "{both()}"], expect := ["1321"] },
  -- 2つのモジュールの、同じ名前の公開していないマクロ
  { name := "macro_own_two", files := [("left", ["macro int SCALE = 2;", "export int left(int n) { return n * SCALE; }"]), ("right", ["macro int SCALE = 5;", "export int right(int n) { return n * SCALE; }"])]
    imports := ["./left::{left}", "./right::{right}"], body := [say "{left(3)} {right(3)}"], expect := ["6 15"] },
  { name := "macro_own_two_functions", files := [("left", ["macro int*(int) grow = (int n) => n * 2;", "export int left(int n) { return grow(n); }"]), ("right", ["macro int*(int) grow = (int n) => n * 5;", "export int right(int n) { return grow(n); }"])]
    imports := ["./left::{left}", "./right::{right}"], body := [say "{left(3)} {right(3)}"], expect := ["6 15"] } ]

/-- 取り込む側で、モジュールの公開していないマクロ `SCALE` と同じ名前を付ける物 -/
def hiddenMacros : List Probe :=
  let uses : List (String × List String × List String × String) := [
    ("local", [], ["int SCALE = 4;", "SCALE += 1;", say "{SCALE}"], "5"),
    ("loop", [], ["int n = 0;", "for (int SCALE = 0; SCALE < 3; SCALE++) { n += SCALE; }", say "{n}"], "3"),
    ("parameter", ["int twice(int SCALE) { return SCALE * 2; }"], [say "{twice(4)}"], "8"),
    ("constant", ["const int SCALE = 4;"], [say "{SCALE}"], "4"),
    ("global", ["int SCALE = 4;"], ["SCALE += 1;", say "{SCALE}"], "5"),
    ("function", ["int SCALE(int n) { return n + 4; }"], [say "{SCALE(1)}"], "5"),
    ("field", ["struct Row { int SCALE; }"], ["Row r = Row{SCALE: 4};", "r.SCALE += 1;", say "{r.SCALE}"], "5"),
    ("member", ["enum Kind { SCALE = 4, OTHER = 6 }"], ["Kind k = Kind::SCALE;", say "{k as int}"], "4"),
    ("binding", ["enum Shape { Circle(int), Empty }"], ["Shape s = Shape::Circle(4);", "int n = 0;", "match (s) {", "    Shape::Circle(SCALE) => { n = SCALE; }", "    Shape::Empty => { n = 1; }", "}", say "{n}"], "4"),
    ("lambda", [], ["int*(int) f = (int SCALE) => SCALE + 1;", say "{f(4)}"], "5"),
    ("text", [], [say "SCALE {1 + 1}"], "SCALE 2") ]
  uses.map fun (n, ds, b, e) => { name := s!"macro_hidden_{n}", files := [conf], imports := ["./conf::{scaled}"], decls := ds, body := b ++ [say "{scaled(3)}"], expect := [e, "21"] }

def macroCases : List Probe := useMacros ++ ownMacros ++ hiddenMacros

end CmVerify.Items.Cm.Call10Rules
