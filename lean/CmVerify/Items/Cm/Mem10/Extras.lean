import CmVerify.Items.Cm.Mem10.Checks

/-!
# CM-MEM-10 の、表に入らない検査

- 配列の配列、フィールドの配列、ループの中のリテラルの `push`（`grid_`、`row_`、`loop_`）、メソッド、構造体のスライス、ジェネリック関数と再帰、部分スライス（`method_`、`holders_`、`through_`、`part_`）、300個の変種（`tags_`）、自分自身へのポインタ（`recursive_`）、定数での初期化（`constant_`）
- 型の位置へ直接書いたユニオン（`inline_`。大きさは規定しないので、値だけを確かめる）
- ユニオン、ペイロード付きenum、ジェネリック構造体の具体化、構造体の別名を変種に書いたユニオンの、大きさと間隔（`stride_`）
- 今の `cm` で誤る形（`order_`、`tag_`、`inner_`、`param_`。検査ごとに別のプログラムにする）
-/

namespace CmVerify.Items.Cm.Mem10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Layout (Ty)

/-- 検査を作る -/
def plainCase (name : String) (decls body lines : List String) : ExecCase := { name, decls, body, expect := lines.map (Line.exact ·) }

/-- 大きさの違う変種を混ぜたユニオン（`mix`）を、入れ子の置き場所に置く検査 -/
def placeCases : List ExecCase :=
  let u := mix
  let grid := ((List.range 6).set 3 8).set 4 12
  [ u.test "grid" [] [s!"{u.name}[2][3] g = [{u.genList [0, 1]}, {u.genList [2, 3]}, {u.genList [4, 5]}];", s!"g[1][1] = {u.gen "8"};", "int at = 2;", s!"g[at][0] = {u.gen "12"};",
      s!"for (int i = 0; i < 3; i++) \{ for (int j = 0; j < 2; j++) \{ println({u.view "g[i][j]"}); } }"] (grid.map u.shown),
    u.test "row" [s!"struct Row \{ tiny a; {u.name}[3] cells; int b; }", func "string row(Row r)" ["return \"{r.a} \" + " ++ u.view "r.cells[0]" ++ " + \" \" + " ++ u.view "r.cells[1]" ++ " + \" \" + " ++ u.view "r.cells[2]" ++ " + \" {r.b}\";"]]
      [s!"Row r = Row\{a: (-7 as tiny), cells: {u.genList [0, 1, 2]}, b: -70000};", out "row(r)", s!"r.cells[1] = {u.gen "11"};", out "row(r)", s!"r.cells[2] = {u.gen "8"};", "r.cells[0] = null as Mix;", out "row(r)"]
      ([[0, 1, 2], [0, 11, 2], [9, 11, 8]].map fun ks => "-7 " ++ " ".intercalate (ks.map u.shown) ++ " -70000"),
    u.test "loop" [] [s!"{u.name}[] xs;", "for (int i = 0; i < 5; i++) { xs.push(((i as long) * (5000000001 as long)) as Mix); xs.push((i as tiny) as Mix); }",
      s!"for (int i = 0; i < 10; i++) \{ println({u.view "xs[i]"}); }"] ((List.range 5).flatMap fun i => [s!"long:{i * 5000000001}", s!"tiny:{i}"]),
    -- フィールドを読んで返すメソッド、書き換えるメソッド、入れ替えて前の値を返すメソッド
    u.test "method" ["struct Keep { tiny a; Mix m; long z; }", "impl Keep { Mix take() { return self.m; } void put(Mix v) { self.m = v; } Mix swap(Mix v) { Mix old = self.m; self.m = v; return old; } }"]
      [s!"Keep k = Keep\{a: (-7 as tiny), m: {u.gen "0"}, z: -5000000001};", out (u.view "k.take()"), s!"k.put({u.gen "8"});", out (u.view "k.m"), s!"Mix old = k.swap({u.gen "4"});",
       out s!"{u.view "old"} + \" \" + {u.view "k.take()"} + \" \{k.a} \{k.z}\""]
      [u.shown 0, u.shown 8, s!"{u.shown 8} {u.shown 4} -7 -5000000001"],
    -- ユニオンのフィールドを持つ構造体を要素とするスライス
    u.test "holders" ["struct Holder { tiny a; Mix m; long z; }"]
      ["Holder[] hs = [];", s!"for (int i = 0; i < 9; i++) \{ hs.push(Holder\{a: (i as tiny), m: {u.gen "i"}, z: (i as long) - (5000000001 as long)}); }", s!"hs[2].m = {u.gen "8"};", s!"hs[1].m = {u.gen "2"};",
       "for (Holder h in hs) { println(\"{h.a} \" + " ++ u.view "h.m" ++ " + \" {h.z}\"); }"]
      ((((List.range 9).set 2 8).set 1 2).zipIdx.map fun (k, i) => s!"{i} {u.shown k} {(i : Int) - 5000000001}"),
    -- ジェネリック関数と、再帰する関数の、仮引数と戻り値
    u.test "through" ["<T> T echo(T x) { return x; }", "<T> T second(tiny a, T x, long b, T y) { return y; }", "Mix deep(int n, Mix v) { if (n == 0) { return v; } return deep(n - 1, v); }"]
      [s!"for (int k = 0; k < 14; k++) \{ Mix x = {u.gen "k"}; Mix a = echo(x); Mix b = second(-1 as tiny, x, -5000000001, {u.gen "k + 1"}); Mix c = deep(k, x); println({u.view "a"} + \" \" + {u.view "b"} + \" \" + {u.view "c"}); }"]
      ((List.range 14).map fun k => s!"{u.shown k} {u.shown (k + 1)} {u.shown k}"),
    -- スライスの部分スライス
    u.test "part" [u.allDecl] [s!"Mix[] xs = {u.genList [0, 1, 2, 3, 4, 5, 8]};", "Mix[] some = xs[1:4];", "println(all_mix(some));", s!"some[1] = {u.gen "11"};", "println(all_mix(some));"]
      [u.line [1, 2, 3], u.line [1, 11, 3]] ]

/-- 変種が300個あるユニオン（タグが1バイトに収まらない値になる） -/
def tagCase : ExecCase :=
  let used := [0, 1, 44, 255, 256, 257, 299]
  plainCase "tags_wide"
    ((List.range 300).map (fun i => s!"struct V{i} \{ long a; int b; }") ++
      ["typedef Tags = " ++ " | ".intercalate ((List.range 300).map fun i => s!"V{i}") ++ ";",
       func "string show_tags(Tags v)" (used.map (fun i => s!"if (v is V{i}) \{ V{i} p{i} = v as V{i}; return \"V{i}:\{p{i}.a},\{p{i}.b}\"; }") ++ ["return \"other\";"]),
       func "int tag_of(Tags* p)" ["int* t = p as int*;", "return *t;"]])
    (used.flatMap fun i => [s!"Tags t{i} = V{i}\{a: {5000000001 + i}, b: -{i}} as Tags;", out s!"show_tags(t{i})", out s!"\"\{tag_of(&t{i})}\""])
    (used.flatMap fun i => [s!"V{i}:{5000000001 + i},{-(i : Int)}", toString i])

/-- 自分自身へのポインタを持つ構造体を、変種に持つユニオン -/
def treeCase : ExecCase :=
  plainCase "recursive_tree"
    ["struct Fork { Bush* l; Bush* r; tiny k; }", "typedef Bush = long | Fork | null;",
     func "long total(Bush* t)" ["Bush v = *t;", "if (v is long) { long x = v as long; return x; }",
       "if (v is Fork) { Fork f = v as Fork; return total(f.l) * 10 + total(f.r) + f.k; }", "return 1000;"]]
    ["Bush a = (5000000001 as long) as Bush;", "Bush b = (-7 as long) as Bush;", "Bush n = null as Bush;", "Bush c = Fork{l: &a, r: &b, k: (-3 as tiny)} as Bush;",
     "Bush e = Fork{l: &c, r: &n, k: (5 as tiny)} as Bush;", "println(\"{total(&c)} {total(&e)} {__sizeof__(Bush)}\");"]
    [let c : Int := 5000000001 * 10 - 7 - 3; s!"{c} {c * 10 + 1000 + 5} {(Layout.sizeOf (Layout.Union.ty [some (.prim .long), some (.struct [.pointer, .pointer, .prim .tiny]), none])).getD 0}"]

/-- 値の違う定数だけで初期化した、グローバル変数と `static` 変数 -/
def constantCase : ExecCase :=
  let u := ladder
  u.test "constant"
    ["Ladder first = (5000000001 as long) as Ladder;", "Ladder[4] rest = [(-7 as tiny) as Ladder, 2.5 as Ladder, \"word\" as Ladder, (30000 as short) as Ladder];", "long last = -5000000001;",
     func "string count()" ["static Ladder kept = 77 as Ladder;", "string s = show_ladder(kept);", "kept = (-5000000002 as long) as Ladder;", "return s;"]]
    ["println(show_ladder(first));", "for (int i = 0; i < 4; i++) { println(show_ladder(rest[i])); }", "println(\"{last}\");", "println(count());", "println(count());"]
    ["long:5000000001", "tiny:-7", s!"double:{(2.5 : Float).toBits.toNat}", "string:[word]", "short:30000", "-5000000001", "int:77", "long:-5000000002"]

/-! ## 型の位置へ直接書いたユニオン -/

/-- 型の名前を、直接書いたユニオンにした検査（`null` か、変種と型が同じ変数の値を入れる） -/
def inlineCases : List ExecCase :=
  let wide := "struct Pair { long a; long b; }"
  let show1 := func "string text1(int | null v)" ["if (v is null) { return \"null\"; }", "int n = v as int;", "return \"int {n}\";"]
  let show2 := func "string text2(string | Pair | null v)"
    ["if (v is Pair) { Pair p = v as Pair; return \"pair {p.a} {p.b}\"; }", "if (v is string) { string s = v as string; return \"string {s}\"; }", "return \"null {v is null}\";"]
  let make1 := func "int | null make1(int k)" ["if (k < 0) { return null; }", "int n = k * -70000;", "return n;"]
  let make2 := func "string | Pair | null make2(int k)"
    ["if (k % 3 == 0) { Pair p = Pair{a: (k as long) - (5000000001 as long), b: -1}; return p; }", "if (k % 3 == 1) { string s = \"w{k}\"; return s; }", "return null;"]
  let w0 (k : Int) := s!"pair {k - 5000000001} -1"
  [ plainCase "inline_local" [wide, show1, show2] ["int | null a = null;", "println(text1(a));", "int n = -2147483647;", "a = n;", "println(text1(a));", "Pair p = Pair{a: -5000000001, b: 7};",
      "string | Pair | null b = p;", "println(text2(b));", "string s = \"あ\";", "b = s;", "println(text2(b));", "b = null;", "println(text2(b));", "println(text1(a));"]
      ["null", "int -2147483647", "pair -5000000001 7", "string あ", "null true", "int -2147483647"],
    plainCase "inline_call" [wide, show1, show2, make1, make2] ["for (int k = -1; k < 3; k++) { println(text1(make1(k))); }", "for (int k = 0; k < 6; k++) { println(text2(make2(k))); }"]
      ["null", "int 0", "int -70000", "int -140000", w0 0, "string w1", "null true", w0 3, "string w4", "null true"],
    plainCase "inline_field" [wide, show1, show2, make1, make2, "struct Config { tiny a; int | null t; short b; string | Pair | null h; long c; }",
        func "string config(Config c)" ["return \"{c.a} \" + text1(c.t) + \" {c.b} \" + text2(c.h) + \" {c.c}\";"]]
      ["Config c = Config{a: (-7 as tiny), t: make1(1), b: (-300 as short), h: make2(1), c: -5000000001};", "println(config(c));", "c.h = make2(3);", "println(config(c));", "c.t = make1(-1);", "println(config(c));",
       "Config[2] cs = [c, c];", "cs[0].h = make2(2);", "cs[1].t = make1(2);", "println(config(cs[0]));", "println(config(cs[1]));"]
      ["-7 int -70000 -300 string w1 -5000000001", s!"-7 int -70000 -300 {w0 3} -5000000001", s!"-7 null -300 {w0 3} -5000000001", "-7 null -300 null true -5000000001", s!"-7 int -140000 -300 {w0 3} -5000000001"],
    -- ペイロードの大きさが同じで、変種の違う3つのユニオン
    plainCase "inline_shared"
      [func "string pick1(int | string v)" ["if (v is int) { int n = v as int; return \"int {n}\"; }", "string s = v as string;", "return \"string {s}\";"],
       func "string pick2(string | long v)" ["if (v is long) { long n = v as long; return \"long {n}\"; }", "string s = v as string;", "return \"string {s}\";"],
       func "string pick3(bool | double | null v)" ["if (v is null) { return \"null\"; }", "if (v is bool) { bool b = v as bool; return \"bool {b}\"; }", "double d = v as double;", "return \"double {d}\";"]]
      ["int n = -5;", "long l = -5000000001;", "string s = \"x\";", "double d = 2.5;", "bool b = true;", "int | string a = n;", "string | long c = l;", "bool | double | null e = d;",
       "println(pick1(a) + \" \" + pick2(c) + \" \" + pick3(e));", "a = s;", "c = s;", "e = b;", "println(pick1(a) + \" \" + pick2(c) + \" \" + pick3(e));"]
      ["int -5 long -5000000001 double 2.5", "string x string x bool true"] ]

/-! ## 今の `cm` で値の格納が誤る変種を持つユニオン -/

/-- ユニオンを変種に持つユニオン -/
def outer : Union := { tag := "outer", name := "Outer", arms := [s12.kind, bool] }

/-- ペイロード付きenumの変種（配置は、同じペイロードを持つenumの定義から求める） -/
def shape : Kind :=
  { tag := "shape", ty := "Shape", lay := Layout.Enum.ty [some (.prim .int), some trio.lay, none]
    uses := trio.base ++ ["enum Shape { Dot(int), Tri(Trio), Empty }"], gen := ["Trio t = gen_trio(k);", "return Shape::Tri(t);"]
    view := ["match (v) {", "    Shape::Dot(x) => { return \"dot {x}\"; }", "    Shape::Tri(y) => { return show_trio(y); }", "    Shape::Empty => { return \"empty\"; }", "}", "return \"?\";"]
    lit := fun k => s!"Shape::Tri({trio.lit k})", shown := trio.shown, direct := false, pattern := false }

def shaped : Union := { tag := "shaped", name := "Shaped", arms := [int, shape] }

/-- ジェネリック構造体の具体化の変種 -/
def box : Kind :=
  { tag := "box", ty := "Box<long>", lay := .struct [.prim .long, .prim .long], uses := long.base ++ ["struct Box<T> { T v; T w; }"]
    gen := ["return Box<long>{v: gen_long(k), w: gen_long(k + 1)};"], view := ["return \"{v.v} {v.w}\";"]
    lit := fun k => s!"Box<long>\{v: {long.lit k}, w: {long.lit (k + 1)}}", shown := fun k => s!"{long.shown k} {long.shown (k + 1)}", direct := false, pattern := false }

def boxed : Union := { tag := "boxed", name := "Boxed", arms := [box, text] }

/-- 構造体の別名の変種 -/
def aliased : Union := { tag := "aliased", name := "Aliased", arms := [int, some { trio with tag := "same", ty := "Same", uses := trio.uses ++ ["typedef Same = Trio;"] }] }

/-- 大きさと、配列の要素の間隔（値は読まない） -/
def strideCase (u : Union) : ExecCase :=
  let s := (Layout.sizeOf u.lay).getD 0
  { name := s!"stride_{u.tag}", decls := u.arms.flatMap (fun a => (a.map (·.base)).getD []) ++ [s!"typedef {u.name} = " ++ " | ".intercalate (u.arms.map fun a => (a.map (·.ty)).getD "null") ++ ";"]
    body := (List.range 2).flatMap (fun i => (u.arm i).toList.map fun q => s!"{q.ty} v{i} = gen_{q.tag}(1);") ++
      [s!"{u.name}[3] arr = [v0 as {u.name}, v1 as {u.name}, v0 as {u.name}];",
       out s!"\"{hole s!"__sizeof__({u.name})"} {hole s!"__alignof__({u.name})"} {hole "(&arr[1]) as long - (&arr[0]) as long"} {hole "(&arr[2]) as long - (&arr[0]) as long"}\""]
    expect := [.exact s!"{s} {(Layout.alignOf u.lay).getD 0} {s} {2 * s}"] }

def strideCases : List ExecCase := [outer, shaped, boxed, aliased].map strideCase

/-- 値を入れた後のタグだけを読む検査（`src` は、入れる値を作る文。値の変数は `x`） -/
def tagOnly (name : String) (decls : List String) (vs : Layout.Union.Variants) (union : String) (src : String) (i : Nat) : ExecCase :=
  plainCase s!"tag_{name}" (decls ++ [Union.peekDecl]) [src, s!"{union} u = x as {union};", "utiny* p = (&u) as utiny*;", out s!"peek(p, 0, {Layout.tagSize})"]
    (Union.imageLines ((Layout.Union.image vs i []).take Layout.tagSize))

/-- 今の `cm` で誤る形の検査（1件ずつ、別のプログラムにする） -/
def oddCases : List ExecCase :=
  let long' := some (.prim .long)
  let point := "struct Point { long x; long y; }"
  let order (name : String) (decls : List String) (field value : String) := plainCase name decls
    [s!"Item it = Item\{value: {value}, id: 3};", s!"Late g = it.value{field};", "Point p = g as Point;", "println(\"{p.x} {p.y} {it.id}\");"] ["5000000001 -2 3"]
  let late := "Point{x: 5000000001, y: -2} as Late"
  [ -- 型の定義の順序に制限があると書いた文書は無い
    order "order_variant" ["typedef Late = int | Point;", "struct Item { Late value; int id; }", point] "" late,
    order "order_array" ["typedef Late = int | Point;", "struct Item { Late[2] value; int id; }", point] "[1]" s!"[4 as Late, {late}]",
    tagOnly "enum" ["enum Color { Red, Green }", "typedef Paint = int | Color;"] [some (.prim .int), some .plainEnum] "Paint" "Color x = Color::Green;" 1,
    tagOnly "payload_enum" ["enum Mark { None, At(long) }", "typedef Marked = int | Mark;"] [some (.prim .int), some (Layout.Enum.ty [none, long'])] "Marked" "long n = -3; Mark x = Mark::At(n);" 1,
    tagOnly "generic" ["struct Crate<T> { T v; }", "typedef Crated = Crate<long> | string;"] [some (.struct [.prim .long]), some .text] "Crated" "long n = -3; Crate<long> x = Crate<long>{v: n};" 0,
    tagOnly "alias" ["typedef Count = int;", "typedef Counted = null | Count;"] [none, some (.prim .int)] "Counted" "int x = -3;" 1,
    tagOnly "pointers" ["typedef Refs2 = int* | long*;"] [some .pointer, some .pointer] "Refs2" "long n = -3; long* x = &n;" 1,
    tagOnly "arrays" ["typedef Runs = int[2] | int[3];"] [some (.array (.prim .int) 2), some (.array (.prim .int) 3)] "Runs" "int[3] x = [1, 2, 3];" 1,
    -- 内側のユニオンのタグは、外側のペイロードの先頭の4バイトに置かれる
    plainCase "inner_union" ["typedef Leaf = bool | int;", "typedef Stem = Leaf | string;", Union.peekDecl]
      ["Leaf x = 7 as Leaf;", "Stem u = x as Stem;", "utiny* p = (&u) as utiny*;", "println(peek(p, 0, 8));"]
      (let leaf : Layout.Union.Variants := [some (.prim .bool), some (.prim .int)]
       Union.imageLines ((Layout.Union.image [some (Layout.Union.ty leaf), some .text] 0 (Layout.Union.image leaf 1 (Layout.Enum.bytes 4 7))).take 8)) ]

/--
ユニオンの固定長配列を値で受け取る関数が、`double` の変種を取り出して `long` へ変換する検査。

arm64のmacOSの `-O0` では、呼び出し側と違う位置から引数を読む。
値を整数にしたので、`long` への変換の丸めによらない。
-/
def arrayParamCase : ExecCase :=
  plainCase "param_array" ["typedef Pay = int | double;", func "long second(Pay[2] us)" ["double d = us[1] as double;", "return d as long;"]]
    ["Pay[2] us = [100 as Pay, -5000000001.0 as Pay];", "println(\"{second(us)}\");"] ["-5000000001"]

/-- 定義の順序だけが違う、コンパイルできる対照の検査 -/
def orderControl : ExecCase :=
  plainCase "order_control" ["struct Point { long x; long y; }", "typedef Late = int | Point;", "struct Item { Late value; int id; }"]
    ["Item it = Item{value: Point{x: 5000000001, y: -2} as Late, id: 3};", "Late g = it.value;", "Point p = g as Point;", "println(\"{p.x} {p.y} {it.id}\");"] ["5000000001 -2 3"]

end CmVerify.Items.Cm.Mem10
