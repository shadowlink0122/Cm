import CmVerify.Item

/-!
# CM-SYN-01 の型の別の書き方

`docs/bnf/common/type.bnf` が許す、次の型の書き方が、ふつうの書き方と同じ型になることを確かめる。

| 名前の始まり | 書き方 | 同じ型 |
|---|---|---|
| `prefix_` | `*T` | `T*` |
| `slice_` | `[T]` | `T[]` |
| `array_` | `[T; N]` | `T[N]` |
| `paren_` | `(T)` | `T` |
| `typeof_` | `typeof(式)` | 式の型 |

- 型を書ける場所（変数、仮引数、戻り値、フィールド、`typedef`、型引数、`as`、`sizeof`、パターンなど）を、1つずつ確かめる
- 宣言の先頭に書ける型の名前は、場所ごとに違うので、`pointee` などの文法の規則に合わせる
-/

namespace CmVerify.Items.Cm.Syn01

/-- 要素の型（名前、宣言、2つの値の、式と表示） -/
structure Elem where
  ty : String
  decls : List String := []
  first : String × String
  second : String × String
  view : String → String := fun e => "{" ++ e ++ "}"
  deriving Inhabited

private def cast (ty a b : String) : Elem := { ty, first := (s!"{a} as {ty}", a), second := (s!"{b} as {ty}", b) }

def int : Elem := { ty := "int", first := ("5", "5"), second := ("7", "7") }

/-- 文の先頭の `*` の後ろに書ける型 -/
def pointees : List Elem := [
  int, { ty := "float", first := ("1.5", "1.5"), second := ("2.25", "2.25") }, { ty := "double", first := ("1.5", "1.5"), second := ("2.25", "2.25") },
  { ty := "ufloat", first := ("1.5", "1.5"), second := ("2.25", "2.25") }, { ty := "udouble", first := ("1.5", "1.5"), second := ("2.25", "2.25") }, { ty := "char", first := ("'a'", "a"), second := ("'z'", "z") },
  { ty := "bool", first := ("false", "false"), second := ("true", "true") }, { ty := "string", first := ("\"ab\"", "ab"), second := ("\"cde\"", "cde") }, cast "isize" "-5" "-7", cast "usize" "5" "7",
  { ty := "Spot", decls := ["struct Spot { int x; int y; }"], first := ("Spot{x: 1, y: 2}", "1:2"), second := ("Spot{x: 3, y: 4}", "3:4"), view := fun e => "{" ++ e ++ ".x}:{" ++ e ++ ".y}" },
  { ty := "Hue", decls := ["enum Hue { Red, Green = 7, Blue }"], first := ("Hue::Green", "7"), second := ("Hue::Blue", "8"), view := fun e => "{" ++ e ++ " as int}" },
  { ty := "Meter", decls := ["typedef Meter = int;"], first := ("5", "5"), second := ("7", "7") } ]

/-- `[T]` と `[T; N]` の要素に書ける型 -/
def elements : List Elem := pointees ++ [
  cast "tiny" "-5" "-7", cast "utiny" "200" "250", cast "short" "-300" "301", cast "ushort" "65000" "65001", cast "uint" "4000000000" "4000000001", cast "long" "4294967301" "4294967399", cast "ulong" "4294967301" "4294967399" ]

/-- 1件の検査（名前の始まり、名前、宣言、本体、期待する行） -/
def case (pre tag : String) (decls body : List String) (lines : List (String × String)) : ExecCase :=
  { name := s!"{pre}_{tag}", decls, body, expect := lines.map fun (s, what) => .exact s what }

/-- 出力する文 -/
def show1 (s : String) : String := "println(\"" ++ s ++ "\");"

/-- 式を1つずつ変数に入れてから、並べて出力する文（文字列の中の式は、別の経路で読まれるので、式は文字列の外に書く） -/
def showAll (ty : String) (es : List String) : List String :=
  ((List.range es.length).zip es).map (fun (i, e) => s!"{ty} v{i} = {e};") ++ [show1 (" ".intercalate ((List.range es.length).map fun i => "{v" ++ toString i ++ "}"))]

/-- 前に `*` を書くポインタの型 -/
def prefixCases : List ExecCase :=
  let c := case "prefix"
  (pointees.map fun e => c s!"local_{e.ty}" e.decls [s!"{e.ty} x = {e.first.1};", s!"*{e.ty} p = &x;", show1 (e.view "(*p)"), s!"*p = {e.second.1};", show1 (e.view "x")]
    [(e.first.2, s!"`*{e.ty} p = &x;` の指す値"), (e.second.2, "ポインタを通して書いた値")]) ++
  [ c "local_void" [] ["int x = 5;", "*void p = (&x) as void*;", show1 "{*(p as int*)}"] [("5", "`*void` から戻したポインタの指す値")],
    c "const" [] ["int x = 5;", "const *int p = &x;", show1 "{*p}"] [("5", "`const *int p`")],
    c "suffixed" [] ["int x = 5;", "int* q = &x;", "*int p = q;", "int* r = p;", "*r = 6;", show1 "{x} {p == q}"] [("6 true", "`*int` と `int*` の間の代入")],
    c "parameter" ["void bump_value(*int p) { *p = *p + 1; }"] ["int x = 5;", "bump_value(&x);", show1 "{x}"] [("6", "`*int` の仮引数")],
    c "parameter_second" ["void bump_other(int n, *int p) { *p = *p + n; }"] ["int x = 5;", "bump_other(3, &x);", show1 "{x}"] [("8", "2つ目の `*int` の仮引数")],
    c "parameter_twice" ["void move_pointer(**int p, int* to) { *p = to; }"] ["int x = 5;", "int y = 6;", "int* q = &x;", "move_pointer(&q, &y);", show1 "{*q}"] [("6", "`**int` の仮引数")],
    c "parameter_array" ["int second_of(*[int; 2] p) { return (*p)[1]; }"] ["int[2] a = [5, 7];", show1 "{second_of(&a)}"] [("7", "`*[int; 2]` の仮引数")],
    c "result" ["int shared_cell = 5;", "*int cell_address() { return &shared_cell; }"] ["int* p = cell_address();", "*p = 7;", show1 "{shared_cell}"] [("7", "`*int` を返す関数")],
    c "field" ["struct Holder { int a; *int p; int b; }"] ["int x = 5;", "Holder h = Holder{a: 1, p: &x, b: 2};", "*(h.p) = 7;", show1 "{h.a} {x} {h.b}"] [("1 7 2", "`*int` のフィールド")],
    c "typedef" ["typedef Cell = *int;"] ["int x = 5;", "Cell p = &x;", "*p = 7;", show1 "{x}"] [("7", "`typedef Cell = *int;`")],
    c "array_suffix" ["struct Table { *int[2] ps; }"] ["int x = 5;", "int y = 6;", "Table t = Table{ps: [&x, &y]};", "*(t.ps[1]) = 7;", show1 "{x} {y}"] [("5 7", "`*int[2]` のフィールド")],
    c "lambda" [] ["auto f = (*int p) => *p + 1;", "int x = 5;", show1 "{f(&x)}"] [("6", "ラムダの `*int` の仮引数")],
    c "lambda_second" [] ["auto f = (int n, *int p) => *p + n;", "int x = 5;", show1 "{f(2, &x)}"] [("7", "ラムダの2つ目の `*int` の仮引数")],
    c "struct_argument" ["struct Box<T> { T v; }"] ["int x = 5;", "Box<*int> b = Box<*int>{v: &x};", "*(b.v) = 7;", show1 "{x}"] [("7", "`Box<*int>`")],
    c "function_argument" ["<T> T same(T v) { return v; }"] ["int x = 5;", "int* p = same<*int>(&x);", show1 "{*p}"] [("5", "`same<*int>(&x)`")],
    c "option" [] ["int x = 5;", "Option<*int> o = Option::Some(&x);", "int* p = o.unwrap();", "*p = 7;", show1 "{x}"] [("7", "`Option<*int>`")],
    c "cast" [] ["int x = 5;", "long place = (&x) as long;", "int* p = place as *int;", show1 "{*p}"] [("5", "`as *int`")],
    c "union" ["typedef Link = string | *int;"] ["int x = 5;", "Link u = &x;", "match (u) { string s => { println(\"text {s}\"); } *int p => { println(\"pointer {*p}\"); } }"] [("pointer 5", "ユニオンの `*int` の変種と、`*int p` のパターン")],
    c "payload" ["enum Node { Empty, At(*int) }"] ["int x = 5;", "Node n = Node::At(&x);", "match (n) { Node::Empty => { println(\"empty\"); } Node::At(p) => { println(\"at {*p}\"); } }"] [("at 5", "enumの `*int` のペイロード")],
    c "function_type" ["int read_cell(*int p) { return *p; }", "typedef Reader = int*(*int);"] ["Reader f = read_cell;", "int x = 5;", show1 "{f(&x)}"] [("5", "関数ポインタの `*int` の引数")],
    c "interface" ["interface Source { *int place(*int other, bool mine); }", "struct Slot { int v; }", "impl Slot for Source { *int place(*int other, bool mine) { if (mine) { return &self.v; } return other; } }"]
      ["Slot s = Slot{v: 5};", "int x = 6;", "*(s.place(&x, false)) = 7;", "*(s.place(&x, true)) = 8;", show1 "{s.v} {x}"] [("8 7", "インターフェースの `*int` の仮引数と戻り値")],
    c "size" [] (showAll "long" ["sizeof(*int)", "__sizeof__(*char)", "__alignof__(*int)", "sizeof(*int[3])"]) [("8 8 8 24", "`*T` の大きさとアライメント")],
    c "extern" ["extern \"C\" int atoi(*char text);"] ["string s = \"12\";", show1 "{atoi(s as char*)}"] [("12", "外部関数の `*char` の仮引数")],
    c "local_cstring" [] ["cstring x = \"ab\" as cstring;", "*cstring p = &x;", "string s = (*p) as string;", show1 "{s}"] [("ab", "`*cstring p = &x;` の指す値")] ]

/-- `[T]` のスライスの型 -/
def sliceCases : List ExecCase :=
  let c := case "slice"
  (elements.map fun e => c s!"local_{e.ty}" e.decls [s!"[{e.ty}] xs = [{e.first.1}, {e.second.1}];", s!"xs.push({e.first.1});", show1 ("{xs.len()} " ++ e.view "xs[1]" ++ " " ++ e.view "xs[2]")] [(s!"3 {e.second.2} {e.first.2}", s!"`[{e.ty}] xs`")]) ++
  [ c "const" [] ["const [int] xs = [5, 7];", show1 "{xs.len()} {xs[1]}"] [("2 7", "`const [int] xs`")],
    c "suffixed" [] ["int[] ys = [5, 7];", "[int] xs = ys;", "int[] zs = xs;", show1 "{xs.len()} {zs[1]}"] [("2 7", "`[int]` と `int[]` の間の代入")],
    c "parameter" ["int last_of([int] xs) { return xs[xs.len() - 1]; }"] ["int[] xs = [5, 6, 7];", "int[2] a = [8, 9];", show1 "{last_of(xs)} {last_of(a)}"] [("7 9", "`[int]` の仮引数（スライスと固定長配列を渡す）")],
    c "result" ["[int] some_numbers() { int[] r = [5, 6, 7]; return r; }"] ["int[] xs = some_numbers();", show1 "{xs.len()} {xs[2]}"] [("3 7", "`[int]` を返す関数")],
    c "field" ["struct Bag { int a; [int] xs; int b; }"] ["Bag g = Bag{a: 1, xs: [5, 6], b: 2};", "g.xs.push(7);", show1 "{g.a} {g.xs.len()} {g.xs[2]} {g.b}"] [("1 3 7 2", "`[int]` のフィールド")],
    c "typedef" ["typedef Numbers = [int];"] ["Numbers xs = [5, 7];", "xs.push(9);", show1 "{xs.len()} {xs[2]}"] [("3 9", "`typedef Numbers = [int];`")],
    c "nested" [] ["[[int]] xs = [[5], [6, 7]];", show1 "{xs.len()} {xs[1].len()} {xs[1][1]}"] [("2 2 7", "`[[int]]`")],
    c "nested_array" [] ["[[int; 2]] xs = [[5, 6], [7, 8], [9, 10]];", show1 "{xs.len()} {xs[2][0]} {xs[1][1]}"] [("3 9 8", "`[[int; 2]]`（`int[2]` のスライス）")],
    c "suffix_slice" ["struct Rows { [int][] xs; }"] ["Rows r = Rows{xs: [[5], [6, 7]]};", show1 "{r.xs.len()} {r.xs[1][1]}"] [("2 7", "`[int][]` のフィールド")],
    c "lambda" [] ["auto f = ([int] xs) => xs[1];", "int[] xs = [5, 7];", show1 "{f(xs)}"] [("7", "ラムダの `[int]` の仮引数")],
    c "lambda_second" [] ["auto f = (int n, [int] xs) => xs[n];", "int[] xs = [5, 7];", show1 "{f(1, xs)}"] [("7", "ラムダの2つ目の `[int]` の仮引数")],
    c "struct_argument" ["struct Box<T> { T v; }"] ["Box<[int]> b = Box<[int]>{v: [5, 7]};", show1 "{b.v.len()} {b.v[1]}"] [("2 7", "`Box<[int]>`")],
    c "function_argument" ["<T> T same(T v) { return v; }"] ["int[] ys = [5, 7];", "int[] xs = same<[int]>(ys);", show1 "{xs.len()} {xs[1]}"] [("2 7", "`same<[int]>(ys)`")],
    c "function_argument_literal" ["<T> T same(T v) { return v; }"] ["int[] xs = same<[int]>([5, 7]);", show1 "{xs.len()} {xs[1]}"] [("2 7", "`same<[int]>([5, 7])`")],
    c "option" [] ["int[] ys = [5, 7];", "Option<[int]> o = Option::Some(ys);", "int[] xs = o.unwrap();", show1 "{xs.len()} {xs[1]}"] [("2 7", "`Option<[int]>`")],
    c "cast" ["typedef Words = string | int[];"] ["int[] ys = [5, 7];", "Words u = ys;", "int[] xs = u as [int];", show1 "{xs.len()} {xs[1]}"] [("2 7", "ユニオンからの `as [int]`")],
    c "union" ["typedef Data = string | [int];"] ["int[] ys = [5, 7];", "Data u = ys;", "match (u) { string s => { println(\"text {s}\"); } [int] xs => { println(\"slice {xs.len()} {xs[1]}\"); } }"] [("slice 2 7", "ユニオンの `[int]` の変種と、`[int] xs` のパターン")],
    c "pattern_unnamed" ["typedef Data = string | [int];"] ["int[] ys = [5, 7];", "Data u = ys;", "match (u) { string => { println(\"text\"); } [int] => { println(\"slice\"); } }"] [("slice", "名前の無い `[int]` のパターン")],
    c "payload" ["enum Tree { Leaf, Many([int]) }"] ["int[] ys = [5, 7];", "Tree t = Tree::Many(ys);", "match (t) { Tree::Leaf => { println(\"leaf\"); } Tree::Many(xs) => { println(\"many {xs.len()} {xs[1]}\"); } }"] [("many 2 7", "enumの `[int]` のペイロード")],
    c "function_type" ["int sum_two([int] xs) { return xs[0] + xs[1]; }", "typedef Summer = int*([int]);"] ["Summer f = sum_two;", "int[] xs = [5, 7];", show1 "{f(xs)}"] [("12", "関数ポインタの `[int]` の引数")],
    c "size" [] (showAll "long" ["sizeof([int])", "__sizeof__([char])"]) [("8 8", "`[T]` の大きさ")],
    c "alignment" [] (showAll "long" ["__alignof__([int])", "__alignof__([char])"]) [("8 8", "`[T]` のアライメント")] ]

/-- `[T; N]` の固定長配列の型 -/
def arrayCases : List ExecCase :=
  let c := case "array"
  (elements.map fun e => c s!"local_{e.ty}" e.decls [s!"[{e.ty}; 3] a = [{e.first.1}, {e.second.1}, {e.first.1}];", s!"a[0] = {e.second.1};", show1 ("{a.len()} " ++ e.view "a[0]" ++ " " ++ e.view "a[2]")] [(s!"3 {e.second.2} {e.first.2}", s!"`[{e.ty}; 3] a`")]) ++
  [ c "const" [] ["const [int; 2] a = [5, 7];", show1 "{a.len()} {a[1]}"] [("2 7", "`const [int; 2] a`")],
    c "unsized" [] ["[int;] xs = [5, 6, 7];", "xs.push(8);", show1 "{xs.len()} {xs[3]}"] [("4 8", "大きさを省いた `[int;]`（スライスになる）")],
    c "suffixed" [] ["int[2] b = [5, 7];", "[int; 2] a = b;", "int[2] d = a;", "a[1] = 9;", show1 "{b[1]} {a[1]} {d[1]}"] [("7 9 7", "`[int; 2]` と `int[2]` の間の代入（複製になる）")],
    c "parameter" ["int change_copy([int; 2] a) { a[0] = 9; return a[0] + a[1]; }"] ["int[2] a = [5, 7];", show1 "{change_copy(a)} {a[1]}"] [("16 7", "`[int; 2]` の仮引数")],
    c "result" ["[int; 3] three_numbers() { int[3] r = [5, 6, 7]; return r; }"] ["int[3] a = three_numbers();", show1 "{a[0]} {a[2]}"] [("5 7", "`[int; 3]` を返す関数")],
    c "field" ["struct Pack { int a; [int; 2] xs; int b; }"] ["Pack p = Pack{a: 1, xs: [5, 6], b: 2};", "p.xs[1] = 7;", show1 "{p.a} {p.xs[0]} {p.xs[1]} {p.b} {sizeof(Pack)}"] [("1 5 7 2 16", "`[int; 2]` のフィールド")],
    c "typedef" ["typedef Pair = [int; 2];"] ["Pair p = [5, 7];", "Pair q = p;", "q[0] = 9;", show1 "{p[0]} {q[0]} {q[1]}"] [("5 9 7", "`typedef Pair = [int; 2];`")],
    c "nested" [] ["[[int; 2]; 3] a = [[5, 6], [7, 8], [9, 10]];", show1 "{a.len()} {a[0].len()} {a[2][1]} {a[1][0]} {sizeof(a)}"] [("3 2 10 7 24", "`[[int; 2]; 3]`（`int[2]` が3つ）")],
    c "nested_slice" [] ["[[int]; 2] a = [[5], [6, 7]];", show1 "{a.len()} {a[1].len()} {a[1][1]}"] [("2 2 7", "`[[int]; 2]`（スライスが2つ）")],
    c "suffix_array" ["struct Grid { [int; 2][3] a; }"] ["Grid g = Grid{a: [[5, 6], [7, 8], [9, 10]]};", show1 "{g.a.len()} {g.a[2][1]} {sizeof(Grid)}"] [("3 10 24", "`[int; 2][3]` のフィールド")],
    c "suffix_slice" ["struct Rows { [int; 2][] xs; }"] ["Rows r = Rows{xs: [[5, 6], [7, 8]]};", show1 "{r.xs.len()} {r.xs[1][0]}"] [("2 7", "`[int; 2][]` のフィールド")],
    c "lambda" [] ["auto f = ([int; 2] a) => a[1];", "int[2] a = [5, 7];", show1 "{f(a)}"] [("7", "ラムダの `[int; 2]` の仮引数")],
    c "option" [] ["int[2] b = [5, 7];", "Option<[int; 2]> o = Option::Some(b);", "int[2] a = o.unwrap();", show1 "{a.len()} {a[1]}"] [("2 7", "`Option<[int; 2]>`")],
    c "union" ["typedef Data = string | [int; 2];"] ["int[2] b = [5, 7];", "Data u = b;", "match (u) { string s => { println(\"text {s}\"); } [int; 2] a => { println(\"array {a.len()} {a[1]}\"); } }"] [("array 2 7", "ユニオンの `[int; 2]` の変種と、`[int; 2] a` のパターン")],
    c "payload" ["enum Shape { Dot, Line([int; 2]) }"] ["int[2] b = [5, 7];", "Shape s = Shape::Line(b);", "match (s) { Shape::Dot => { println(\"dot\"); } Shape::Line(a) => { println(\"line {a[0]} {a[1]}\"); } }"] [("line 5 7", "enumの `[int; 2]` のペイロード")],
    c "function_type" ["int sum_pair([int; 2] a) { return a[0] + a[1]; }", "typedef Summer = int*([int; 2]);"] ["Summer f = sum_pair;", "int[2] a = [5, 7];", show1 "{f(a)}"] [("12", "関数ポインタの `[int; 2]` の引数")],
    c "interface" ["interface Maker { [int; 2] make([int; 2] base); }", "struct Adder { int n; }", "impl Adder for Maker { [int; 2] make([int; 2] base) { int[2] r = [base[0] + self.n, base[1] + self.n]; return r; } }"]
      ["Adder d = Adder{n: 10};", "int[2] a = [5, 7];", "int[2] r = d.make(a);", show1 "{r[0]} {r[1]}"] [("15 17", "インターフェースの `[int; 2]` の仮引数と戻り値")],
    c "size" [] (showAll "long" ["sizeof([int; 4])", "__sizeof__([char; 3])", "__alignof__([long; 2])", "sizeof([int; 2][3])"]) [("16 3 8 24", "`[T; N]` の大きさとアライメント")] ]

/-- ふつうの書き方のうち、ほかの項目の検査が使っていないもの -/
def plainCases : List ExecCase :=
  let same := "<T> T same(T v) { return v; }"
  [ case "plain" "argument_const" [same] (showAll "long" ["same<const int>(5)", "same<const long>(4294967301 as long)"]) [("5 4294967301", "`same<const int>(5)`")],
    case "plain" "argument_const_second" ["<T, U> U second(T a, U b) { return b; }"] (showAll "long" ["second<int, const long>(5, 4294967301 as long)"]) [("4294967301", "2つ目の型引数の `const long`")],
    case "plain" "sized_generic" ["struct Box<T> { T v; }"] ["Box<int>[2] bs;", "bs[1].v = 7;", show1 "{bs.len()} {bs[0].v} {bs[1].v}"] [("2 0 7", "`Box<int>[2] bs;`")],
    case "plain" "sized_generic_name" ["struct Box<T> { T v; }"] ["const int N = 2;", "Box<int>[N] bs;", "bs[1].v = 7;", show1 "{bs.len()} {bs[0].v} {bs[1].v}"] [("2 0 7", "`Box<int>[N] bs;`（大きさが名前付きの定数）")],
    case "plain" "sized_generic_pair" ["struct Pair<A, B> { A a; B b; }"] ["Pair<int, long>[2] ps = [Pair<int, long>{a: 5, b: 6 as long}, Pair<int, long>{a: 7, b: 4294967301 as long}];", show1 "{ps.len()} {ps[0].a} {ps[1].b}"] [("2 5 4294967301", "`Pair<int, long>[2] ps = …;`")] ]

/-- `( )` で囲んだ型と、`typeof(式)` -/
def groupCases : List ExecCase :=
  let p := case "paren"; let t := case "typeof"
  [ p "local" [] ["(int) a = 5;", "(string) s = \"ab\";", show1 "{a} {s}"] [("5 ab", "`(int) a`")],
    p "pointer_inside" [] ["int a = 5;", "(int*) q = &a;", "*q = 7;", show1 "{a}"] [("7", "`(int*) q`")],
    p "pointer_outside" [] ["int a = 5;", "(int)* q = &a;", "*q = 7;", show1 "{a}"] [("7", "`(int)* q`")],
    p "slice" [] ["(int)[] xs = [5, 7];", "xs.push(9);", show1 "{xs.len()} {xs[2]}"] [("3 9", "`(int)[] xs`")],
    p "union" [] ["(int | string) u = \"ab\";", "match (u) { int n => { println(\"int {n}\"); } string s => { println(\"text {s}\"); } }", "u = 5;", "println(\"{u as int}\");"] [("text ab", "`(int | string) u`"), ("5", "別の変種の代入")],
    p "union_slice" [] ["(int | string)[] us = [5, \"ab\"];", "println(\"{us.len()} {us[1] as string}\");"] [("2 ab", "`(int | string)[] us`（ユニオンのスライス）")],
    p "parameter" ["(int) add_through((int) n, (int*) q) { return n + *q; }"] ["int a = 5;", show1 "{add_through(7, &a)}"] [("12", "仮引数と戻り値の `(int)` と `(int*)`")],
    p "field" ["struct Cell { (int | string) v; (int) n; }"] ["Cell c = Cell{v: \"ab\", n: 5};", show1 "{c.v as string} {c.n}"] [("ab 5", "フィールドの `(int | string)`")],
    p "typedef" ["typedef Serial = (int);"] ["Serial n = 5;", show1 "{n + 1}"] [("6", "`typedef Serial = (int);`")],
    p "pattern" ["typedef Id = int | string;"] ["Id u = 5;", "match (u) { (int) n => { println(\"int {n}\"); } (string) s => { println(\"text {s}\"); } }"] [("int 5", "`(int) n` のパターン")],
    p "cast" [] ["double d = 5.75;", show1 "{d as (int)}"] [("5", "`as (int)`")],
    p "size" [] (showAll "long" ["__alignof__((short))", "__alignof__((long))"]) [("2 8", "`(T)` のアライメント")],
    t "local" [] (["long a = 5;", "typeof(a) b = 4294967301;"] ++ showAll "long" ["b", "sizeof(typeof(a))", "__sizeof__(typeof(b))"]) [("4294967301 8 8", "`typeof(a) b`")],
    t "slice" [] ["int a = 5;", "typeof(a)[] xs = [5, 7];", "xs.push(a);", show1 "{xs.len()} {xs[1]}"] [("3 7", "`typeof(a)[] xs`")],
    t "pointer" [] ["int a = 5;", "typeof(a)* q = &a;", "*q = 7;", show1 "{a}"] [("7", "`typeof(a)* q`")],
    t "size" [] ("int a = 5;" :: showAll "long" ["sizeof(typeof(a)[3])", "sizeof(typeof(a)*)", "sizeof(typeof(a + 1))"]) [("12 8 4", "`sizeof` の中の `typeof(式)`")],
    t "pattern" ["typedef Id = int | string;"] ["int a = 5;", "Id u = 7;", "match (u) { string s => { println(\"text {s}\"); } typeof(a) n => { println(\"int {n}\"); } }"] [("int 7", "`typeof(a) n` のパターン")],
    t "bracket" [] (showAll "string" ["typeof([int; 3])", "typeof([int])"]) [("int[3] int[]", "`[ ]` で書いた型の名前")],
    t "name" [] (["int a = 5;", "string s = \"ab\";"] ++ showAll "string" ["typeof(a)", "typeof(s)", "__typeof__(a)", "__typename__(s)", "typeof(int)", "__typename__(double)"]) [("int string int string int double", "式の中の `typeof` が作る、型の名前")] ]

def typeCases : List ExecCase := prefixCases ++ sliceCases ++ arrayCases ++ plainCases ++ groupCases

end CmVerify.Items.Cm.Syn01
