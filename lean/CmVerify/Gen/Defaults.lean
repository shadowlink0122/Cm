import CmVerify.Gen.Basic

/-!
# デフォルト引数の値の形

デフォルト引数の値に書く式の表を、関数の検査とメソッドの検査で共通に使うために、1か所に置く。
値の式に書けるのは、リテラル、関数の呼び出し、グローバル変数と、それらを組み合わせた式である。

- `typed` — 17の型の、グローバル変数、関数の呼び出し、配列の要素、三項演算子
- `mixed` — 演算、型の違う数を混ぜた式、文字列、メソッドの呼び出し
- `aggregates` — 構造体、固定長配列、スライス、enum、ユニオン、インターフェース、ポインタ
-/

namespace CmVerify.Gen.Defaults

/-- デフォルト引数の値の形（表の1行） -/
structure Form where
  /-- 検査の名前に使う語 -/
  name : String
  /-- 値の式で使う宣言 -/
  uses : List String := []
  /-- 仮引数の型 -/
  ty : String
  /-- デフォルト引数の値の式 -/
  value : String
  /-- 仮引数 `w` を出力するときの、補間を含む文字列の中身 -/
  view : String := "{w}"
  /-- 呼び出す前に書く文 -/
  setup : List String := []
  /-- 出力の表記 -/
  shown : String
  deriving Inhabited

/-- 型ごとの2つの値（`left` は、違う値を使ったことに気づくための値） -/
structure Row where
  ty : String
  left : String
  right : String
  view : String := "{w}"
  shown : String

/-- 整数の値のリテラル（`int` のほかは、`as` で型を揃える） -/
def whole (ty : String) (v : Int) : Row := { ty, left := s!"(9 as {ty})", right := if ty == "int" then toString v else s!"({v} as {ty})", shown := toString v }

/-- 浮動小数の値（`n / 8`。`8` を掛けた整数で出力する） -/
def real (ty : String) (n : Nat) (text : String) : Row := { ty, left := s!"(9.0 as {ty})", right := s!"({text} as {ty})", view := "{(w * 8.0) as long}", shown := toString n }

/-- 17の型の値（`long` と `double` は、`int` と `float` に収まらない値にし、`string` は、一部のバイトだけが届いたときに、偶然に一致しない長さにする） -/
def rows : List Row := [
  whole "tiny" (-121), whole "utiny" 197, whole "short" (-32001), whole "ushort" 40001, whole "int" (-2050000763), whole "uint" 2947000000,
  whole "long" (-4500000000000002857), whole "ulong" 4500000000000002859, whole "isize" (-4300000000000002857), whole "usize" 4300000000000002859,
  real "float" 9877 "1234.625", real "double" 40000000009 "5000000001.125", real "ufloat" 9875 "1234.375", real "udouble" 40000000011 "5000000001.375",
  { ty := "bool", left := "false", right := "true", shown := "true" }, { ty := "char", left := "'p'", right := "'q'", view := "{w as int}", shown := "113" },
  { ty := "string", left := "\"p\"", right := "\"あqrstuvw\"", view := "[{w}]", shown := "[あqrstuvw]" }]

/-- 型ごとの形。グローバル変数の値は、呼び出すときの値になるので、呼び出す前に書き換えておく -/
def typed : List Form := rows.flatMap fun r =>
  let t := r.ty
  let form := fun (way : String) (uses : List String) (value : String) (setup : List String) => ({ name := s!"{way}_{t}", uses, ty := t, value, view := r.view, setup, shown := r.shown } : Form)
  [ form "global" [s!"{t} kept_{t} = {r.left};"] s!"kept_{t}" [s!"kept_{t} = {r.right};"],
    form "call" [s!"{t} made_{t}(bool late) \{ if (late) \{ return {r.right}; } return {r.left}; }"] s!"made_{t}(true)" [],
    form "element" [s!"{t}[2] pair_{t} = [{r.left}, {r.left}];"] s!"pair_{t}[1]" [s!"pair_{t}[1] = {r.right};"],
    form "choice" ["bool late_on = true;"] s!"late_on ? {r.right} : {r.left}" [] ]

/-- `int` と `string` のグローバル変数と、値を2倍にする関数 -/
def count : String := "int count_def = 77;"
def greeting : String := "string greeting_def = \"Hello\";"
def twice : String := "int twice_def(int x) { return x * 2; }"

/-- 演算、文字列、メソッドの呼び出しの形 -/
def mixed : List Form := [
  -- 型の違う数を混ぜた式は、書いたとおりの型で計算してから、仮引数の型になる
  { name := "constant_product", uses := ["const double RATIO_def = 1.5;"], ty := "double", value := "RATIO_def * 3", view := "{(w * 8.0) as long}", shown := "36" },
  { name := "literal_sum", ty := "double", value := "2 + 0.5", view := "{(w * 8.0) as long}", shown := "20" },
  { name := "global_product", uses := [count], ty := "double", value := "count_def * 2.5", view := "{(w * 8.0) as long}", shown := "1540" },
  { name := "global_widen", uses := [count], ty := "long", value := "count_def + 5000000000", shown := "5000000077" },
  { name := "call_sum", uses := ["long far_def() { return 5000000000; }"], ty := "long", value := "far_def() + 1", shown := "5000000001" },
  { name := "call_nested", uses := [twice], ty := "int", value := "twice_def(twice_def(3)) + 1", shown := "13" },
  { name := "call_argument", uses := [count, twice], ty := "int", value := "twice_def(count_def)", shown := "154" },
  { name := "operators", uses := [count], ty := "int", value := "(~count_def & 255) + (count_def << 2) % 100", shown := "186" },
  { name := "compare", uses := [count, greeting], ty := "bool", value := "count_def > 5 && !(greeting_def == \"Hi\")", shown := "true" },
  { name := "size", ty := "usize", value := "sizeof(long)", shown := "8" },
  -- 文字列の連結と補間と、メソッドの呼び出し
  { name := "text_join", uses := [greeting], ty := "string", value := "greeting_def + \"!\"", view := "[{w}]", shown := "[Hello!]" },
  { name := "text_interpolation", uses := [count], ty := "string", value := "\"<{count_def}>\"", view := "[{w}]", shown := "[<77>]" },
  { name := "text_interpolation_call", uses := [twice], ty := "string", value := "\"<{twice_def(4)}>\"", view := "[{w}]", shown := "[<8>]" },
  { name := "text_length", uses := [greeting], ty := "usize", value := "greeting_def.len()", shown := "5" },
  { name := "text_upper", uses := [greeting], ty := "string", value := "greeting_def.toUpperCase()", view := "[{w}]", shown := "[HELLO]" } ]

/-- 構造体と、大きさが24バイトを超える構造体 -/
def spot : List String := ["struct Spot_def { int x; int y; }", "Spot_def spot_def = Spot_def{x: 5, y: 6};", "Spot_def spot_made() { return Spot_def{x: 7, y: 8}; }", "impl Spot_def { int code() { return self.x * 10 + self.y; } }"]
def wide : List String := ["struct Wide_def { long a; double b; string c; int d; }", "Wide_def wide_made() { return Wide_def{a: 5000000001, b: 2.5, c: \"w\", d: 9}; }"]

/-- ペイロード付きenumと、中身を数にする関数 -/
def shape : List String := ["enum Shape_def { Empty, Circle(int), Named(string) }",
  "int shape_code(Shape_def s) { match (s) { Shape_def::Empty => { return 1; }, Shape_def::Circle(r) => { return r; }, Shape_def::Named(n) => { return 1000 + (n.len() as int); }, } return 0; }"]

/-- 集約とポインタの形 -/
def aggregates : List Form := [
  { name := "struct_global", uses := spot, ty := "Spot_def", value := "spot_def", view := "{w.x} {w.y}", shown := "5 6" },
  { name := "struct_call", uses := spot, ty := "Spot_def", value := "spot_made()", view := "{w.x} {w.y}", shown := "7 8" },
  { name := "struct_literal", uses := spot, ty := "Spot_def", value := "Spot_def{x: 3, y: 4}", view := "{w.x} {w.y}", shown := "3 4" },
  { name := "struct_anonymous", uses := spot, ty := "Spot_def", value := "{x: 3, y: 4}", view := "{w.x} {w.y}", shown := "3 4" },
  { name := "struct_field", uses := spot, ty := "int", value := "spot_def.y", shown := "6" },
  { name := "struct_method", uses := spot, ty := "int", value := "spot_def.code()", shown := "56" },
  { name := "wide_call", uses := wide, ty := "Wide_def", value := "wide_made()", view := "{w.a} {(w.b * 8.0) as long} {w.c} {w.d}", shown := "5000000001 20 w 9" },
  { name := "array_literal", ty := "int[3]", value := "[1, 2, 3]", view := "{w[0]} {w[2]}", shown := "1 3" },
  { name := "array_global", uses := ["int[3] row_def = [4, 5, 6];"], ty := "int[3]", value := "row_def", view := "{w[0]} {w[2]}", shown := "4 6" },
  { name := "array_call", uses := ["int[3] row_made() { return [7, 8, 9]; }"], ty := "int[3]", value := "row_made()", view := "{w[0]} {w[2]}", shown := "7 9" },
  { name := "array_long", ty := "long[2]", value := "[5000000001, 5000000002]", view := "{w[0]} {w[1]}", shown := "5000000001 5000000002" },
  { name := "array_string", ty := "string[2]", value := "[\"a\", \"b\"]", view := "{w[0]} {w[1]}", shown := "a b" },
  { name := "array_struct", uses := spot, ty := "Spot_def[2]", value := "[{x: 1, y: 2}, {x: 3, y: 4}]", view := "{w[0].y} {w[1].x}", shown := "2 3" },
  { name := "slice_literal", ty := "int[]", value := "[1, 2, 3]", view := "{w.len()} {w[2]}", shown := "3 3" },
  { name := "slice_empty", ty := "int[]", value := "[]", view := "{w.len()}", shown := "0" },
  { name := "slice_global", uses := ["int[] list_def = [31, 32, 33];"], ty := "int[]", value := "list_def", view := "{w.len()} {w[2]}", shown := "3 33" },
  { name := "slice_range", uses := ["int[] list_def = [31, 32, 33];"], ty := "int[]", value := "list_def[1:3]", view := "{w.len()} {w[1]}", shown := "2 33" },
  { name := "slice_call", uses := ["int[] list_made() { return [21, 22]; }"], ty := "int[]", value := "list_made()", view := "{w.len()} {w[1]}", shown := "2 22" },
  { name := "slice_long", ty := "long[]", value := "[5000000001, 5000000002]", view := "{w.len()} {w[1]}", shown := "2 5000000002" },
  { name := "slice_string", ty := "string[]", value := "[\"a\", \"b\"]", view := "{w.len()} {w[1]}", shown := "2 b" },
  { name := "slice_struct", uses := spot, ty := "Spot_def[]", value := "[Spot_def{x: 1, y: 2}, Spot_def{x: 3, y: 4}]", view := "{w.len()} {w[1].x}", shown := "2 3" },
  { name := "enum_value", uses := ["enum Tone_def { Low = 3, High = 250 }"], ty := "Tone_def", value := "Tone_def::High", view := "{w as int}", shown := "250" },
  { name := "enum_call", uses := ["enum Tone_def { Low = 3, High = 250 }", "Tone_def tone_made() { return Tone_def::High; }"], ty := "Tone_def", value := "tone_made()", view := "{w as int}", shown := "250" },
  { name := "payload_literal", uses := shape, ty := "Shape_def", value := "Shape_def::Named(\"abc\")", view := "{shape_code(w)}", shown := "1003" },
  { name := "payload_call", uses := shape ++ ["Shape_def shape_made() { return Shape_def::Circle(33); }"], ty := "Shape_def", value := "shape_made()", view := "{shape_code(w)}", shown := "33" },
  { name := "union_literal", uses := ["typedef Mix_def = int | string;"], ty := "Mix_def", value := "\"abc\"", view := "{w as string}", shown := "abc" },
  { name := "interface_global", uses := spot ++ ["interface Coded_def { int coded(); }", "impl Spot_def for Coded_def { int coded() { return self.x * 100 + self.y; } }"], ty := "Coded_def", value := "spot_def", view := "{w.coded()}", shown := "506" },
  { name := "pointer_function", uses := [twice], ty := "int*(int)", value := "twice_def", view := "{w(21)}", shown := "42" },
  { name := "pointer_global", uses := [count], ty := "int*", value := "&count_def", view := "{*w}", shown := "77" } ]

def forms : List Form := typed ++ mixed ++ aggregates

-- 検査の名前に使う語は、重ならない
#guard (dedup (forms.map (·.name))).length == forms.length
-- 型ごとの形は、2つの値が違う（取り違えると、出力が変わる）
#guard rows.all fun r => r.left != r.right && r.left != r.shown

end CmVerify.Gen.Defaults
