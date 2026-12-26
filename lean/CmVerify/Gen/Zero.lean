import CmVerify.Item
import CmVerify.Spec.Float
import CmVerify.Spec.Zero.Test

/-!
# ゼロ値の検査で使う、型の一覧

型ごとに、ゼロ値と違う1つの値と、値を1行の文字列にする方法を並べる。
値を与えていない場所の値を確かめる検証項目が、型の書き方を揃えるときに使う。

- 値は、型の幅の上半分のビットが立つものを選ぶ（幅の一部だけがゼロになる誤りが見えるようにする）
- 文字列にする関数は、浮動小数をビット列で、文字列を長さと内容で、ユニオンとenumを変種の番号と中身で書く
-/

namespace CmVerify.Gen.Zero

open CmVerify.Spec
open CmVerify.Spec.Zero (Ty Value)

/-- 値の表記（`text_<型>` の返す文字列と、同じ形にする） -/
def render : Value → String
  | .num n => toString n
  | .bool b => toString b
  | .bits n => toString n
  | .text s => s!"{s.utf8ByteSize}:{s}"
  | .null => "null"
  | .target n => s!"to {n}"
  | .struct fs => "(" ++ " ".intercalate (renders fs) ++ ")"
  | .variant t none => s!"v{t}"
  | .variant t (some p) => s!"v{t} " ++ render p
  | .seq xs => "<" ++ " ".intercalate (renders xs) ++ ">"
where
  renders : List Value → List String
    | [] => []
    | v :: vs => render v :: renders vs

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 型の種類（関数の形によって、使える型が違う） -/
inductive Family where
  /-- 数値、`bool`、`char`、ポインタ、値だけのenum -/
  | scalar
  | string
  /-- 構造体、ユニオン、ペイロード付きenum、固定長配列 -/
  | aggregate
  | slice
  deriving Repr, BEq, Inhabited

/-- 型の1つ -/
structure Kind where
  /-- 検査の名前に使う名前 -/
  tag : String
  /-- 型のソース -/
  type : String
  family : Family
  ty : Ty
  /-- 使う型とグローバル変数の宣言 -/
  decls : List String := []
  /-- ゼロ値と違う値のソース -/
  source : String
  value : Value
  /-- `text_<型>` の本体（仮引数は `v`） -/
  view : List String
  deriving Inhabited

namespace Kind

/-- 値を1行の文字列にする関数の名前 -/
def text (k : Kind) : String := s!"text_{k.tag}"

/-- 使う宣言と、値を1行の文字列にする関数 -/
def helpers (k : Kind) : List String := k.decls ++ [fn s!"string {k.text}({k.type} v)" k.view]

/-- ゼロ値と違う値の表記 -/
def given (k : Kind) : String := render k.value

/-- ゼロ値の表記 -/
def zero (k : Kind) : String := render (CmVerify.Spec.Zero.zero k.ty)

/-- ポインタかどうか -/
def pointer (k : Kind) : Bool := match k.ty with
  | .pointer => true
  | _ => false

end Kind

/-- 整数の型 -/
def whole (type : String) (n : Int) (tag : String := type) (decls : List String := []) : Kind :=
  { tag, type, family := .scalar, ty := .num, decls, source := toString n, value := .num n, view := ["return \"{v}\";"] }

/-- 浮動小数の型（値は `-n / d` か `n / d` で、2進数で正確に表せるもの） -/
def floating (type bits source : String) (f : Float.Format) (n : Int) (d : Nat) : Kind :=
  { tag := type, type, family := .scalar, ty := .float, source, value := .bits (Float.ofRat f n d false)
    view := [s!"{bits}* p = (&v) as {bits}*;", "return \"{*p}\";"] }

def pointDecl : String := "struct Point { int x; int y; }"
def pointText : String := fn "string point_text(Point v)" ["return \"({v.x} {v.y})\";"]
def pointTy : Ty := .struct [.num, .num]
def bigDecl : String := "struct Big { long a; string s; long c; }"
def bigText : String := fn "string big_text(Big v)" ["return \"({v.a} {v.s.len()}:{v.s} {v.c})\";"]
def bigTy : Ty := .struct [.num, .text, .num]
def bigSource : String := "Big { a: 5000000001, s: \"big\", c: -7 }"
def bigValue : Value := .struct [.num 5000000001, .text "big", .num (-7)]

/-- 別名を付けた型 -/
def Kind.renamed (k : Kind) (alias_ : String) : Kind :=
  { k with tag := s!"alias_{k.tag}", type := alias_, decls := k.decls ++ [s!"typedef {alias_} = {k.type};"] }

/-- 別名でない型 -/
def plainKinds : List Kind := [
  whole "tiny" (-128), whole "utiny" 200, whole "short" (-32768), whole "ushort" 40000,
  whole "int" (-2147483647), whole "uint" 4000000000, whole "long" (-5000000001), whole "ulong" 18446744073709551615,
  whole "isize" (-5000000002), whole "usize" 5000000001,
  { tag := "bool", type := "bool", family := .scalar, ty := .bool, source := "true", value := .bool true, view := ["return \"{v}\";"] },
  { tag := "char", type := "char", family := .scalar, ty := .num, source := "'~'", value := .num 126, view := ["int n = v as int;", "return \"{n}\";"] },
  floating "float" "uint" "-2.25" Float.binary32 (-9) 4, floating "ufloat" "uint" "1024.125" Float.binary32 8193 8,
  floating "double" "ulong" "-1024.125" Float.binary64 (-8193) 8, floating "udouble" "ulong" "2.25" Float.binary64 9 4,
  { tag := "string", type := "string", family := .string, ty := .text, source := "\"text\"", value := .text "text", view := ["return \"{v.len()}:{v}\";"] },
  whole "Digit" 2 "digit" ["typedef Digit = 0 | 1 | 2;"],
  { tag := "pointer", type := "int*", family := .scalar, ty := .pointer, decls := ["int g_cell = 77;"], source := "&g_cell", value := .target 77
    view := ["if (v == null) { return \"null\"; }", "int n = *v;", "return \"to {n}\";"] },
  { tag := "void_pointer", type := "void*", family := .scalar, ty := .pointer, decls := ["int g_any = 78;"], source := "(&g_any) as void*", value := .target 78
    view := ["if (v == null) { return \"null\"; }", "int* p = v as int*;", "int n = *p;", "return \"to {n}\";"] },
  { tag := "struct_pointer", type := "Point*", family := .scalar, ty := .pointer, decls := [pointDecl, "Point g_point = Point { x: 79, y: 80 };"]
    source := "&g_point", value := .target 80, view := ["if (v == null) { return \"null\"; }", "int n = v->y;", "return \"to {n}\";"] },
  { tag := "color", type := "Color", family := .scalar, ty := .enum [none, none, none], decls := ["enum Color { Red, Green, Blue }"]
    source := "Color::Blue", value := .variant 2 none, view := ["int n = v as int;", "return \"v{n}\";"] },
  { tag := "point", type := "Point", family := .aggregate, ty := pointTy, decls := [pointDecl, pointText]
    source := "Point { x: -11, y: 12 }", value := .struct [.num (-11), .num 12], view := ["return point_text(v);"] },
  { tag := "big", type := "Big", family := .aggregate, ty := bigTy, decls := [bigDecl, bigText], source := bigSource, value := bigValue
    view := ["return big_text(v);"] },
  { tag := "deep", type := "Deep", family := .aggregate
    ty := .struct [.num, bigTy, .array 3 .num, .bool, .slice, .float]
    decls := [bigDecl, bigText, "struct Deep { tiny t; Big inner; int[3] cells; bool on; int[] items; double d; }"]
    source := s!"Deep \{ t: -5, inner: {bigSource}, cells: [1, -2, 3], on: true, items: [4, 5], d: -1024.125 }"
    value := .struct [.num (-5), bigValue, .seq [.num 1, .num (-2), .num 3], .bool true, .seq [.num 4, .num 5], .bits (Float.ofRat Float.binary64 (-8193) 8 false)]
    view := ["string s = \"({v.t} \" + big_text(v.inner) + \" <{v.cells[0]} {v.cells[1]} {v.cells[2]}> {v.on} <\";",
      "for (int i = 0; i < v.items.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.items[i]}\"; }",
      "double d = v.d;", "ulong* p = (&d) as ulong*;", "return s + \"> {*p})\";"] },
  { tag := "num", type := "Num", family := .aggregate, ty := .union [.num, .text], decls := ["typedef Num = int | string;"]
    source := "\"two\" as Num", value := .variant 1 (some (.text "two"))
    view := ["if (v is int) { int n = v as int; return \"v0 {n}\"; }", "string s = v as string;", "return \"v1 {s.len()}:{s}\";"] },
  { tag := "sum", type := "Sum", family := .aggregate, ty := .union [bigTy, .num], decls := [bigDecl, bigText, "typedef Sum = Big | int;"]
    source := "-7 as Sum", value := .variant 1 (some (.num (-7)))
    view := ["if (v is Big) { Big b = v as Big; return \"v0 \" + big_text(b); }", "int n = v as int;", "return \"v1 {n}\";"] },
  { tag := "shape", type := "Shape", family := .aggregate, ty := .enum [some .num, some .text, none], decls := ["enum Shape { Circle(int), Named(string), Dot }"]
    source := "Shape::Named(\"nm\")", value := .variant 1 (some (.text "nm"))
    view := ["match (v) {", "    Shape::Circle(r) => { return \"v0 {r}\"; }", "    Shape::Named(s) => { return \"v1 {s.len()}:{s}\"; }",
      "    Shape::Dot => { return \"v2\"; }", "}"] },
  { tag := "slot", type := "Slot", family := .aggregate, ty := .enum [none, some bigTy], decls := [bigDecl, bigText, "enum Slot { Empty, Full(Big) }"]
    source := s!"Slot::Full({bigSource})", value := .variant 1 (some bigValue)
    view := ["match (v) {", "    Slot::Empty => { return \"v0\"; }", "    Slot::Full(b) => { return \"v1 \" + big_text(b); }", "}"] },
  { tag := "crate", type := "Crate", family := .aggregate, ty := .enum [some bigTy, some .num], decls := [bigDecl, bigText, "enum Crate { Full(Big), Code(int) }"]
    source := "Crate::Code(-9)", value := .variant 1 (some (.num (-9)))
    view := ["match (v) {", "    Crate::Full(b) => { return \"v0 \" + big_text(b); }", "    Crate::Code(n) => { return \"v1 {n}\"; }", "}"] },
  { tag := "trio", type := "int[3]", family := .aggregate, ty := .array 3 .num, source := "[-70001, 12, 13]"
    value := .seq [.num (-70001), .num 12, .num 13], view := ["return \"<{v[0]} {v[1]} {v[2]}>\";"] },
  { tag := "grid", type := "long[2][3]", family := .aggregate, ty := .array 3 (.array 2 .num), source := "[[1, -5000000001], [3, 4], [5, 6]]"
    value := .seq [.seq [.num 1, .num (-5000000001)], .seq [.num 3, .num 4], .seq [.num 5, .num 6]]
    view := ["return \"<<{v[0][0]} {v[0][1]}> <{v[1][0]} {v[1][1]}> <{v[2][0]} {v[2][1]}>>\";"] },
  { tag := "words", type := "string[2]", family := .aggregate, ty := .array 2 .text, source := "[\"a\", \"bc\"]", value := .seq [.text "a", .text "bc"]
    view := ["return \"<{v[0].len()}:{v[0]} {v[1].len()}:{v[1]}>\";"] },
  { tag := "points", type := "Point[2]", family := .aggregate, ty := .array 2 pointTy, decls := [pointDecl, pointText]
    source := "[Point { x: 1, y: -2 }, Point { x: 3, y: 4 }]", value := .seq [.struct [.num 1, .num (-2)], .struct [.num 3, .num 4]]
    view := ["return \"<\" + point_text(v[0]) + \" \" + point_text(v[1]) + \">\";"] },
  { tag := "ints", type := "int[]", family := .slice, ty := .slice, source := "[-70001, 12]", value := .seq [.num (-70001), .num 12]
    view := ["string s = \"<\";", "for (int i = 0; i < v.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v[i]}\"; }", "return s + \">\";"] },
  { tag := "strings", type := "string[]", family := .slice, ty := .slice, source := "[\"a\", \"bc\"]", value := .seq [.text "a", .text "bc"]
    view := ["string s = \"<\";", "for (int i = 0; i < v.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v[i].len()}:{v[i]}\"; }", "return s + \">\";"] },
  { tag := "bigs", type := "Big[]", family := .slice, ty := .slice, decls := [bigDecl, bigText], source := s!"[{bigSource}]", value := .seq [bigValue]
    view := ["string s = \"<\";", "for (int i = 0; i < v.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + big_text(v[i]); }", "return s + \">\";"] } ]

/-- 別名を付けて使う型と、別名 -/
def aliases : List (String × String) :=
  [("long", "Meters"), ("double", "Ratio"), ("bool", "Flag"), ("string", "Label"), ("pointer", "Cursor"), ("color", "Paint"), ("point", "Spot"), ("big", "Parcel"), ("shape", "Figure"), ("trio", "Row"),
    ("words", "Names"), ("ints", "Items"), ("strings", "Lines")]

/-- 全ての型 -/
def kinds : List Kind :=
  plainKinds ++ aliases.filterMap fun (tag, name) => (plainKinds.find? (·.tag == tag)).map (·.renamed name)

/-- 名前で選んだ型 -/
def kind (tag : String) : Kind := (kinds.find? (·.tag == tag)).getD default

-- 型の名前は重ならない
#guard (dedup (kinds.map (·.tag))).length == kinds.length
-- 別名は、どれも、一覧にある型に付けている
#guard kinds.length == plainKinds.length + aliases.length
-- どの型でも、使う値はゼロ値と違う
#guard kinds.all fun k => k.given != k.zero
-- 表記の例
#guard (kind "deep").zero == "(0 (0 0: 0) <0 0 0> false <> 0)" && (kind "deep").given == "(-5 (5000000001 3:big -7) <1 -2 3> true <4 5> 13875591001684312064)"
#guard (kind "shape").zero == "v0 0" && (kind "slot").zero == "v0" && (kind "crate").zero == "v0 (0 0: 0)" && (kind "color").zero == "v0"
#guard (kind "grid").zero == "<<0 0> <0 0> <0 0>>" && (kind "strings").zero == "<>" && (kind "pointer").zero == "null"

end CmVerify.Gen.Zero
