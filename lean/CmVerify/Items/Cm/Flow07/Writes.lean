import CmVerify.Items.Cm.Flow07.Values

/-!
# CM-FLOW-07 のうち、代入の左辺と、右辺の中の穴

- `write_*`: 代入
- `compound_*`: 複合代入
- `step_*`: `++` と `--`

複合代入と `++`、`--` の結果は、左辺の場所を1回だけ決めて、その場所の値を変えたものである。
-/

namespace CmVerify.Items.Cm.Flow07

/-- 横に3個ずつ並べた要素を出力する式と、その値 -/
def grid (r : String) (xs : List Int) : List (String × String) := xs.zipIdx.map fun (x, i) => (s!"{r}[{i / 3}][{i % 3}]", toString x)
/-- 構造体の並びのフィールド `y` を出力する式と、その値 -/
def ysOf (r : String) (xs : List Int) : List (String × String) := xs.zipIdx.map fun (x, i) => (s!"{r}[{i}].y", toString x)
/-- ポインタ `p` の指す並びを出力する式と、その値 -/
def behind (xs : List Int) : List (String × String) := xs.zipIdx.map fun (x, i) => (s!"*(p + {i})", toString x)

/-- `i` 番目の要素を `x` にする -/
def put (xs : List Int) (i x : Int) : List Int := xs.set i.toNat x
/-- `i` 番目の要素の値を変える -/
def change (xs : List Int) (i : Int) (f : Int → Int) : List Int := xs.modify i.toNat f

/-! ## 左辺の場所 -/

/-- 左辺の形（`text` の中の穴が、場所を決める） -/
structure Place where
  name : String
  /-- 場所を決める穴の値 -/
  holes : List Int
  text : String
  setup : List String
  decls : List String := []
  /-- 最初の要素の並び -/
  start : List Int
  /-- 穴の値から、要素の番号を求める -/
  index : Vals → Int
  /-- 要素の並びを出力する式と、その値 -/
  printed : List Int → List (String × String)

def places : List Place :=
  let one := fun (v : Vals) => v 0
  let two := fun (v : Vals) => v 0 * 3 + v 1
  [ { name := "array", holes := [2], text := "a[@0]", setup := [five], start := fives, index := one, printed := elements "a" },
    { name := "slice", holes := [2], text := "xs[@0]", setup := [fiveSlice], start := fives, index := one, printed := whole "xs" },
    { name := "pointer", holes := [2], text := "p[@0]", setup := [five, "int* p = &a[0];"], start := fives, index := one, printed := behind },
    { name := "deref", holes := [2], text := "*(p + @0)", setup := [five, "int* p = &a[0];"], start := fives, index := one, printed := behind },
    { name := "deref_call", holes := [2], text := "*cell_at(&a[0], @0)", setup := [five], decls := [cellAt], start := fives, index := one, printed := elements "a" },
    { name := "computed", holes := [1, 2], text := "a[@0 + @1]", setup := [five], start := fives, index := fun v => v 0 + v 1, printed := elements "a" },
    { name := "matrix", holes := [1, 2], text := "m[@0][@1]", setup := [matrix], start := cells6, index := two, printed := grid "m" },
    { name := "rows", holes := [1, 2], text := "rows[@0][@1]", setup := [twoRows], start := cells6, index := two, printed := grid "rows" },
    { name := "array_slice", holes := [1, 2], text := "rows[@0][@1]", setup := ["int[3][] rows = [[1, 2, 3], [4, 5, 6]];"], start := cells6, index := two, printed := grid "rows" },
    { name := "field", holes := [1], text := "ps[@0].y", setup := [threePoints], decls := points, start := ys, index := one, printed := ysOf "ps" },
    { name := "slice_field", holes := [1], text := "qs[@0].y", setup := [slicePoints], decls := points, start := ys, index := one, printed := ysOf "qs" },
    { name := "arrow", holes := [1], text := "point_at(&ps[0], @0)->y", setup := [threePoints], decls := points, start := ys, index := one, printed := ysOf "ps" },
    { name := "field_array", holes := [1, 2], text := "cs[@0].v[@1]", setup := ["Triple[2] cs = [Triple { id: 7, v: [1, 2, 3] }, Triple { id: 8, v: [4, 5, 6] }];"], decls := [triple], start := cells6, index := two
      printed := fun xs => xs.zipIdx.map fun (x, i) => (s!"cs[{i / 3}].v[{i % 3}]", toString x) },
    { name := "global", holes := [2], text := "g_five[@0]", setup := ["g_five[0] = 10;", "g_five[1] = 20;", "g_five[2] = 30;", "g_five[3] = 40;", "g_five[4] = 50;"], decls := ["int[5] g_five = [10, 20, 30, 40, 50];"]
      start := fives, index := one, printed := elements "g_five" },
    { name := "call_index", holes := [1, 2], text := "cell_at(&a[0], @0)[@1]", setup := [five], decls := [cellAt], start := fives, index := fun v => v 0 + v 1, printed := elements "a" } ]

/-- 場所へ書く文（`right` は、右辺の穴の値） -/
def Place.shape (p : Place) (prefix_ : String) (right : List Int) (stmt : String → String → String) (f : Int → Int → Int) (extra : Int → List (String × String) := fun _ => []) : Shape :=
  let k := p.holes.length
  { name := s!"{prefix_}_{p.name}", holes := p.holes ++ right, decls := p.decls, setup := p.setup, body := [stmt p.text s!"@{k}"]
    shown := fun v => extra (nth p.start (p.index v)) ++ p.printed (change p.start (p.index v) (f · (v k))) }

/-! ## 代入 -/

def writeShapes : List Shape :=
  places.map (·.shape "write" [77] (fun l r => s!"{l} = {r};") fun _ x => x) ++ [
  { name := "write_row", holes := [1, 7], decls := [trioOf], setup := [matrix], body := ["m[@0] = trio_of(@1);"], shown := fun v => grid "m" (cells6.take (v 0 * 3).toNat ++ trioCells (v 1)) },
  { name := "write_struct", holes := [1, 7, 77], decls := points, setup := [threePoints], body := ["ps[@0] = Point { x: @1, y: @2 };"], shown := fun v => ysOf "ps" (put ys (v 0) (v 2)) ++ [("ps[1].x", toString (v 1))] },
  { name := "write_from_call", holes := [1, 7], decls := points, setup := [slicePoints], body := ["qs[@0] = point_of(@1);"], shown := fun v => ysOf "qs" (put ys (v 0) (v 1 * 2)) },
  { name := "write_element", holes := [1, 3], setup := [five], body := ["a[@0] = a[@1];"], shown := fun v => elements "a" (put fives (v 0) (nth fives (v 1))) },
  { name := "write_address", holes := [2, 77], setup := [five], body := ["int* q = &a[@0];", "*q = @1;"], shown := fun v => elements "a" (put fives (v 0) (v 1)) },
  { name := "write_option", holes := [1, 7], setup := ["Option<int>[2] os = [Option::None, Option::None];"], body := ["os[@0] = Option::Some(@1);"]
    shown := fun v => [("os[0].is_some()", "false"), ("os[1].unwrap_or(-1)", toString (v 1))] } ]

/-- `self` を通した書き込み（穴はメソッドの中にあるので、呼び出しだけ） -/
def selfShape (name type stmt : String) (values : List Int) (seen : Nat) : Shape :=
  { name, holes := [], decls := [s!"struct {type} \{ int id; int[4] v; }", s!"impl {type} \{\n    void work() \{\n        {stmt}\n    }\n}"], setup := [s!"{type} t = {type} \{ id: 9, v: [1, 2, 3, 4] };"]
    body := ["t.work();"] ++ (List.range seen).map (fun k => s!"int seen{k} = g_ticks[{k}];"), shown := fun _ => elements "t.v" values ++ (List.range seen).map fun k => (s!"seen{k}", "1") }

def selfShapes : List Shape := [
  selfShape "write_self" "TableA" "self.v[tick(0, 1)] = tick(1, 77);" (put [1, 2, 3, 4] 1 77) 2,
  selfShape "step_self" "TableB" "self.v[tick(0, 1)]++;" (change [1, 2, 3, 4] 1 (· + 1)) 1,
  selfShape "compound_self" "TableC" "self.v[tick(0, 1)] += tick(1, 7);" (change [1, 2, 3, 4] 1 (· + 7)) 2 ]

/-! ## 複合代入 -/

/-- 演算子の全て（`30` に使う） -/
def compoundOps : List (String × String × Int × (Int → Int → Int)) := [
  ("sub", "-=", 7, (· - ·)), ("mul", "*=", 3, (· * ·)), ("div", "/=", 4, (· / ·)), ("mod", "%=", 7, (· % ·)), ("and", "&=", 22, fun x y => (x.toNat &&& y.toNat : Nat)), ("or", "|=", 33, fun x y => (x.toNat ||| y.toNat : Nat)),
  ("xor", "^=", 21, fun x y => (x.toNat ^^^ y.toNat : Nat)), ("shl", "<<=", 2, fun x y => x * 2 ^ y.toNat), ("shr", ">>=", 1, fun x y => x / 2 ^ y.toNat)]

def compoundShapes : List Shape :=
  places.map (·.shape "compound" [7] (fun l r => s!"{l} += {r};") (· + ·)) ++
  compoundOps.map (fun (n, op, b, f) => ({ name := s!"compound_{n}", holes := [2, b], setup := [five], body := [s!"a[@0] {op} @1;"], shown := fun v => elements "a" (change fives (v 0) (f · (v 1))) } : Shape)) ++
  [{ name := "compound_string", holes := [1], setup := ["string[3] w = [\"a\", \"b\", \"c\"];"], body := ["w[@0] += \"z\";"]
     shown := fun v => (["a", "b", "c"].modify (v 0).toNat (· ++ "z")).zipIdx.map fun (s, i) => (s!"w[{i}]", s) }]

/-- 右辺だけに穴を置く形 -/
def compoundRightShapes : List Shape := [
  { name := "compound_right_local", holes := [7], setup := ["int x = 30;"], body := ["x += @0;"], shown := fun v => [("x", toString (30 + v 0))] },
  { name := "compound_right_all", holes := [7, 3], setup := ["int x = 30;"], body := ["x -= @0;", "x *= @1;"], shown := fun v => [("x", toString ((30 - v 0) * v 1))] },
  { name := "compound_right_field", holes := [7], decls := points, setup := ["Point p = Point { x: 1, y: 30 };"], body := ["p.y += @0;"], shown := fun v => [("p.x", "1"), ("p.y", toString (30 + v 0))] },
  { name := "compound_right_arrow", holes := [7], decls := points, setup := ["Point q = Point { x: 1, y: 30 };", "Point* p = &q;"], body := ["p->y += @0;"], shown := fun v => [("p->x", "1"), ("p->y", toString (30 + v 0))] },
  { name := "compound_right_element", holes := [7], setup := [five], body := ["a[2] += @0;"], shown := fun v => elements "a" (change fives 2 (· + v 0)) },
  { name := "compound_right_slice", holes := [7], setup := [fiveSlice], body := ["xs[2] += @0;"], shown := fun v => whole "xs" (change fives 2 (· + v 0)) },
  { name := "compound_right_index", holes := [3], setup := [five], body := ["a[1] += a[@0];"], shown := fun v => elements "a" (change fives 1 (· + nth fives (v 0))) },
  { name := "compound_right_string", holes := [7], decls := [wordOf], setup := ["string w = \"a\";"], body := ["w += word_of(@0);"], shown := fun v => [("w", s!"aword{v 0}")] } ]

/-! ## `++` と `--` -/

/--
`++` か `--` を書く形（値を使うときは、使う前の値か、変えた後の値を `r` で受ける）

スライスのスライスの要素（`rows[@0][@1]`）は、添字に副作用が無くても誤るので、`CM-MEM-06` だけで確かめる。
-/
def stepShapes : List Shape :=
  let places := places.filter (·.name != "rows")
  let named := fun (suffix : String) (s : Shape) => { s with name := s.name ++ suffix }
  let quoted := fun (l : String) => if l.startsWith "*" then s!"({l})" else l
  places.map (·.shape "step" [] (fun l _ => s!"{quoted l}++;") fun x _ => x + 1) ++
  places.map (fun p => named "_down" (p.shape "step" [] (fun l _ => s!"--{quoted l};") fun x _ => x - 1)) ++
  places.map (fun p => named "_value" (p.shape "step" [] (fun l _ => s!"int r = {quoted l}--;") (fun x _ => x - 1) fun x => [("r", toString x)])) ++
  places.map fun p => named "_new_value" (p.shape "step" [] (fun l _ => s!"int r = ++{quoted l};") (fun x _ => x + 1) fun x => [("r", toString (x + 1))])

end CmVerify.Items.Cm.Flow07
