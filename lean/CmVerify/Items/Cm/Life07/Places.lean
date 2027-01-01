import CmVerify.Items.Cm.Life07.Script
import CmVerify.Str

/-!
# CM-LIFE-07 の、再代入の前の状態と、スライスを置く場所を変える検査

- 前の状態（`from_`）: `int` のローカル変数で、宣言の形と、前に行った操作を変える
- 置く場所（`value_`、`literal_`）: `long` と、`string` のフィールドを持つ構造体（`Named`）で、左辺の形を変える
  - ローカル変数、構造体のフィールド、空で初期化したグローバル変数は、要素の型ごとの検査（`Elems.lean`）にある
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen
open CmVerify.Spec

/-! ## 再代入の前の状態 -/

/-- 再代入の前の状態 -/
structure Before where
  name : String
  /-- `xs` の宣言 -/
  decl : String
  /-- 宣言の直後の中身 -/
  init : List Nat
  /-- 再代入の前に行う操作 -/
  acts : List Act := []

/-- 前の状態の一覧（どれも、容量は4以上になる） -/
def befores : List Before := [
  ⟨"zero", "int[] xs;", [], []⟩,
  ⟨"empty", "int[] xs = [];", [], []⟩,
  ⟨"one", "int[] xs = [];", [], [.push 0 4]⟩,
  ⟨"many", declare int "xs" (seq 1 6), seq 1 6, []⟩,
  ⟨"grown", "int[] xs = [];", [], (seq 1 9).map (.push 0)⟩,
  ⟨"popped", declare int "xs" (seq 1 5), seq 1 5, [.pop 0, .pop 0, .pop 0]⟩,
  ⟨"cleared", declare int "xs" (seq 1 5), seq 1 5, [.clear 0]⟩,
  ⟨"removed", declare int "xs" (seq 1 5), seq 1 5, [.remove 0 0, .remove 0 1]⟩,
  ⟨"returned", "int[] xs = make_int(3, 5);", seq 3 5, []⟩]

/-- 前の状態1つの検査（右辺の形ごと） -/
def beforeCases (b : Before) : List ExecCase :=
  let k := int
  let n := ((Reassign.value (b.acts.foldl (Run.step k ["xs"]) { state := Reassign.start [b.init] }).state 0).getD []).length
  let one := fun (name : String) (r : Src) (rest : List Act) =>
    let p := play k [("xs", b.init), ("ys", [7, 8, 9])] (b.acts ++ [.show 0, .set 0 r, .show 0] ++ rest)
    { name := s!"from_{b.name}_{name}", decls := k.decls, body := [b.decl, declare k "ys" [7, 8, 9]] ++ p.code, expect := p.expect : ExecCase }
  let rest : List Act := [.push 0 3, .show 0, .pop 0, .pop 0, .show 0]
  [one "call" (.call 6 4) rest, one "var" (.var 1) rest, one "part" (.part 1 1 none) rest, one "literal" (.lit (if n < 3 then [8, 9, 10] else [8, 9])) rest] ++
    (if n == 0 then [] else [one "even" (.lit (seq 7 n)) (if n < 2 then rest.take 2 else rest)])

/-! ## スライスを置く場所 -/

/-- スライスを置く場所（`u` は、検査ごとに違う語） -/
structure Place where
  name : String
  /-- 左辺の式 -/
  lhs : (u : String) → String
  /-- 検査の本体を置く宣言と、検査の関数の文（`ty` は要素の型、`init` は始めの値のリテラル、`o` は隣の場所の値のリテラル） -/
  wrap : (u ty init o : String) → List String → List String × List String
  /-- 前後に置いた値を読む式と、その値（本体の後で出力する） -/
  tail : (u : String) → List (String × Int) := fun _ => []
  /-- 前後に置いた値を、左辺と同じ関数の中で読む式と、その値（検査の関数から読めない場所で使う。本体の終わりで出力する） -/
  inner : List (String × Int) := []
  /-- 本体の後で、同じ場所を別の式で読むときの式 -/
  also : List String := []
  /-- 隣の場所の式 -/
  beside : List String := []
  deriving Inhabited

/-- 構造体の宣言 -/
def bag (u ty : String) : String := s!"struct Bag_{u} \{ int head; {ty}[] items; long tail; }"
/-- 構造体のリテラル -/
def bagLit (u items : String) : String := s!"Bag_{u}\{head: -7, items: {items}, tail: -5000000001}"
/-- 構造体の前後のフィールド -/
def ends (e : String) : List (String × Int) := [(e ++ ".head", -7), (e ++ ".tail", -5000000001)]

/-- 場所の一覧 -/
def places : List Place := [
  { name := "param", lhs := fun _ => "xs"
    wrap := fun u ty i _ b => ([Kind.fn s!"void work_{u}({ty}[] xs)" b], [s!"{ty}[] a = {i};", s!"work_{u}(a);"]) },
  { name := "global", lhs := (s!"g_{·}"), wrap := fun u ty i _ b => ([s!"{ty}[] g_{u} = {i};"], b) },
  { name := "globalfield", lhs := (s!"g_{·}.items"), tail := fun u => ends s!"g_{u}"
    wrap := fun u ty i _ b => ([bag u ty, s!"Bag_{u} g_{u} = {bagLit u i};"], b) },
  { name := "static", lhs := fun _ => "xs", wrap := fun _ ty i _ b => ([], s!"static {ty}[] xs = {i};" :: b) },
  { name := "nested", lhs := fun _ => "w.box.items", tail := fun _ => ("w.a", -7) :: ends "w.box" ++ [("w.b", 9)]
    wrap := fun u ty i _ b => ([bag u ty, s!"struct Wrap_{u} \{ tiny a; Bag_{u} box; int b; }"],
      s!"Wrap_{u} w = Wrap_{u}\{a: -7, box: {bagLit u i}, b: 9};" :: b) },
  { name := "arrow", lhs := fun _ => "p->items", tail := fun _ => ends "h", also := ["h.items"]
    wrap := fun u ty i _ b => ([bag u ty, Kind.fn s!"void work_{u}(Bag_{u}* p)" b], [s!"Bag_{u} h = {bagLit u i};", s!"work_{u}(&h);"]) },
  { name := "deref", lhs := fun _ => "(*p)", also := ["a"]
    wrap := fun u ty i _ b => ([Kind.fn s!"void work_{u}({ty}[]* p)" b], [s!"{ty}[] a = {i};", s!"work_{u}(&a);"]) },
  { name := "method", lhs := fun _ => "self.items", tail := fun _ => ends "h", also := ["h.items"]
    wrap := fun u ty i _ b => ([bag u ty, s!"impl Bag_{u} \{\n" ++ Kind.fn "void work()" b ++ "\n}"], [s!"Bag_{u} h = {bagLit u i};", "h.work();"]) },
  { name := "interface", lhs := fun _ => "self.items", inner := ends "self"
    wrap := fun u ty i _ b => ([bag u ty, s!"interface Work_{u} \{ void work_{u}(); }",
        s!"impl Bag_{u} for Work_{u} \{\n" ++ Kind.fn s!"void work_{u}()" b ++ "\n}"],
      [s!"Bag_{u} h = {bagLit u i};", s!"Work_{u} w = h as Work_{u};", s!"w.work_{u}();"]) },
  { name := "structparam", lhs := fun _ => "h.items", inner := ends "h"
    wrap := fun u ty i _ b => ([bag u ty, Kind.fn s!"void work_{u}(Bag_{u} h)" b], [s!"Bag_{u} a = {bagLit u i};", s!"work_{u}(a);"]) },
  { name := "arrayelem", lhs := fun _ => "arr[1]", beside := ["arr[0]", "arr[2]"]
    wrap := fun _ ty i o b => ([], s!"{ty}[][3] arr = [{o}, {i}, {o}];" :: b) },
  { name := "arrayfield", lhs := fun _ => "bags[1].items", tail := fun _ => ends "bags[1]", beside := ["bags[0].items", "bags[2].items"]
    wrap := fun u ty i o b => ([bag u ty], s!"Bag_{u}[3] bags = [{bagLit u o}, {bagLit u i}, {bagLit u o}];" :: b) },
  { name := "slicefield", lhs := fun _ => "bags[1].items", tail := fun _ => ends "bags[1]", beside := ["bags[0].items", "bags[2].items"]
    wrap := fun u ty i o b => ([bag u ty], s!"Bag_{u}[] bags = [{bagLit u o}, {bagLit u i}, {bagLit u o}];" :: b) }]

/-- 場所1つの検査 -/
def placeCase (form : String) (k : Kind) (p : Place) (acts : List Act) : ExecCase :=
  let u := s!"{form}_{p.name}_{k.tag}"
  let r := play k [(p.lhs u, seq 1 6), ("ys", seq 7 4)] acts
  let final := (Reassign.value r.state 0).getD []
  let other := [10, 11]
  let value := fun (t : String × Int) => "println(\"{" ++ t.1 ++ "}\");"
  let (decls, body) : List String × List String :=
    p.wrap u k.ty (k.arr (seq 1 6)) (k.arr other) (declare k "ys" (seq 7 4) :: r.code ++ p.inner.map value)
  let view := fun (vs : List Nat) (e : String) => s!"println(line_{k.tag}({e}, {vs.length}));"
  let tail : List (String × Int) := p.tail u
  { name := u, decls := k.decls ++ decls
    body := body ++ tail.map value ++ p.also.map (view final) ++ p.beside.map (view other)
    expect := r.expect ++ ((p.inner ++ tail).map (fun t => toString t.2) ++ p.also.map (fun _ => k.line final) ++ p.beside.map fun _ => k.line other).map (Line.exact ·) }

/-- 関数の戻り値、別の変数、部分スライス、空のリテラルを、順に代入する -/
def valueActs : List Act := [.show 0, .set 0 (.call 3 8), .show 0, .set 0 (.part 0 2 (some 5)), .show 0, .push 0 0, .show 0, .set 0 (.var 1), .show 0, .show 1,
  .pop 0, .show 0, .set 0 (.lit []), .show 0, .push 0 5, .show 0, .set 0 (.call 6 1), .show 0]

/-- 前より短い配列リテラルと、長い配列リテラルを、順に代入する（先に要素を取り除いて、長さの先の位置も容量の中に収まるようにする） -/
def literalActs : List Act := [.pop 0, .pop 0, .show 0, .set 0 (.lit [8, 9]), .show 0, .set 0 (.lit [2, 3, 4, 5, 6]), .show 0]

/-- 1つの型の、`ps` の場所の検査 -/
def placeCases (k : Kind) (ps : List Place) : List ExecCase := ps.flatMap fun p => [placeCase "value" k p valueActs, placeCase "literal" k p literalActs]

/-- 構造体の要素で確かめる場所（`long` では全ての場所を確かめる） -/
def namedPlaces : List Place := places.filter fun p => ["param", "global", "static", "nested", "deref", "method", "arrayelem", "slicefield"].contains p.name

#guard (placeCase "value" long (places[3]!) valueActs).expect.length == 10
#guard namedPlaces.length == 8
-- 構造体のフィールドの場所では、どれも前後のフィールドを読む
#guard places.all fun p => !Str.hasSub (p.lhs "u") ".items" && !Str.hasSub (p.lhs "u") "->items" || !(p.tail "u" ++ p.inner).isEmpty
#guard befores.length == 9 && (befores.flatMap beforeCases).length == 42

end CmVerify.Items.Cm.Life07
