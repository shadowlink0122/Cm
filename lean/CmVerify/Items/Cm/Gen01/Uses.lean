import CmVerify.Items.Cm.Gen01.Infer

/-!
# CM-GEN-01 の、実引数の書き方と、結果を使う場所の検査

- `from_`: 実引数の式の種類（変数、フィールド、要素、ポインタの先、演算の結果、関数の戻り値、別のジェネリック関数の結果など）
- `into_`: 呼び出しの結果を使う場所（宣言、代入、演算、条件、添字、フィールドの読み出し、補間、実引数、`return`、リテラルの中など）
- `print_`: ジェネリック関数の本体の中での、型パラメータの値の出力
- `bytes_`: ジェネリック関数の本体の中での、`__sizeof__(T)` を使う計算
- `order_`: 実引数の副作用が、型引数の推論で増えたり消えたりしない
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic

/-! ## 実引数の式 -/

/-- 実引数の式の検査に使う宣言 -/
def sourceDecls : List String := [
  sameDecl, secondDecl, boxDecl, pairDecl, "struct Spot { int x; long y; }", "struct Holder { long v; string s; Spot spot; long[2] row; }",
  "enum Tone { Do = 3, Re = 10 }", "enum Shape { Dot, Circle(long) }",
  fn "long radius(Shape s)" ["match (s) {", "    Shape::Circle(r) => { return r; }", "    Shape::Dot => { return 0; }", "}", "return -1;"], "long g_long = 7000000001;", "const long LIMIT = 7000000002;",
  "long give_long(int n) { return 7000000003 + n; }", "string give_text() { return \"given\"; }", "Spot give_spot() { return Spot{x: 4, y: 7000000004}; }" ]

/-- `r = same(<式>)` の検査（型、準備の文、式、出力の補間、行） -/
def fromCase (name ty : String) (setup : List String) (arg : String) (view : String) (expect : String) : ExecCase :=
  written s!"from_{name}" sourceDecls (setup ++ [s!"{ty} r = same({arg});", say view]) [expect]

def fromCases : List ExecCase := [
  fromCase "variable" "long" ["long a = 7000000010;"] "a" "{r}" "7000000010",
  fromCase "global" "long" [] "g_long" "{r}" "7000000001",
  fromCase "constant" "long" [] "LIMIT" "{r}" "7000000002",
  fromCase "field" "long" ["Holder h;", "h.v = 7000000011;"] "h.v" "{r}" "7000000011",
  fromCase "nested_field" "long" ["Holder h;", "h.spot = Spot{x: 1, y: 7000000012};"] "h.spot.y" "{r}" "7000000012",
  fromCase "struct_field" "Spot" ["Holder h;", "h.spot = Spot{x: 1, y: 7000000013};"] "h.spot" "{r.x} {r.y}" "1 7000000013",
  fromCase "field_element" "long" ["Holder h;", "h.row[1] = 7000000014;"] "h.row[1]" "{r}" "7000000014",
  fromCase "element" "long" ["long[3] xs = [1, 7000000015, 3];", "int i = 1;"] "xs[i]" "{r}" "7000000015",
  fromCase "slice_element" "string" ["string[] xs = [\"a\", \"bc\"];", "int i = 1;"] "xs[i]" "{r}" "bc",
  fromCase "deref" "long" ["long a = 7000000016;", "long* p = &a;"] "*p" "{r}" "7000000016",
  fromCase "arrow" "long" ["Spot s = Spot{x: 1, y: 7000000017};", "Spot* p = &s;"] "p->y" "{r}" "7000000017",
  fromCase "struct_deref" "Spot" ["Spot s = Spot{x: 2, y: 7000000018};", "Spot* p = &s;"] "*p" "{r.x} {r.y}" "2 7000000018",
  fromCase "address" "long*" ["long a = 7000000019;"] "&a" "{*r}" "7000000019",
  fromCase "call" "long" [] "give_long(5)" "{r}" "7000000008",
  fromCase "text_call" "string" [] "give_text()" "{r} {r.len()}" "given 5",
  fromCase "struct_call" "Spot" [] "give_spot()" "{r.x} {r.y}" "4 7000000004",
  fromCase "struct_call_field" "long" [] "give_spot().y" "{r}" "7000000004",
  fromCase "sum" "long" ["long a = 7000000000;", "int b = 20;"] "a + b" "{r}" "7000000020",
  fromCase "negative" "long" ["long a = 7000000021;"] "-a" "{r}" "-7000000021",
  fromCase "comparison" "bool" ["long a = 7000000022;"] "a > 1" "{r}" "true",
  fromCase "logic" "bool" ["bool a = true;", "bool b = false;"] "a && !b" "{r}" "true",
  fromCase "cast" "long" ["int a = 23;"] "a as long" "{r}" "23",
  fromCase "narrow_cast" "tiny" ["long a = 1000;"] "a as tiny" "{r}" "-24",
  fromCase "ternary" "long" ["bool c = false;", "long a = 1;", "long b = 7000000024;"] "c ? a : b" "{r}" "7000000024",
  fromCase "concat" "string" ["string a = \"ab\";"] "a + \"cd\"" "{r} {r.len()}" "abcd 4",
  fromCase "interpolated" "string" ["int a = 25;"] "\"n={a}\"" "{r} {r.len()}" "n=25 4",
  fromCase "enum_member" "Tone" [] "Tone::Re" "{r as int}" "10",
  fromCase "variant" "Shape" [] "Shape::Circle(7000000026)" "{radius(r)}" "7000000026",
  fromCase "literal_int" "int" [] "27" "{r}" "27",
  fromCase "literal_text" "string" [] "\"lit\"" "{r} {r.len()}" "lit 3",
  fromCase "literal_bool" "bool" [] "true" "{r}" "true",
  fromCase "literal_char" "char" [] "'z'" "{r as int}" "122",
  fromCase "literal_struct" "Spot" [] "Spot{x: 5, y: 7000000028}" "{r.x} {r.y}" "5 7000000028",
  fromCase "generic_literal" "Box<long>" [] "Box<long>{v: 7000000029}" "{r.v}" "7000000029",
  fromCase "nested_call" "long" ["long a = 7000000030;"] "same(second(1, same(a)))" "{r}" "7000000030",
  fromCase "nested_given" "long" ["int a = 31;"] "same<long>(second<long>(a, a))" "{r}" "31",
  fromCase "assignment" "long" ["long a = 1;", "long b = 7000000032;"] "a = b" "{r} {a}" "7000000032 7000000032",
  fromCase "size" "uint" ["long a = 1;"] "__sizeof__(a) as uint" "{r}" "8" ]

/-! ## メソッドの中の実引数 -/

def cellDecl : String := "struct Cell { long v; Spot spot; }"
def cellImpl : String := "\n".intercalate [
  "impl Cell {", "    long own() { return same(self.v); }", "    long pick_own(long other) { return second(other, self.v); }", "    Spot own_spot() { return same(self.spot); }",
  "    void swap_own(long* p) { swap_at(&self.v, p); }", "}"]

def methodCases : List ExecCase := [
  written "from_self_field" [spotDecl, cellDecl, sameDecl, secondDecl, swapDecl, cellImpl]
    ["Cell c;", "c.v = 7000000040;", "c.spot = Spot{x: 6, y: 7000000041};", "Spot s = c.own_spot();", say "{c.own()} {c.pick_own(1)} {s.x} {s.y}"] ["7000000040 7000000040 6 7000000041"],
  written "from_self_address" [spotDecl, cellDecl, sameDecl, secondDecl, swapDecl, cellImpl]
    ["Cell c;", "c.v = 7000000042;", "long other = 7000000043;", "c.swap_own(&other);", say "{c.v} {other}"] ["7000000043 7000000042"],
  written "from_self" ["struct Item { long a; long b; }", sameDecl, "impl Item {\n    Item copy() { return same(self); }\n}"]
    ["Item i = Item{a: 7000000044, b: 7000000045};", "Item j = i.copy();", say "{j.a} {j.b}"] ["7000000044 7000000045"] ]

/-! ## 結果を使う場所 -/

def usedDecls : List String := [
  sameDecl, secondDecl, atDecl, boxDecl, "struct Spot { int x; long y; }", "impl Spot {\n    long sum(int n) { return self.y + self.x + n; }\n}",
  "enum Tone { Do = 3, Re = 10 }", "long twice(long n) { return n * 2; }", "<T> T* pick_ref(bool c, T* a, T* b) {\n    if (c) { return a; }\n    return b;\n}" ]

def intoCase (name : String) (extra setup : List String) (statements : List String) (expect : List String) : ExecCase :=
  written s!"into_{name}" (usedDecls ++ extra) (setup ++ statements) expect

def intoCases : List ExecCase :=
  let a := "long a = 7000000100;"
  let s := "Spot s = Spot{x: 3, y: 7000000200};"
  [ intoCase "auto" [] [a] ["auto r = same(a);", "r = r + 1;", say "{r}"] ["7000000101"],
    intoCase "const" [] [a] ["const long r = same(a);", say "{r}"] ["7000000100"],
    intoCase "assign" [] [a] ["long r = 1;", "r = same(a);", say "{r}"] ["7000000100"],
    intoCase "compound" [] [a] ["long r = 5;", "r += same(a);", "r -= second(a, 2);", say "{r}"] ["7000000103"],
    intoCase "field" [] [a] ["Spot t;", "t.x = same(9);", "t.y = same(a);", say "{t.x} {t.y}"] ["9 7000000100"],
    intoCase "element" [] [a] ["long[3] xs;", "xs[0] = 1;", "xs[1] = same(a);", "xs[2] = 3;", say "{xs[0]} {xs[1]} {xs[2]}"] ["1 7000000100 3"],
    intoCase "deref" [] [a] ["long b = 1;", "long* p = &b;", "*p = same(a);", say "{b}"] ["7000000100"],
    intoCase "arithmetic" [] [a] ["long r = same(a) + second(1, 2) * 3 - same(a) / 7;", say "{r}"] [toString (7000000100 + 6 - (7000000100 : Int) / 7)],
    intoCase "comparison" [] [a] ["bool r = same(a) > same(7000000099) && same(a) == a;", say "{r}"] ["true"],
    intoCase "condition" [] [a] ["if (same(a) == 7000000100) { println(\"then\"); } else { println(\"else\"); }", "if (same(false)) { println(\"then\"); } else { println(\"else\"); }"] ["then", "else"],
    intoCase "loop" [] [] ["int n = 0;", "while (same(n) < same(3)) { n++; }", "for (int i = same(10); i < same(12); i = same(i + 1)) { n += i; }", say "{n}"] ["24"],
    intoCase "ternary" [] [a] ["long r = same(true) ? same(a) : 1;", "long q = same(false) ? 1 : second(2, a);", say "{r} {q}"] ["7000000100 7000000100"],
    intoCase "index" [] [] ["long[] xs = [11, 7000000012, 13];", say "{xs[same(1)]} {at(xs, same(2))}"] ["7000000012 13"],
    intoCase "member" [] [s] [say "{same(s).y} {second(s, s).x}", "long r = same(s).y + 1;", say "{r}"] ["7000000200 3", "7000000201"],
    intoCase "method" [] [s] ["long r = same(s).sum(5);", say "{r} {same(s).sum(1)}"] ["7000000208 7000000204"],
    intoCase "interpolation" [] [a] [say "{same(a)} {same(1.5)} {same(true)} [{same(a) + 1}]"] ["7000000100 1.5 true [7000000101]"],
    intoCase "print" [] [a, "string t = \"txt\";"] ["println(same(a));", "println(same(t));", "println(same(true));", "println(same(2.5));"] ["7000000100", "txt", "true", "2.5"],
    intoCase "concat" [] [a, "string t = \"txt\";"] ["string r = same(t) + \"-\" + same(t);", say "{r}"] ["txt-txt"],
    intoCase "argument" [] [a] ["long r = twice(same(a));", say "{r} {twice(second(1, a))}"] ["14000000200 14000000200"],
    intoCase "return" ["long outer(long n) { return second(1, n); }", "string outer_text(string t) { return same(t); }"] [a, "string t = \"qr\";"] [say "{outer(a)} {outer_text(t)}"] ["7000000100 qr"],
    intoCase "statement" ["int g_calls = 0;", "<T> T counted(T a) { g_calls = g_calls + 1; return a; }"] [a] ["counted(a);", "counted(1.5);", say "{g_calls}"] ["2"],
    intoCase "struct_literal" [] [a] ["Spot t = Spot{x: same(4), y: same(a)};", say "{t.x} {t.y}"] ["4 7000000100"],
    intoCase "array_literal" [] [a] ["long[3] xs = [same(a), 2, second(1, a)];", say "{xs[0]} {xs[1]} {xs[2]}"] ["7000000100 2 7000000100"],
    intoCase "slice_literal" [] [a] ["long[] xs = [same(a), same(a) + 1];", say "{xs.len()} {xs[0]} {xs[1]}"] ["2 7000000100 7000000101"],
    intoCase "push" [] [a] ["long[] xs;", "xs.push(same(a));", "xs.push(second(1, a));", say "{xs.len()} {xs[0]} {xs[1]}"] ["2 7000000100 7000000100"],
    intoCase "variant" ["enum Shape { Dot, Circle(long) }"] [a] ["Shape o = Shape::Circle(same(a));", "match (o) {", "    Shape::Circle(r) => { println(\"{r}\"); }", "    Shape::Dot => { println(\"dot\"); }", "}"] ["7000000100"],
    intoCase "match" ["enum Shape { Dot, Circle(long) }"] [a] ["Shape o = Shape::Circle(a);", "match (same(o)) {", "    Shape::Circle(r) => { println(\"{r}\"); }", "    Shape::Dot => { println(\"dot\"); }", "}"] ["7000000100"],
    intoCase "switch" [] [] ["switch (same(2)) {", "    case(1) { println(\"one\"); }", "    case(2) { println(\"two\"); }", "    else { println(\"other\"); }", "}"] ["two"],
    intoCase "pointer" [] [a, "long b = 2;"] ["*pick_ref(false, &a, &b) = 7000000300;", "long* p = pick_ref(true, &a, &b);", "*p = *p + 1;", say "{a} {b}"] ["7000000101 7000000300"],
    intoCase "cast" [] [a] ["int r = same(a) as int;", "double d = same(3) as double;", say "{r} {d / 2}"] [toString (7000000100 - 2 * 4294967296 : Int) ++ " 1.5"],
    intoCase "size" [] [a] [say "{__sizeof__(same(a))} {__sizeof__(same(1 as tiny))}"] ["8 1"] ]

/-! ## 本体の中の出力 -/

/-- 本体で値を出力する関数の、書き方ごとの検査 -/
def printCases : List ExecCase :=
  let kinds : List (Kind × String × String) := [
    (int, "-5", "-5"), (long, "7000000400", "7000000400"), (ulong, "(18000000000000000000 as ulong)", "18000000000000000000"), (tiny, "(-7 as tiny)", "-7"),
    (bool, "true", "true"), (char, "'q'", "q"), (double, "2.5", "2.5"), (float, "(1.5 as float)", "1.5"), (text, "\"txt\"", "txt")]
  let ways : List (String × List String × (String → List String)) := [
    ("interpolation", ["println(\"<{v}>\");"], fun t => [s!"<{t}>"]), ("print", ["print(v);", "println(\"\");"], fun t => [t]),
    ("println", ["println(v);"], fun t => [t]), ("concat", ["string s = \"<\" + v;", "println(s + \">\");"], fun t => [s!"<{t}>"]) ]
  ways.flatMap fun (way, body, shown) => kinds.map fun (k, value, t) =>
    written s!"print_{way}_{k.tag}" [fn "<T> void show(T v)" body] [s!"{k.ty} a = {value};", "show(a);"] (shown t)

/-! ## 本体の中の `__sizeof__(T)` の計算 -/

/-- `n` を `10` にした計算（式と、`T` の大きさから求める値） -/
def bytesForms : List (String × String × (Nat → Nat)) := [
  ("count_first", "n * __sizeof__(T) + 16", fun s => 10 * s + 16), ("product", "__sizeof__(T) * n", fun s => s * 10), ("sum", "__sizeof__(T) + n", fun s => s + 10),
  ("quotient", "n / __sizeof__(T)", fun s => 10 / s), ("shift", "__sizeof__(T) << 3", fun s => s * 8), ("converted", "(__sizeof__(T) as ulong) * n + 16", fun s => s * 10 + 16),
  ("keyword", "sizeof(T) * n", fun s => s * 10), ("pointer", "__sizeof__(T*) * n", fun _ => 80), ("sum_more", "__sizeof__(T) + n + 1", fun s => s + 11), ("product_more", "__sizeof__(T) * n + __sizeof__(T)", fun s => s * 11) ]

def bytesCases : List ExecCase :=
  bytesForms.map (fun (tag, form, value) =>
    written s!"bytes_{tag}" [s!"<T> ulong bytes_{tag}(T a, int n) \{ return {form}; }"] ["long l = 5;", "tiny t = 5 as tiny;", say (hole s!"bytes_{tag}(l, 10)" ++ " " ++ hole s!"bytes_{tag}(t, 10)")]
      [s!"{value 8} {value 1}"]) ++ [
  written "bytes_stored" [fn "<A, B> ulong bytes_stored(A a, B b, int n)" ["ulong x = __sizeof__(A);", "ulong y = __sizeof__(B);", "return x * n + y;"]]
    ["long l = 5;", "tiny t = 5 as tiny;", say "{bytes_stored(l, t, 10)} {bytes_stored(t, l, 10)}"] ["81 18"],
  written "bytes_two" ["<A, B> ulong bytes_two(A a, B b) { return __sizeof__(A) + __sizeof__(B); }"] ["long l = 5;", "tiny t = 5 as tiny;", say "{bytes_two(l, t)} {bytes_two(t, l)} {bytes_two(l, l)}"] ["9 9 16"],
  written "bytes_equal" ["<T> bool bytes_equal(T a) { return __sizeof__(T) == 8; }"] ["long l = 5;", "tiny t = 5 as tiny;", say "{bytes_equal(l)} {bytes_equal(t)}"] ["true false"],
  written "bytes_compare" ["<T> bool bytes_compare(T a) { return __sizeof__(T) * 2 > 10; }"] ["long l = 5;", "tiny t = 5 as tiny;", say "{bytes_compare(l)} {bytes_compare(t)}"] ["true false"] ]

/-! ## 実引数の副作用 -/

def orderDecls : List String := [
  secondDecl, swapDecl, "int g_step = 0;", "long next_long() { g_step = g_step + 1; return 7000000500 + g_step; }", "int next_int() { g_step = g_step + 10; return g_step; }" ]

def orderCases : List ExecCase := [
  written "order_once" orderDecls ["g_step = 0;", "long r = second(1, next_long());", say "{r} {g_step}"] ["7000000501 1"],
  written "order_literal_first" orderDecls ["g_step = 0;", "long r = second(next_long(), 5);", say "{r} {g_step}"] ["5 1"],
  written "order_increment" orderDecls ["long i = 7000000600;", "long r = second(1, i++);", "long q = second(1, ++i);", say "{r} {q} {i}"] ["7000000600 7000000602 7000000602"],
  written "order_converted" orderDecls ["g_step = 0;", "double d = 0.5;", "double r = second(d, next_int());", say "{r} {g_step}"] ["10 10"],
  written "order_given" orderDecls ["g_step = 0;", "long r = second<long>(1, next_int());", say "{r} {g_step}"] ["10 10"] ]

end CmVerify.Items.Cm.Gen01
