import CmVerify.Items.Cm.Mem09.Checks

/-!
# CM-MEM-09 の、表に入らない検査

- 文書の例（`example_`）
- 配列の配列、フィールドの配列、`Vector` の要素、ループの中のリテラルの `push`（`grid_`、`row_`、`vector_`、`loop_`）、300個のバリアント（`tags_`）、自分自身へのポインタ（`recursive_`）
- 構造体のフィールドの型に、構造体をペイロードに持つenumを書いた形のうち、今の `cm` でコンパイルできないもの（`order_`、`special_`。検査ごとに別のプログラムにする）
-/

namespace CmVerify.Items.Cm.Mem09

open CmVerify.Gen
open CmVerify.Spec

/-- 検査を作る -/
def plainCase (name : String) (decls body lines : List String) (imports : List String := []) : ExecCase :=
  { name, imports, decls, body, expect := lines.map (Line.exact ·) }

/-- `docs/tutorials/ja/types/enums.md` の例（期待する行は、例の注釈と、`match` のアームの文字列から決まる） -/
def exampleCases : List ExecCase :=
  [ plainCase "example_message"
      ["enum Message { Quit, Write(string), Code(int) }",
       func "string read_message(Message m)" ["match (m) {", "    Message::Quit => { return \"quit\"; }", "    Message::Write(s) => { return \"write {s}\"; }",
         "    Message::Code(c) => { return \"code {c}\"; }", "}", "return \"?\";"]]
      ["Message m1 = Message::Quit;", "Message m2 = Message::Write(\"Hello\");", "Message m3 = Message::Code(404);",
       "println(read_message(m1));", "println(read_message(m2));", "println(read_message(m3));"]
      ["quit", "write Hello", "code 404"],
    plainCase "example_shape"
      ["struct Rect { int w; int h; }", "enum Figure { Circle(int), Rectangle(Rect), Point }",
       func "void describe_shape(Figure s)" ["match (s) {", "    Figure::Circle(r) => println(\"Circle with radius {r}\"),",
         "    Figure::Rectangle(rect) => println(\"Rectangle {rect.w}x{rect.h}\"),", "    Figure::Point => println(\"A point\"),", "}"]]
      ["Figure c = Figure::Circle(5);", "describe_shape(c);", "Rect r = Rect { w: 10, h: 20 };", "Figure rect = Figure::Rectangle(r);",
       "describe_shape(rect);", "describe_shape(Figure::Point);"]
      ["Circle with radius 5", "Rectangle 10x20", "A point"],
    plainCase "example_unit"
      ["enum Opt { None, Some(int) }", func "int unwrap_or(Opt o, int fallback)" ["return match (o) {", "    Opt::Some(v) => v,", "    Opt::None => fallback,", "};"]]
      ["println(\"{unwrap_or(Opt::None, 7)}\");", "Opt[] xs = [Opt::Some(1), Opt::None];", "println(\"{unwrap_or(xs[1], -1)}\");", "bool has = false;",
       "Opt t = has ? Opt::Some(9) : Opt::None;", "println(\"{unwrap_or(t, 0)}\");", "auto n = Opt::None;", "println(\"{n == Opt::None}\");"]
      ["7", "-1", "0", "true"],
    plainCase "example_nested_types"
      ["enum Category {\n    enum Sub {\n        MEM = 10,\n        REG,\n    },\n    A = 5,\n    B,\n}",
       "enum Msg {\n    struct Payload {\n        int code;\n    },\n    Data(Msg::Payload),\n    Quit,\n}"]
      ["println(\"{Category::A as int}\");", "println(\"{Category::Sub::MEM as int}\");", "Category::Sub s = Category::Sub::REG;", "match (s) {",
       "    Category::Sub::MEM => { println(\"mem\"); }", "    Category::Sub::REG => { println(\"reg\"); }", "}", "Msg::Payload p;", "p.code = 7;", "Msg m = Msg::Data(p);",
       "match (m) {", "    Msg::Data(d) => { println(\"data {d.code}\"); }", "    Msg::Quit => { println(\"quit\"); }", "}"]
      ["5", "10", "reg", "data 7"],
    plainCase "example_result"
      [func "Result<int, string> safe_divide(int a, int b)" ["if (b == 0) {", "    return Result::Err(\"Division by zero\");", "}", "return Result::Ok(a / b);"],
       func "Result<int, string> calc(int a, int b)" ["int q = safe_divide(a, b)?;", "int q2 = safe_divide(q, 2)?;", "return Result::Ok(q2 * 10);"]]
      ["Result<int, string> r = safe_divide(10, 2);", "match (r) {", "    Result::Ok(v) => { println(\"Result: {v}\"); }", "    Result::Err(e) => { println(\"Error: {e}\"); }", "}",
       "Result<int, string> c = calc(40, 2);", "println(\"{r.is_ok()} {r.unwrap_or(-1)} {c.unwrap()}\");", "Result<int, string> bad = calc(1, 0);", "match (bad) {",
       "    Result::Ok(v2) => { println(\"Result: {v2}\"); }", "    Result::Err(e2) => { println(\"Error: {e2}\"); }", "}"]
      ["Result: 5", "true 5 100", "Error: Division by zero"],
    plainCase "example_option"
      [func "Option<int> find_value(int[] arr, int target)" ["for (int i = 0; i < arr.len(); i++) {", "    if (arr[i] == target) {", "        return Option::Some(i);", "    }", "}", "return Option::None;"]]
      ["int[] data = [1, 2, 3, 4, 5];", "Option<int> idx = find_value(data, 3);", "match (idx) {", "    Option::Some(i) => { println(\"Found at index {i}\"); }",
       "    Option::None => { println(\"Not found\"); }", "}", "Option<int> o = find_value(data, 9);", "println(\"{o.is_some()} {o.is_none()} {o.unwrap_or(0)}\");"]
      ["Found at index 2", "false true 0"] ]

/-- 大きさの違うペイロードを混ぜたenum（`mix`）を、入れ子の置き場所に置く検査 -/
def placeCases : List ExecCase :=
  let e := mix
  let grid := ((List.range 6).set 3 8).set 4 12
  [ e.test "grid" [] [s!"{e.ty}[2][3] g = [{e.genList [0, 1]}, {e.genList [2, 3]}, {e.genList [4, 5]}];", s!"g[1][1] = {e.gen "8"};", "int at = 2;", s!"g[at][0] = {e.gen "12"};",
      s!"for (int i = 0; i < 3; i++) \{ for (int j = 0; j < 2; j++) \{ println({e.view "g[i][j]"}); } }"] (grid.map e.shown),
    e.test "row" [s!"struct Row \{ tiny a; {e.ty}[3] cells; int b; }", func "string row(Row r)" ["return \"{r.a} \" + " ++ e.view "r.cells[0]" ++ " + \" \" + " ++ e.view "r.cells[1]" ++ " + \" \" + " ++ e.view "r.cells[2]" ++ " + \" {r.b}\";"]]
      [s!"Row r = Row\{a: (-7 as tiny), cells: {e.genList [0, 1, 2]}, b: -70000};", out "row(r)", s!"r.cells[1] = {e.gen "11"};", out "row(r)", s!"r.cells[2] = {e.gen "8"};", "r.cells[0] = Mix::Nil;", out "row(r)"]
      ([[0, 1, 2], [0, 11, 2], [9, 11, 8]].map fun ks => "-7 " ++ " ".intercalate (ks.map e.shown) ++ " -70000"),
    { e.test "vector" [] [s!"Vector<{e.ty}> v;", s!"for (int k = 0; k < 20; k++) \{ {e.ty} x = {e.gen "k"}; v.push(x); }",
        s!"for (int k = 0; k < 20; k++) \{ {e.ty}* p = v.get(k); println({e.view "*p"}); }"] ((List.range 20).map e.shown) with imports := ["std::collections::vector::Vector"] },
    -- `docs/tutorials/ja/advanced/slices.md` の「ループの中でリテラルを `push` しても各要素は独立した値になります」
    e.test "loop" [] [s!"{e.ty}[] xs;", "for (int i = 0; i < 5; i++) { xs.push(Mix::L((i as long) * (5000000001 as long))); xs.push(Mix::T(i as tiny)); }",
      s!"for (int i = 0; i < 10; i++) \{ println({e.view "xs[i]"}); }"] ((List.range 5).flatMap fun i => [s!"L:{i * 5000000001}", s!"T:{i}"]) ]

/-- バリアントが300個あるenum（タグが1バイトに収まらない値になる） -/
def tagCase : ExecCase :=
  let named := [0, 1, 44, 255, 256, 257, 299]
  let payload (i : Nat) := if i == 256 || i == 299 then "(int)" else if i == 0 || i == 44 then "(long)" else ""
  let value (i : Nat) := if payload i == "(int)" then "(-70000)" else if payload i == "(long)" then "(5000000001)" else ""
  plainCase "tags_wide"
    ["enum Tags { " ++ ", ".intercalate ((List.range 300).map fun i => s!"V{i}{payload i}") ++ " }",
     func "string show_tags(Tags v)" (["match (v) {"] ++ named.map (fun i =>
        if payload i == "" then s!"    Tags::V{i} => \{ return \"V{i}\"; }" else s!"    Tags::V{i}(x) => \{ return \"V{i}:\{x}\"; }") ++ ["    _ => { return \"other\"; }", "}", "return \"?\";"]),
     func "int tag_of(Tags* p)" ["int* t = p as int*;", "return *t;"]]
    ((named ++ [128]).flatMap fun i => [s!"Tags t{i} = Tags::V{i}{value i};", out s!"show_tags(t{i})", out s!"\"\{tag_of(&t{i})}\""])
    (named.flatMap (fun i => ["V" ++ toString i ++ (if payload i == "(int)" then ":-70000" else if payload i == "(long)" then ":5000000001" else ""), toString i]) ++ ["other", "128"])

/-- 自分自身へのポインタを、ペイロードの構造体と、ペイロードそのものに持つenum -/
def treeCase : ExecCase :=
  plainCase "recursive_tree"
    ["struct Fork { Tree* l; Tree* r; }", "enum Tree { Leaf(long), Node(Fork), Nil, Link(Tree*) }",
     func "long total(Tree* t)" ["match (*t) {", "    Tree::Leaf(v) => { return v; }", "    Tree::Node(f) => { return total(f.l) * 10 + total(f.r); }", "    Tree::Nil => { return 1000; }",
       "    Tree::Link(p) => { return total(p) - 3; }", "}", "return -1;"]]
    ["Tree a = Tree::Leaf(5000000001);", "Tree b = Tree::Leaf((-7 as long));", "Tree n = Tree::Nil;", "Tree c = Tree::Node(Fork{l: &a, r: &b});", "Tree d = Tree::Link(&c);",
     "Tree e = Tree::Node(Fork{l: &d, r: &n});", "println(\"{total(&c)} {total(&d)} {total(&e)}\");"]
    [let c : Int := 5000000001 * 10 - 7; s!"{c} {c - 3} {(c - 3) * 10 + 1000}"]

/-- フィールドの型のenumと、ペイロードの構造体の、定義の順序を変えた検査 -/
def orderCase (name : String) (decls : List String) (field value : String) (read : String) (line : String) : ExecCase :=
  plainCase name decls [s!"Item it = Item\{shape: {value}, id: 3};", s!"Shape g = it.shape{field};", "match (g) {",
    s!"    Shape::Dot(p) => \{ println(\"dot {read} \{it.id}\"); }", "    Shape::Empty => { println(\"empty {it.id}\"); }", "}"] [line]

/-- 今の `cm` でコンパイルできない形の検査（型の定義の順序に制限があると書いた文書は無い） -/
def plainOdd : List ExecCase :=
  let point := "struct Point { long x; long y; }"
  let shape := "enum Shape { Empty, Dot(Point) }"
  let item := "struct Item { Shape shape; int id; }"
  let dot := "Shape::Dot(Point{x: 5000000001, y: -2})"
  [ orderCase "order_payload" [item, point, shape] "" dot "{p.x} {p.y}" "dot 5000000001 -2 3",
    orderCase "order_inner" ["struct Point { Core c; long y; }", shape, item, "struct Core { long x; long w; }"] ""
      "Shape::Dot(Point{c: Core{x: 5000000001, w: 6}, y: -2})" "{p.c.x} {p.c.w} {p.y}" "dot 5000000001 6 -2 3",
    orderCase "order_array" ["struct Item { Shape[2] shape; int id; }", point, shape] "[1]" s!"[Shape::Empty, {dot}]" "{p.x} {p.y}" "dot 5000000001 -2 3",
    { boxes.fieldCase with name := "special_boxes" } ]

/-- 定義の順序だけが違う、コンパイルできる対照の検査 -/
def orderControl : ExecCase :=
  orderCase "example_order" ["struct Point { long x; long y; }", "enum Shape { Empty, Dot(Point) }", "struct Item { Shape shape; int id; }"] ""
    "Shape::Dot(Point{x: 5000000001, y: -2})" "{p.x} {p.y}" "dot 5000000001 -2 3"

end CmVerify.Items.Cm.Mem09
