import CmVerify.Gen.Batches

/-!
# CM-CONV-11 への追加: ユニオンから構造体を取り出す処理は、構造体のフィールドの並びによらない

`typedef` のユニオンの変種には、どんな構造体も書ける。
構造体の変種を、`as`、`is`、`match` の型のパターンで取り出した結果が、フィールドの型、数、並びによって変わらないことを確かめる。

- 検査の名前は `shape_<フィールドの並び>_<first|last>_<取り出し方>` で、`first` と `last` は、ユニオンの中での構造体の位置である
- 構造体の値を2つ（1つ目のフィールドが3と6）と、`int` の値（51）を入れたユニオンを作る
- `is` の検査は、構造体を入れたユニオンと `int` を入れたユニオンの、両方の結果を出力するので、いつも同じ値になると失敗する
-/

namespace CmVerify.Items.Cm.Conv11Shape

open CmVerify.Gen

/-- フィールドの並びの1つ（`@T` は構造体の名前。`values` は2つの値のフィールド、`shown` はその出力） -/
structure Shape where
  tag : String
  decls : List String := []
  fields : String
  values : String × String
  /-- 値 `$` の全てのフィールドを出力する補間 -/
  read : String
  shown : String × String
  deriving Inhabited

def dotDecl : String := "struct Dot { short p; short q; }"
def hueDecl : String := "enum Hue { Red, Green, Blue, Gray }"

/-- 1つ目が32ビットの整数で、2つ目が固定長配列 -/
def wordRows : List Shape := [
  { tag := "int_ints", fields := "int n; int[3] xs;", values := ("n: 3, xs: [10, 20, 30]", "n: 6, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "int_one", fields := "int n; int[1] xs;", values := ("n: 3, xs: [10]", "n: 6, xs: [11]"), read := "{$.n} {$.xs[0]}", shown := ("3 10", "6 11") },
  { tag := "int_bytes", fields := "int n; utiny[16] xs;", values := ("n: 3, xs: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]", "n: 6, xs: [21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36]"), read := "{$.n} {$.xs[0]} {$.xs[15]}", shown := ("3 1 16", "6 21 36") },
  { tag := "int_doubles", fields := "int n; double[2] xs;", values := ("n: 3, xs: [1.5, 2.5]", "n: 6, xs: [3.5, 4.5]"), read := "{$.n} {$.xs[0]} {$.xs[1]}", shown := ("3 1.5 2.5", "6 3.5 4.5") },
  { tag := "int_texts", fields := "int n; string[2] xs;", values := ("n: 3, xs: [\"a\", \"b\"]", "n: 6, xs: [\"c\", \"d\"]"), read := "{$.n} {$.xs[0]} {$.xs[1]}", shown := ("3 a b", "6 c d") },
  { tag := "int_grid", fields := "int n; int[2][2] xs;", values := ("n: 3, xs: [[1, 2], [3, 4]]", "n: 6, xs: [[5, 6], [7, 8]]"), read := "{$.n} {$.xs[0][1]} {$.xs[1][0]}", shown := ("3 2 3", "6 6 7") },
  { tag := "int_structs", decls := [dotDecl], fields := "int n; Dot[2] xs;", values := ("n: 3, xs: [Dot{p: 1, q: 2}, Dot{p: 3, q: 4}]", "n: 6, xs: [Dot{p: 5, q: 6}, Dot{p: 7, q: 8}]"), read := "{$.n} {$.xs[0].q} {$.xs[1].p}", shown := ("3 2 3", "6 6 7") },
  { tag := "uint_ints", fields := "uint n; int[3] xs;", values := ("n: 3, xs: [10, 20, 30]", "n: 6, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "enum_ints", decls := [hueDecl], fields := "Hue n; int[3] xs;", values := ("n: Hue::Gray, xs: [10, 20, 30]", "n: Hue::Green, xs: [11, 21, 31]"), read := "{$.n as int} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "1 11 31") } ]

/-- ほかの並び -/
def otherShapes : List Shape := [
  { tag := "short_ints", fields := "short n; int[3] xs;", values := ("n: 3, xs: [10, 20, 30]", "n: 6, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "long_ints", fields := "long n; int[3] xs;", values := ("n: 3, xs: [10, 20, 30]", "n: 6, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "float_ints", fields := "float n; int[3] xs;", values := ("n: 3.5, xs: [10, 20, 30]", "n: 6.5, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3.5 10 30", "6.5 11 31") },
  { tag := "bool_ints", fields := "bool n; int[3] xs;", values := ("n: true, xs: [10, 20, 30]", "n: false, xs: [11, 21, 31]"), read := "{$.n as int} {$.xs[0]} {$.xs[2]}", shown := ("1 10 30", "0 11 31") },
  { tag := "string_ints", fields := "string n; int[3] xs;", values := ("n: \"k\", xs: [10, 20, 30]", "n: \"m\", xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("k 10 30", "m 11 31") },
  { tag := "int_ints_int", fields := "int n; int[3] xs; int m;", values := ("n: 3, xs: [10, 20, 30], m: 4", "n: 6, xs: [11, 21, 31], m: 5"), read := "{$.n} {$.xs[0]} {$.xs[2]} {$.m}", shown := ("3 10 30 4", "6 11 31 5") },
  { tag := "ints_int", fields := "int[3] xs; int n;", values := ("xs: [10, 20, 30], n: 3", "xs: [11, 21, 31], n: 6"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "ints", fields := "int[3] xs;", values := ("xs: [10, 20, 30]", "xs: [11, 21, 31]"), read := "{$.xs[0]} {$.xs[2]}", shown := ("10 30", "11 31") },
  { tag := "int_slice", fields := "int n; int[] xs;", values := ("n: 3, xs: [10, 20, 30]", "n: 6, xs: [11, 21, 31]"), read := "{$.n} {$.xs[0]} {$.xs[2]}", shown := ("3 10 30", "6 11 31") },
  { tag := "int_struct", decls := [dotDecl], fields := "int n; Dot d;", values := ("n: 3, d: Dot{p: 1, q: 2}", "n: 6, d: Dot{p: 5, q: 6}"), read := "{$.n} {$.d.p} {$.d.q}", shown := ("3 1 2", "6 5 6") },
  { tag := "int_int", fields := "int n; int m;", values := ("n: 3, m: 4", "n: 6, m: 5"), read := "{$.n} {$.m}", shown := ("3 4", "6 5") },
  { tag := "int_pointer", decls := ["int near = 71;", "int far = 72;"], fields := "int n; int* p;", values := ("n: 3, p: &near", "n: 6, p: &far"), read := "{$.n} {*$.p}", shown := ("3 71", "6 72") } ]

def shapes : List Shape := wordRows ++ otherShapes

/-- 取り出し方の1つ（`a` と `b` は構造体を入れたユニオン、`c` は `int` を入れたユニオン。`@SHOW(変数)` は、構造体の全てのフィールドを出力する文） -/
structure Taking where
  tag : String
  decls : List String := []
  body : List String
  /-- 出力（`one`、`two` は、2つの構造体の値の出力） -/
  want : List String

def takings : List Taking := [
  { tag := "as", body := ["@T s = a as @T;", "@T t = b as @T;", "@SHOW(s)", "@SHOW(t)"], want := ["one", "two"] },
  { tag := "is", body := ["println(\"{(a is @T) as int} {(c is @T) as int} {(b is @T) as int} {(a is int) as int} {(c is int) as int}\");"], want := ["1 0 1 0 1"] },
  { tag := "if", body := ["if (a is @T) { @T s = a as @T; @SHOW(s) } else { println(\"other\"); }", "if (c is @T) { println(\"wrong\"); } else { int k = c as int; println(\"{k}\"); }"], want := ["one", "51"] },
  { tag := "match", decls := ["void show_@TAG(@U u) {\n    match (u) {\n        @T s => { @SHOW(s) }\n        int k => { println(\"{k}\"); }\n    }\n}"]
    body := ["show_@TAG(a);", "show_@TAG(c);", "show_@TAG(b);"], want := ["one", "51", "two"] },
  { tag := "match_value", decls := ["int mark_@TAG(@T s) { @SHOW(s) return 7; }"]
    body := ["int r = match (a) { @T s => mark_@TAG(s), int k => k };", "int q = match (c) { @T s => mark_@TAG(s), int k => k };", "println(\"{r} {q}\");"], want := ["one", "7 51"] },
  { tag := "argument", decls := ["void take_@TAG(@U u) { @T s = u as @T; @SHOW(s) }"], body := ["take_@TAG(@ONE);", "take_@TAG(b);"], want := ["one", "two"] },
  { tag := "field", decls := ["struct Case_@TAGx { int head; @U u; int tail; }"]
    body := ["Case_@TAGx h = Case_@TAGx{head: 81, u: a, tail: 82};", "@T s = h.u as @T;", "@SHOW(s)", "h.u = b;", "@T t = h.u as @T;", "@SHOW(t)", "println(\"{h.head} {h.tail}\");"], want := ["one", "two", "81 82"] },
  { tag := "element", body := ["@U[] us = [];", "us.push(a);", "us.push(c);", "us.push(b);", "@U x = us[0];", "@U y = us[2];", "@T s = x as @T;", "@T t = y as @T;", "@SHOW(s)", "@SHOW(t)"], want := ["one", "two"] },
  { tag := "other", body := ["int k = c as int;", "println(\"{k}\");", "c = b;", "println(\"{(c is int) as int}\");"], want := ["51", "0"] } ]

def shapeCase (sh : Shape) (first : Bool) (k : Taking) : ExecCase :=
  let s := s!"shape_{sh.tag}_{if first then "first" else "last"}_{k.tag}"
  let name := "Cell_" ++ s ++ "x"
  let union := "Mix_" ++ s ++ "x"
  let display (v : String) : String := "println(\"" ++ sh.read.replace "$" v ++ "\");"
  let value (v : String) : String := name ++ "{" ++ v ++ "}"
  let fill (t : String) : String := [("@SHOW(s)", display "s"), ("@SHOW(t)", display "t"), ("@ONE", value sh.values.1), ("@TAG", s), ("@T", name), ("@U", union)].foldl (fun t (k, v) => t.replace k v) t
  { name := s
    decls := sh.decls ++ [s!"struct {name} \{ {sh.fields} }", s!"typedef {union} = {if first then s!"{name} | int" else s!"int | {name}"};"] ++ k.decls.map fill
    body := [s!"{union} a = ({value sh.values.1}) as {union};", s!"{union} b = ({value sh.values.2}) as {union};", s!"{union} c = 51 as {union};"] ++ k.body.map fill
    expect := k.want.map fun w =>
      match w with
      | "one" => .exact sh.shown.1 "1つ目の構造体の全てのフィールド"
      | "two" => .exact sh.shown.2 "2つ目の構造体の全てのフィールド"
      | w => .exact w "ユニオンの変種の判定と、ほかの値" }

def cases : List ExecCase := shapes.flatMap fun sh => [true, false].flatMap fun f => takings.map (shapeCase sh f)

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "shape" 63 cases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CONV-11", minCases := 378, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Conv11Shape
