import CmVerify.Items.Cm.Flow07.Shape

/-!
# CM-FLOW-07 のうち、値を求める式の中の穴

- `args_*`: 実引数
- `recv_*`: メソッドの呼び出しのレシーバ
- `read_*`: 添字と、フィールドの読み出し
- `part_*`: 部分スライスと、部分文字列
- `make_*`: 値を作る式（リテラル、演算、変換、補間）
- `with_*`: 組み込みのメソッドのレシーバと実引数
- `stmt_*`: 文の条件と、対象の式
-/

namespace CmVerify.Items.Cm.Flow07

/-! ## 道具の関数と型 -/

def sum3 : String := "int sum3(int a, int b, int c) {\n    return a * 100 + b * 10 + c;\n}"
def pointDecl : String := "struct Point { int x; int y; }"
def pointImpl : String := "impl Point {\n    int sum() {\n        return self.x + self.y;\n    }\n    int mix(int a, int b) {\n        return self.x * 100 + a * 10 + b;\n    }\n    void bump(int d) {\n        self.y = self.y + d;\n    }\n    Point plus(int d) {\n        return Point { x: self.x * 10 + d, y: self.y };\n    }\n    static int join(int a, int b) {\n        return a * 10 + b;\n    }\n}"
/-- `x` が `n` で、`y` が `n` の2倍の構造体を返す関数 -/
def pointOf : String := "Point point_of(int n) {\n    return Point { x: n, y: n * 2 };\n}"
/-- `i` 番目の要素へのポインタを返す関数 -/
def pointAt : String := "Point* point_at(Point* p, int i) {\n    return p + i;\n}"
def cellAt : String := "int* cell_at(int* p, int i) {\n    return p + i;\n}"
/-- `n * 10` から始まる4個の要素のスライスを返す関数 -/
def rowOf : String := "int[] row_of(int n) {\n    int[] r = [];\n    for (int i = 0; i < 4; i++) {\n        r.push(n * 10 + i);\n    }\n    return r;\n}"
/-- `n * 10` から始まる3個の要素の固定長配列を返す関数 -/
def trioOf : String := "int[3] trio_of(int n) {\n    int[3] r = [n * 10, n * 10 + 1, n * 10 + 2];\n    return r;\n}"
/-- `n` を含む文字列を返す関数 -/
def wordOf : String := "string word_of(int n) {\n    return \"word{n}\";\n}"
/-- スライスの要素の和を返す関数 -/
def sumAll : String := "int sum_all(int[] xs) {\n    int s = 0;\n    for (int x in xs) {\n        s += x;\n    }\n    return s;\n}"
def someOf : String := "Option<int> some_of(int n) {\n    return Option::Some(n);\n}"
def okOf : String := "Result<int, string> ok_of(int n) {\n    return Result::Ok(n);\n}"
def numberOf : List String := ["typedef Number = int | string;", "Number number_of(int n) {\n    return n as Number;\n}"]
def points : List String := [pointDecl, pointImpl, pointOf, pointAt]
def mixer : List String := ["interface Mixer { int mix2(int m, int n); }", "struct Seven { int v; }", "impl Seven for Mixer {\n    int mix2(int m, int n) {\n        return self.v * 100 + m * 10 + n;\n    }\n}"]
def triple : String := "struct Triple { int id; int[3] v; }"
def figure : List String := ["enum Figure { Circle(int), Line(Ends), Dot }", "struct Ends { int from_x; int to_x; }", "int figure_code(Figure f) {\n    match (f) {\n        Figure::Circle(r) => { return r; }\n        Figure::Line(e) => { return e.from_x * 10 + e.to_x; }\n        Figure::Dot => { return -1; }\n    }\n}"]

def fives : List Int := [10, 20, 30, 40, 50]
def ys : List Int := [10, 20, 30]
def five : String := "int[5] a = [10, 20, 30, 40, 50];"
def fiveSlice : String := "int[] xs = [10, 20, 30, 40, 50];"
def threePoints : String := "Point[3] ps = [Point { x: 1, y: 10 }, Point { x: 2, y: 20 }, Point { x: 3, y: 30 }];"
def slicePoints : String := "Point[] qs = [Point { x: 1, y: 10 }, Point { x: 2, y: 20 }, Point { x: 3, y: 30 }];"
def matrix : String := "int[3][2] m = [[1, 2, 3], [4, 5, 6]];"
def twoRows : String := "int[][] rows = [[1, 2, 3], [4, 5, 6]];"
def cells6 : List Int := [1, 2, 3, 4, 5, 6]

/-- `i` 番目の要素（範囲の中だけで使う） -/
def nth (xs : List Int) (i : Int) : Int := xs.getD i.toNat 0
/-- `row_of(n)` の要素 -/
def rowCells (n : Int) : List Int := (List.range 4).map fun (i : Nat) => n * 10 + i
/-- `trio_of(n)` の要素 -/
def trioCells (n : Int) : List Int := (rowCells n).take 3

/-- 1つの `int` を求める文の形 -/
def value (name : String) (holes : List Int) (expr : String) (result : Vals → Int) (decls setup : List String := []) : Shape :=
  { name, holes, decls, setup, body := [s!"int r = {expr};"], shown := fun v => [("r", toString (result v))] }

/-- 1つの `bool` を求める文の形 -/
def truth (name : String) (holes : List Int) (expr : String) (result : Vals → Bool) (decls setup : List String := []) : Shape :=
  { name, holes, decls, setup, body := [s!"bool r = {expr};"], shown := fun v => [("r", toString (result v))] }

/-- 1つの `string` を求める文の形 -/
def text (name : String) (holes : List Int) (expr : String) (result : Vals → String) (decls setup : List String := []) : Shape :=
  { name, holes, decls, setup, body := [s!"string r = {expr};"], shown := fun v => [("r", result v)] }

/-- 変数 `r` の要素を出力する式と、その値 -/
def elements (r : String) (xs : List Int) : List (String × String) := xs.zipIdx.map fun (x, i) => (s!"{r}[{i}]", toString x)
/-- スライスの長さと、全ての要素 -/
def whole (r : String) (xs : List Int) : List (String × String) := (s!"{r}.len()", toString xs.length) :: elements r xs

/-! ## 実引数 -/

def argShapes : List Shape := [
  value "args_one" [4] "twice(@0)" (fun v => v 0 * 2) ["int twice(int a) {\n    return a * 2;\n}"],
  value "args_function" [1, 2, 3] "sum3(@0, @1, @2)" (fun v => v 0 * 100 + v 1 * 10 + v 2) [sum3],
  value "args_nested" [1, 2, 3] "sum3(@0, sum3(0, @1, @2), 4)" (fun v => v 0 * 100 + (v 1 * 10 + v 2) * 10 + 4) [sum3],
  value "args_computed" [1, 2, 3] "sum3(@0 + @1, 5, -(@2))" (fun v => (v 0 + v 1) * 100 + 50 - v 2) [sum3],
  value "args_six" [1, 2, 3, 4, 5, 6] "six(@0, @1, @2, @3, @4, @5)" (fun v => (((((v 0 * 10 + v 1) * 10 + v 2) * 10) + v 3) * 10 + v 4) * 10 + v 5)
    ["int six(int a, int b, int c, int d, int e, int f) {\n    return ((((a * 10 + b) * 10 + c) * 10 + d) * 10 + e) * 10 + f;\n}"],
  value "args_method" [4, 5] "p.mix(@0, @1)" (fun v => 100 + v 0 * 10 + v 1) points ["Point p = Point { x: 1, y: 2 };"],
  value "args_static" [4, 5] "Point::join(@0, @1)" (fun v => v 0 * 10 + v 1) points,
  { name := "args_constructor", holes := [4, 5], decls := ["struct Built { int m; int n; }", "impl Built {\n    self(int m, int n) {\n        self.m = m;\n        self.n = n;\n    }\n}"]
    body := ["Built b(@0, @1);"], shown := fun v => [("b.m", toString (v 0)), ("b.n", toString (v 1))] },
  value "args_pointer" [1, 2, 3] "f(@0, @1, @2)" (fun v => v 0 * 100 + v 1 * 10 + v 2) [sum3] ["int*(int, int, int) f = sum3;"],
  value "args_lambda" [4, 5] "f(@0, @1)" (fun v => v 0 * 10 + v 1) [] ["int*(int, int) f = (int m, int n) => { return m * 10 + n; };"],
  value "args_field_function" [4, 5] "h.f(@0, @1)" (fun v => v 0 * 10 + v 1) ["struct Holder { int*(int, int) f; }", "int join_two(int m, int n) {\n    return m * 10 + n;\n}"] ["Holder h = Holder { f: join_two };"],
  value "args_generic" [4, 5] "second_of(@0, @1)" (fun v => v 1) ["<T> T second_of(T m, T n) {\n    return n;\n}"],
  value "args_interface" [4, 5] "m.mix2(@0, @1)" (fun v => 700 + v 0 * 10 + v 1) mixer ["Seven s = Seven { v: 7 };", "Mixer m = s as Mixer;"],
  value "args_struct" [4, 5] "sum_of(Point { x: @0, y: @1 })" (fun v => v 0 + v 1) (points ++ ["int sum_of(Point p) {\n    return p.x + p.y;\n}"]),
  value "args_array" [4, 5, 6] "total_of([@0, @1, @2])" (fun v => v 0 + v 1 + v 2) ["int total_of(int[3] v) {\n    return v[0] + v[1] + v[2];\n}"],
  value "args_default" [4] "scaled(@0)" (fun v => v 0 * 10) ["int scaled(int m, int k = 10) {\n    return m * k;\n}"],
  value "args_slice" [4, 5] "sum_all([@0, @1])" (fun v => v 0 + v 1) [sumAll],
  -- 固定長配列からスライスへの変換を挟む実引数
  value "args_converted" [4] "sum_all(trio_of(@0))" (fun v => (trioCells (v 0)).sum) [sumAll, trioOf],
  value "args_extern" [97] "toupper(@0)" (fun v => v 0 - 32) ["extern \"C\" {\n    int toupper(int c);\n}"],
  -- 結果と実引数を使わない呼び出し
  { name := "args_unused", holes := [4, 5], decls := ["void ignore_two(int m, int n) {\n}"], body := ["ignore_two(@0, @1);"] },
  { name := "args_widened", holes := [-4, 5], decls := ["long join_wide(long m, long n) {\n    return m * 10000000000 + n;\n}"], body := ["long r = join_wide(@0, @1);"]
    shown := fun v => [("r", toString (v 0 * 10000000000 + v 1))] },
  { name := "args_println", holes := [4], body := ["println(@0);"], prints := fun v => [toString (v 0)] } ]

/-! ## レシーバ -/

def recvShapes : List Shape :=
  let bumped := fun (v : Vals) (r : String) => (ys.modify (v 0).toNat (· + v 1)).zipIdx.map fun (y, i) => (s!"{r}[{i}].y", toString y)
  [ value "recv_call" [4] "point_of(@0).sum()" (fun v => v 0 * 3) points,
    value "recv_call_args" [4, 5, 6] "point_of(@0).mix(@1, @2)" (fun v => v 0 * 100 + v 1 * 10 + v 2) points,
    value "recv_chain" [4, 5, 6] "point_of(@0).plus(@1).plus(@2).sum()" (fun v => (v 0 * 10 + v 1) * 10 + v 2 + v 0 * 2) points,
    value "recv_element" [2, 5, 6] "ps[@0].mix(@1, @2)" (fun v => (v 0 + 1) * 100 + v 1 * 10 + v 2) points [threePoints],
    value "recv_pointer" [2] "point_at(&ps[0], @0)->sum()" (fun v => (v 0 + 1) * 11) points [threePoints],
    { name := "recv_element_update", holes := [1, 7], decls := points, setup := [threePoints], body := ["ps[@0].bump(@1);"], shown := (bumped · "ps") },
    { name := "recv_slice_update", holes := [1, 7], decls := points, setup := [slicePoints], body := ["qs[@0].bump(@1);"], shown := (bumped · "qs") },
    { name := "recv_field_update", holes := [1, 7], decls := points ++ ["struct Crate { int id; Point[3] ps; }"], setup := [threePoints, "Crate c = Crate { id: 1, ps: ps };"]
      body := ["c.ps[@0].bump(@1);"], shown := (bumped · "c.ps") },
    { name := "recv_pointer_update", holes := [1, 7], decls := points, setup := [threePoints], body := ["point_at(&ps[0], @0)->bump(@1);"], shown := (bumped · "ps") },
    value "recv_interface" [1, 4, 5] "ms[@0].mix2(@1, @2)" (fun v => (v 0 + 7) * 100 + v 1 * 10 + v 2) mixer
      ["Seven s7 = Seven { v: 7 };", "Seven s8 = Seven { v: 8 };", "Mixer[2] ms = [s7 as Mixer, s8 as Mixer];"],
    value "recv_primitive" [4] "(@0).twofold()" (fun v => v 0 * 2) ["interface Doubler { int twofold(); }", "impl int for Doubler {\n    int twofold() {\n        return self * 2;\n    }\n}"],
    value "recv_option_unwrap" [1] "os[@0].unwrap_or(-1)" (fun v => nth [7, 8, 9] (v 0)) [] ["Option<int>[3] os = [Option::Some(7), Option::Some(8), Option::Some(9)];"],
    truth "recv_option_is" [1] "os[@0].is_some()" (fun v => v 0 = 1) [] ["Option<int>[3] os = [Option::None, Option::Some(8), Option::None];"] ]

/-! ## 読み出し -/

def readShapes : List Shape := [
  value "read_array" [2] "a[@0]" (fun v => nth fives (v 0)) [] [five],
  value "read_slice" [2] "xs[@0]" (fun v => nth fives (v 0)) [] [fiveSlice],
  value "read_pointer" [2] "p[@0]" (fun v => nth fives (v 0)) [] [five, "int* p = &a[0];"],
  value "read_deref" [2] "*(p + @0)" (fun v => nth fives (v 0)) [] [five, "int* p = &a[0];"],
  value "read_deref_call" [2] "*cell_at(&a[0], @0)" (fun v => nth fives (v 0)) [cellAt] [five],
  value "read_matrix" [1, 2] "m[@0][@1]" (fun v => nth cells6 (v 0 * 3 + v 1)) [] [matrix],
  value "read_rows" [1, 2] "rows[@0][@1]" (fun v => nth cells6 (v 0 * 3 + v 1)) [] [twoRows],
  value "read_array_slice" [1, 2] "rows[@0][@1]" (fun v => nth cells6 (v 0 * 3 + v 1)) [] ["int[3][] rows = [[1, 2, 3], [4, 5, 6]];"],
  value "read_field" [2] "ps[@0].y" (fun v => nth ys (v 0)) points [threePoints],
  value "read_field_array" [1, 2] "cs[@0].v[@1]" (fun v => nth cells6 (v 0 * 3 + v 1)) [triple] ["Triple[2] cs = [Triple { id: 7, v: [1, 2, 3] }, Triple { id: 8, v: [4, 5, 6] }];"],
  value "read_arrow" [2] "point_at(&ps[0], @0)->y" (fun v => nth ys (v 0)) points [threePoints],
  value "read_field_of_call" [4] "point_of(@0).y" (fun v => v 0 * 2) points,
  value "read_row_of_call" [4, 2] "row_of(@0)[@1]" (fun v => v 0 * 10 + v 1) [rowOf],
  value "read_trio_of_call" [4, 2] "trio_of(@0)[@1]" (fun v => v 0 * 10 + v 1) [trioOf],
  value "read_pointer_of_call" [1, 2] "cell_at(&a[0], @0)[@1]" (fun v => nth fives (v 0 + v 1)) [cellAt] [five],
  { name := "read_address", holes := [2], setup := [five], body := ["int* q = &a[@0];", "int r = *q;"], shown := fun v => [("r", toString (nth fives (v 0)))] },
  value "read_index_of_index" [3] "a[b[@0]]" (fun v => nth fives (nth [3, 2, 1, 4] (v 0))) [] [five, "int[4] b = [3, 2, 1, 4];"],
  value "read_two" [1, 3] "a[@0] + a[@1]" (fun v => nth fives (v 0) + nth fives (v 1)) [] [five],
  value "read_string" [2] "(s[@0]) as int" (fun v => 97 + v 0) [] ["string s = \"abcde\";"],
  value "read_string_of_call" [4, 1] "(word_of(@0)[@1]) as int" (fun v => nth [119, 111, 114, 100, 48 + v 0] (v 1)) [wordOf],
  value "read_global" [2] "g_five[@0]" (fun v => nth fives (v 0)) ["int[5] g_five = [10, 20, 30, 40, 50];"],
  -- 値を使わない式の文
  { name := "read_unused", holes := [2], setup := [five], body := ["a[@0];"] },
  { name := "read_unused_field", holes := [4], decls := points, body := ["point_of(@0).x;"] },
  value "read_get_array" [2] "a.get(@0).unwrap_or(-1)" (fun v => nth fives (v 0)) [] [five],
  value "read_get_slice" [2] "xs.get(@0).unwrap_or(-1)" (fun v => nth fives (v 0)) [] [fiveSlice] ]

/-- レシーバの式を評価しないと、異常終了する形 -/
def getAlone : List Shape := [value "read_get_of_call" [4, 2] "row_of(@0).get(@1).unwrap_or(-1)" (fun v => v 0 * 10 + v 1) [rowOf]]

/-! ## 部分スライス -/

def partShapes : List Shape :=
  let part := fun (xs : List Int) (lo hi : Int) => (xs.drop lo.toNat).take (hi - lo).toNat
  let letters := fun (s : String) (lo hi : Int) => String.ofList ((s.toList.drop lo.toNat).take (hi - lo).toNat)
  [ { name := "part_array", holes := [1, 4], setup := [five], body := ["int[] t = a[@0:@1];"], shown := fun v => whole "t" (part fives (v 0) (v 1)) },
    { name := "part_slice", holes := [1, 4], setup := [fiveSlice], body := ["int[] t = xs[@0:@1];"], shown := fun v => whole "t" (part fives (v 0) (v 1)) },
    { name := "part_slice_of_call", holes := [4, 1, 3], decls := [rowOf], body := ["int[] t = row_of(@0)[@1:@2];"], shown := fun v => whole "t" (part (rowCells (v 0)) (v 1) (v 2)) },
    { name := "part_row", holes := [1, 1, 3], setup := [twoRows], body := ["int[] t = rows[@0][@1:@2];"], shown := fun v => whole "t" (part (cells6.drop (v 0 * 3).toNat) (v 1) (v 2)) },
    text "part_string" [1, 4] "s[@0:@1]" (fun v => letters "abcde" (v 0) (v 1)) [] ["string s = \"abcde\";"],
    text "part_string_of_call" [4, 1, 3] "word_of(@0)[@1:@2]" (fun v => letters s!"word{v 0}" (v 1) (v 2)) [wordOf],
    text "part_substring" [1, 4] "s.substring(@0, @1)" (fun v => letters "abcde" (v 0) (v 1)) [] ["string s = \"abcde\";"] ]

/-! ## 値を作る式 -/

def makeShapes : List Shape :=
  let pair := fun (a b : String) (x y : Int) => [(a, toString x), (b, toString y)]
  [ value "make_binary" [2, 3, 4] "@0 + @1 * @2" (fun v => v 0 + v 1 * v 2),
    value "make_divide" [17, 5] "@0 / @1 * 10 + 2" (fun v => v 0 / v 1 * 10 + 2),
    value "make_unary" [4] "-(@0)" (fun v => -v 0),
    value "make_shift" [3, 2] "(@0) << (@1)" (fun v => v 0 * 2 ^ (v 1).toNat),
    truth "make_compare" [2, 3] "@0 < @1" (fun v => v 0 < v 1),
    truth "make_not" [2] "!(@0 == 2)" (fun v => v 0 ≠ 2),
    truth "make_and" [2, 3] "@0 > 1 && @1 > 1" (fun v => v 0 > 1 ∧ v 1 > 1),
    truth "make_or" [2, 3] "@0 > 9 || @1 > 1" (fun v => v 0 > 9 ∨ v 1 > 1),
    value "make_ternary" [2] "@0 > 1 ? 10 : 20" (fun v => if v 0 > 1 then 10 else 20),
    { name := "make_cast", holes := [-2], body := ["long r = (@0) as long;"], shown := fun v => [("r", toString (v 0))] },
    { name := "make_float", holes := [3], body := ["double r = ((@0) as double) * 2.0;"], shown := fun v => [("r as int", toString (v 0 * 2))] },
    { name := "make_array", holes := [4, 5, 6], body := ["int[3] r = [@0, @1, @2];"], shown := fun v => elements "r" [v 0, v 1, v 2] },
    { name := "make_slice", holes := [4, 5, 6], body := ["int[] r = [@0, @1, @2];"], shown := fun v => whole "r" [v 0, v 1, v 2] },
    { name := "make_matrix", holes := [4, 5, 6, 7], body := ["int[2][2] r = [[@0, @1], [@2, @3]];"], shown := fun v => pair "r[0][0]" "r[0][1]" (v 0) (v 1) ++ pair "r[1][0]" "r[1][1]" (v 2) (v 3) },
    { name := "make_rows", holes := [4, 5, 6], body := ["int[][] r = [[@0, @1], [@2]];"], shown := fun v => whole "r[0]" [v 0, v 1] ++ whole "r[1]" [v 2] },
    { name := "make_struct", holes := [4, 5], decls := points, body := ["Point r = Point { x: @0, y: @1 };"], shown := fun v => pair "r.x" "r.y" (v 0) (v 1) },
    -- フィールドの宣言と違う順に書いた構造体リテラル
    { name := "make_struct_swapped", holes := [4, 5], decls := points, body := ["Point r = Point { y: @0, x: @1 };"], shown := fun v => pair "r.x" "r.y" (v 1) (v 0) },
    { name := "make_nested_struct", holes := [4, 5, 6], decls := points ++ ["struct Pack { int id; Point p; }"], body := ["Pack r = Pack { id: @0, p: Point { x: @1, y: @2 } };"]
      shown := fun v => ("r.id", toString (v 0)) :: pair "r.p.x" "r.p.y" (v 1) (v 2) },
    { name := "make_struct_array", holes := [4, 5, 6], decls := [triple], body := ["Triple r = Triple { id: @0, v: [@1, @2, 9] };"], shown := fun v => ("r.id", toString (v 0)) :: elements "r.v" [v 1, v 2, 9] },
    { name := "make_option", holes := [4], body := ["Option<int> r = Option::Some(@0);"], shown := fun v => [("r.is_some()", "true"), ("r.unwrap_or(-1)", toString (v 0))] },
    value "make_enum" [4] "figure_code(Figure::Circle(@0))" (fun v => v 0) figure,
    value "make_enum_struct" [4, 5] "figure_code(Figure::Line(Ends { from_x: @0, to_x: @1 }))" (fun v => v 0 * 10 + v 1) figure,
    { name := "make_union", holes := [4], decls := numberOf, body := ["Number r = (@0) as Number;"], shown := fun v => [("r is int", "true"), ("r as int", toString (v 0))] },
    truth "make_is" [4] "number_of(@0) is int" (fun _ => true) numberOf,
    value "make_as" [4] "number_of(@0) as int" (fun v => v 0) numberOf,
    text "make_interpolation" [4, 5] "\"<{@0}|{@1}>\"" (fun v => s!"<{v 0}|{v 1}>"),
    text "make_interpolation_format" [4, 5] "\"<{@0:03}|{@1:x}>\"" (fun v => s!"<00{v 0}|{v 1}>"),
    { name := "make_interpolation_print", holes := [4, 5], body := ["println(\"<{@0}|{@1}>\");"], prints := fun v => [s!"<{v 0}|{v 1}>"] },
    text "make_concat" [4, 5] "word_of(@0) + \"-\" + word_of(@1)" (fun v => s!"word{v 0}-word{v 1}") [wordOf],
    truth "make_equal_struct" [4, 4] "pixel_of(@0) == pixel_of(@1)" (fun v => v 0 = v 1) ["#[derive(Eq)]\nstruct Pixel { int x; int y; }", "Pixel pixel_of(int n) {\n    return Pixel { x: n, y: n * 2 };\n}"],
    truth "make_equal_array" [4, 5] "trio_of(@0) == trio_of(@1)" (fun v => v 0 = v 1) [trioOf],
    truth "make_equal_slice" [4, 4] "row_of(@0) == row_of(@1)" (fun v => v 0 = v 1) [rowOf],
    truth "make_equal_string" [4, 4] "word_of(@0) == word_of(@1)" (fun v => v 0 = v 1) [wordOf],
    { name := "make_operator", holes := [4, 5], decls := ["struct Vec { int x; int y; }", "impl Vec {\n    operator Vec +(Vec o) {\n        return Vec { x: self.x + o.x, y: self.y + o.y };\n    }\n}", "Vec vec_of(int n) {\n    return Vec { x: n, y: n * 2 };\n}"]
      body := ["Vec r = vec_of(@0) + vec_of(@1);"], shown := fun v => pair "r.x" "r.y" (v 0 + v 1) ((v 0 + v 1) * 2) },
    { name := "make_unused", holes := [2, 3], body := ["@0 + @1;"] },
    { name := "make_auto", holes := [2, 3], body := ["auto r = @0 * 10 + @1;"], shown := fun v => [("r", toString (v 0 * 10 + v 1))] },
    { name := "make_const", holes := [2, 3], body := ["const int r = @0 * 10 + @1;"], shown := fun v => [("r", toString (v 0 * 10 + v 1))] } ]

/-! ## 組み込みのメソッド -/

/-- 固定長配列とスライスに共通のメソッド（`f` は、`n` から始まる要素を返す関数） -/
def sharedMethods (kind f decl : String) (xs : Int → List Int) : List Shape :=
  let on := fun (name call : String) (result : List Int → Int) => value s!"{kind}_{name}" [4] s!"{f}(@0).{call}" (fun v => result (xs (v 0))) [decl]
  [ on "first" "first()" (·.headD 0), on "last" "last()" (·.getLastD 0),
    on "reduce" "reduce((int acc, int x) => { return acc + x; }, 0)" (·.sum), on "find" "find((int x) => { return x > 41; })" (fun l => (l.find? (· > 41)).getD 0),
    on "find_index" "findIndex((int x) => { return x > 41; })" (fun l => l.findIdx (· > 41)), on "map" "map((int x) => { return x * 2; }).last()" (fun l => l.getLastD 0 * 2),
    on "filter" "filter((int x) => { return x > 40; }).len()" (fun l => (l.filter (· > 40)).length), on "sort" "sort().first()" (·.headD 0), on "reverse" "reverse().first()" (·.getLastD 0),
    value s!"{kind}_index_of" [4, 42] s!"{f}(@0).indexOf(@1)" (fun v => (xs (v 0)).findIdx (· = v 1)) [decl],
    truth s!"{kind}_includes" [4, 42] s!"{f}(@0).includes(@1)" (fun v => (xs (v 0)).contains (v 1)) [decl],
    truth s!"{kind}_some" [4] s!"{f}(@0).some((int x) => \{ return x > 41; })" (fun v => (xs (v 0)).any (· > 41)) [decl],
    truth s!"{kind}_every" [4] s!"{f}(@0).every((int x) => \{ return x > 41; })" (fun v => (xs (v 0)).all (· > 41)) [decl],
    value s!"{kind}_reduce_initial" [4, 1000] s!"{f}(@0).reduce((int acc, int x) => \{ return acc + x; }, @1)" (fun v => (xs (v 0)).sum + v 1) [decl],
    { name := s!"{kind}_for_each", holes := [4], decls := [decl], body := [s!"{f}(@0).forEach((int x) => \{ println(\"each \{x}\"); });"], prints := fun v => (xs (v 0)).map fun x => s!"each {x}" } ]

def withShapes : List Shape :=
  sharedMethods "with_slice" "row_of" rowOf rowCells ++ sharedMethods "with_array" "trio_of" trioOf trioCells ++
  [ value "with_slice_len" [4] "row_of(@0).len()" (fun v => (rowCells (v 0)).length) [rowOf],
    value "with_array_len" [4] "trio_of(@0).len()" (fun v => (trioCells (v 0)).length) [trioOf],
    value "with_array_dim" [4] "trio_of(@0).dim()" (fun _ => 1) [trioOf],
    value "with_row_len" [1] "rows[@0].len()" (fun v => nth [2, 1] (v 0)) [] ["int[][] rows = [[1, 2], [3]];"],
    value "with_matrix_row_len" [1] "m[@0].len()" (fun _ => 3) [] [matrix],
    { name := "with_push", holes := [60], setup := [fiveSlice], body := ["xs.push(@0);"], shown := fun v => whole "xs" (fives ++ [v 0]) },
    { name := "with_remove", holes := [1], setup := [fiveSlice], body := ["xs.remove(@0);"], shown := fun v => whole "xs" (fives.eraseIdx (v 0).toNat) },
    { name := "with_row_push", holes := [1, 7], setup := [twoRows], body := ["rows[@0].push(@1);"], shown := fun v => [("rows[0].len()", "3")] ++ whole "rows[1]" [4, 5, 6, v 1] },
    value "with_row_pop" [1] "rows[@0].pop()" (fun v => nth cells6 (v 0 * 3 + 2)) [] [twoRows],
    value "with_string_len" [4] "word_of(@0).len()" (fun v => s!"word{v 0}".length) [wordOf],
    text "with_string_part" [4, 1, 3] "word_of(@0).substring(@1, @2)" (fun v => String.ofList ((s!"word{v 0}".toList.drop (v 1).toNat).take (v 2 - v 1).toNat)) [wordOf],
    text "with_string_upper" [4] "word_of(@0).toUpperCase()" (fun v => s!"WORD{v 0}") [wordOf],
    value "with_option" [4] "some_of(@0).unwrap_or(-1)" (fun v => v 0) [someOf],
    value "with_option_fallback" [4, 9] "some_of(@0).unwrap_or(@1)" (fun v => v 0) [someOf],
    value "with_none_fallback" [9] "o.unwrap_or(@0)" (fun v => v 0) [] ["Option<int> o = Option::None;"],
    value "with_result" [4] "ok_of(@0).unwrap_or(-1)" (fun v => v 0) [okOf],
    value "with_result_fallback" [4, 9] "ok_of(@0).unwrap_or(@1)" (fun v => v 0) [okOf],
    value "with_expect" [4, 9] "some_of(@0).expect(word_of(@1))" (fun v => v 0) [someOf, wordOf] ]

/-! ## 文の条件と、対象の式 -/

def stmtShapes : List Shape :=
  let chosen := fun (name : String) (holes : List Int) (body : List String) (result : Vals → Int) (decls : List String) =>
    ({ name, holes, decls, setup := ["int r = 0;"], body, shown := fun v => [("r", toString (result v))] } : Shape)
  let above := fun (limit : Nat) => [s!"if (@0 > {limit}) \{", "    r = 1;", "} else {", "    r = 2;", "}"]
  [ chosen "stmt_if" [4] (above 3) (fun v => if v 0 > 3 then 1 else 2) [], chosen "stmt_if_else" [4] (above 4) (fun v => if v 0 > 4 then 1 else 2) [],
    chosen "stmt_else_if" [4] ["if (r == 1) {", "    r = 5;", "} else if (@0 == 4) {", "    r = 6;", "} else {", "    r = 7;", "}"] (fun v => if v 0 = 4 then 6 else 7) [],
    chosen "stmt_switch" [5] ["switch (@0) {", "    case(4) { r = 1; }", "    case(5) { r = 2; }", "    else { r = 3; }", "}"] (fun v => if v 0 = 4 then 1 else if v 0 = 5 then 2 else 3) [],
    chosen "stmt_switch_range" [15] ["switch (@0) {", "    case(1...9) { r = 1; }", "    case(10...19) { r = 2; }", "    else { r = 3; }", "}"]
      (fun v => if 1 ≤ v 0 ∧ v 0 ≤ 9 then 1 else if 10 ≤ v 0 ∧ v 0 ≤ 19 then 2 else 3) [],
    chosen "stmt_match" [5] ["match (@0) {", "    4 => { r = 1; }", "    n if n > 9 => { r = 2; }", "    n => { r = n * 10; }", "}"] (fun v => if v 0 = 4 then 1 else if v 0 > 9 then 2 else v 0 * 10) [],
    chosen "stmt_match_enum" [5] ["match (some_of(@0)) {", "    Option::Some(n) => { r = n * 10; }", "    Option::None => { r = -1; }", "}"] (fun v => v 0 * 10) [someOf],
    chosen "stmt_match_element" [1] ["match (os[@0]) {", "    Option::Some(n) => { r = n * 10; }", "    Option::None => { r = -1; }", "}"] (fun v => nth [70, 80, -1] (v 0)) [] |> fun s =>
      { s with setup := s.setup ++ ["Option<int>[3] os = [Option::Some(7), Option::Some(8), Option::None];"] },
    chosen "stmt_for_in" [4] ["for (int x in row_of(@0)) {", "    r += x;", "}"] (fun v => (rowCells (v 0)).sum) [rowOf],
    chosen "stmt_for_in_array" [4] ["for (int x in trio_of(@0)) {", "    r += x;", "}"] (fun v => (trioCells (v 0)).sum) [trioOf],
    chosen "stmt_for_in_row" [1] ["for (int x in rows[@0]) {", "    r += x;", "}"] (fun v => (cells6.drop (v 0 * 3).toNat |>.take 3).sum) [] |> fun s => { s with setup := s.setup ++ [twoRows] },
    chosen "stmt_for_start" [2] ["for (int i = @0; i < 5; i++) {", "    r += i;", "}"] (fun v => ((List.range 5).drop (v 0).toNat).sum) [],
    chosen "stmt_assign" [4] ["r = @0;"] (fun v => v 0) [],
    { name := "stmt_assign_two", holes := [4], setup := ["int x = 0;", "int y = 0;"], body := ["x = y = @0;"], shown := fun v => [("x", toString (v 0)), ("y", toString (v 0))] },
    { name := "stmt_defer", holes := [4], decls := ["int g_kept = 0;", "void keep_value(int v) {\n    g_kept = v;\n}"], body := ["{", "    defer keep_value(@0);", "    g_kept = 1;", "}"], shown := fun v => [("g_kept", toString (v 0))] },
    chosen "stmt_must" [4] ["must { r = @0; }"] (fun v => v 0) [] ]

/-- 穴を、返す式の中に置く関数（穴は関数の中にあるので、呼び出しだけ） -/
def returnShapes : List Shape :=
  let inside := fun (s : Shape) => { s with body := s.body ++ ["int seen0 = g_ticks[0];", "int seen1 = g_ticks[1];"], shown := fun v => s.shown v ++ [("seen0", "1"), ("seen1", "1")] }
  [ inside (value "stmt_return" [] "returned()" (fun _ => 45) ["int returned() {\n    return tick(0, 4) * 10 + tick(1, 5);\n}"]),
    inside (value "stmt_return_struct" [] "returned_point().y" (fun _ => 5) (points ++ ["Point returned_point() {\n    return Point { x: tick(0, 4), y: tick(1, 5) };\n}"])) ]

end CmVerify.Items.Cm.Flow07
