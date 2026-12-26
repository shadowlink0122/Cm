import CmVerify.Items.Cm.Life02.Uses

/-!
# CM-LIFE-02 のうち、型とループの表に入らない検査

- 反復の番号から決まる初期化子
- 一部のフィールドや要素にだけ値を書く本体
- 0回から1000回までの反復
- 文書の例と、いろいろな本体の形
-/

namespace CmVerify.Items.Cm.Life02

open CmVerify.Gen
open CmVerify.Gen.Zero
open CmVerify.Spec.Zero (Value)
open CmVerify.Spec.Iteration (Step loop)

/-- 反復の番号から決まる初期化子の1つ -/
structure From where
  name : String
  /-- 型の一覧の名前 -/
  tag : String
  /-- 関数の前に置く宣言 -/
  decls : List String := []
  /-- ループの前の文 -/
  setup : List String := []
  /-- 初期化子の式（`i` が反復の番号） -/
  init : String
  /-- 変数 `v` に値を書く文 -/
  change : List String
  first : Nat → Value
  next : Nat → Value → Value

def number (f : Nat → Int) (i : Nat) : Value := .num (f i)

/-- 整数の値を変える -/
def Value.plus (n : Int) : Value → Value
  | .num m => .num (m + n)
  | v => v

/-- 文字列の後ろへ足す -/
def Value.append (t : String) : Value → Value
  | .text s => .text (s ++ t)
  | v => v

/-- 並びの後ろへ足す -/
def Value.pushed (x : Value) : Value → Value
  | .seq xs => .seq (xs ++ [x])
  | v => v

def real (n : Int) (d : Nat) : Value := .bits (CmVerify.Spec.Float.ofRat CmVerify.Spec.Float.binary64 n d false)

def fromTable : List From := [
  { name := "int", tag := "int", init := "i * 7 - 3", change := ["v = v + 1000;"], first := number fun i => i * 7 - 3, next := fun _ => Value.plus 1000 },
  { name := "long", tag := "long", init := "(i as long) * 5000000001", change := ["v = v + 9;"], first := number fun i => i * 5000000001, next := fun _ => Value.plus 9 },
  { name := "double", tag := "double", init := "(i as double) * 0.5 - 0.25", change := ["v = 8.0;"], first := fun i => real (2 * i - 1) 4, next := fun _ _ => real 8 1 },
  { name := "bool", tag := "bool", init := "i == 1", change := ["v = !v;"], first := fun i => .bool (i == 1)
    next := fun _ v => match v with | .bool b => .bool (!b) | w => w },
  { name := "string", tag := "string", init := "\"n{i}\"", change := ["v = v + \"-more\";"], first := fun i => .text s!"n{i}", next := fun _ => Value.append "-more" },
  { name := "point", tag := "point", init := "Point { x: i, y: i * 10 }", change := ["v.x = 99;"], first := fun i => .struct [.num i, .num (i * 10)]
    next := fun i _ => .struct [.num 99, .num (i * 10)] },
  { name := "big", tag := "big", init := "Big { a: 1, s: \"s{i}\", c: 5 }", change := ["v.s = v.s + \"x\";", "v.c = 6;"]
    first := fun i => .struct [.num 1, .text s!"s{i}", .num 5], next := fun i _ => .struct [.num 1, .text s!"s{i}x", .num 6] },
  { name := "trio", tag := "trio", init := "[i, i + 1, i + 2]", change := ["v[1] = 99;"], first := fun i => .seq [.num i, .num (i + 1), .num (i + 2)]
    next := fun i _ => .seq [.num i, .num 99, .num (i + 2)] },
  { name := "words", tag := "words", init := "[\"a{i}\", \"b\"]", change := ["v[0] = \"z\";"], first := fun i => .seq [.text s!"a{i}", .text "b"]
    next := fun _ _ => .seq [.text "z", .text "b"] },
  { name := "ints", tag := "ints", init := "[i, i * 2]", change := ["v.push(99);"], first := fun i => .seq [.num i, .num (i * 2)], next := fun _ => Value.pushed (.num 99) },
  { name := "ints_empty", tag := "ints", init := "[]", change := ["v.push(i);", "v.push(i);"], first := fun _ => .seq []
    next := fun i v => Value.pushed (.num i) (Value.pushed (.num i) v) },
  { name := "strings", tag := "strings", init := "[\"p{i}\"]", change := ["v.push(\"q\");"], first := fun i => .seq [.text s!"p{i}"], next := fun _ => Value.pushed (.text "q") },
  { name := "color", tag := "color", init := "i == 2 ? Color::Green : Color::Blue", change := ["v = Color::Red;"]
    first := fun i => .variant (if i == 2 then 1 else 2) none, next := fun _ _ => .variant 0 none },
  { name := "shape", tag := "shape", init := "Shape::Circle(i * 3)", change := ["v = Shape::Named(\"w\");"], first := fun i => .variant 0 (some (.num (i * 3)))
    next := fun _ _ => .variant 1 (some (.text "w")) },
  { name := "num", tag := "num", init := "i as Num", change := ["v = \"w\" as Num;"], first := fun i => .variant 0 (some (.num i)), next := fun _ _ => .variant 1 (some (.text "w")) },
  { name := "pointer", tag := "pointer", setup := ["int[3] cells = [5, 6, 7];"], init := "&cells[i]", change := ["*v = 50;"], first := fun i => .target (5 + i), next := fun _ _ => .target 50 },
  -- 初期化子の式の種類
  { name := "call", tag := "int", decls := [fn "int square_of(int n)" ["return n * n;"]], init := "square_of(i + 2)", change := ["v = 0;"], first := number fun i => (i + 2) * (i + 2)
    next := fun _ _ => .num 0 },
  { name := "choice", tag := "int", init := "i == 1 ? 10 : 20", change := ["v = v + 1;"], first := number fun i => if i == 1 then 10 else 20, next := fun _ => Value.plus 1 },
  { name := "match", tag := "int", init := "match (i) { 0 => 5, 1 => 6, _ => 7 }", change := ["v = v * 2;"], first := number fun i => i + 5, next := fun i _ => .num ((i + 5) * 2) },
  { name := "element", tag := "int", setup := ["int[3] table = [4, 5, 6];"], init := "table[i]", change := ["table[i] = 0;", "v = v + 1;"], first := number fun i => i + 4, next := fun _ => Value.plus 1 },
  { name := "outer", tag := "int", setup := ["int total = 1;"], init := "total", change := ["total = total * 3;", "v = v + total;"], first := number fun i => 3 ^ i
    next := fun i _ => .num (3 ^ i + 3 ^ (i + 1)) },
  { name := "method", tag := "string", setup := ["string all = \"abcdef\";"], init := "all.substring(i, i + 2)", change := ["v = \"\";"]
    first := fun i => .text (["ab", "bc", "cd"].getD i ""), next := fun _ _ => .text "" } ]

/-- 反復の番号から決まる初期化子を持つ宣言 -/
def fromCases : List ExecCase := fromTable.map fun f =>
  let k := kind f.tag
  looped s!"from_{f.name}" (k.helpers ++ f.decls) (f.setup ++ three ([s!"{k.type} v = {f.init};", note k] ++ f.change ++ [note k]))
    (shown plainLoop [.declare f.first, .read, .write f.next, .read])

/-- 本体の中で、一部のフィールドや要素にだけ値を書く -/
def partialCases : List ExecCase :=
  let bag := ["struct Bag { int id; int[] items; }"]
  let point := (kind "point").helpers
  let words := (kind "words").helpers
  let four := fun (v : String) => "r = r + \"{" ++ v ++ "[0]}{" ++ v ++ "[1]}{" ++ v ++ "[2]}{" ++ v ++ "[3]} \";"
  let loop4 := forLoop "int i = 0; i < 4; i++"
  [ ("elements", [], fun (init : Bool) => loop4 ["int[4] v" ++ (if init then " = [0, 0, 0, 0];" else ";"), "v[i] = i + 1;", four "v"], "1000 0200 0030 0004 "),
    ("fields", point, fun init => loop4 ["Point v" ++ (if init then " = Point { x: 0, y: 0 };" else ";"), "if (i % 2 == 0) {", "    v.x = i + 1;", "} else {", "    v.y = i + 1;", "}",
      "r = r + point_text(v) + \" \";"], "(1 0) (0 2) (3 0) (0 4) "),
    ("text", words, fun init => loop4 ["string[2] v" ++ (if init then " = [\"\", \"\"];" else ";"), "v[i % 2] = \"s{i}\";", "r = r + text_words(v) + \" \";"],
      "<2:s0 0:> <0: 2:s1> <2:s2 0:> <0: 2:s3> "),
    ("items", bag, fun init => loop4 ["Bag v" ++ (if init then " = Bag { id: 0, items: [] };" else ";"), "v.id = v.id + i;", "for (int j = 0; j < i; j++) {", "    v.items.push(j);", "}",
      "r = r + \"{v.id}:{v.items.len()} \";"], "0:0 1:1 2:2 3:3 ") ].flatMap fun (name, decls, body, expect) =>
    [looped s!"partial_bare_{name}" decls (body false) expect "書いた場所の他は、ゼロ値", looped s!"partial_given_{name}" decls (body true) expect "書いた場所の他は、初期化子の値"]

/-- 反復の回数の検査: 宣言の直後の値と、書いた後の値を、回数だけ足し合わせる -/
def countCases : List ExecCase :=
  let counts := [0, 1, 2, 7, 50, 1000]
  let make := fun (name : String) (decls : List String) (declare first change last : String) (value : Nat → Nat) =>
    ({ name := s!"count_{name}", decls := [dirty] ++ decls ++ [fn s!"long count_{name}(int n)" ["long firsts = 0;", "long lasts = 0;", "for (int i = 0; i < n; i++) {",
          s!"    {declare}", s!"    firsts = firsts + {first};", s!"    {change}", s!"    lasts = lasts + {last};", "}", "return firsts * 1000000 + lasts;"]]
       body := ["dirty(5);"] ++ counts.map fun n => s!"println(count_{name}({n}));"
       expect := counts.map fun n => .exact (toString (((List.range n).map value).foldl (· + ·) 0)) s!"{n}回の反復（最初の値の合計は0）" } : ExecCase)
  [ make "int" [] "int v;" "v" "v = v + i % 7 + 1;" "v" fun i => i % 7 + 1,
    make "long" [] "long v;" "v" "v = v + 3;" "v" fun _ => 3,
    make "bool" [] "bool v;" "(v ? 1 : 0)" "v = i % 3 == 0;" "(v ? 1 : 0)" fun i => if i % 3 == 0 then 1 else 0,
    make "double" [] "double v;" "(v as long)" "v = v + 2.0;" "(v as long)" fun _ => 2,
    make "string" [] "string v;" "v.len()" "v = v + \"ab\";" "v.len()" fun _ => 2,
    make "slice" [] "int[] v;" "v.len()" "v.push(i);" "v.len()" fun _ => 1,
    make "point" [pointDecl] "Point v;" "(v.x + v.y)" "v.x = v.x + 1;" "(v.x + v.y)" fun _ => 1,
    make "trio" [] "int[3] v;" "(v[0] + v[1] + v[2])" "v[i % 3] = v[i % 3] + 1;" "(v[0] + v[1] + v[2])" fun _ => 1,
    make "point_given" [pointDecl] "Point v = Point { x: 0, y: 0 };" "(v.x + v.y)" "v.x = v.x + 1;" "(v.x + v.y)" fun _ => 1,
    make "trio_given" [] "int[3] v = [0, 0, 0];" "(v[0] + v[1] + v[2])" "v[i % 3] = v[i % 3] + 1;" "(v[0] + v[1] + v[2])" fun _ => 1 ]

/-- スライスのフィールドを省いた構造体リテラルを、反復ごとに評価する -/
def literalCases : List ExecCase :=
  let group := ["struct Group { string name; int[] members; }"]
  let show3 := ["for (int j = 0; j < groups.len(); j++) {", "    Group g = groups[j];", "    r = r + \"{g.name}:{g.members.len()} \";", "}"]
  [ looped "literal_omitted_variable" group (["Group[] groups;"] ++ three ["Group g = Group { name: \"g{i}\" };", "g.members.push(i);", "groups.push(g);"] ++ show3) "g0:1 g1:1 g2:1 " "要素ごとの長さ",
    looped "literal_omitted_direct" group (["Group[] groups;"] ++ three ["groups.push(Group { name: \"g{i}\" });"] ++ ["groups[0].members.push(7);"] ++ show3) "g0:1 g1:0 g2:0 " "要素ごとの長さ",
    looped "literal_written_variable" group (["Group[] groups;"] ++ three ["Group g = Group { name: \"g{i}\", members: [] };", "g.members.push(i);", "groups.push(g);"] ++ show3) "g0:1 g1:1 g2:1 " "要素ごとの長さ",
    looped "literal_written_direct" group (["Group[] groups;"] ++ three ["groups.push(Group { name: \"g{i}\", members: [] });"] ++ ["groups[0].members.push(7);"] ++ show3) "g0:1 g1:0 g2:0 " "要素ごとの長さ",
    looped "literal_enum" (kind "shape").helpers (["Shape[] shapes;"] ++ three ["shapes.push(Shape::Circle(i * 5));"] ++ ["for (int j = 0; j < shapes.len(); j++) {", "    Shape got = shapes[j];", "    r = r + text_shape(got) + \" \";", "}"])
      "v0 0 v0 5 v0 10 " "要素ごとの値",
    looped "literal_array" [] (["int[2][] rows;"] ++ three ["rows.push([i, i * 10]);"] ++ ["for (int j = 0; j < rows.len(); j++) {", "    int[2] got = rows[j];", "    r = r + \"{got[0]},{got[1]} \";", "}"])
      "0,0 1,10 2,20 " "要素ごとの値",
    looped "literal_struct" (kind "point").helpers (["Point[] points;"] ++ three ["points.push(Point { x: i, y: -i });"] ++ ["for (int j = 0; j < points.len(); j++) {", "    Point got = points[j];", "    r = r + point_text(got) + \" \";", "}"])
      "(0 0) (1 -1) (2 -2) " "要素ごとの値" ]

/-- いろいろな本体の形 -/
def shapeCases : List ExecCase := [
  -- 反復ごとに作った行を集める（行の長さは、反復ごとに違う）
  looped "rows_triangle" [] (["int[][] rows;"] ++ three (["int[] row = [];", "for (int j = 0; j <= i; j++) {", "    row.push(i * 10 + j);", "}", "rows.push(row);"]) ++
    ["for (int j = 0; j < rows.len(); j++) {", "    int[] got = rows[j];", "    r = r + \"{got.len()}:{got[got.len() - 1]} \";", "}"]) "1:0 2:11 3:22 " "行の長さと、最後の要素",
  looped "rows_bare" [] (["int[][] rows;"] ++ three (["int[] row;", "for (int j = 0; j <= i; j++) {", "    row.push(i * 10 + j);", "}", "rows.push(row);"]) ++
    ["for (int j = 0; j < rows.len(); j++) {", "    int[] got = rows[j];", "    r = r + \"{got.len()}:{got[got.len() - 1]} \";", "}"]) "1:0 2:11 3:22 " "行の長さと、最後の要素",
  looped "rows_independent" [] (["int[][] rows;"] ++ three ["int[] row = [i];", "rows.push(row);", "row.push(9);"] ++ ["rows[1].push(5);", "rows[1].push(6);", "for (int j = 0; j < rows.len(); j++) {",
    "    int[] got = rows[j];", "    r = r + \"{got.len()}:{got[0]} \";", "}"]) "1:0 3:1 1:2 " "1つの行にだけ要素を足した後の、行の長さと、最初の要素",
  -- 前の文で `continue` した反復では、宣言を実行しない
  looped "after_continue" [] (forLoop "int i = 0; i < 5; i++" ["if (i == 1 || i == 3) {", "    continue;", "}", "int v;", "string s;", "v = v + i;", "s = s + \"x\";", "r = r + \"{v}{s} \";"]) "0x 2x 4x "
    "通った反復の値",
  -- 途中で `break` した後に、もう一度同じループを始める
  looped "after_break" [] (forLoop "int k = 0; k < 2; k++" (forLoop "int i = 0; i < 5; i++" ["int v;", "string s;", "v = v + i + 1;", "s = s + \"y\";", "if (i == 2) {", "    break;", "}", "r = r + \"{v}{s} \";"]))
    "1y 2y 1y 2y " "2回のループの値",
  -- 1つ目の変数へ書いても、2つ目の変数の最初の値は変わらない
  looped "neighbors" [] (three ["tiny a;", "long b;", "tiny c;", "bool d;", "r = r + \"{a}{b}{c}{d} \";", "a = -1;", "b = -1;", "c = -1;", "d = true;"]) "000false 000false 000false ",
  -- 初期化子が、同じ本体の前の変数を使う
  looped "chain" [] (three ["int v = i + 1;", "int w = v * 2;", "v = 50;", "int x = v + w;", "w = 0;", "r = r + \"{v} {w} {x} \";"]) "50 0 52 50 0 54 50 0 56 " "反復ごとの3つの変数の値",
  -- 前の反復の値を、外の変数を通して受け渡す
  looped "handed_over" [] (["int last = -1;"] ++ three ["int v = last;", "last = i * 10;", "r = r + \"{v} \";"]) "-1 0 10 ",
  -- 本体の中の `if`、`else`、ブロックで、同じ名前の変数を宣言する
  looped "same_name" [] (three ["if (i % 2 == 0) {", "    int v;", "    r = r + \"a{v} \";", "    v = 7;", "} else {", "    long v;", "    r = r + \"b{v} \";", "    v = -7;", "}", "{", "    string v;",
    "    r = r + \"c{v.len()} \";", "    v = \"seven\";", "}"]) "a0 c0 b0 c0 a0 c0 ",
  -- `match` の腕の中の宣言
  looped "match_arm" [] (three ["match (i) {", "    1 => {", "        int v;", "        r = r + \"one{v} \";", "        v = 4;", "    }", "    _ => {", "        int v;", "        r = r + \"other{v} \";", "        v = 5;",
    "    }", "}"]) "other0 one0 other0 ",
  -- `must` と `defer` の本体の中の宣言（`defer` は、反復の終わりに実行される）
  { name := "must_body", body := three ["must {", "    int v;", "    print(\"{v} \");", "    v = 8;", "}"] ++ ["println(\"end\");"], expect := [.exact "0 0 0 end"] },
  { name := "defer_body", body := three ["defer {", "    int v;", "    print(\"{v} \");", "    v = 8;", "}"] ++ ["println(\"end\");"], imports := ["std::io::print"], expect := [.exact "0 0 0 end"] },
  -- 毎回、変数の持ち主を関数へ移す（ownership.md の「ループ内moveの制限」の、正当な形）
  { name := "moved_text", decls := [fn "void take_text(string s)" ["println(\"[{s}]\");"]], body := three ["string msg = \"m{i}\";", "take_text(move msg);"], expect := ["[m0]", "[m1]", "[m2]"].map fun t => .exact t },
  { name := "moved_slice", decls := [fn "void take_items(int[] xs)" ["println(\"{xs.len()} {xs[0]}\");"]], body := three ["int[] xs = [i + 1];", "xs.push(5);", "take_items(move xs);"]
    expect := ["2 1", "2 2", "2 3"].map fun t => .exact t },
  -- 再帰する関数のループ（内側の呼び出しの後も、外側の変数の値は変わらない）
  { name := "recursive", decls := [fn "string walk(int depth)" ["string r = \"\";", "for (int i = 0; i < 2; i++) {", "    int v;", "    int[] xs;", "    v = v + depth * 10 + i;", "    xs.push(v);", "    if (depth > 0) {",
      "        r = r + walk(depth - 1);", "    }", "    r = r + \"{v}:{xs.len()} \";", "}", "return r;"]], body := ["println(walk(1));"], expect := [.exact "0:1 1:1 10:1 0:1 1:1 11:1 " "外側と内側の値"] },
  -- 大きい構造体と固定長配列（初期化子を、反復ごとに実行する）
  looped "wide_given" ["struct Wide { int[40] cells; string label; long tail; }", fn "Wide make_wide(int n)" ["Wide w;", "for (int i = 0; i < 40; i++) {", "    w.cells[i] = n * 100 + i;", "}", "w.label = \"w{n}\";", "w.tail = n;", "return w;"]]
    (three ["Wide w = make_wide(i);", "r = r + \"{w.cells[0]} {w.cells[39]} {w.label} {w.tail} \";", "w.cells[39] = -1;", "w.label = \"\";", "w.tail = -1;"]) "0 39 w0 0 100 139 w1 1 200 239 w2 2 ",
  looped "wide_bare" ["struct Wide { int[40] cells; string label; long tail; }"] (three ["Wide w;", "r = r + \"{w.cells[0]} {w.cells[39]} [{w.label}] {w.tail} \";", "w.cells[39] = -1;", "w.label = \"zz\";", "w.tail = -1;"])
    "0 0 [] 0 0 0 [] 0 0 0 [] 0 ",
  looped "large_bare" [] (three ["long[200] a;", "long sum = 0;", "for (int j = 0; j < 200; j++) {", "    sum = sum + a[j];", "}", "r = r + \"{sum} \";", "a[7] = 5;", "a[199] = 6;"]) "0 0 0 " ]

end CmVerify.Items.Cm.Life02
