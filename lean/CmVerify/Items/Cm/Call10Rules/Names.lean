import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 取り込む名前の検査

- `open_` — `export` を付けていない型と定数も、取り込んで使える（文書の、型の透過の規則）。付けた形と、同じ値になる
- `renamed_` — `import ./shop::{X as Y};` の別名で、関数でない物も使える。元の名前（`_free`）は、取り込む側の別の宣言に使える
- `twins_` — 2つのモジュールの、同じ名前の物を、別名で区別して使う
- `word_kept_` — 別名を付けた関数と同じ名前の、モジュールの中の別の物（フィールド、文字列など）は変わらない
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- モジュールが公開する物（`word` を、取り込む側で使う名前に置き換える） -/
structure Thing where
  name : String
  /-- 宣言（1つ目に `export` を付ける。残りは、メソッドなど） -/
  decls : List String
  /-- 宣言の名前 -/
  word : String
  /-- 使う文（`@` が、取り込む側で使う名前になる） -/
  use : List String
  expect : List String
  /-- `export` を付けなくても、取り込んで使える物 -/
  free : Bool := false

def things : List Thing := [
  { name := "struct", decls := ["struct Point { int x; int y; }"], word := "Point", use := ["@ p = @{x: 2, y: 9};", "p.x += 5;", say "{p.x} {p.y}"], expect := ["7 9"], free := true },
  { name := "method", decls := ["struct Point { int x; int y; }", "impl Point {\n    int sum() { return self.x + self.y; }\n    void move_by(int n) { self.x += n; }\n}"], word := "Point", use := ["@ p = @{x: 2, y: 9};", "p.move_by(5);", say "{p.sum()}"], expect := ["16"], free := true },
  { name := "static_method", decls := ["struct Point { int x; int y; }", "impl Point {\n    static Point at(int n) { return Point{x: n, y: n + 1}; }\n}"], word := "Point", use := ["@ p = @::at(4);", say "{p.x} {p.y}"], expect := ["4 5"], free := true },
  { name := "constructor", decls := ["struct Point { int x; int y; }", "impl Point {\n    self(int n) { self.x = n; self.y = n * 2; }\n}"], word := "Point", use := ["@ p(4);", say "{p.x} {p.y}"], expect := ["4 8"], free := true },
  { name := "destructor", decls := ["struct Door { int id; }", "impl Door {\n    ~self() { println(\"close {self.id}\"); }\n}"], word := "Door", use := ["@ d = @{id: 5};", say "open {d.id}"], expect := ["open 5", "close 5"], free := true },
  { name := "operator", decls := ["struct Point { int x; int y; }", "impl Point {\n    operator Point +(Point o) { return Point{x: self.x + o.x, y: self.y + o.y}; }\n}"], word := "Point", use := ["@ p = @{x: 2, y: 9};", "@ q = p + p;", say "{q.x} {q.y}"], expect := ["4 18"], free := true },
  { name := "derived", decls := ["#[derive(Eq)]\nstruct Point { int x; int y; }"], word := "Point", use := ["@ p = @{x: 2, y: 9};", "@ q = @{x: 2, y: 9};", "bool same = p == q;", say "{same}"], expect := ["true"], free := true },
  { name := "array_field", decls := ["struct Row { int[3] cells; string title; }"], word := "Row", use := ["@ r = @{cells: [4, 5, 6], title: \"row\"};", "r.cells[1] = 8;", say "{r.cells[0]} {r.cells[1]} {r.cells[2]} {r.title}"], expect := ["4 8 6 row"], free := true },
  { name := "slice", decls := ["struct Point { int x; int y; }"], word := "Point", use := ["@[] ps = [];", "@ p = @{x: 2, y: 9};", "ps.push(p);", "p.y = 1;", "ps.push(p);", say "{ps.len()} {ps[0].y} {ps[1].y}"], expect := ["2 9 1"], free := true },
  { name := "enum", decls := ["enum Color { Red = 3, Blue = 5 }"], word := "Color", use := ["@ c = @::Blue;", "int n = 0;", "match (c) {", "    @::Red => { n = 1; }", "    @::Blue => { n = 2; }", "}", say "{c as int} {n}"], expect := ["5 2"], free := true },
  { name := "payload", decls := ["enum Shape { Circle(int), Empty }"], word := "Shape", use := ["@ s = @::Circle(6);", "int n = 0;", "match (s) {", "    @::Circle(r) => { n = r * 2; }", "    @::Empty => { n = 1; }", "}", say "{n}"], expect := ["12"], free := true },
  { name := "typedef", decls := ["typedef Count = long;"], word := "Count", use := ["@ n = 3000000000;", "n += 1;", say "{n}"], expect := ["3000000001"], free := true },
  { name := "constant", decls := ["const int LIMIT = 300;"], word := "LIMIT", use := ["int n = @ + 1;", "int[@] xs;", say "{@} {n} {xs.len()}"], expect := ["300 301 300"], free := true },
  { name := "text_constant", decls := ["const string TITLE = \"shop\";"], word := "TITLE", use := ["string s = @ + \"!\";", say "{@} {s}"], expect := ["shop shop!"], free := true },
  { name := "union", decls := ["typedef Value = int | string;"], word := "Value", use := ["@ v = 7;", "int n = 0;", "match (v) {", "    int i => { n = i; }", "    string s => { n = 1; }", "}", say "{n}"], expect := ["7"], free := true },
  { name := "generic_struct", decls := ["struct Box<T> { T item; int count; }"], word := "Box", use := ["@<long> b = @<long>{item: 5000000000, count: 2};", "b.count += 1;", say "{b.item} {b.count}"], expect := ["5000000000 3"], free := true },
  { name := "function", decls := ["int area(int n) { return n * 3; }"], word := "area", use := ["int a = @(5);", say "{a} {@(2)}"], expect := ["15 6"] },
  { name := "function_value", decls := ["int area(int n) { return n * 3; }"], word := "area", use := ["int*(int) f = @;", say "{f(5)}"], expect := ["15"] },
  { name := "recursive", decls := ["int down(int n) { if (n <= 0) { return 100; } return down(n - 1) + 1; }"], word := "down", use := [say "{@(5)}"], expect := ["105"] },
  { name := "generic", decls := ["<T> T pick(T a, T b, bool first) { return first ? a : b; }"], word := "pick", use := ["string s = @(\"left\", \"right\", false);", say "{@(3, 4, true)} {s}"], expect := ["3 right"] },
  { name := "variable", decls := ["int level = 7;"], word := "level", use := ["@ += 2;", say "{@}"], expect := ["9"] },
  { name := "array_variable", decls := ["int[3] table = [4, 5, 6];"], word := "table", use := ["@[1] = 8;", say "{@[0]} {@[1]} {@[2]}"], expect := ["4 8 6"] },
  { name := "interface", decls := ["interface Show { int show(); }", "struct Item { int id; }", "impl Item for Show {\n    int show() { return self.id + 1; }\n}", "export Item made(int n) { return Item{id: n}; }"], word := "Show", use := ["Item it = made(8);", "@ s = it;", say "{s.show()}"], expect := ["9"] },
  { name := "macro", decls := ["macro int VERSION = 13;"], word := "VERSION", use := ["int n = @ + 1;", say "{@} {n}"], expect := ["13 14"] },
  { name := "macro_function", decls := ["macro int*(int, int) join = (int a, int b) => a * 10 + b;"], word := "join", use := [say "{@(1, 2)}"], expect := ["12"] } ]

/-- 宣言のモジュール -/
def Thing.file (t : Thing) (exported : Bool) : String × List String :=
  let first := t.decls.headD ""
  -- `#[derive(Eq)]` の行は、`export` の前に書く
  let head := match first.splitOn "]\n" with
    | [a, b] => a ++ "]\nexport " ++ b
    | _ => "export " ++ first
  ("shop", ["import std::io::println;", ""] ++ (if exported then head else first) :: t.decls.drop 1)

/-- 一緒に取り込む名前（インターフェースは、実装した構造体を作る関数も要る） -/
def Thing.beside (t : Thing) : List String := if t.name == "interface" then ["Item", "made"] else []

def Thing.body (t : Thing) (word : String) : List String := t.use.map (·.replace "@" word)

def nameCases : List Probe := things.flatMap fun t =>
  -- `export` を付けない物
  (if t.free then ((styles "./shop" (t.word :: t.beside)).filter (·.2.2 == "")).map fun (tag, imp, _) =>
      { name := s!"open_{t.name}_{tag}", files := [t.file false], imports := [imp], body := t.body t.word, expect := t.expect } else []) ++
  (if t.free then [{ name := s!"open_{t.name}_single", files := [t.file false], imports := [s!"./shop::{t.word}"], body := t.body t.word, expect := t.expect }] else []) ++
  -- 別名（`other` を付けた名前）
  [ { name := s!"renamed_{t.name}", files := [t.file true], imports := ["./shop::{" ++ ", ".intercalate (s!"{t.word} as {t.word}Other" :: t.beside) ++ "}"], body := t.body (t.word ++ "Other"), expect := t.expect },
    -- 元の名前の自分の宣言と、別名の物を、一緒に使う
    { name := s!"renamed_{t.name}_free", files := [t.file true], imports := ["./shop::{" ++ ", ".intercalate (s!"{t.word} as {t.word}Other" :: t.beside) ++ "}"]
      decls := [if t.word.front.isLower then s!"int {t.word}() \{ return 41; }" else s!"struct {t.word} \{ int own; }"]
      body := (if t.word.front.isLower then [say ("{" ++ t.word ++ "()}")] else [s!"{t.word} mine = {t.word}\{own: 41};", say "{mine.own}"]) ++ t.body (t.word ++ "Other"), expect := "41" :: t.expect } ]

/-- 2つのモジュールの同じ名前の物（名前、`first` と `second` の宣言、使う文、出力。`@1` と `@2` が、取り込む側で使う名前になる） -/
def twins : List (String × String × String × String × List String × List String) := [
  ("function", "area", "int area(int n) { return n * 2; }", "int area(int n) { return n * 5; }", [say "{@1(3)} {@2(3)}"], ["6 15"]),
  ("generic", "pick", "<T> T pick(T a, T b) { return a; }", "<T> T pick(T a, T b) { return b; }", [say "{@1(3, 4)} {@2(3, 4)}"], ["3 4"]),
  ("constant", "LIMIT", "const int LIMIT = 10;", "const int LIMIT = 20;", [say "{@1} {@2}"], ["10 20"]),
  ("variable", "level", "int level = 10;", "int level = 20;", ["@1 += 1;", say "{@1} {@2}"], ["11 20"]),
  ("struct", "Spot", "struct Spot { int x; }", "struct Spot { long x; long y; }", ["@1 a = @1{x: 3};", "@2 b = @2{x: 5000000000, y: 7};", say "{a.x} {b.x} {b.y}"], ["3 5000000000 7"]),
  ("struct_size", "Spot", "struct Spot { int x; }", "struct Spot { long x; long y; }", ["@1 a = @1{x: 3};", "ulong n = sizeof(@1);", say "{a.x} {n}"], ["3 4"]),
  ("enum", "Hue", "enum Hue { Red = 2, Blue = 3 }", "enum Hue { Red = 22, Blue = 33 }", ["@1 a = @1::Blue;", "@2 b = @2::Blue;", say "{a as int} {b as int}"], ["3 33"]),
  ("typedef", "Num", "typedef Num = int;", "typedef Num = long;", ["@1 a = 3;", "@2 b = 5000000000;", say "{a} {b}"], ["3 5000000000"]),
  ("macro", "SIZE", "macro int SIZE = 4;", "macro int SIZE = 8;", [say "{@1} {@2}"], ["4 8"]),
  ("generic_struct", "Box", "struct Box<T> { T v; }", "struct Box<T> { int k; T v; }", ["@1<long> a = @1<long>{v: 5000000000};", "@2<long> b = @2<long>{k: 2, v: 6000000000};", say "{a.v} {b.k} {b.v}"], ["5000000000 2 6000000000"]) ]

/-- 1つ目を元の名前で、2つ目を別名で取り込む形（2つの順序）と、両方に別名を付ける形 -/
def twinCases : List Probe := twins.flatMap fun (n, word, first, second, use, expect) =>
  let files := [("first", ["export " ++ first]), ("second", ["export " ++ second])]
  let plain := "./first::{" ++ word ++ "}"
  let other := "./second::{" ++ word ++ " as " ++ word ++ "Other}"
  let named := "./first::{" ++ word ++ " as " ++ word ++ "Own}"
  let put (one : String) := use.map fun (l : String) => (l.replace "@1" one).replace "@2" (word ++ "Other")
  [ { name := s!"twins_{n}_plain_first", files, imports := [plain, other], body := put word, expect },
    { name := s!"twins_{n}_alias_first", files, imports := [other, plain], body := put word, expect },
    { name := s!"twins_{n}_both", files, imports := [named, other], body := put (word ++ "Own"), expect } ]

/-- 関数 `area` と同じ名前の物（名前、宣言、取り込む名前、使う式、値） -/
def sameWords : List (String × List String × String × String × String) := [
  ("field", ["struct Row { int area; }", "export int got() { Row r = Row{area: 5}; r.area += 1; return r.area; }"], "got", "got()", "6"),
  ("field_seen", ["export struct Row { int area; }"], "Row", "Row{area: 5}.area", "5"),
  ("method", ["struct Row { int n; }", "impl Row {\n    int area() { return self.n + 1; }\n}", "export int got() { Row r = Row{n: 5}; return r.area(); }"], "got", "got()", "6"),
  ("method_seen", ["export struct Row { int n; }", "impl Row {\n    int area() { return self.n + 1; }\n}"], "Row", "Row{n: 5}.area()", "6"),
  ("static_method", ["export struct Row { int n; }", "impl Row {\n    static int area(int k) { return k + 1; }\n}"], "Row", "Row::area(5)", "6"),
  ("interface", ["interface Shape { int area(); }", "struct Row { int n; }", "impl Row for Shape {\n    int area() { return self.n + 1; }\n}", "export int got() { Row r = Row{n: 5}; Shape s = r; return s.area(); }"], "got", "got()", "6"),
  ("local", ["export int got() { int area = 5; area += 1; return area; }"], "got", "got()", "6"),
  ("parameter", ["export int got(int area) { return area + 1; }"], "got", "got(5)", "6"),
  ("generic", ["export <T> T got(T area) { return area; }"], "got", "got(6)", "6"),
  ("binding", ["enum Box { Full(int), Empty }", "export int got() { Box b = Box::Full(5); match (b) { Box::Full(area) => { return area + 1; } Box::Empty => { return 0; } } return 1; }"], "got", "got()", "6"),
  ("lambda", ["export int got() { int*(int) f = (int area) => area + 1; return f(5); }"], "got", "got()", "6"),
  ("member", ["export enum Kind { area = 4, other = 6 }"], "Kind", "Kind::area as int", "4"),
  ("text", ["export string got() { return \"area\"; }"], "got", "got()", "area"),
  ("text_hole", ["export string got() { int area = 5; return \"<{area}>\"; }"], "got", "got()", "<5>"),
  ("text_call", ["export string got() { return \"<{area(2)}>\"; }"], "got", "got()", "<6>"),
  ("comment", ["export int got() { /* area */ return 6; } // area"], "got", "got()", "6"),
  ("value", ["export int got() { int*(int) f = area; return f(2); }"], "got", "got()", "6"),
  ("longer", ["export int area2(int n) { return n * 4; }", "export int got() { return area2(2) + area(1); }"], "got", "got()", "11") ]

def keptCases : List Probe := sameWords.flatMap fun (n, ds, word, e, v) =>
  [("plain", "area", "area"), ("renamed", "area as area_of", "area_of")].map fun (tag, item, f) =>
    { name := s!"word_kept_{n}_{tag}", files := [("shop", "export int area(int n) { return n * 3; }" :: ds)], imports := ["./shop::{" ++ item ++ ", " ++ word ++ "}"], body := [s!"auto v = {e};", say ("{v} {" ++ f ++ "(5)}")], expect := [v ++ " 15"] }

end CmVerify.Items.Cm.Call10Rules
