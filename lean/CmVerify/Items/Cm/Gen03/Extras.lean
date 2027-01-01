import CmVerify.Items.Cm.Gen03.Values
import CmVerify.Items.Cm.Gen03.Derived

/-!
# CM-GEN-03 の、組み合わせの表に入らない検査

- `example_`: チュートリアルの例
- `suffix_`、`spaced_`: `>>` の直後に `[]`、`[2]`、`*`、`,` が続く型と、同じ型を `> >` と書いた形
- `cells_in_`、`beside_in_`: ジェネリック関数の本体での、入れ子の構築と取り出し
- `wide_`: 8バイトを超えるペイロードを持つenumを、型引数にした構造体
- `rows_of_slices_`: `U[2]` のフィールドの `U` をスライスにした構造体
- `alias_`: 入れ子の特殊化に付けた別名
- `union_`: ユニオンを、入れ子の内側の型引数にした型
- `distinct_`: 葉の並びが同じで、入れ子の形が違う型を、1つの関数で使う
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open Build

/-! ## 文書の例 -/

private def boxDecls : List String := ["struct Box<T> { T v; }", "struct Pair<A, B> { A first; B second; }", fn "impl<T> Box<T>" ["static Box<T> new(T v) { return Box<T>{v: v}; }"]]

def exampleCases : List ExecCase := [
  written "example_nested" (boxDecls.take 2)
    ["Pair<Box<int>, Box<string>> nested = Pair { first: Box { v: 42 }, second: Box { v: \"deep\" } };", say "{nested.first.v} {nested.second.v}",
      "Box<Pair<int, string>> outer = Box { v: Pair { first: 5, second: \"inner\" } };", say "{outer.v.first} {outer.v.second}"] ["42 deep", "5 inner"],
  written "example_closing" boxDecls ["Box<Box<int>> bb = Box<Box<int>>{v: Box<int>{v: 7}};", "Box<Box<int>> made = Box<Box<int>>::new(Box<int>{v: 7});", say "{bb.v.v} {made.v.v}"] ["7 7"],
  written "example_wrap" (boxDecls ++ [fn "<T> Box<Box<T>> wrap_twice(T x)" ["Box<T> inner = Box<T>::new(x);", "return Box<Box<T>>::new(inner);"]])
    ["Box<Box<int>> bi = wrap_twice(42);", "Box<Box<string>> bs = wrap_twice(\"deep\");", say "{bi.v.v} {bs.v.v}"] ["42 deep"] ]

/-! ## `>>` の直後に続くもの -/

private def cells2 : Nested := { tag := "cells", ty := .app "Cell" (.app "Cell" int.spec), known := scalars }

/-- 名前の始まりと、`Cell<Cell<int>>` の書き方 -/
private def suffixes : List (String × String) := [("suffix", "Cell<Cell<int>>"), ("spaced", "Cell<Cell<int> >")]

def suffixCases : List ExecCase := suffixes.flatMap fun (name, ty) =>
  let one := fun (kind : String) (body : List String) (expect : String) => written s!"{name}_{kind}" (dedup (cells2.decls ++ declsOf 8 (.app2 "Both" int.spec int.spec))) (["Cell<Cell<int>> c;", "c.v.v = 1234567;", "c.z = 8;"] ++ body) [expect]
  [one "slice" [s!"{ty}[] xs = [];", "xs.push(c);", "xs.push(c);", say "{xs.len()} {xs[1].v.v} {xs[1].z}"] "2 1234567 8", one "array" [s!"{ty}[2] xs;", "xs[1] = c;", say "{xs[0].z} {xs[1].v.v} {xs[1].z}"] "0 1234567 8",
    one "pointer" [s!"{ty}* p = &c;", say "{p->v.v} {p->z}"] "1234567 8", one "comma" [s!"Both<{ty}, int> b;", "b.a = c;", "b.b = 9;", say "{b.a.v.v} {b.a.z} {b.b}"] "1234567 8 9"]

/-! ## ジェネリック関数の本体での構築と取り出し -/

private def builders : List String := [
  fn "<T> Cell<Cell<T>> cells_with(T v)" ["Cell<T> inner;", "inner.n = 6000000000000000011;", "inner.v = v;", "inner.z = 12;", "Cell<Cell<T>> outer;", "outer.n = 6000000000000000013;", "outer.v = inner;", "outer.z = 14;", "return outer;"],
  fn "<T> T deepest(Cell<Cell<T>> c)" ["Cell<T> inner = c.v;", "return inner.v;"],
  fn "<S, T> Both<Cell<S>, Cell<T>> beside(S a, T b)" ["Cell<S> l = Cell<S>::of(15, a);", "Cell<T> r = Cell<T>::of(16, b);", "return Both<Cell<S>, Cell<T>>::of(l, r);"],
  fn "<S, T> Both<T, S> turned(Both<S, T> p)" ["Both<T, S> r;", "r.a = p.b;", "r.b = p.a;", "return r;"] ]

/-- 型引数 `k` で、入れ子の値を作って取り出す検査と、2つの値を並べて左右を入れ替える検査 -/
def builtInCases (k : Kind) : List ExecCase :=
  let decls := dedup (k.uses ++ [keepDecl k] ++ declsOf 8 (.app "Cell" k.spec) ++ declsOf 8 (.app2 "Both" k.spec int.spec) ++ builders)
  let name := fun (t : Ty) => sourceText t
  let cell := fun (t : Ty) => Ty.app "Cell" t
  [written ("cells_in_" ++ k.tag) decls
      [s!"{k.ty} v = {kept k 5};", s!"{name (cell (cell k.spec))} c = cells_with(v);", s!"{k.ty} inside = c.v.v;", say ("{c.n} {c.v.n} " ++ k.view "inside" ++ " {c.v.z} {c.z}"), s!"{k.ty} o = deepest(c);", say (k.view "o")]
      [s!"6000000000000000013 6000000000000000011 {k.shown 5} 12 14", k.shown 5],
    written ("beside_in_" ++ k.tag) decls
      [s!"{k.ty} v = {kept k 5};", s!"{name (.app2 "Both" (cell k.spec) (cell int.spec))} p = beside(v, 77);", s!"{name (.app2 "Both" (cell int.spec) (cell k.spec))} t = turned(p);", s!"{k.ty} last = t.b.v;",
        say ("{t.a.n} {t.a.v} {t.a.z} {t.b.n} " ++ k.view "last" ++ " {t.b.z}")]
      [s!"16 77 31 15 {k.shown 5} 31"]]

/-! ## 型引数にすると大きさを誤りやすい型 -/

/-- 大きいペイロードのenumを、フィールドへ代入して読む -/
def wideCases : List ExecCase := [option li, result li text].map fun k =>
  written ("wide_" ++ k.tag) (dedup (k.uses ++ [source cellForm]))
    [s!"Cell<{k.ty}> x;", "x.n = 7000000001;", s!"x.v = {k.lit 5};", "x.z = 9;", say ("{x.n} " ++ k.view "x.v" ++ " {x.z}")] [s!"7000000001 {k.shown 5} 9"]

/-- スライスを `U[2]` の `U` にする（要素は、変数へ写してから読む） -/
def rowsOfSlicesCases : List ExecCase :=
  let decls := (template "Rows" |> source) :: [fn "impl<U> Rows<U>" ["void set(int i, U v) { self.row[i] = v; }", "U at(int i) { return self.row[i]; }"]]
  let start := ["int[] a = [1, 2, 3];", "int[] b = [4, 5];", "Rows<int[]> r;", "r.n = 6;", "r.z = 7000000001;"]
  let finish := [say "{x.len()} {x[2]} {y.len()} {y[1]} {r.n} {r.z}"]
  [written "rows_of_slices_outside" decls (start ++ ["r.row[0] = a;", "r.row[1] = b;", "int[] x = r.row[0];", "int[] y = r.row[1];"] ++ finish) ["3 3 2 5 6 7000000001"],
    written "rows_of_slices_inside" decls (start ++ ["r.set(0, a);", "r.set(1, b);", "int[] x = r.at(0);", "int[] y = r.at(1);"] ++ finish) ["3 3 2 5 6 7000000001"],
    written "rows_of_slices_whole" decls (start ++ ["int[][2] rows = [a, b];", "r.row = rows;", "int[][2] back = r.row;", "int[] x = back[0];", "int[] y = back[1];"] ++ finish) ["3 3 2 5 6 7000000001"]]

/-! ## 別名とユニオン -/

def aliasCases : List ExecCase :=
  let cell := source cellForm
  let both := source bothForm
  let cells := "typedef Cells = Cell<Cell<int>>;"
  let write := ["Cells c;", "c.n = 5;", "c.v.n = 7000000001;", "c.v.v = 1234567;", "c.v.z = 8;", "c.z = 9;"]
  let view := fun (e : String) => say ("{" ++ e ++ ".n} {" ++ e ++ ".v.n} {" ++ e ++ ".v.v} {" ++ e ++ ".v.z} {" ++ e ++ ".z}")
  let shown := "5 7000000001 1234567 8 9"
  [written "alias_call" [cell, cells, fn "Cells changed(Cells c)" ["c.v.v = c.v.v + 1;", "return c;"]] (write ++ ["Cell<Cell<int>> d = changed(c);", view "c", view "d"]) [shown, "5 7000000001 1234568 8 9"],
    written "alias_pointer" [cell, cells, fn "void change(Cells* c)" ["c->v.v = 11;"]] (write ++ ["change(&c);", view "c"]) ["5 7000000001 11 8 9"],
    written "alias_rows" [cell, cells] (write ++ ["Cells[2] row;", "row[1] = c;", "Cells[] list = [];", "list.push(c);", "list.push(row[0]);", "list.push(row[1]);", view "row[0]", view "row[1]", view "list[2]"]) ["0 0 0 0 0", shown, shown],
    written "alias_global" [cell, cells, "Cells shared_cells = {n: 0, v: {n: 0, v: 0, z: 0}, z: 0};"] (write ++ [view "shared_cells", "shared_cells = c;", "shared_cells.v.z = 10;", view "shared_cells", view "c"]) ["0 0 0 0 0", "5 7000000001 1234567 10 9", shown],
    written "alias_argument" [cell, both, "typedef Entry = Both<long, double>;"] ["Cell<Entry> e;", "e.v.a = 7000000001;", "e.v.b = 1.5;", "e.z = 3;", say "{e.v.a} {e.v.b} {e.z}"] ["7000000001 1.5 3"] ]

/-- ユニオンを内側に持つ型 -/
def unionNests : List Nested := [nest ("cc", fun a _ => .app "Cell" (.app "Cell" a)) either int, nest ("cb", fun a b => .app "Cell" (.app2 "Both" a b)) either int]

def unionCases : List ExecCase := unionNests.flatMap fun t =>
  [writeCase t, literalCase .bare "literal" t, innerCase t, passCase t] ++ ((places t).filter fun p => p.1 == "array" || p.1 == "slice").map (placeCase t)

/-! ## 入れ子の形の区別 -/

/-- 葉の並びが同じ型（`int`、`long`、`short`）を、違う入れ子にする -/
def distinctCases : List ExecCase :=
  let forms := [("bb_c", "Both<Both<int, long>, short>", "x.a.a", "x.a.b", "x.b"), ("b_cb", "Both<int, Both<long, short>>", "x.a", "x.b.a", "x.b.b")]
  let decls := [source bothForm]
  [written "distinct_nesting" decls (forms.flatMap fun (n, ty, a, b, c) =>
      let x := fun (e : String) => e.replace "x" n
      [s!"{ty} {n};", s!"{x a} = 1234567;", s!"{x b} = 7000000001;", s!"{x c} = (-321) as short;", say ("{" ++ x a ++ "} {" ++ x b ++ "} {" ++ x c ++ "}")]) ["1234567 7000000001 -321", "1234567 7000000001 -321"]]

end CmVerify.Items.Cm.Gen03
