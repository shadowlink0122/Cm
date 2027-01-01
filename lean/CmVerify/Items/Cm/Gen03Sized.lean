import CmVerify.Gen.Batches

/-!
# CM-GEN-03 への追加: ジェネリックな入れ物は、中に入れる構造体の大きさを、フィールドの型によらず正しく求める

ジェネリックなenumのペイロード、ジェネリック関数の中のスライス、ジェネリック構造体のフィールドなどに、構造体の値を入れて取り出し、全てのフィールドが残ることを確かめる。
入れ物の領域の大きさは、型引数を置き換えた後に、フィールドの型から計算し直すので、型の種類ごとに、計算を誤ることがある。

- 検査の名前は `sized_<フィールドの型>_<direct|alias>_<入れ物>` である
- フィールドの型は、直接書く形（`direct`）と、`typedef` の別名で書く形（`alias`）を、どちらも確かめる
- 構造体は、同じ型の2つのフィールドと、最後の `tiny` のフィールドを持つので、後ろのフィールドの位置のずれと、後ろの欠けが、どちらも出力に現れる
  - 先頭に小さいフィールドを置くと、後ろの詰め物が計算の不足を隠す型（12バイトのユニオンなど）があるので、先頭には置かない
- ジェネリックなenumのペイロードの大きさは、プログラムの中で最も大きい型で決まるので、フィールドの型ごとに、別のプログラムにする
- 大きさが足りないと、後ろのフィールドは、メモリに残っていた値になる。偶然に正しい値にならないように、どの入れ物でも、違う2つの値を続けて確かめる
-/

namespace CmVerify.Items.Cm.Gen03Sized

open CmVerify.Gen

/-- フィールドの型の1つ（ひな形の `@TAG` は検査ごとに違う名前に、`$` はフィールドを読む式に置き換える） -/
structure Content where
  tag : String
  decls : List String := []
  type : String
  /-- 2つの値 -/
  values : String × String
  /-- 値を出力する補間 -/
  read : String := "{$}"
  /-- 2つの値の出力 -/
  shown : String × String

def bigDecls : List String := [
  "struct Big_@TAGx { long x; long y; long z; }",
  "long big_@TAG(Big_@TAGx b) { return b.x * 100 + b.y * 10 + b.z; }" ]

def sayDecls : List String := [
  "interface Say_@TAGx { int say(); }",
  "struct Dog_@TAGx { int n; }",
  "struct Cat_@TAGx { long m; long n; }",
  "impl Dog_@TAGx for Say_@TAGx { int say() { return self.n; } }",
  "impl Cat_@TAGx for Say_@TAGx { int say() { return (self.n as int) + 100; } }" ]

/-- 数、文字、文字列 -/
def scalars : List Content := [
  { tag := "tiny", type := "tiny", values := ("-5", "7"), shown := ("-5", "7") },
  { tag := "short", type := "short", values := ("-500", "700"), shown := ("-500", "700") },
  { tag := "int", type := "int", values := ("-70000", "70001"), shown := ("-70000", "70001") },
  { tag := "long", type := "long", values := ("5000000001", "-5000000002"), shown := ("5000000001", "-5000000002") },
  { tag := "usize", type := "usize", values := ("5000000001 as usize", "7 as usize"), shown := ("5000000001", "7") },
  { tag := "float", type := "float", values := ("1.5", "-2.25"), shown := ("1.5", "-2.25") },
  { tag := "double", type := "double", values := ("1.5", "-2.25"), shown := ("1.5", "-2.25") },
  { tag := "bool", type := "bool", values := ("true", "false"), read := "{$ as int}", shown := ("1", "0") },
  { tag := "char", type := "char", values := ("'k'", "'m'"), shown := ("k", "m") },
  { tag := "string", type := "string", values := ("\"one\"", "\"two\""), shown := ("one", "two") } ]

/-- 配列とスライス -/
def arrays : List Content := [
  { tag := "ints", type := "int[4]", values := ("[1, 2, 3, 4]", "[5, 6, 7, 8]"), read := "{$[0]}{$[1]}{$[2]}{$[3]}", shown := ("1234", "5678") },
  { tag := "tinys", type := "tiny[3]", values := ("[1, 2, 3]", "[5, 6, 7]"), read := "{$[0]}{$[1]}{$[2]}", shown := ("123", "567") },
  { tag := "grid", type := "long[2][2]", values := ("[[1, 2], [3, 4]]", "[[5, 6], [7, 8]]"), read := "{$[0][0]}{$[0][1]}{$[1][0]}{$[1][1]}", shown := ("1234", "5678") },
  { tag := "texts", type := "string[3]", values := ("[\"a\", \"b\", \"c\"]", "[\"d\", \"e\", \"f\"]"), read := "{$[0]}{$[1]}{$[2]}", shown := ("abc", "def") },
  { tag := "slice", type := "int[]", values := ("[1, 2, 3]", "[4, 5]"), read := "{$.len()}{$[0]}{$[1]}", shown := ("312", "245") } ]

/-- 利用者が定義した型 -/
def owned : List Content := [
  { tag := "big", decls := bigDecls, type := "Big_@TAGx", values := ("Big_@TAGx{x: 1, y: 2, z: 3}", "Big_@TAGx{x: 4, y: 5, z: 6}"), read := "{big_@TAG($)}", shown := ("123", "456") },
  { tag := "small", decls := ["struct Small_@TAGx { tiny x; tiny y; tiny z; }", "int small_@TAG(Small_@TAGx b) { return (b.x as int) * 100 + (b.y as int) * 10 + (b.z as int); }"]
    type := "Small_@TAGx", values := ("Small_@TAGx{x: 1, y: 2, z: 3}", "Small_@TAGx{x: 4, y: 5, z: 6}"), read := "{small_@TAG($)}", shown := ("123", "456") },
  { tag := "pair", decls := ["struct Duo_@TAGx<A, B> { A x; B y; A z; }", "long duo_@TAG(Duo_@TAGx<long, tiny> d) { return d.x * 100 + d.y * 10 + d.z; }"]
    type := "Duo_@TAGx<long, tiny>", values := ("Duo_@TAGx<long, tiny>{x: 1, y: 2, z: 3}", "Duo_@TAGx<long, tiny>{x: 4, y: 5, z: 6}"), read := "{duo_@TAG($)}", shown := ("123", "456") },
  { tag := "color", decls := ["enum Color_@TAGx { Red, Green, Blue }"], type := "Color_@TAGx", values := ("Color_@TAGx::Blue", "Color_@TAGx::Green"), read := "{$ as int}", shown := ("2", "1") },
  { tag := "shape"
    decls := bigDecls ++ ["enum Shape_@TAGx { Circle(double), Wide(Big_@TAGx), Nil }",
      "long last_@TAG(Shape_@TAGx s) {\n    match (s) {\n        Shape_@TAGx::Circle(r) => { return r as long; }\n        Shape_@TAGx::Wide(b) => { return big_@TAG(b); }\n        Shape_@TAGx::Nil => { return 0; }\n    }\n    return -1;\n}"]
    type := "Shape_@TAGx", values := ("Shape_@TAGx::Wide(Big_@TAGx{x: 1, y: 2, z: 3})", "Shape_@TAGx::Wide(Big_@TAGx{x: 4, y: 5, z: 6})"), read := "{last_@TAG($)}", shown := ("123", "456") },
  { tag := "option", decls := ["int open_@TAG(Option<int> o) { return o.unwrap_or(0); }"], type := "Option<int>", values := ("Option::Some(41)", "Option::Some(42)"), read := "{open_@TAG($)}", shown := ("41", "42") },
  { tag := "result", decls := ["int open_@TAG(Result<int, string> o) { return o.unwrap_or(0); }"], type := "Result<int, string>", values := ("Result::Ok(41)", "Result::Ok(42)"), read := "{open_@TAG($)}", shown := ("41", "42") },
  { tag := "union", decls := ["typedef Num_@TAGx = int | string;", "int num_@TAG(Num_@TAGx v) { if (v is int) { return v as int; } return -1; }"]
    type := "int | string", values := ("51 as Num_@TAGx", "52 as Num_@TAGx"), read := "{num_@TAG($)}", shown := ("51", "52") },
  { tag := "wide_union", decls := bigDecls ++ ["typedef Num_@TAGx = int | Big_@TAGx;", "long num_@TAG(Num_@TAGx v) { if (v is Big_@TAGx) { Big_@TAGx b = v as Big_@TAGx; return big_@TAG(b); } return -1; }"]
    type := "int | Big_@TAGx", values := ("(Big_@TAGx{x: 1, y: 2, z: 3}) as Num_@TAGx", "(Big_@TAGx{x: 4, y: 5, z: 6}) as Num_@TAGx"), read := "{num_@TAG($)}", shown := ("123", "456") },
  { tag := "face", decls := sayDecls, type := "Say_@TAGx", values := ("Dog_@TAGx{n: 3}", "Cat_@TAGx{m: 9, n: 4}"), read := "{$.say()}", shown := ("3", "104") } ]

/-- ポインタと関数ポインタ -/
def pointers : List Content := [
  { tag := "pointer", decls := ["int p_@TAG = 31;", "int q_@TAG = 32;"], type := "int*", values := ("&p_@TAG", "&q_@TAG"), read := "{*$}", shown := ("31", "32") },
  { tag := "face_pointer", decls := sayDecls ++ ["Dog_@TAGx dog_@TAG = Dog_@TAGx{n: 3};", "Cat_@TAGx cat_@TAG = Cat_@TAGx{m: 9, n: 4};"]
    type := "Say_@TAGx*", values := ("&dog_@TAG", "&cat_@TAG"), read := "{$->say()}", shown := ("3", "104") },
  { tag := "function", decls := ["int up_@TAG(int n) { return n + 1; }", "int down_@TAG(int n) { return n - 1; }", "int call_@TAG(int*(int) f) { return f(10); }"]
    type := "int*(int)", values := ("&up_@TAG", "&down_@TAG"), read := "{call_@TAG($)}", shown := ("11", "9") } ]

def contents : List Content := scalars ++ arrays ++ owned ++ pointers

/-- 構造体の値を入れて取り出す形の1つ（`@ONE`、`@TWO`、`@ZERO` は3つの構造体の値、`@SHOW(変数)` は、変数の3つのフィールドを出力する文） -/
structure Holder where
  tag : String
  title : String
  decls : List String := []
  body : List String
  /-- 出力（`one`、`two`、`zero` は、3つの値の出力） -/
  want : List String
  /-- まとめるプログラムの番号（同じジェネリックなenumを、別の経路で使う形を分ける） -/
  group : Nat := 0

def holders : List Holder := [
  { tag := "plain", title := "ジェネリックでない変数（対照）", body := ["Cell_@TAGx c = @ONE;", "@SHOW(c)", "Cell_@TAGx d = @TWO;", "c = d;", "@SHOW(c)"], want := ["one", "two"] },
  { tag := "option", title := "`Option` のペイロードを、`match` で取り出す"
    body := ["Option<Cell_@TAGx> o = Option::Some(@ONE);", "match (o) {", "    Option::Some(c) => { @SHOW(c) }", "    Option::None => { println(\"none\"); }", "}"
      , "Option<Cell_@TAGx> p = Option::Some(@TWO);", "match (p) {", "    Option::Some(d) => { @SHOW(d) }", "    Option::None => { println(\"none\"); }", "}"], want := ["one", "two"] },
  { tag := "option_or", title := "関数が返した `Option` を、`unwrap_or` で取り出す"
    decls := ["Option<Cell_@TAGx> find_@TAG(int k, Cell_@TAGx v) { if (k == 0) { return Option::None; } return Option::Some(v); }"]
    body := ["Cell_@TAGx v = @ONE;", "Cell_@TAGx w = @TWO;", "Cell_@TAGx z = @ZERO;", "Cell_@TAGx c = find_@TAG(1, v).unwrap_or(z);", "@SHOW(c)", "Cell_@TAGx d = find_@TAG(1, w).unwrap_or(z);", "@SHOW(d)"
      , "Cell_@TAGx e = find_@TAG(0, v).unwrap_or(z);", "@SHOW(e)"], want := ["one", "two", "zero"], group := 1 },
  { tag := "found", title := "ジェネリック構造体のメソッドが返した `Option` を、`unwrap_or` で取り出す"
    decls := ["struct Pool_@TAGx<T> { T v; bool has; }", "impl<T> Pool_@TAGx<T> { Option<T> find() { if (self.has) { return Option::Some(self.v); } return Option::None; } }"]
    body := ["Pool_@TAGx<Cell_@TAGx> p = Pool_@TAGx<Cell_@TAGx>{v: @ONE, has: true};", "Pool_@TAGx<Cell_@TAGx> q = Pool_@TAGx<Cell_@TAGx>{v: @TWO, has: true};", "Cell_@TAGx z = @ZERO;"
      , "Cell_@TAGx c = p.find().unwrap_or(z);", "@SHOW(c)", "Cell_@TAGx d = q.find().unwrap_or(z);", "@SHOW(d)"], want := ["one", "two"], group := 2 },
  { tag := "result", title := "関数が返した `Result` を、`match` で取り出す"
    decls := ["Result<Cell_@TAGx, string> make_@TAG(int k, Cell_@TAGx v) { if (k == 0) { return Result::Err(\"bad\"); } return Result::Ok(v); }"]
    body := ["Cell_@TAGx v = @ONE;", "Cell_@TAGx w = @TWO;", "match (make_@TAG(1, v)) {", "    Result::Ok(c) => { @SHOW(c) }", "    Result::Err(x) => { println(x); }", "}"
      , "match (make_@TAG(1, w)) {", "    Result::Ok(d) => { @SHOW(d) }", "    Result::Err(x) => { println(x); }", "}"], want := ["one", "two"] },
  { tag := "own", title := "利用者が定義したジェネリックなenumのペイロード", decls := ["enum Maybe_@TAGx<T> { Just(T), Zero }"]
    body := ["Maybe_@TAGx<Cell_@TAGx> o = Maybe_@TAGx::Just(@ONE);", "match (o) {", "    Maybe_@TAGx::Just(c) => { @SHOW(c) }", "    Maybe_@TAGx::Zero => { println(\"zero\"); }", "}"
      , "Maybe_@TAGx<Cell_@TAGx> p = Maybe_@TAGx::Just(@TWO);", "match (p) {", "    Maybe_@TAGx::Just(d) => { @SHOW(d) }", "    Maybe_@TAGx::Zero => { println(\"zero\"); }", "}"], want := ["one", "two"] },
  { tag := "push", title := "ジェネリック関数の中で作るスライスへの `push`", decls := ["<T> T[] both_@TAG(T x, T y) { T[] xs = []; xs.push(x); xs.push(y); return xs; }"]
    body := ["Cell_@TAGx[] xs = both_@TAG(@ONE, @TWO);", "Cell_@TAGx c = xs[0];", "@SHOW(c)", "Cell_@TAGx d = xs[1];", "@SHOW(d)"], want := ["one", "two"] },
  { tag := "listed", title := "ジェネリック関数の中で、配列リテラルから作るスライス", decls := ["<T> T[] list_@TAG(T x, T y) { T[] xs = [x, y]; return xs; }"]
    body := ["Cell_@TAGx[] xs = list_@TAG(@ONE, @TWO);", "Cell_@TAGx c = xs[0];", "@SHOW(c)", "Cell_@TAGx d = xs[1];", "@SHOW(d)"], want := ["one", "two"] },
  { tag := "array", title := "ジェネリック関数の中の固定長配列", decls := ["<T> T pick_@TAG(T x, T y, int k) { T[2] xs = [x, y]; return xs[k]; }"]
    body := ["Cell_@TAGx c = pick_@TAG(@ONE, @TWO, 0);", "@SHOW(c)", "Cell_@TAGx d = pick_@TAG(@ONE, @TWO, 1);", "@SHOW(d)"], want := ["one", "two"] },
  { tag := "swapped", title := "ジェネリック関数の中で、ポインタの先の値を入れ替える", decls := ["<T> void swap_@TAG(T* x, T* y) { T t = *x; *x = *y; *y = t; }"]
    body := ["Cell_@TAGx c = @ONE;", "Cell_@TAGx d = @TWO;", "swap_@TAG(&c, &d);", "@SHOW(c)", "@SHOW(d)"], want := ["two", "one"] },
  { tag := "size", title := "ジェネリック関数の中の `sizeof(T)`", decls := ["<T> bool same_@TAG(T x, uint n) { return sizeof(T) == n; }"]
    body := ["Cell_@TAGx[2] cs = [@ONE, @TWO];", "long p = (&cs[0]) as long;", "long q = (&cs[1]) as long;", "println(\"{same_@TAG(cs[0], (q - p) as uint) as int}\");"], want := ["1"] },
  { tag := "box", title := "ジェネリック構造体のフィールド", decls := ["struct Box_@TAGx<T> { int n; T v; int m; }", "impl<T> Box_@TAGx<T> { T get() { return self.v; } void put(T v) { self.v = v; } }"]
    body := ["Box_@TAGx<Cell_@TAGx> b = Box_@TAGx<Cell_@TAGx>{n: 71, v: @ONE, m: 72};", "Cell_@TAGx c = b.get();", "@SHOW(c)", "b.put(@TWO);", "Cell_@TAGx d = b.v;", "@SHOW(d)", "println(\"{b.n} {b.m}\");"], want := ["one", "two", "71 72"] },
  { tag := "box_slice", title := "ジェネリック構造体のスライス", decls := ["struct Box_@TAGx<T> { int n; T v; int m; }"]
    body := ["Box_@TAGx<Cell_@TAGx>[] bs = [];", "bs.push(Box_@TAGx<Cell_@TAGx>{n: 71, v: @ONE, m: 72});", "bs.push(Box_@TAGx<Cell_@TAGx>{n: 73, v: @TWO, m: 74});",
      "Box_@TAGx<Cell_@TAGx> b = bs[0];", "Cell_@TAGx c = b.v;", "@SHOW(c)", "Box_@TAGx<Cell_@TAGx> e = bs[1];", "Cell_@TAGx d = e.v;", "@SHOW(d)", "println(\"{b.n} {b.m} {e.n} {e.m}\");"], want := ["one", "two", "71 72 73 74"] },
  { tag := "many", title := "ジェネリック構造体の、`T[2]` のフィールド", decls := ["struct Many_@TAGx<T> { int n; T[2] xs; int m; }", "impl<T> Many_@TAGx<T> { T at(int k) { return self.xs[k]; } void put(int k, T v) { self.xs[k] = v; } }"]
    body := ["Many_@TAGx<Cell_@TAGx> b;", "b.n = 71;", "b.m = 72;", "b.put(1, @TWO);", "b.put(0, @ONE);", "Cell_@TAGx c = b.at(0);", "@SHOW(c)", "Cell_@TAGx d = b.at(1);", "@SHOW(d)", "println(\"{b.n} {b.m}\");"], want := ["one", "two", "71 72"] } ]

/-- 検査の1つ（`alias` なら、フィールドの型を `typedef` の別名で書く） -/
def sizedCase (c : Content) (alias : Bool) (h : Holder) : ExecCase :=
  let s := s!"sized_{c.tag}_{if alias then "alias" else "direct"}_{h.tag}"
  let (v1, v2) := c.values
  let (r1, r2) := c.shown
  let value (a b : String) (m : Nat) : String := "Cell_@TAGx{a: " ++ a ++ ", b: " ++ b ++ ", after: " ++ toString m ++ "}"
  let shows (x : String) : String := "println(\"" ++ c.read.replace "$" (x ++ ".a") ++ " " ++ c.read.replace "$" (x ++ ".b") ++ " {" ++ x ++ ".after}\");"
  let fill (t : String) : String := [("@ONE", value v1 v2 2), ("@TWO", value v2 v1 4), ("@ZERO", value v2 v1 8), ("@SHOW(c)", shows "c"), ("@SHOW(d)", shows "d"), ("@SHOW(e)", shows "e"), ("@TAG", s)].foldl (fun t (k, v) => t.replace k v) t
  let field := if alias then "Field_@TAGx" else c.type
  { name := s
    decls := (c.decls ++ (if alias then [s!"typedef Field_@TAGx = {c.type};"] else []) ++ [s!"struct Cell_@TAGx \{ {field} a; {field} b; tiny after; }"] ++ h.decls).map fill
    body := h.body.map fill
    expect := h.want.map fun w =>
      match w with
      | "one" => .exact s!"{r1} {r2} 2" "1つ目の値の3つのフィールド"
      | "two" => .exact s!"{r2} {r1} 4" "2つ目の値の3つのフィールド"
      | "zero" => .exact s!"{r2} {r1} 8" "代わりの値の3つのフィールド"
      | w => .exact w (if h.tag == "size" then "大きさが、配列の要素の間隔と一致するか" else "値を挟むフィールド") }

def batches (_ : Level) (_ : Nat) : List Batch :=
  contents.flatMap fun c => [false, true].flatMap fun a => [0, 1, 2].map fun g =>
    { name := s!"sized-{c.tag.replace "_" "-"}-{if a then "alias" else "direct"}-{g}", cases := (holders.filter (·.group == g)).map (sizedCase c a) }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-GEN-03", minCases := 784, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Gen03Sized
