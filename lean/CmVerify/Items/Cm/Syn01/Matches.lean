import CmVerify.Items.Cm.Syn01.Types

/-!
# CM-SYN-01 の `match` の別の書き方

- `subject_`: `match` の対象を、かっこで包まずに書く（`docs/bnf/common/expr.bnf` の `match_operand`）
- `range_`: 範囲のパターンの両端に、負の数を書く
- `attribute_`: `switch` と `match` の前に、SystemVerilogの属性を書く（`docs/architecture/pipeline/attributes.md` は、nativeでは無視すると書いている）
-/

namespace CmVerify.Items.Cm.Syn01

/-- 対象の書き方（名前、宣言、前に書く文、対象の式、当たる値のパターン、当たらない値のパターン） -/
structure Subject where
  tag : String
  decls : List String := []
  setup : List String := []
  value : String
  hit : String
  miss : String

private def spot : List String := ["struct Spot { int x; int y; }"]

def subjects : List Subject := [
  { tag := "name", setup := ["int n = 5;"], value := "n", hit := "5", miss := "7" },
  { tag := "name_string", setup := ["string s = \"ab\";"], value := "s", hit := "\"ab\"", miss := "\"cd\"" },
  { tag := "name_bool", setup := ["bool b = true;"], value := "b", hit := "true", miss := "false" },
  { tag := "name_enum", decls := ["enum Hue { Red, Green = 7, Blue }"], setup := ["Hue h = Hue::Blue;"], value := "h", hit := "Hue::Blue", miss := "Hue::Green" },
  { tag := "integer", value := "5", hit := "5", miss := "7" },
  { tag := "string", value := "\"ab\"", hit := "\"ab\"", miss := "\"cd\"" },
  { tag := "true", value := "true", hit := "true", miss := "false" },
  { tag := "sizeof", value := "sizeof(int)", hit := "4", miss := "8" },
  { tag := "qualified", decls := ["namespace depot { const int LIMIT = 5; }"], value := "depot::LIMIT", hit := "5", miss := "7" },
  { tag := "call", decls := ["int next_of(int n) { return n + 1; }"], value := "next_of(4)", hit := "5", miss := "7" },
  { tag := "generic_call", decls := ["<T> T same(T v) { return v; }"], value := "same<int>(5)", hit := "5", miss := "7" },
  { tag := "member", decls := spot, setup := ["Spot p = Spot{x: 7, y: 5};"], value := "p.y", hit := "5", miss := "7" },
  { tag := "member_member", decls := spot ++ ["struct Line { Spot a; Spot b; }"], setup := ["Line l = Line{a: Spot{x: 1, y: 2}, b: Spot{x: 5, y: 7}};"], value := "l.b.x", hit := "5", miss := "7" },
  { tag := "index", setup := ["int[3] a = [7, 6, 5];"], value := "a[2]", hit := "5", miss := "7" },
  { tag := "index_slice", setup := ["int[] xs = [7, 6, 5];", "int i = 1;"], value := "xs[i + 1]", hit := "5", miss := "7" },
  { tag := "index_index", setup := ["int[2][2] g = [[1, 2], [5, 7]];"], value := "g[1][0]", hit := "5", miss := "7" },
  { tag := "index_index_slice", setup := ["int[][] g = [[1, 2], [5, 7]];"], value := "g[1][0]", hit := "5", miss := "7" },
  { tag := "index_index_member", decls := spot, setup := ["Spot[2][2] g = [[Spot{x: 1, y: 2}, Spot{x: 3, y: 4}], [Spot{x: 7, y: 5}, Spot{x: 8, y: 9}]];"], value := "g[1][0].y", hit := "5", miss := "7" },
  { tag := "index_member", decls := spot, setup := ["Spot[2] ps = [Spot{x: 1, y: 2}, Spot{x: 7, y: 5}];"], value := "ps[1].y", hit := "5", miss := "7" },
  { tag := "member_index", decls := ["struct Row { int[3] cells; }"], setup := ["Row r = Row{cells: [7, 6, 5]};"], value := "r.cells[2]", hit := "5", miss := "7" },
  { tag := "call_member", decls := spot ++ ["Spot make_spot() { return Spot{x: 7, y: 5}; }"], value := "make_spot().y", hit := "5", miss := "7" },
  { tag := "call_index", decls := ["int[3] make_row() { int[3] r = [7, 6, 5]; return r; }"], value := "make_row()[2]", hit := "5", miss := "7" },
  { tag := "method", decls := spot ++ ["impl Spot { int total() { return self.x + self.y; } }"], setup := ["Spot p = Spot{x: 2, y: 3};"], value := "p.total()", hit := "5", miss := "7" },
  { tag := "method_slice", setup := ["int[] xs = [7, 6, 5];"], value := "xs.len()", hit := "3", miss := "7" } ]

/-- 文の `match` と、値を作る `match`（`base_` は、比べるための、対象をかっこで包んだふつうの書き方） -/
def subjectCases : List ExecCase := subjects.flatMap fun s =>
  [("subject", s.value), ("base", "(" ++ s.value ++ ")")].flatMap fun (pre, v) => [
    case pre s!"statement_{s.tag}" s.decls (s.setup ++ [s!"match {v} \{ {s.miss} => \{ println(\"miss\"); } {s.hit} => \{ println(\"hit\"); } _ => \{ println(\"other\"); } }"]) [("hit", s!"`match {v} \{ … }` が選ぶ腕")],
    case pre s!"value_{s.tag}" s.decls (s.setup ++ [s!"int v = match {v} \{ {s.miss} => 10, {s.hit} => 20, _ => 30 };", show1 "{v}"]) [("20", s!"値を作る `match {v} \{ … }`")] ]

/-- ペイロードを取り出す形と、対象に `self` を書く形 -/
def boundCases : List ExecCase := [
  case "subject" "payload" ["enum Shape { Dot, Line(int) }"] ["Shape s = Shape::Line(5);", "match s { Shape::Dot => { println(\"dot\"); } Shape::Line(n) => { println(\"line {n}\"); } }"] [("line 5", "ペイロードの束縛")],
  case "subject" "option_call" ["Option<int> half_of(int n) { if (n % 2 == 1) { return Option::None; } return Option::Some(n / 2); }"]
    ["match half_of(10) { Option::Some(n) => { println(\"some {n}\"); } Option::None => { println(\"none\"); } }", "match half_of(11) { Option::Some(n) => { println(\"some {n}\"); } Option::None => { println(\"none\"); } }"] [("some 5", "`Some` を返す呼び出し"), ("none", "`None` を返す呼び出し")],
  case "subject" "union" ["typedef Id = int | string;"] ["Id u = \"ab\";", "match u { int n => { println(\"int {n}\"); } string s => { println(\"text {s}\"); } }"] [("text ab", "ユニオンの変種")],
  case "subject" "guard" [] ["int n = 12;", "match n { m if m > 10 => { println(\"big {m}\"); } _ => { println(\"small\"); } }"] [("big 12", "ガードの付いた束縛")],
  case "subject" "self" ["enum Lamp { Off, On }", "impl Lamp { int watts() { return match self { Lamp::Off => 0, Lamp::On => 60 }; } }"] ["Lamp a = Lamp::On;", "Lamp b = Lamp::Off;", show1 "{a.watts()} {b.watts()}"] [("60 0", "`match self { … }`")],
  case "subject" "self_member" ["struct Spot { int x; int y; }", "impl Spot { int side() { return match self.x { 0 => 1, _ => 2 }; } }"] ["Spot p = Spot{x: 0, y: 5};", "Spot q = Spot{x: 3, y: 5};", show1 "{p.side()} {q.side()}"] [("1 2", "`match self.x { … }`")],
  case "subject" "loop" [] ["for (int i = 0; i < 4; i++) { match i { 0 => { println(\"zero\"); } 2 => { println(\"two\"); } _ => { println(\"other {i}\"); } } }"] [("zero", "`i` が0の回"), ("other 1", "`i` が1の回"), ("two", "`i` が2の回"), ("other 3", "`i` が3の回")],
  case "subject" "nested" [] ["int a = 1;", "int b = 2;", "int v = match a { 1 => match b { 1 => 11, 2 => 12, _ => 13 }, _ => 20 };", show1 "{v}"] [("12", "入れ子の `match a { … match b { … } }`")],
  case "subject" "parenthesized" [] ["int n = 5;", "int v = match (n + 2) { 5 => 10, 7 => 20, _ => 30 };", show1 "{v}"] [("20", "`( )` で始まる対象")] ]

/-- 負の数を両端に書いた範囲のパターン（両端を含む） -/
def rangeCases : List ExecCase := [
  case "range" "double" ["string band_of(double d) { return match (d) { -2.5...-0.5 => \"low\", -0.25...1.5 => \"middle\", _ => \"out\" }; }"]
    [show1 "{band_of(-2.75)} {band_of(-2.5)} {band_of(-1.0)} {band_of(-0.5)} {band_of(-0.375)} {band_of(-0.25)} {band_of(0.0)} {band_of(1.5)} {band_of(1.75)}"] [("out low low low out middle middle middle out", "`-2.5...-0.5` と `-0.25...1.5`")],
  case "range" "float" ["string band_of_float(float d) { return match (d) { -2.5...-0.5 => \"low\", -0.25...1.5 => \"middle\", _ => \"out\" }; }"]
    [show1 "{band_of_float(-2.75 as float)} {band_of_float(-2.5 as float)} {band_of_float(-0.5 as float)} {band_of_float(-0.375 as float)} {band_of_float(1.5 as float)}"] [("out low low out middle", "`float` の `-2.5...-0.5`")],
  case "range" "int" ["string band_of_int(int n) { return match (n) { -20...-5 => \"low\", -4...3 => \"middle\", _ => \"out\" }; }"]
    [show1 "{band_of_int(-21)} {band_of_int(-20)} {band_of_int(-5)} {band_of_int(-4)} {band_of_int(3)} {band_of_int(4)}"] [("out low low middle middle out", "`-20...-5` と `-4...3`")],
  case "range" "negative_to_name" [] ["double d = -1.0;", "match (d) { -3.0...-2.0 => { println(\"a\"); } -1.5...-0.5 => { println(\"b\"); } _ => { println(\"c\"); } }"] [("b", "2つ目の範囲")] ]

/-- `switch` と `match` の前の、SystemVerilogの属性（nativeでは、無いときと同じ動作をする） -/
def attributeCases : List ExecCase :=
  [("priority", "#[sv::priority]"), ("unique0", "#[sv::unique0]"), ("arguments", "#[sv::priority(a, \"b\", 3, !c, d: 4, e: \"f\", g: h)]"), ("both", "#[sv::priority] #[sv::unique0]")].flatMap fun (n, a) => [
    case "attribute" s!"switch_{n}" [] ["for (int i = 1; i < 4; i++) {", s!"{a} switch (i) \{ case (1) \{ println(\"one\"); } case (2) \{ println(\"two\"); } else \{ println(\"other\"); } }", "}"] [("one", "1つ目の `case`"), ("two", "2つ目の `case`"), ("other", "`else`")],
    case "attribute" s!"match_{n}" [] ["for (int i = 1; i < 4; i++) {", s!"{a} match (i) \{ 1 => \{ println(\"one\"); } 2 => \{ println(\"two\"); } _ => \{ println(\"other\"); } }", "}"] [("one", "1つ目の腕"), ("two", "2つ目の腕"), ("other", "最後の腕")] ]

def matchCases : List ExecCase := subjectCases ++ boundCases ++ rangeCases ++ attributeCases

end CmVerify.Items.Cm.Syn01
