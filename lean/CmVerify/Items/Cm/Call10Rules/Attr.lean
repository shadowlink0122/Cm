import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 属性と条件付きコンパイルを使うモジュールの検査

- `attr_import_` — `import` に付けた `#[target(…)]` は、その `import` だけを選び、次の宣言に影響しない
- `attr_unused_` — モジュールの中の、使わない関数の属性が、次の宣言に影響しない
- `attr_version_` — `#[target(…)]` で版を分けた関数を取り込むと、nativeの版になる
- `define_` — モジュールの中の `#ifdef` が、`-D` を含む、入口のファイルと同じ定義で評価される
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- 属性の次に来る宣言（名前、宣言、使う文、期待する出力） -/
def nexts : List (String × List String × List String × List String) := [
  ("function", ["int width() { return 80; }"], [say "{width()}"], ["80"]),
  ("struct", ["struct Point { int x; int y; }"], ["Point p = Point{x: 2, y: 9};", say "{p.x} {p.y}"], ["2 9"]),
  ("enum", ["enum Color { Red = 3, Blue = 5 }"], ["Color c = Color::Blue;", say "{c as int}"], ["5"]),
  ("constant", ["const int LIMIT = 300;"], [say "{LIMIT}"], ["300"]),
  ("variable", ["int level = 7;"], ["level += 1;", say "{level}"], ["8"]),
  ("typedef", ["typedef Count = long;"], ["Count n = 3000000000;", say "{n}"], ["3000000000"]),
  ("generic", ["<T> T pick(T a, T b, bool first) { return first ? a : b; }"], [say "{pick(3, 4, false)}"], ["4"]) ]

/-- デストラクタのある構造体（属性の後に、`impl` を書く） -/
def door : String := "struct Door { int id; }"
def doorClose : String := "impl Door {\n    ~self() { println(\"close {self.id}\"); }\n}"
/-- メソッドのある構造体 -/
def point : String := "struct Spot { int x; }"
def pointTwice : String := "impl Spot {\n    int twice() { return self.x * 2; }\n}"

/-- 取り込む側（1つのファイル）で、`import` に属性を付ける -/
def importCases : List Probe :=
  let lib : String × List String := ("lib", [gives "seven" 70, gives "eight" 80])
  let file := fun (attr : String) (decls body : List String) => ["import std::io::println;", attr, "import ./lib::{seven};", ""] ++ decls ++ ["", "int main() {"] ++ body.map ("    " ++ ·) ++ ["    return 0;", "}"]
  let off := "#[target(js)]"
  (nexts.map fun (n, ds, b, e) => { name := s!"attr_import_{n}", files := [lib], whole := file off ds b, expect := e }) ++ [
  { name := "attr_import_main", files := [lib], whole := file off [] [say "ok"], expect := ["ok"] },
  { name := "attr_import_destructor", files := [lib], whole := file off [doorClose] ["Door d = Door{id: 5};", say "open {d.id}"] |>.map fun l => if l.startsWith "import std" then l ++ "\n" ++ door else l, expect := ["open 5", "close 5"] },
  { name := "attr_import_method", files := [lib], whole := file off [pointTwice] ["Spot p = Spot{x: 4};", say "{p.twice()}"] |>.map fun l => if l.startsWith "import std" then l ++ "\n" ++ point else l, expect := ["8"] },
  -- 選ばれない `import` の名前は、自分の宣言に使える
  { name := "attr_import_own", files := [lib], whole := file off ["int other() { return 1; }", "int seven() { return 7; }"] [say "{other()} {seven()}"], expect := ["1 7"] },
  -- 選ばれる `import`
  { name := "attr_import_native", files := [lib], whole := file "#[target(native)]" ["int width() { return 80; }"] [say "{seven()} {width()}"], expect := ["70 80"] },
  { name := "attr_import_not_js", files := [lib], whole := file "#[target(!js)]" ["int width() { return 80; }"] [say "{seven()} {width()}"], expect := ["70 80"] },
  { name := "attr_import_or", files := [lib], whole := file "#[target(js, native)]" ["int width() { return 80; }"] [say "{seven()} {width()}"], expect := ["70 80"] } ]

/-- モジュールの中で、使わない関数に付ける属性 -/
def attrs : List (String × String × String) := [
  ("js", "#[target(js)]\n", "export int unused() { return 1; }"), ("js_line", "#[target(js)] ", "export int unused() { return 1; }"), ("native", "#[target(native)]\n", "export int unused() { return 1; }"),
  ("test", "#[test]\n", "void unused() { }"), ("hidden", "#[target(js)]\n", "int unused() { return 1; }") ]

/-- 使わない関数の次に、`next` を書いたモジュール -/
def unusedCases : List Probe := attrs.flatMap fun (a, attr, f) =>
  let styles := fun (names : List String) => (styles "./lib" names).filter fun (tag, _, _) => tag == "select" || tag == "star"
  (nexts.flatMap fun (n, ds, b, e) =>
    let word := if n == "function" then "width" else if n == "struct" then "Point" else if n == "enum" then "Color" else if n == "constant" then "LIMIT" else if n == "variable" then "level" else if n == "typedef" then "Count" else "pick"
    (styles [word]).map fun (tag, imp, _) => { name := s!"attr_unused_{a}_{n}_{tag}", files := [("lib", [attr ++ f, ""] ++ ds.map ("export " ++ ·))], imports := [imp], body := b, expect := e }) ++
  ((styles ["visit"]).map fun (tag, imp, _) => { name := s!"attr_unused_{a}_destructor_{tag}", files := [("lib", ["import std::io::println;", "export " ++ door, attr ++ f, doorClose, "export void visit() {\n    Door d = Door{id: 5};\n    println(\"open {d.id}\");\n}"])], imports := [imp], body := ["visit();"], expect := ["open 5", "close 5"] }) ++
  ((styles ["visit"]).map fun (tag, imp, _) => { name := s!"attr_unused_{a}_method_{tag}", files := [("lib", ["export " ++ point, attr ++ f, pointTwice, "export int visit() {\n    Spot p = Spot{x: 4};\n    return p.twice();\n}"])], imports := [imp], body := [say "{visit()}"], expect := ["8"] })

/-- 版を分けた関数（`gap` は、属性と宣言の間の文字） -/
def versions (first : Bool) (gap : String) : List String :=
  let native := "#[target(native)]" ++ gap ++ "export string backend() { return \"native\"; }"
  let js := "#[target(js)]" ++ gap ++ "export string backend() { return \"js\"; }"
  if first then [native, js] else [js, native]

def versionCases : List Probe := [("first", true, "\n"), ("last", false, "\n"), ("first_line", true, " "), ("last_line", false, " ")].flatMap fun (n, first, gap) =>
  ((styles "./lib" ["backend"]).map fun (tag, imp, pre) => { name := s!"attr_version_{n}_{tag}", files := [("lib", versions first gap)], imports := [imp], body := [say ("{" ++ pre ++ "backend()}")], expect := ["native"] }) ++ [
  { name := s!"attr_version_{n}_renamed", files := [("lib", versions first gap)], imports := ["./lib::{backend as name}"], body := [say "{name()}"], expect := ["native"] },
  { name := s!"attr_version_{n}_inner", files := [("lib", versions first gap ++ ["export string shown() { return \"<\" + backend() + \">\"; }"])], imports := ["./lib::{shown}"], body := [say "{shown()}"], expect := ["<native>"] },
  { name := s!"attr_version_{n}_chain", files := [("lib", versions first gap), ("user", ["import ./lib::{backend};", "export string shown() { return \"<\" + backend() + \">\"; }"])], imports := ["./user::{shown}"], body := [say "{shown()}"], expect := ["<native>"] } ]

/-! ## 条件付きコンパイル -/

def part : String × List String := ("part", ["#ifdef WIDE", "export int size() { return 64; }", "#else", "export int size() { return 32; }", "#end", "", "#ifdef __CM__", "export string who() { return \"cm\"; }", "#end", "",
  "#ifndef WIDE", "const int STEP = 1;", "#else", "const int STEP = 5;", "#end", "export int third() {", "    #ifdef WIDE", "    return 3 * STEP;", "    #else", "    return 4 * STEP;", "    #end", "}"])

def defineCases : List Probe :=
  ([("plain", ([] : List String), "32 cm 4"), ("wide", ["-D", "WIDE"], "64 cm 15"), ("other", ["-D", "NARROW"], "32 cm 4")].flatMap fun (n, flags, want) =>
    (styles "./part" ["size", "who", "third"]).map fun (tag, imp, pre) =>
      { name := s!"define_{n}_{tag}", files := [part], flags, imports := [imp], body := [say ("{" ++ pre ++ "size()} {" ++ pre ++ "who()} {" ++ pre ++ "third()}")], expect := [want] }) ++
  -- 間に別のモジュールがある
  ([("plain", ([] : List String), "32 4"), ("wide", ["-D", "WIDE"], "64 15")].map fun (n, flags, want) =>
    { name := s!"define_{n}_chain", files := [part, ("user", ["import ./part as p;", "export int both() { return p::size() * 100 + p::third(); }"])], flags, imports := ["./user::{both}", "./part::{third}"]
      body := [say "{both() / 100} {third()}"], expect := [want] }) ++ [
  -- `import` を囲む
  { name := "define_import_off", files := [("lib", [gives "code" 14])], whole := ["import std::io::println;", "#ifdef NOTHING", "import ./lib::{code};", "#end", "", "int code() { return 5; }", "", "int main() {", "    " ++ say "{code()}", "    return 0;", "}"], expect := ["5"] },
  { name := "define_import_on", files := [("lib", [gives "code" 14])], whole := ["import std::io::println;", "#ifdef __CM__", "import ./lib::{code};", "#end", "", "int main() {", "    " ++ say "{code()}", "    return 0;", "}"], expect := ["14"] },
  { name := "define_import_either", files := [("left", [gives "code" 14]), ("right", [gives "code" 15])], whole := ["import std::io::println;", "#ifdef NOTHING", "import ./left::{code};", "#else", "import ./right::{code};", "#end", "", "int main() {", "    " ++ say "{code()}", "    return 0;", "}"], expect := ["15"] },
  { name := "define_import_either_wide", files := [("left", [gives "code" 14]), ("right", [gives "code" 15])], flags := ["-D", "WIDE"], whole := ["import std::io::println;", "#ifdef WIDE", "import ./left::{code};", "#else", "import ./right::{code};", "#end", "", "int main() {", "    " ++ say "{code()}", "    return 0;", "}"], expect := ["14"] },
  -- 選ばれない `import` と同じファイルを、もう一度取り込む
  { name := "define_import_twice", files := [("lib", [gives "code" 14])], whole := ["import std::io::println;", "#ifdef NOTHING", "import ./lib::{code};", "#end", "import ./lib::{code};", "", "int main() {", "    " ++ say "{code()}", "    return 0;", "}"], expect := ["14"] },
  { name := "define_import_twice_whole", files := [("lib", [gives "code" 14]), ("user", ["#ifdef NOTHING", "import ./lib;", "#end", gives "width" 80])], imports := ["./user", "./lib"], body := [say "{user::width()} {lib::code()}"], expect := ["80 14"] } ]

def attrCases : List Probe := importCases ++ unusedCases ++ versionCases ++ defineCases

end CmVerify.Items.Cm.Call10Rules
