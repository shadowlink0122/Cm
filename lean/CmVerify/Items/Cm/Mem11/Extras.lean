import CmVerify.Items.Cm.Mem11.Tables

/-!
# CM-MEM-11 の、表に入らない検査

- 文書の例（`example_`）
- ループの中の代入、ポインタの葉の指す先への代入、連結リスト、代入の連鎖、同じ値の中から読んだ添字、大きな添字
- 今の `cm` で誤る形の検査（`oddCases`）: 1件ずつ別のプログラムにする
-/

namespace CmVerify.Items.Cm.Mem11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Place (Val Path set?)

/-- 行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 葉への代入の並びを行った後の値 -/
def written (v : Val String) (ws : List (Path × String)) : Val String := ws.foldl (fun v (p, s) => (set? v p (.leaf s)).getD v) v

def pointDecl : String := "struct Point { int x; int y; }"
def lineDecl : String := "struct Line { Point start; Point end; }"

/-- 文書の例 -/
def exampleCases : List ExecCase :=
  [{ name := "example_line", decls := [pointDecl, lineDecl]
     body := ["Line line;", "line.start.x = 0;", "line.start.y = 0;", "line.end.x = 100;", "line.end.y = 100;",
       "println(\"Line from ({line.start.x}, {line.start.y}) to ({line.end.x}, {line.end.y})\");"]
     expect := exacts ["Line from (0, 0) to (100, 100)"] },
   { name := "example_circle", decls := [pointDecl, "struct Circle { Point center; double radius; }"]
     body := ["Circle c;", "c.center.x = 50;", "c.center.y = 50;", "c.radius = 10.0;", "println(\"{c.center.x} {c.center.y} {c.radius as int}\");"]
     expect := exacts ["50 50 10"] },
   { name := "example_nested_type", decls := ["struct Outer { struct Inner { int mem; }; enum Mode { FAST, SLOW } Inner inner; Mode mode; }"]
     body := ["Outer o;", "o.inner.mem = 42;", "o.mode = Outer::Mode::FAST;", "Outer::Inner i;", "i.mem = 99;",
       "println(\"{o.inner.mem} {o.mode == Outer::Mode::FAST} {i.mem}\");"]
     expect := exacts ["42 true 99"] },
   { name := "example_declarator", decls := ["struct { struct { int mem; } str; } STR;", "struct Pair { struct Inner { int mem; } a, b; enum { FAST, SLOW } mode; };"]
     body := ["STR.str.mem = 42;", "println(STR.str.mem);", "Pair o;", "o.a.mem = 1;", "o.b.mem = 2;", "println(\"{o.a.mem} {o.b.mem}\");"]
     expect := exacts ["42", "1 2"] },
   { name := "example_points", decls := [pointDecl]
     body := ["Point[3] points;", "points[0].x = 0;", "points[0].y = 0;", "points[1].x = 10;", "points[1].y = 20;", "points[2].x = 30;", "points[2].y = 40;",
       "for (int i = 0; i < 3; i++) { println(\"Point[{i}]: ({points[i].x}, {points[i].y})\"); }"]
     expect := exacts ["Point[0]: (0, 0)", "Point[1]: (10, 20)", "Point[2]: (30, 40)"] },
   { name := "example_struct_array", decls := [pointDecl]
     body := ["Point[4] pts;", "for (int i = 0; i < 4; i++) { pts[i].y = i * 2; }", "for (int j = 0; j < 4; j++) { println(\"{pts[j].x} {pts[j].y}\"); }"]
     expect := exacts ["0 0", "0 2", "0 4", "0 6"] },
   { name := "example_matrix"
     body := ["int[4][3] matrix;", "matrix[0][0] = 1;", "matrix[0][1] = 2;", "println(\"{matrix[0][0]} {matrix[0][1]} {matrix[1][0]}\");",
       "for (int i = 0; i < 3; i++) { for (int j = 0; j < 4; j++) { matrix[i][j] = i * 4 + j; } }",
       "for (int r = 0; r < 3; r++) { println(\"{matrix[r][0]} {matrix[r][1]} {matrix[r][2]} {matrix[r][3]}\"); }"]
     expect := exacts ["1 2 0", "0 1 2 3", "4 5 6 7", "8 9 10 11"] },
   { name := "example_pointer", decls := [pointDecl]
     body := ["Point pt = Point{x: 10, y: 20};", "Point* ptr = &pt;", "(*ptr).x = 30;", "println(\"{pt.x} {pt.y}\");", "(*ptr).y = 40;", "println(\"{pt.x} {pt.y}\");"]
     expect := exacts ["30 20", "30 40"] }]

/-- ループの中の代入（全ての要素の `l` と、行ごとの `tag` を書き換える） -/
def loopCases : List ExecCase :=
  let writes : List (Path × String) := (List.range 3).flatMap fun i =>
    ((List.range 2).map fun j => (path s!"mids.{i}.leaves.{j}.l", (Kind.num .long).shown (100 + i * 10 + j))) ++ [(path s!"mids.{i}.tag", (Kind.num .int).shown (150 + i))]
  let loop (base : String) : String := "for (int i = 0; i < 3; i++) { for (int j = 0; j < 2; j++) { " ++ base ++ "mids[i].leaves[j].l = gen_long(100 + i * 10 + j); } " ++
    base ++ "mids[i].tag = gen_int(150 + i); }"
  let make (tag base call : String) (tops : List String) : ExecCase :=
    let r := bare tag topTy base
    { name := s!"loop_{tag}", imports := ["std::io::print"], decls := topTy.decls ++ tops, body := r.setup ++ [call] ++ r.emit
      expect := [r.line (written r.tree writes) "loop"] }
  [make "local" "a." (loop "a.") [], make "arrow" "p->" ("Top* p = &a; " ++ loop "p->") [],
   make "self" "self." "a.fill_loop();" ["impl Top { void fill_loop() { " ++ loop "self." ++ " } }"]]

/-- 大きな添字（下位の8ビットか16ビットだけでは表せない位置と、最上位のビットが立つ符号なしの型の値） -/
def bigCases : List ExecCase :=
  let decl := "struct Big { short head; tiny[70000] low; Leaf[300] many; int tail; }"
  let count := "int count_big(Big* p) { int bad = 0; for (int i = 0; i < 70000; i++) { if (p->low[i] != ((i % 100) as tiny)) { bad++; } } for (int j = 0; j < 300; j++) { if (p->many[j].l != (j as long) || p->many[j].s != (j as short) || p->many[j].i != -j) { bad++; } } return bad; }"
  let fill := "void fill_big(Big* p) { p->head = 7 as short; p->tail = 8; for (int i = 0; i < 70000; i++) { p->low[i] = (i % 100) as tiny; } for (int j = 0; j < 300; j++) { p->many[j].l = j as long; p->many[j].s = j as short; p->many[j].i = -j; } }"
  let make (tag base : String) (ls tops : List String) (call : Option String) : ExecCase :=
    let ws := [s!"{base}low[k] = -5 as tiny;", s!"{base}low[w] = -6 as tiny;", s!"{base}many[m].l = -5000000001 as long;", s!"{base}many[299].s = -9 as short;",
      s!"{base}low[h] = -7 as tiny;", s!"{base}many[q].i = -8;"]
    let vars := "int k = 65538; long w = 69999; ushort m = 258; ushort h = 40000; utiny q = 200;"
    { name := s!"big_{tag}", decls := leafTy.decls ++ [decl, count, fill] ++ tops
      body := ["Big a;", "fill_big(&a);", "println(\"{count_big(&a)}\");"] ++ ls ++ (match call with
        | some c => [c]
        | none => vars :: ws) ++
        ["println(\"{count_big(&a)} {a.head} {a.low[2]} {a.low[65538]} {a.low[69999]} {a.many[2].l} {a.many[258].l} {a.many[299].s} {a.low[40000]} {a.many[200].i} {a.tail}\");"]
      expect := exacts ["0", "6 7 2 -5 -6 2 -5000000001 -9 -7 -8 8"] }
  [make "local" "a." [] [] none, make "arrow" "p->" ["Big* p = &a;"] [] none,
   make "self" "" [] ["impl Big { void poke_big() { int k = 65538; long w = 69999; ushort m = 258; ushort h = 40000; utiny q = 200; self.low[k] = -5 as tiny; self.low[w] = -6 as tiny; self.many[m].l = -5000000001 as long; self.many[299].s = -9 as short; self.low[h] = -7 as tiny; self.many[q].i = -8; } }"] (some "a.poke_big();")]

/-- 表に入らない形 -/
def miscCases : List ExecCase :=
  let r := bare "local" topTy "a."
  let node := "struct Node { short pad; long v; Node* next; tiny tail; }"
  let pins := "struct Pins { tiny pad; long*[2] ps; short tail; }"
  [{ name := "misc_pointer_leaf", decls := [pins]
     body := ["long[3] cells = [10 as long, 20 as long, 30 as long];", "Pins one = Pins{pad: 1, ps: [&cells[0], &cells[1]], tail: 2};", "Pins two = Pins{pad: 3, ps: [&cells[1], &cells[2]], tail: 4};",
       "Pins[2] a = [one, two];", "int i = 1;", "*a[i].ps[0] = -5000000001 as long;", "for (int j = 0; j < 3; j++) { println(\"{cells[j]}\"); }",
       "*(a[0].ps[0]) += 5 as long;", "a[0].ps[i] = &cells[2];", "*a[0].ps[i] = 7000000000 as long;",
       "for (int k = 0; k < 3; k++) { println(\"{cells[k]}\"); }", "println(\"{a[0].pad} {a[0].tail} {a[1].pad} {a[1].tail} {*(a[1].ps[0])}\");"]
     expect := exacts ["10", "-5000000001", "30", "15", "-5000000001", "7000000000", "1 2 3 4 -5000000001"] },
   { name := "misc_linked_list", decls := [node]
     body := ["Node c = Node{pad: 7, v: 3, next: null as Node*, tail: 8};", "Node b = Node{pad: 5, v: 2, next: &c, tail: 6};", "Node a = Node{pad: 3, v: 1, next: &b, tail: 4};",
       "a.next->next->v = -5000000001 as long;", "println(\"{a.v} {b.v} {c.v}\");", "a.next->v += 5 as long;", "a.next->next->v++;", "Node* p = &a;", "p->next->next->tail = -8 as tiny;", "(*(*p).next).pad = -5 as short;",
       "println(\"{a.pad} {a.v} {a.tail} {b.pad} {b.v} {b.tail} {c.pad} {c.v} {c.tail}\");"]
     expect := exacts ["1 2 -5000000001", "3 1 4 -5 7 6 7 -5000000000 -8"] },
   { name := "misc_chained", imports := ["std::io::print"], decls := topTy.decls
     body := r.setup ++ ["a.mids[1].leaves[0].l = a.mids[2].leaves[1].l = gen_long(90);"] ++ r.emit
     expect := [r.line (written r.tree [(path "mids.1.leaves.0.l", (Kind.num .long).shown 90), (path "mids.2.leaves.1.l", (Kind.num .long).shown 90)]) "chained"] },
   { name := "misc_own_index", imports := ["std::io::print"], decls := topTy.decls
     body := r.setup ++ ["a.mids[0].tag = 1;", "a.mids[1].tag = 2;", "a.mids[a.mids[0].tag].leaves[a.mids[0].tag].s = gen_short(91);", "a.mids[a.mids[a.mids[0].tag].tag].leaves[0].l = gen_long(92);"] ++ r.emit
     expect := [r.line (written r.tree [(path "mids.0.tag", "1"), (path "mids.1.tag", "2"), (path "mids.1.leaves.1.s", (Kind.num .short).shown 91), (path "mids.2.leaves.0.l", (Kind.num .long).shown 92)]) "own"] },
   { name := "misc_value_param", imports := ["std::io::print"]
     decls := topTy.decls ++ ["void take_top(Top a, int i) { a.mids[i].leaves[1].l = gen_long(93); a.mid.tag = gen_int(94); show_Top(a); println(\"\"); }"]
     body := r.setup ++ ["take_top(a, 2);"] ++ r.emit
     expect := [.exact (flat (written r.tree [(path "mids.2.leaves.1.l", (Kind.num .long).shown 93), (path "mid.tag", (Kind.num .int).shown 94)])), r.line r.tree "caller"] }]

/-- 別名を型にしたフィールドのうち、正しく動く形（スカラの別名と、スカラの配列の別名） -/
def aliasCases : List ExecCase :=
  let t := Ty.struct "Plain" [("pad", tiny), ("id", .alias "Id" long), ("row", .alias "Row" (.array short 3)), ("ids", .array (.alias "Id" long) 2), ("tail", utiny)]
  ["local", "arrow", "self"].zipIdx.map fun (tag, i) => onRoot "alias" t tag (sets ["row.1", "ids.1", "id", "ids.0", "row.2"]) i

/-- 幅の違う値を入れる代入のうち、正しく動く形（ローカル変数を根元にしたもの） -/
def wideCases : List ExecCase :=
  [onRoot "wide_top" topTy "local" (wides [("mids.1.leaves.1.l", 7), ("mids.2.leaves.0.l", -3), ("mid.leaves.0.t", 5), ("mids.0.leaves.1.s", 300), ("mid.leaves.1.l", 9)]) 1,
   onRoot "wide_board" boardTy "local" (wides [("tiles.1.2.r", 200), ("tiles.0.1.v.1", 60000), ("grid.2.1", -300), ("head", -5)]) 1,
   onRoot "wide_compound" boardTy "local" (([("tiles.1.2.r", .add, 1), ("tiles.0.1.v.1", .sub, 2), ("grid.2.1", .add, 300), ("head", .bxor, 3), ("grid.1.0", .mul, -1)] : List (String × BinOp × Int)).map
     fun (p, o, n) => { path := path p, op := .wideComp o n }) 1]

/-! ## 今の `cm` で誤る形 -/

/-- 幅の違う整数の代入（`self` とポインタを通した、配列の要素とその先のフィールド） -/
def oddWidth : List ExecCase :=
  let one (tag : String) (t : Ty) (root p : String) (n : Int) (lit : Bool) : ExecCase := onRoot s!"width_{tag}" t root [{ path := path p, op := .wide n lit }] 1
  ["self", "arrow"].flatMap (fun root =>
    [one "item_utiny" (shelfTy (.num .utiny)) root "racks.1.xs.1" 200 false, one "item_short" (shelfTy (.num .short)) root "racks.1.xs.1" (-7) true,
     one "item_long" (shelfTy (.num .long)) root "racks.1.xs.1" 7 false, one "field_long" topTy root "mids.1.leaves.1.l" (-3) false]) ++
  [one "nested_short" boardTy "self" "grid.1.0" 300 false, one "elem_long" (shelfTy (.num .long)) "param" "racks.0.xs.2" 7 true]

/-- 右辺が `int` のリテラルの、幅の違う複合代入（`self`、ポインタ、グローバル変数） -/
def oddCompound : List ExecCase :=
  let one (tag : String) (t : Ty) (root p : String) (op : BinOp) (n : Int) : ExecCase := onRoot s!"width_compound_{tag}" t root [{ path := path p, op := .wideComp op n }] 1
  [one "field_utiny" boardTy "self" "tiles.1.1.r" .add 1, one "item_short" (shelfTy (.num .short)) "arrow" "racks.1.xs.1" .sub 1, one "chain_ushort" chainTy "global" "two.three.four.five.w" .add 1]

/-- グローバル変数への、幅の違う整数の代入 -/
def oddGlobal : List ExecCase :=
  let one (tag : String) (t : Ty) (p : String) (n : Int) (lit : Bool) : ExecCase := onRoot s!"width_{tag}" t "global" [{ path := path p, op := .wide n lit }] 0
  [one "chain_long" chainTy "two.three.four.v" 7 true, one "chain_ushort" chainTy "two.three.four.five.w" 60000 false]

/-- 変数でない式に、添字や `++` を続けた左辺 -/
def oddPlaces : List ExecCase :=
  let act (p : String) (op : Op) : List Act := [{ path := path p, op }]
  let passDecl := "Top* pass_Top(Top* p) { return p; }"
  let elem (name base : String) (a : List Act) : ExecCase :=
    build name topTy { middle name topTy base ["Top* p = &a[0];"] with decls := [passDecl] } a 1
  let view := single "view" topTy "v.p->" ["View2<Top> v = View2<Top>{p: &a.v, n: 2 as long};"] .inline ["struct View2<T> { T* p; long n; }"]
  let rows := Ty.array leafTy 3
  [elem "drop_call_set" "pass_Top(&a[0])[1]." (act "mids.1.leaves.0.l" (.set 0)), elem "drop_call_add" "pass_Top(&a[0])[1]." (act "mid.tag" (.comp .bxor 37)),
   elem "drop_address_set" "(&a[0])[1]." (act "mids.1.leaves.0.l" (.set 0)), elem "drop_cast_set" "(p as Top*)[1]." (act "mids.2.tag" (.set 0)),
   elem "drop_sum_set" "(p + 1)[0]." (act "mids.1.leaves.0.l" (.set 0)),
   build "drop_call_step" topTy (bare "call" topTy "pass_Top(&a)->" [] .inline [passDecl]) (act "mids.1.tag" (.step .inc .post false)) 1,
   build "drop_address_step" topTy (bare "address" topTy "(&a)->") (act "mids.1.tag" (.step .dec .post false)) 1,
   build "drop_generic_field" topTy view (act "mids.1.tag" (.set 0)) 1,
   build "paren_index_set" rows (bare "rows" rows "(*p)." (mode := .func "&a")) (act "1.s" (.set 0)) 1,
   build "paren_index_step" rows (bare "rows" rows "(*p)." (mode := .func "&a")) (act "1.i" (.step .inc .post false)) 1]

/-- 変数の宣言の直後に、ポインタの添字を通して定数を書き、同じ場所と隣のフィールドを、元の変数から読む（間に関数の呼び出しを挟まない） -/
def oddStale : List ExecCase :=
  let two := Ty.array topTy 2
  let value := written (two.value 1) [(path "1.mids.1.leaves.0.s", "-7")]
  let read (p : String) : String := match Place.get? value (path p) with
    | some (.leaf s) => s
    | _ => "none"
  let near (name base : String) (ls tops : List String) : ExecCase :=
    { name, decls := topTy.decls ++ tops
      body := [s!"Top[2] a = {two.make "1" 0};"] ++ ls ++ [base ++ "mids[1].leaves[0].s = -7 as short;", "println(\"{a[1].mids[1].leaves[0].s} {a[1].mids[1].leaves[0].i}\");"]
      expect := exacts [read "1.mids.1.leaves.0.s" ++ " " ++ read "1.mids.1.leaves.0.i"] }
  [near "stale_index" "p[1]." ["Top* p = &a[0];"] [], near "stale_field_index" "h.ptr[1]." ["Pin h = Pin{pad: 1, ptr: &a[0]};"] ["struct Pin { tiny pad; Top* ptr; }"]]

/-- `typedef` の別名を型にしたフィールドの先への代入 -/
def oddAlias : List ExecCase :=
  let act (p : String) (op : Op := .set 0) : List Act := [{ path := path p, op }]
  let point := Ty.struct "Point" [("x", long), ("y", int)]
  let player := Ty.struct "Player" [("pad", tiny), ("pos", .alias "Position" point), ("spots", .array (.alias "Position" point) 2), ("hp", short)]
  let grid := Ty.struct "Stage" [("pad", tiny), ("cells", .alias "Cells" (.array leafTy 3)), ("tail", short)]
  let link (name base : String) (a : List Act) : ExecCase :=
    let r := double name topTy base ["Chained h = Chained{pad: 1, ptr: &a.v, refs: [&b.v, &a.v], tail: 2};"] ["typedef TopRef = Top*;", "struct Chained { tiny pad; TopRef ptr; TopRef[2] refs; short tail; }"]
    build name topTy r a 1
  [build "alias_struct_field" player (single "local" player "a.v.") (act "pos.x") 0, build "alias_struct_elem" player (single "local" player "a.v.") (act "spots.1.y") 0,
   build "alias_struct_step" player (single "local" player "a.v.") (act "pos.x" (.step .inc .post false)) 0,
   build "alias_array_elem" grid (single "local" grid "a.v.") (act "cells.1.s") 1,
   link "alias_pointer_set" "h.ptr->" (act "mids.1.tag"), link "alias_pointer_add" "h.ptr->" (act "mid.tag" (.comp .bxor 37)), link "alias_pointer_step" "h.ptr->" (act "mid.tag" (.step .inc .post false)),
   link "alias_pointer_elem" "h.refs[1]->" (act "mids.1.leaves.0.l")]

/-- 今の `cm` で誤る形の検査 -/
def oddCases : List ExecCase := oddWidth ++ oddCompound ++ oddGlobal ++ oddPlaces ++ oddStale ++ oddAlias

end CmVerify.Items.Cm.Mem11
