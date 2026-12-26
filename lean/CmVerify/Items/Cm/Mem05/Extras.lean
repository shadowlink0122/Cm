import CmVerify.Items.Cm.Mem05.Script
import CmVerify.Spec.Compound
import CmVerify.Spec.Step

/-!
# CM-MEM-05 の、要素の型の表に入らない検査

- 書き込みの形（複合代入、`++` と `--`、要素のフィールド、メソッドの呼び出し、式を経由したスライス）
- 添字の型と、`tiny` や `short` の範囲を超える添字と個数
- 並べて伸ばす2つのスライス、初期化子の無い宣言、ループの中のリテラルの `push`、要素の型検査を通る別の書き方
- 文書の例と、直っているはずの不具合の再現プログラム
- 関数の戻り値のスライスから直接取り出す形（コンパイルエラーになる）
-/

namespace CmVerify.Items.Cm.Mem05

open CmVerify.Gen
open CmVerify.Spec

/-- 並びの `i` 番目へ `v` を書いた後の並び（範囲の外なら空にする。書き込みの規則は `Spec/Store.lean` で求める） -/
def put (xs : List α) (i : Nat) (v : α) : List α := ((Store.run xs [.write i v]).map (·.1)).getD []

/-- 値の並びを空白で区切った行 -/
def spaced [ToString α] (xs : List α) : String := " ".intercalate (xs.map toString)

/-- 補間を並べて1行に出力する文 -/
def show' (es : List String) : String := "println(\"" ++ " ".intercalate (es.map hole) ++ "\");"

/-! ## 書き込みの形 -/

/-- 複合代入の右辺と、元の値（上位のビットを使い、結果が型の範囲に入る値にする） -/
def compounds (t : IntTy) : List (BinOp × Int × Int) :=
  let low := if t.signed then t.minVal else t.maxVal
  let bit : Int := 2 ^ (t.width - 2)
  [(.mul, t.maxVal / 3, 3), (.div, low, 7), (.mod, low, 10), (.band, t.maxVal, bit + 5), (.bor, 1, bit), (.bxor, t.maxVal, bit),
    (.shl, 3, t.width - 3), (.shr, low, 2)]

/-- 複合代入の後の値 -/
def compoundRes (t : IntTy) : List (Res Int) := (compounds t).map fun (op, a, b) => Compound.intInt op t t a b

/-- 整数の要素への複合代入と `++`、`--`（`n` は型。1つ目のスライスは `+=`、`-=` と、値を使わない `++`、`--`、2つ目は残りの複合代入と、値を使う形） -/
def updateCase (n : Num) : ExecCase :=
  let d := n.ty.maxVal / 3
  let xs : List Int := [d, d + 7, 5, 9, d * 2]
  let ys := put (put (put (put xs 0 (d + d)) 1 (d + 8)) 3 8) 4 (d * 2 - d)
  let zs := put ys 2 6
  let cs := compounds n.ty
  let us := (compoundRes n.ty).map (·.val)
  let u := fun (i : Nat) => us.getD i 0
  let steps : List (Nat × Step.Fix × Step.Dir) := [(5, .pre, .inc), (1, .post, .dec), (2, .pre, .dec)]
  let vs := steps.foldl (fun l (i, _, dir) => put l i (Step.intStoredOf dir n.ty (u i)).val) us
  let all := fun (s : String) (k : Nat) => (List.range k).map fun i => s!"{s}[{i}]"
  { name := s!"update_{n.name}"
    body := [s!"{n.name}[] xs = [" ++ ", ".intercalate (xs.map toString) ++ "];", s!"{n.name} d = {d};", "int j = 4;", "xs[0] += d;", "xs[1]++;", "--xs[3];",
      "xs[j] -= d;", show' (all "xs" 5), s!"{n.name} old = xs[2]++;", show' ("old" :: all "xs" 5),
      s!"{n.name}[] us = [" ++ ", ".intercalate (cs.map fun (_, a, _) => toString a) ++ "];"] ++
      cs.zipIdx.flatMap (fun ((op, _, b), i) => [s!"{n.name} r{i} = {b};", s!"us[{if i % 2 == 0 then toString i else s!"j + {i} - 4"}] {Compound.symbol op} r{i};"]) ++
      [show' (all "us" cs.length)] ++
      steps.zipIdx.map (fun ((i, fix, dir), k) => s!"{n.name} p{k} = {Step.expr fix dir s!"us[{i}]"};") ++
      [show' (((List.range steps.length).map fun k => s!"p{k}") ++ all "us" cs.length)]
    expect := exacts [spaced ys, spaced (5 :: zs), spaced us,
      spaced ((steps.map fun (i, fix, dir) => (Step.intValueOf fix dir n.ty (u i)).val) ++ vs)] }

-- 複合代入の結果は、どの型でも、値が規定されていて、元の値と違う
#guard nums.all fun n => ((compounds n.ty).zip (compoundRes n.ty)).all fun ((_, a, _), r) => !r.panic && !r.unspec && r.val != a
-- `++` と `--` の結果も、どの型でも、値が規定されている
#guard nums.all fun n => [(5, Step.Dir.inc), (1, .dec), (2, .dec)].all fun (i, dir) =>
  !(Step.intStoredOf dir n.ty (((compoundRes n.ty).map (·.val)).getD i 0)).unspec

/-- 浮動小数の要素への複合代入（どの値も、2進数で正確に表せる） -/
def updateFloat (t : String) : ExecCase :=
  { name := s!"update_{t}"
    body := [s!"{t}[] xs = [1.5, 2.5, -4.25, 9.0, 7.0];", "int j = 1;", "xs[j] += 0.25;", "xs[2] *= 2.0;", "xs[j + 2] /= 4.0;", "xs[4] -= 10.5;",
      show' ["xs[0] == 1.5", "xs[1] == 2.75", "xs[2] == -8.5", "xs[3] == 2.25", "xs[4] == -3.5"]]
    expect := exacts ["true true true true true"] }

def inner : List String := ["struct Pos { int x; long y; }", "struct Obj { tiny id; Pos at; int[3] cells; string name; }",
  "impl Obj { void bump() { self.at.x = self.at.x + 1; self.at.y = self.at.y - 5000000000; } int sum() { return self.at.x + self.cells[0]; } }",
  "string show_obj(Obj o) { return \"{o.id} {o.at.x} {o.at.y} {o.cells[0]} {o.cells[1]} {o.cells[2]} {o.name}\"; }",
  "Obj make_obj(int k) { return Obj{id: k as tiny, at: Pos{x: k * 10, y: (k as long) * 5000000000}, cells: [k, k + 1, k + 2], name: \"n{k}\"}; }"]

/-- 構造体の要素のフィールドへ、いろいろな形で書く（書いた要素の両隣も読む） -/
def fieldWrite (name : String) (stmts : List String) (after : String) : ExecCase :=
  { name := s!"member_{name}", decls := inner
    body := ["Obj[] os = [];", "for (int i = 1; i < 4; i++) { os.push(make_obj(i)); }", "int j = 1;"] ++ stmts ++
      ["for (int i = 0; i < os.len(); i++) { println(show_obj(os[i])); }"]
    expect := exacts ["1 10 5000000000 1 2 3 n1", after, "3 30 15000000000 3 4 5 n3"] }

def fieldWrites : List ExecCase := [
  fieldWrite "assign" ["os[1].id = -7;", "os[1].name = \"zz\";"] "-7 20 10000000000 2 3 4 zz",
  fieldWrite "nested" ["os[j].at.y = -5000000001;", "os[1].at.x = 77;"] "2 77 -5000000001 2 3 4 n2",
  fieldWrite "struct" ["os[j].at = Pos{x: 5, y: 5000000005};"] "2 5 5000000005 2 3 4 n2",
  fieldWrite "array" ["os[j].cells[2] = 2000000000;", "os[1].cells[0] = -1;"] "2 20 10000000000 -1 3 2000000000 n2",
  fieldWrite "compound" ["os[j].at.y += 5000000001;", "os[1].at.x -= 3;", "os[1].cells[1] *= 100;"] "2 17 15000000001 2 300 4 n2",
  fieldWrite "step" ["os[j].at.x++;", "os[1].at.y--;", "os[1].cells[1]++;"] "2 21 9999999999 2 4 4 n2",
  fieldWrite "method" ["os[j].bump();", "os[1].bump();"] "2 22 0 2 3 4 n2",
  fieldWrite "text" ["os[j].name += \"x\";", "os[1].name = os[0].name + os[1].name;"] "2 20 10000000000 2 3 4 n1n2x",
  fieldWrite "move" ["Obj a = os[1];", "a.at.x = 99;", "println(\"{os[1].at.x} {os[1].sum()}\");", "os[1] = a;"] "20 22" |> fun c =>
    { c with expect := exacts ["20 22", "1 10 5000000000 1 2 3 n1", "2 99 10000000000 2 3 4 n2", "3 30 15000000000 3 4 5 n3"] }]

/-- スライスを、変数でない式で指す（構造体へのポインタ、`self`、構造体の配列、入れ子の構造体） -/
def holder : List String := ["struct Box { tiny pad; long[] items; tiny end; }", "struct Room { int id; Box box; }",
  "impl Box { void add(long v) { self.items.push(v); } void put(int i, long v) { self.items[i] = v; } long take() { return self.items.pop(); } }",
  "void put_at(Box* b, int i, long v) { b->items[i] = v; b->items.push(v + 1); }", long.lineDecl, long.showDecl]

def reach (name : String) (decl : String) (xs : String) (stmts : List String) (start end' : List Int) (more : List String := []) : ExecCase :=
  let line := fun (vs : List Int) => spaced (s!"len={vs.length}" :: vs.map toString)
  { name := s!"reach_{name}", decls := holder
    body := [decl, s!"println(line_long({xs}));"] ++ stmts ++ [s!"println(line_long({xs}));"] ++ more
    expect := exacts [line start, line end'] }

def reaches : List ExecCase :=
  let xs : List Int := [5000000001, -5000000002, 3]
  let lit := "Box{pad: 1, items: [5000000001, -5000000002, 3], end: 2}"
  [ reach "pointer" s!"Box b = {lit};" "b.items" ["put_at(&b, 1, 5000000007);"] xs (put xs 1 5000000007 ++ [5000000008]),
    reach "self" s!"Box b = {lit};" "b.items" ["b.put(2, -5000000009);", "b.add(5000000010);", "b.add(8);", "long t = b.take();", "b.put(0, t);"]
      xs (put (put xs 2 (-5000000009)) 0 8 ++ [5000000010]),
    reach "nested" s!"Room r = Room\{id: 1, box: {lit}};" "r.box.items" ["r.box.items[0] = 5000000011;", "r.box.items.push(6);", "r.box.items[1] += 1;"]
      xs (put (put xs 0 5000000011) 1 (-5000000001) ++ [6]),
    reach "array" ("Box[2] bs = [" ++ lit ++ ", Box{pad: 3, items: [9], end: 4}];") "bs[0].items" ["bs[0].items[2] = -4;", "bs[1].items.push(7);", "bs[0].items.push(5);", "bs[0].items[0] ^= 1;"]
      xs (put (put xs 2 (-4)) 0 5000000000 ++ [5]),
    reach "slice" ("Box[] bs = [Box{pad: 3, items: [9], end: 4}, " ++ lit ++ "];") "bs[1].items" ["bs[1].items[2] = -4;", "bs[0].items.push(7);", "bs[1].items.push(5);", "bs[1].items[1]--;"]
      xs (put (put xs 2 (-4)) 1 (-5000000003) ++ [5]) ]

/-! ## 添字と個数 -/

/-- 添字の型（添字の値は、`tiny` が `100`、`utiny` が `200`、他は、下位の8ビットでは表せない `280`） -/
def indexCase (t : String) : ExecCase :=
  let i := if t == "tiny" then 100 else if t == "utiny" then 200 else 280
  let v := fun (k : Nat) => (nums[2]!).value (k % 290)
  { name := s!"index_{t}", decls := [(nums[2]!).kind.genDecl]
    body := ["short[] xs = [];", "for (int i = 0; i < 300; i++) { xs.push(gen_short(i % 290)); }", s!"{t} at = {i};", "short a = xs[at];", "xs[at] = -7;",
      show' ["a", s!"xs[{i - 1}]", "xs[at]", s!"xs[{i}]", s!"xs[{i + 1}]", s!"xs[{i % 256 % 200}]", "xs[299]", "xs.len()"]]
    expect := exacts [spaced [v i, v (i - 1), -7, -7, v (i + 1), if i < 200 then -7 else v (i % 256 % 200), v 299, 300]] }

/-- 70000個まで伸ばして、`utiny` と `ushort` の範囲を超える位置を、幅が32ビット以上の全ての整数の型の添字で読み書きする -/
def largeCase (k : Kind) (mul : Nat) : ExecCase :=
  let v := fun (i : Nat) => (i * mul : Int)
  let ats := ["int", "long", "uint", "ulong", "isize", "usize"].zipIdx.map fun (t, i) => (t, 65537 + i, -(i + 1 : Int))
  let near := List.range 8
  { name := s!"large_{k.tag}"
    body := [s!"{k.ty}[] xs = [];", s!"for (int i = 0; i < 70000; i++) \{ xs.push((i as {k.ty}) * ({mul} as {k.ty})); }",
      show' ["xs.len()", "xs[0]", "xs[255]", "xs[256]", "xs[65535]", "xs[65536]", "xs[69999]"]] ++
      ats.flatMap (fun (t, at', new) => [s!"{t} j_{t} = {at'};", s!"{k.ty} o_{t} = xs[j_{t}];", s!"xs[j_{t}] = {new};"]) ++
      [show' (ats.map fun (t, _, _) => s!"o_{t}"), show' (near.map fun i => s!"xs[{i}]"), show' (near.map fun i => s!"xs[{65536 + i}]"),
      "int bad = 0;", s!"for (int i = 0; i < 70000; i++) \{ if ((i < 65537 || i > 65542) && xs[i] != (i as {k.ty}) * ({mul} as {k.ty})) \{ bad++; } }", "println(\"{bad}\");"]
    expect := exacts [spaced ((70000 : Int) :: [0, 255, 256, 65535, 65536, 69999].map v), spaced (ats.map fun (_, at', _) => v at'), spaced (near.map v),
      spaced ([v 65536] ++ ats.map (·.2.2) ++ [v 65543]), "0"] }

/-! ## 並べたスライスと、宣言の形 -/

/-- 2つのスライスを、交互に伸ばす -/
def twinCase (a b : Kind) : ExecCase :=
  { name := s!"twin_{a.tag}_{b.tag}", decls := a.decls ++ b.decls
    body := [s!"{a.ty}[] xs = [];", s!"{b.ty}[] ys = [];", s!"for (int i = 0; i < 40; i++) \{ xs.push(gen_{a.tag}(i)); ys.push(gen_{b.tag}(i + 1)); }",
      s!"xs[39] = gen_{a.tag}(50);", s!"ys[0] = gen_{b.tag}(51);", s!"println(line_{a.tag}(xs));", s!"println(line_{b.tag}(ys));"]
    expect := exacts (linesOf a (List.range 40) [.write 39 50, .all] ++ linesOf b ((List.range 40).map (· + 1)) [.write 0 51, .all]) }

/-- 初期化子の無い宣言（空のスライスから始まる） -/
def bareCase (k : Kind) : ExecCase :=
  let acts : List Act := [.len, .push 1, .fill 2 8, .all]
  { name := s!"bare_{k.tag}", decls := k.decls, body := [s!"{k.ty}[] xs;"] ++ codeOf k "xs" acts, expect := exacts (linesOf k [] acts) }

/-- 書かれたとおりのプログラムの本体を持つ検査 -/
def plain (name : String) (decls body : List String) (lines : List String) : ExecCase := { name, decls, body, expect := exacts lines }

def optCell : List String := ["enum Maybe { None, Some(int) }", "struct Slot { Maybe v; int id; }",
  "int get_maybe(Maybe o) {\n    match (o) {\n        Maybe::Some(x) => { return x; }\n        Maybe::None => { return -1; }\n    }\n    return -2;\n}"]

/-- 文書の例と、再現プログラム -/
def examples : List ExecCase := [
  -- `slices.md` の「スライスの作成」
  plain "example_create" [] ["int[] xs = [];", "xs.push(10);", "xs.push(20);", "int[] ys = [1, 2, 3];", "int[5] arr = [1, 2, 3, 4, 5];", "int[] zs = arr;",
    show' ["xs.len()", "xs[0]", "xs[1]"], show' ["ys.len()", "ys[0]", "ys[1]", "ys[2]"], show' ["zs.len()", "zs[0]", "zs[4]"]] ["2 10 20", "3 1 2 3", "5 1 5"],
  -- `slices.md` の「要素のアクセスと書き込み」
  plain "example_write" [] ["int[] xs = [1, 2, 3];", "int a = xs[0];", "xs[1] = 99;", "println(\"x1={xs[1]}\");", "println(\"{a}\");"] ["x1=99", "1"],
  -- `slices.md` の「スライス専用メソッド」（`cap()` の値は規定が無いので、`len()` 以上であることだけを確かめる）
  plain "example_pop" [] ["int[] xs = [];", "xs.push(10);", "xs.push(20);", "xs.push(30);", "int p = xs.pop();", "bool room = xs.cap() >= xs.len();",
    show' ["p", "xs.len()", "room"]] ["30 2 true"],
  -- `slices.md` の「構造体のスライス」
  plain "example_people" ["struct Person {\n    string name;\n    int age;\n}"] ["Person[] people = [", "    Person { name: \"Alice\", age: 30 },",
    "    Person { name: \"Bob\", age: 25 },", "    Person { name: \"Carol\", age: 35 }", "];", "for (Person p in people) { println(\"{p.name} {p.age}\"); }"]
    ["Alice 30", "Bob 25", "Carol 35"],
  -- `slices.md` の「ユニオン型のスライス」
  plain "example_union" ["typedef Either = int | string;"] ["Either[] vals = [];", "vals.push(42 as Either);", "vals.push(\"hello\" as Either);",
    "int n = vals[0] as int;", "string s = vals[1] as string;", "println(\"n={n} s={s}\");"] ["n=42 s=hello"],
  -- `arrays.md` の「何でも格納する void* 配列」と同じ取り出し方（スライスで書く）
  plain "example_anything" ["struct Spot { int x; int y; }"] ["int n = 42;", "string s = \"hi\";", "Spot p = Spot { x: 1, y: 2 };", "void*[] arr = [&n, &s, &p];",
    "auto e0 = arr[0];", "const string ty = typeof(e0);", "const int back = *(arr[0] as int*);", "string t = *(arr[1] as string*);", "Spot q = *(arr[2] as Spot*);",
    "println(\"{ty} {back} {t} {q.x} {q.y}\");"] ["*void 42 hi 1 2"],
  -- `arrays.md` の「何でも格納する void* 配列」の関数ポインタの例（スライスで書く）
  plain "example_any_function" ["int add_two(int a, int b) { return a + b; }"] ["void*[] fns = [&add_two];", "int*(int, int) op = fns[0] as int*(int, int);",
    "const int r = op(3, 2);", "println(\"{r}\");"] ["5"],
  -- `arrays.md` の「要素の型検査」（小さい整数の要素と、型の名前を書かない構造体リテラルを、スライスで書く）
  plain "example_widen" [] ["tiny t = -1;", "short s = -300;", "int[] a = [t, s, 3];", show' ["a[0]", "a[1]", "a[2]", "a.len()"]] ["-1 -300 3 3"],
  plain "example_untyped" ["struct Mark { int x; long y; }"] ["Mark[] pts = [{ x: 1, y: 5000000002 }, { x: 3, y: -4 }];", "pts.push({ x: 5, y: 6 });",
    "for (Mark p in pts) { println(\"{p.x} {p.y}\"); }"] ["1 5000000002", "3 -4", "5 6"],
  -- `slices.md` の「ループの中でリテラルを `push` しても各要素は独立した値になります」
  plain "loop_literal" optCell ["Slot[] ss = [];", "Maybe[] ms = [];", "for (int i = 0; i < 6; i++) { ss.push(Slot{v: Maybe::Some(i), id: i * 10}); ms.push(Maybe::Some(i * 7)); }",
    "ss[2].id = -1;", "for (int i = 0; i < 6; i++) { println(\"{get_maybe(ss[i].v)} {ss[i].id} {get_maybe(ms[i])}\"); }"]
    ((List.range 6).map fun i => s!"{i} {if i == 2 then "-1" else toString (i * 10)} {i * 7}"),
  -- 4バイトのペイロードのenumを含む構造体の、要素の間隔
  plain "repro_enum_field" optCell ["Slot a;", "a.v = Maybe::Some(1);", "a.id = 10;", "Slot b;", "b.v = Maybe::Some(2);", "b.id = 20;", "Slot[] cells = [];",
    "cells.push(a);", "cells.push(b);", "println(\"id0={cells[0].id} id1={cells[1].id}\");", "cells[0].id = 77;",
    "println(\"after write: id0={cells[0].id} v1={get_maybe(cells[1].v)}\");"] ["id0=10 id1=20", "after write: id0=77 v1=2"],
  -- ジェネリック関数の中で作った、ペイロード付きenumのスライス
  plain "repro_enum_generic" ["struct NumLit { long value; }", "struct BinaryOp { int lhs; int rhs; int op; }", "enum Expr { Num(NumLit), Binary(BinaryOp) }",
    "<T> T[] make_arena(T first, T second) {\n    T[] xs = [];\n    xs.push(first);\n    xs.push(second);\n    return xs;\n}"]
    ["Expr[] arena = make_arena(Expr::Num(NumLit{value: 42}), Expr::Binary(BinaryOp{lhs: 7, rhs: 8, op: 3}));", "for (int i = 0; i < arena.len(); i++) {",
    "    match (arena[i]) {", "        Expr::Num(n) => { println(\"num {n.value}\"); }", "        Expr::Binary(b) => { println(\"bin {b.lhs} {b.rhs} {b.op}\"); }", "    }", "}"]
    ["num 42", "bin 7 8 3"],
  -- インターフェース値の要素への代入
  plain "repro_interface_write" ["interface Shape { int area(); }", "struct Sq { int s; }", "impl Sq for Shape { int area() { return self.s; } }"]
    ["Sq a = Sq{s: 1};", "Sq b = Sq{s: 2};", "Shape[] v = [a];", "v[0] = b;", "println(\"slice: {v[0].area()}\");", "Shape[] w = [a, b];", "w[0] = w[1];",
    "println(\"{w[0].area()} {w[1].area()}\");"] ["slice: 2", "2 2"],
  -- `string` の要素の `first()` と `last()`
  plain "repro_string_ends" [] ["string[] s = [];", "s.push(\"alpha\");", "s.push(\"beta\");", "string f = s.first();", "string l = s.last();", "println(\"f={f} l={l}\");",
    "string p = s.pop();", "println(\"pop={p} len={s.len()} f2={s.first()} l2={s.last()}\");"] ["f=alpha l=beta", "pop=beta len=1 f2=alpha l2=alpha"]]

/-- 関数の戻り値のスライスから直接 `pop` する形（一時の値の変更は、診断を出して止まる） -/
def rejectPop : ExecCase :=
  { name := "reject_pop_returned", decls := ["long[] made() {\n    long[] out = [5000000001, 5000000002];\n    return out;\n}"]
    body := ["long v = made().pop();", "println(\"{v}\");"], expect := [], ending := .reject ["could not resolve the slice receiver of a builtin call"] }

/-- 表に入らない検査のまとまり -/
def extraBatches : List Batch := [
  { name := "update", cases := (nums.map updateCase) ++ [updateFloat "float", updateFloat "double",
    plain "update_string" [] ["string[] xs = [\"a\", \"b\", \"c\"];", "int j = 1;", "xs[j] += \"zz\";", "xs[2] = xs[0] + xs[1];", "println(\"{xs[0]} {xs[1]} {xs[2]}\");"]
      ["a bzz abzz"]] },
  { name := "member", cases := fieldWrites ++ reaches },
  { name := "index", cases := (["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong"].map indexCase) ++ [largeCase int 30000, largeCase long 5000000001] },
  { name := "twin", cases := [twinCase tiny long, twinCase named rgb, twinCase cmd text, twinCase value speak] ++ [int, text, cmd, speak].map bareCase },
  { name := "example", cases := examples },
  { name := "reject-pop", cases := [rejectPop] }]

end CmVerify.Items.Cm.Mem05
