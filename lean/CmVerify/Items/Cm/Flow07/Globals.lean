import CmVerify.Item
import CmVerify.Spec.GlobalInit.Test

/-!
# CM-FLOW-07 のうち、グローバル変数の初期化子を評価する時点

初期化子の種類ごとに、値がいつ揃うかを、前と後に宣言した別のグローバル変数の初期化子から読んで確かめる。

- 期待する値は、`Spec/GlobalInit.lean` の定義で求める
- `init_early_<種類>` は、前の初期化子、後の初期化子、`main` の3か所で、変数の値を読む
  - 定数だけの初期化子の値は、前の初期化子からも見える
  - 実行時の初期化子の変数は、前の初期化子からはゼロ値に見える
- `init_write_<種類>` は、前の初期化子の中で、その変数へ別の値を書き込む
  - 定数だけの初期化子の変数では残り、実行時の初期化子の変数では上書きされる
- どちらに読むかを文書が決めていない初期化子は、前の初期化子から見える値として、両方を認める
- 名前の `@` は、検査ごとに違う名前へ置き換える（同じプログラムに並べても重ならない）
-/

namespace CmVerify.Items.Cm.Flow07

open CmVerify.Spec.GlobalInit

/-- 初期化子の種類 -/
structure InitKind where
  name : String
  /-- 定数だけで決まる初期化子か（`none` は、文書が決めていないもの） -/
  fixed : Option Bool
  type : String
  init : String
  /-- 値を文字列にする補間（変数は `g@`） -/
  shown : String
  /-- 初期化子の値の表示 -/
  want : String
  /-- ゼロ値の表示（`none` は、文書が決めていないもの） -/
  zero : Option String
  /-- 前の初期化子で書き込む文と、書き込んだ値の表示 -/
  put : Option (String × String) := none
  /-- 前に置く宣言 -/
  decls : List String := []

/-- 数値などの1つの値の変数（書き込む値は、宣言の型にそろえる） -/
def scalar (name : String) (fixed : Option Bool) (type init want zero other : String) (decls : List String := []) (written : String := other) : InitKind :=
  { name, fixed, type, init, shown := "{g@}", want, zero := some zero, put := some ("g@ = " ++ other ++ ";", written), decls }

/-- 整数の変数（書き込む値は、`other` を宣言の型へ変換したもの） -/
def intKind (name : String) (fixed : Option Bool) (type init want : String) (decls : List String := []) : InitKind :=
  { name, fixed, type, init, shown := "{g@}", want, zero := some "0", put := some ("g@ = (5 as " ++ type ++ ");", "5"), decls }

def pointDecl2 : String := "struct Pt@ { int x; long y; }"
def pairDecls : List String := ["struct Pair@<A, B> { A a; B b; }", "typedef Two@ = Pair@<int, long>;"]
def shapeDecls : List String := ["enum Shape@ { Dot, Circle(int), Tail }",
  "string text@(Shape@ s) {\n    return match (s) {\n        Shape@::Circle(r) => \"circle {r}\",\n        Shape@::Dot => \"dot\",\n        Shape@::Tail => \"tail\",\n    };\n}"]
def baseDecl : String := "const int BASE@ = 42;"
def nameDecl : String := "const string NAME@ = \"name\";"
def makeDecl : String := "int make@() { return 42; }"
def cellDecl : String := "int a@ = 6;"

/-- リテラルを書いた、全ての型の変数 -/
def literalKinds : List InitKind :=
  [("int", "-7"), ("uint", "4000000000"), ("long", "-4294967298"), ("ulong", "18446744073709551615"), ("tiny", "-5"), ("utiny", "200"), ("short", "-300"), ("ushort", "60000"),
    ("isize", "-3"), ("usize", "3000000000")].map (fun (t, v) => intKind s!"literal_{t}" (some true) t v v) ++
  [("double", "2.5"), ("float", "1.5"), ("udouble", "2.5"), ("ufloat", "1.5")].map (fun (t, v) => scalar s!"literal_{t}" (some true) t v v "0" s!"(0.25 as {t})" [] "0.25") ++
  [scalar "literal_bool" (some true) "bool" "true" "true" "false" "false", scalar "literal_string" (some true) "string" "\"text\"" "text" "" "\"new\"" [] "new",
    { name := "literal_char", fixed := some true, type := "char", init := "'A'", shown := "{g@ as int}", want := "65", zero := some "0", put := some ("g@ = 'b';", "98") }]

/-- 定数の参照、演算、変換 -/
def constantKinds : List InitKind := [
  intKind "const_int" (some true) "int" "BASE@" "42" [baseDecl], scalar "const_string" (some true) "string" "NAME@" "name" "" "\"new\"" [nameDecl] "new",
  { name := "const_array", fixed := some true, type := "int[3]", init := "LIST@", shown := "{g@[0]} {g@[2]}", want := "4 6", zero := some "0 0", put := some ("g@[0] = 9;", "9 6"), decls := ["const int[3] LIST@ = [4, 5, 6];"] },
  { name := "const_struct", fixed := some true, type := "Pt@", init := "HOME@", shown := "{g@.x} {g@.y}", want := "4 5", zero := some "0 0", put := some ("g@.x = 9;", "9 5"), decls := [pointDecl2, "const Pt@ HOME@ = Pt@{x: 4, y: 5};"] },
  intKind "arithmetic" (some true) "long" "BASE@ * 2 + 1" "85" ["const long BASE@ = 42;"], intKind "minus" (some true) "int" "-BASE@" "-42" [baseDecl], intKind "complement" (some true) "int" "~BASE@" "-43" [baseDecl],
  intKind "bits" (some true) "int" "(BASE@ << 2) | (BASE@ & 3)" "170" [baseDecl], intKind "isize_steps" (some true) "isize" "PAGE@ * 2 - 1" "8191" ["const isize PAGE@ = 4096;"], intKind "usize_steps" (some true) "usize" "PAGE@ / 3" "1365" ["const usize PAGE@ = 4096;"],
  scalar "not" (some true) "bool" "!FLAG@" "true" "false" "false" ["const bool FLAG@ = false;"], scalar "compare" (some true) "bool" "BASE@ > 40" "true" "false" "false" [baseDecl],
  scalar "logic" (some true) "bool" "(BASE@ > 40) && !(BASE@ == 1)" "true" "false" "false" [baseDecl], scalar "compare_char" (some true) "bool" "MARK@ == 'q'" "true" "false" "false" ["const char MARK@ = 'q';"],
  scalar "double_steps" (some true) "double" "RATE@ * 4.0 - 1.0" "5" "0" "0.5" ["const double RATE@ = 1.5;"], intKind "ternary_int" (some true) "int" "BASE@ > 40 ? 11 : 22" "11" [baseDecl],
  scalar "ternary_string" (some true) "string" "BASE@ > 40 ? \"yes\" : \"no\"" "yes" "" "\"new\"" [baseDecl] "new",
  { name := "ternary_array", fixed := some true, type := "int[3]", init := "BASE@ > 40 ? [1, 2, 3] : [4, 5, 6]", shown := "{g@[0]} {g@[2]}", want := "1 3", zero := some "0 0", put := some ("g@[2] = 9;", "1 9"), decls := [baseDecl] },
  { name := "ternary_struct", fixed := some true, type := "Pt@", init := "BASE@ > 40 ? Pt@{x: 1, y: 2} : Pt@{x: 3, y: 4}", shown := "{g@.x} {g@.y}", want := "1 2", zero := some "0 0", put := some ("g@.y = (9 as long);", "1 9"), decls := [pointDecl2, baseDecl] },
  { name := "ternary_pointer", fixed := some true, type := "int*", init := "BASE@ > 40 ? (&a@) : (&b@)", shown := "{g@ == null}", want := "false", zero := some "true", put := some ("g@ = null as int*;", "true"), decls := [baseDecl, cellDecl, "int b@ = 7;"] },
  intKind "cast_narrow" (some true) "utiny" "300 as utiny" "44", intKind "cast_double" (some true) "int" "2.9 as int" "2", scalar "cast_int" (some true) "double" "7 as double" "7" "0" "0.5",
  { name := "cast_address", fixed := some true, type := "ushort*", init := "0xB8000 as ushort*", shown := "{g@ == null}", want := "false", zero := some "true", put := some ("g@ = null as ushort*;", "true") },
  { name := "cast_text", fixed := some true, type := "void*", init := "\"abc\" as void*", shown := "{g@ == null}", want := "false", zero := some "true", put := some ("g@ = null as void*;", "true") },
  { name := "null", fixed := some true, type := "int*", init := "null", shown := "{g@ == null}", want := "true", zero := some "true", put := some ("g@ = &a@;", "false"), decls := [cellDecl] },
  { name := "address", fixed := some true, type := "int*", init := "&a@", shown := "{g@ == null}", want := "false", zero := some "true", put := some ("g@ = null as int*;", "true"), decls := [cellDecl] }]

/-- 配列と構造体のリテラル -/
def aggregateKinds : List InitKind := [
  { name := "array", fixed := some true, type := "int[3]", init := "[7, 8, 9]", shown := "{g@[0]} {g@[2]}", want := "7 9", zero := some "0 0", put := some ("g@[0] = 5;", "5 9") },
  { name := "array_short", fixed := some true, type := "int[4]", init := "[7, 8]", shown := "{g@[0]} {g@[1]} {g@[2]} {g@[3]}", want := "7 8 0 0", zero := some "0 0 0 0", put := some ("g@[3] = 5;", "7 8 0 5") },
  { name := "array_string", fixed := some true, type := "string[2]", init := "[NAME@, \"z\"]", shown := "{g@[0]}{g@[1]}", want := "namez", zero := some "", put := some ("g@[1] = \"y\";", "namey"), decls := [nameDecl] },
  { name := "array_nested", fixed := some true, type := "int[2][2]", init := "[[1, 2], [3, 4]]", shown := "{g@[0][1]} {g@[1][0]}", want := "2 3", zero := some "0 0", put := some ("g@[1][0] = 5;", "2 5") },
  { name := "array_struct", fixed := some true, type := "Pt@[2]", init := "[Pt@{x: 1, y: 2}, Pt@{x: 3}]", shown := "{g@[0].y} {g@[1].x} {g@[1].y}", want := "2 3 0", zero := some "0 0 0", put := some ("g@[1].y = (5 as long);", "2 3 5"), decls := [pointDecl2] },
  { name := "array_generic", fixed := some true, type := "Two@[2]", init := "[Two@{a: 1, b: 2}, Two@{a: 3, b: 4294967298}]", shown := "{g@[0].b} {g@[1].b}", want := "2 4294967298", zero := some "0 0", decls := pairDecls },
  { name := "struct", fixed := some true, type := "Pt@", init := "Pt@{x: 1, y: -2}", shown := "{g@.x} {g@.y}", want := "1 -2", zero := some "0 0", put := some ("g@.y = (5 as long);", "1 5"), decls := [pointDecl2] },
  { name := "struct_short", fixed := some true, type := "Pt@", init := "{x: 1}", shown := "{g@.x} {g@.y}", want := "1 0", zero := some "0 0", put := some ("g@.y = (5 as long);", "1 5"), decls := [pointDecl2] },
  { name := "struct_nested", fixed := some true, type := "Out@", init := "Out@{h: 3, p: Pt@{x: 1, y: -2}, a: [5, 6]}", shown := "{g@.h} {g@.p.y} {g@.a[1]}", want := "3 -2 6", zero := some "0 0 0", put := some ("g@.p.y = (5 as long);", "3 5 6"), decls := [pointDecl2, "struct Out@ { tiny h; Pt@ p; int[2] a; }"] },
  { name := "struct_generic", fixed := some true, type := "Two@", init := "Two@{a: 1, b: 4294967298}", shown := "{g@.a} {g@.b}", want := "1 4294967298", zero := some "0 0", put := some ("g@.a = 5;", "5 4294967298"), decls := pairDecls },
  { name := "struct_pointer", fixed := some true, type := "Ref@", init := "Ref@{p: &a@, n: 2}", shown := "{g@.p == null} {g@.n}", want := "false 2", zero := some "true 0", put := some ("g@.n = 5;", "false 5"), decls := ["struct Ref@ { int* p; int n; }", cellDecl] }]

/-- 実行時に評価する初期化子 -/
def runtimeKinds : List InitKind := [
  intKind "call" (some false) "int" "make@()" "42" [makeDecl], scalar "call_string" (some false) "string" "word@()" "made" "" "\"new\"" ["string word@() { return \"made\"; }"] "new",
  { name := "call_struct", fixed := some false, type := "Pt@", init := "make@()", shown := "{g@.x} {g@.y}", want := "1 2", zero := some "0 0", put := some ("g@.x = 5;", "5 0"), decls := [pointDecl2, "Pt@ make@() { return Pt@{x: 1, y: 2}; }"] },
  intKind "call_steps" (some false) "long" "make@() * 2 + 1" "85" ["long make@() { return 42; }"],
  { name := "call_element", fixed := some false, type := "int[2]", init := "[make@(), 3]", shown := "{g@[0]} {g@[1]}", want := "42 3", zero := some "0 0", put := some ("g@[1] = 5;", "0 5"), decls := [makeDecl] },
  { name := "call_field", fixed := some false, type := "Pt@", init := "Pt@{x: 3, y: make@()}", shown := "{g@.x} {g@.y}", want := "3 42", zero := some "0 0", put := some ("g@.x = 5;", "5 0"), decls := [pointDecl2, "long make@() { return 42; }"] },
  intKind "method" (some false) "int" "p@.sum()" "3" [pointDecl2, "impl Pt@ {\n    int sum() { return self.x + (self.y as int); }\n}", "Pt@ p@ = Pt@{x: 1, y: 2};"],
  { name := "slice", fixed := some false, type := "int[]", init := "[7, 8, 9]", shown := "{g@.len()}", want := "3", zero := some "0", put := some ("g@.push(5);", "1") },
  { name := "slice_empty", fixed := some false, type := "int[]", init := "[]", shown := "{g@.len()}", want := "0", zero := some "0", put := some ("g@.push(5);", "1") },
  { name := "slice_field", fixed := some false, type := "Bag@", init := "Bag@{n: 4, v: [1, 2, 3]}", shown := "{g@.n} {g@.v.len()}", want := "4 3", zero := some "0 0", put := some ("g@.n = 5;", "5 0"), decls := ["struct Bag@ { int n; int[] v; }"] },
  intKind "global" (some false) "int" "a@" "6" [cellDecl], intKind "global_steps" (some false) "int" "a@ + 1" "7" [cellDecl], intKind "global_field" (some false) "long" "p@.y" "2" [pointDecl2, "Pt@ p@ = Pt@{x: 1, y: 2};"],
  intKind "global_element" (some false) "int" "t@[1]" "5" ["int[2] t@ = [4, 5];"], intKind "global_ternary" (some false) "int" "a@ > 5 ? 11 : 22" "11" [cellDecl],
  { name := "address_element", fixed := some false, type := "int*", init := "&t@[1]", shown := "{g@ == null}", want := "false", zero := some "true", decls := ["int[2] t@ = [4, 5];"] },
  { name := "address_field", fixed := some false, type := "long*", init := "&p@.y", shown := "{g@ == null}", want := "false", zero := some "true", decls := [pointDecl2, "Pt@ p@ = Pt@{x: 1, y: 2};"] },
  scalar "join" (some false) "string" "\"a\" + \"b\"" "ab" "" "\"new\"" [] "new", scalar "join_const" (some false) "string" "NAME@ + \"!\"" "name!" "" "\"new\"" [nameDecl] "new",
  scalar "text_less" (some false) "bool" "\"a\" < \"b\"" "true" "false" "false", scalar "text_equal" (some false) "bool" "NAME@ == \"name\"" "true" "false" "false" [nameDecl],
  scalar "pointer_equal" (some false) "bool" "&a@ == &a@" "true" "false" "false" [cellDecl], scalar "pointer_number" (some false) "bool" "(&a@ as usize) != 0" "true" "false" "false" [cellDecl],
  scalar "not_a_number" (some false) "bool" "(0.0 / 0.0) != (0.0 / 0.0)" "true" "false" "false",
  { name := "function", fixed := some false, type := "Fn@", init := "twice@", shown := "{g@ == null}", want := "false", zero := some "true", decls := ["typedef Fn@ = int*(int);", "int twice@(int x) { return x * 2; }"] },
  { name := "lambda", fixed := some false, type := "Fn@", init := "(int x) => x * 3", shown := "{g@ == null}", want := "false", zero := some "true", decls := ["typedef Fn@ = int*(int);"] },
  { name := "payload", fixed := some false, type := "Shape@", init := "Shape@::Circle(4)", shown := "{text@(g@)}", want := "circle 4", zero := some "dot", put := some ("g@ = Shape@::Tail;", "tail"), decls := shapeDecls },
  { name := "payload_unit", fixed := some false, type := "Shape@", init := "Shape@::Tail", shown := "{text@(g@)}", want := "tail", zero := some "dot", put := some ("g@ = Shape@::Circle(9);", "circle 9"), decls := shapeDecls },
  { name := "option_some", fixed := some false, type := "Opt@", init := "Option::Some(4)", shown := "{g@.unwrap_or(9)}", want := "4", zero := none, put := some ("g@ = Option::Some(5);", "5"), decls := ["typedef Opt@ = Option<int>;"] },
  { name := "option_none", fixed := some false, type := "Opt@", init := "Option::None", shown := "{g@.unwrap_or(9)}", want := "9", zero := none, put := some ("g@ = Option::Some(5);", "5"), decls := ["typedef Opt@ = Option<int>;"] },
  { name := "field_generic", fixed := some false, type := "Out@", init := "Out@{h: 3, p: Pair@<int, int>{a: 1, b: 2}}", shown := "{g@.h}", want := "3", zero := some "0", put := some ("g@.h = 5;", "5"), decls := ["struct Pair@<A, B> { A a; B b; }", "struct Out@ { int h; Pair@<int, int> p; }"] },
  { name := "interface", fixed := some false, type := "Named@", init := "dog@", shown := "{g@.id()}", want := "8", zero := none, decls := ["interface Named@ { int id(); }", "struct Dog@ { int n; }", "impl Dog@ for Named@ {\n    int id() { return self.n; }\n}", "Dog@ dog@ = Dog@{n: 8};"] }]

/-- 型の異なる整数を混ぜた演算（文書は、実行時の値が最適化レベルで変わりうる組だけを、実行時の評価にしている） -/
def mixedKinds : List InitKind :=
  let forms : List (String × Bool × List String × String × String) := [
    ("div", false, ["const int BASE@ = 42;", "const isize STEP@ = 4;"], "BASE@ / STEP@", "10"), ("rem", false, ["const int BASE@ = 42;", "const usize STEP@ = 4;"], "BASE@ % STEP@", "2"),
    ("shift", false, ["const uint BASE@ = 42;", "const usize STEP@ = 2;"], "BASE@ << STEP@", "168"), ("twice_int", false, ["const int BASE@ = 42;", "const usize STEP@ = 2;"], "(BASE@ + STEP@) * 3", "132"),
    ("twice_long", false, ["const long BASE@ = 42;", "const ulong STEP@ = 2;"], "(BASE@ + STEP@) / 4", "11"), ("twice_usize", false, ["const usize BASE@ = 42;", "const long STEP@ = 2;"], "(BASE@ - STEP@) / 4", "10"),
    ("add", true, ["const int BASE@ = 42;", "const isize STEP@ = 4;"], "BASE@ + STEP@", "46"), ("twice_free", true, ["const long BASE@ = 42;", "const usize STEP@ = 4;"], "(BASE@ + STEP@) * 2", "92")]
  forms.flatMap fun (n, fixed, decls, e, v) => [
    { name := s!"mixed_element_{n}", fixed := some fixed, type := "long[2]", init := s!"[{e}, 1]", shown := "{g@[0]} {g@[1]}", want := s!"{v} 1", zero := some "0 0", put := some ("g@[1] = (5 as long);", if fixed then s!"{v} 5" else "0 5"), decls },
    { name := s!"mixed_field_{n}", fixed := some fixed, type := "Pt@", init := "Pt@{x: 1, y: " ++ e ++ "}", shown := "{g@.x} {g@.y}", want := s!"1 {v}", zero := some "0 0", put := some ("g@.x = 5;", if fixed then s!"5 {v}" else "5 0"), decls := pointDecl2 :: decls }]

/-- 値が揃う時点を文書が決めていない初期化子 -/
def openKinds : List InitKind := [
  { name := "enum_plain", fixed := none, type := "Hue@", init := "Hue@::Blue", shown := "{g@ as int}", want := "2", zero := some "0", decls := ["enum Hue@ { Red, Green, Blue }"] },
  { name := "enum_number", fixed := none, type := "int", init := "Hue@::Blue as int", shown := "{g@}", want := "2", zero := some "0", decls := ["enum Hue@ { Red, Green, Blue }"] },
  { name := "macro", fixed := none, type := "int", init := "LIMIT@ + 1", shown := "{g@}", want := "8", zero := some "0", decls := ["macro int LIMIT@ = 7;"] },
  { name := "size", fixed := none, type := "int", init := "sizeof(long) as int", shown := "{g@}", want := "8", zero := some "0" },
  { name := "match_const", fixed := none, type := "int", init := "match (BASE@) { 42 => 1, _ => 2 }", shown := "{g@}", want := "1", zero := some "0", decls := [baseDecl] },
  { name := "mixed_scalar", fixed := none, type := "isize", init := "BASE@ / STEP@", shown := "{g@}", want := "10", zero := some "0", decls := [baseDecl, "const isize STEP@ = 4;"] }]

def initKinds : List InitKind := literalKinds ++ constantKinds ++ aggregateKinds ++ runtimeKinds ++ mixedKinds ++ openKinds

/-- 種類の変数の、定義での初期化子 -/
def InitKind.model (k : InitKind) (fixed : Bool) : Init String := if fixed then .fixed k.want else .run fun s => (s, k.want)

/-- 変数の番号が `1` のときの、評価する前の表示 -/
def InitKind.zeros (k : InitKind) : Vals String := fun i => if i = 1 then k.zero.getD "" else ""

def InitKind.common (k : InitKind) : List String := k.decls ++ ["string show@() { return \"" ++ k.shown ++ "\"; }"]

/-- 前と後の初期化子から読む検査 -/
def InitKind.early (k : InitKind) : ExecCase :=
  let read : Init String := .run fun s => (s, s 1)
  let seen := fun (fixed : Bool) => (List.range 3).map (atEntry k.zeros [read, k.model fixed, read]).vals
  let run := seen (k.fixed.getD false)
  let before := match k.zero, k.fixed with
    | none, _ => []
    | some _, some _ => [Line.exact (run.getD 0 "") "前の初期化子が読んだ値"]
    | some _, none => [Line.unspec "ゼロ値か、初期化子の値" (fun t => t == run.getD 0 "" || t == (seen true).getD 0 "") "前の初期化子が読んだ値"]
  let fill := fun (l : String) => l.replace "@" s!"_early_{k.name}"
  { name := s!"init_early_{k.name}"
    decls := (k.common ++ (if k.zero.isSome then ["string first@ = show@();"] else []) ++ [s!"{k.type} g@ = {k.init};", "string last@ = show@();"]).map fill
    body := ((if k.zero.isSome then ["println(\"{first@}\");"] else []) ++ ["println(\"{last@}\");", "println(\"{show@()}\");"]).map fill
    expect := before ++ [Line.exact (run.getD 2 "") "後の初期化子が読んだ値", Line.exact (run.getD 1 "") "`main` で読んだ値"] }

/-- 前の初期化子の中で書き込む検査 -/
def InitKind.write (k : InitKind) (text left : String) : ExecCase :=
  let put : Init String := .run fun s => (store s 1 left, "1")
  let run := (List.range 2).map (atEntry k.zeros [put, k.model (k.fixed.getD false)]).vals
  let fill := fun (l : String) => l.replace "@" s!"_write_{k.name}"
  { name := s!"init_write_{k.name}"
    decls := (k.common ++ ["int put@() {\n    " ++ text ++ "\n    return 1;\n}", "int first@ = put@();", s!"{k.type} g@ = {k.init};"]).map fill
    body := ["println(\"{first@}\");", "println(\"{show@()}\");"].map fill
    expect := [Line.exact (run.getD 0 "") "書き込んだ初期化子の値", Line.exact (run.getD 1 "") "`main` で読んだ値"] }

def initCases : List ExecCase := initKinds.map (·.early) ++ initKinds.filterMap fun k => k.put.map fun (text, left) => k.write text left

end CmVerify.Items.Cm.Flow07
