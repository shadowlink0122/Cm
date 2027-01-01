import CmVerify.Gen.Generic.Build

/-!
# CM-GEN-02 の、フィールドの検査

ジェネリック構造体のフィールドを、型引数ごとに読み書きする。
型パラメータのフィールドの前後に、決まった型のフィールドを置き、大きさの取り違えが、隣のフィールドの値の変化に現れるようにする。

- `field_`: 初期化子なしの宣言のゼロ値、代入、上書き、複製の独立性、大きさ
- `literal_`、`explicit_`: 構築の書き方（型引数なし、無名、型引数つき）
- `pass_`、`through_`: 仮引数、戻り値、ポインタの引数による受け渡しと、ジェネリック関数を通した受け渡し
- `place_`: 構造体のフィールド、固定長配列とスライスの要素、`static` の変数、ポインタの先
- `refs_`、`list_`、`rows_`: `T*`、`T[]`、`T[3]` のフィールド
- `duo_`、`trio_`: 型パラメータが2つと3つの構造体

ポインタの先と、スライスの要素の、フィールドへの直接の代入は、1つの値だけの型で確かめ、ほかの型は、構造体の全体の代入で確かめる。
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.GenericStruct (Template)
open Build

/-! ## 構造体 -/

def cellForm : Template := ⟨"Cell", ["A"], [("before", long.spec), ("v", .param "A"), ("after", int.spec)]⟩
def duoForm : Template := ⟨"Duo", ["A", "B"], [("head", tiny.spec), ("left", .param "A"), ("mid", short.spec), ("right", .param "B"), ("tail", long.spec)]⟩
def trioForm : Template := ⟨"Trio", ["A", "B", "C"], [("z", .param "C"), ("gap", tiny.spec), ("x", .param "A"), ("y", .param "B")]⟩

def cellDecl : String := source cellForm
def cell (g : Arg) : Special := special cellForm [g]
def duoDecl : String := source duoForm
def duo (a b : Arg) : Special := special duoForm [a, b]
def trioDecl : String := source trioForm
def trio (a b c : Kind) : Special := special trioForm ([a, b, c].map plain)

def refsDecl : String := "struct Refs<A> { int n; A* at; long tail; }"
def listDecl : String := "struct Bag<A> { int n; A[] items; long tail; }"
def rowsDecl : String := "struct Rows<A> { tiny n; A[3] row; long tail; }"

-- 特殊化のフィールドの型は、表にある
#guard kinds.all fun k => (cell (plain k)).fields.map (·.2.tag) == ["long", k.tag, "int"] && (duo (plain k) (plain tiny)).fields.map (·.2.tag) == ["tiny", k.tag, "short", "tiny", "long"]

/-! ## 1つの型引数の検査 -/

/-- 決まった型のフィールドに書く番号 -/
def outer1 : Nat × Nat := (6, 9)
def outer2 : Nat × Nat := (7, 11)

/-- 3つのフィールドを埋める -/
def fill (s : Special) (x place : String) (n : Nat) : Build Unit := do
  put s x place "before" outer1.1; put s x place "v" n; put s x place "after" outer1.2

def fieldCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"field_{g.tag}" (g.decls ++ [cellDecl]) do
    declare s "c"
    display s "c" "c."
    fill s "c" "c." a
    display s "c" "c."
    put s "c" "c." "v" b true
    display s "c" "c."
    copy s "d" "c"
    put s "d" "d." "v" a; put s "d" "d." "after" outer2.2
    display s "d" "d."
    display s "c" "c."
    assign "c" "d"
    display s "c" "c."
    emit [say (hole ("__sizeof__(" ++ s.ty ++ ")"))]
    expect (toString s.size)

def literalCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"literal_{g.tag}" (g.decls ++ [cellDecl]) do
    literal s "p" "Cell" [outer1.1, a, outer1.2]
    literal s "q" "" [outer2.1, b, outer2.2]
    display s "p" "p."
    display s "q" "q."
    assign "p" "q"
    display s "p" "p."

/-- 型引数を書いたリテラル -/
def explicitCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"explicit_{g.tag}" (g.decls ++ [cellDecl]) do
    literal s "p" s.ty [outer1.1, a, outer1.2]
    literal s "q" s.ty [outer2.1, b, outer2.2]
    display s "p" "p."
    display s "q" "q."

def passCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  let changeDecl := fn s!"{s.ty} change_{g.tag}({s.ty} c)" [s!"c.v = {k.run b};", s!"c.before = {long.lit outer2.1};", "return c;"]
  let resetDecl := fn s!"void reset_{g.tag}({s.ty}* p, {s.ty} o)" ["*p = o;", s!"p->after = {int.lit outer2.2};"]
  let readDecl := fn s!"{k.ty} read_{g.tag}({s.ty} c)" ["return c.v;"]
  check s!"pass_{g.tag}" (g.decls ++ [cellDecl, changeDecl, resetDecl, readDecl]) do
    declare s "c"
    fill s "c" "c." a
    -- 値で渡した構造体の変更は、呼び出し元に現れない
    emit [s!"{s.ty} d = change_{g.tag}(c);"]
    store "d" [("before", some outer2.1), ("v", some b), ("after", some outer1.2)]
    display s "c" "c."
    display s "d" "d."
    emit [s!"{k.ty} r = read_{g.tag}(d);"]
    value k b "r"
    emit [s!"reset_{g.tag}(&d, c);"]
    store "d" [("before", some outer1.1), ("v", some a), ("after", some outer2.2)]
    display s "d" "d."
    display s "c" "c."

def openDecl : String := "<T> T open_cell(Cell<T> c) { return c.v; }"
def fillDecl : String := fn "<T> Cell<T> fill_cell(long n, T v)" ["Cell<T> c;", "c.before = n;", "c.v = v;", "c.after = 77;", "return c;"]
def refillDecl : String := fn "<T> void refill_cell(Cell<T>* p, T v)" ["p->v = v;", "(*p).after = (*p).after + 1;"]

def throughCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  let row := say ("{e.before} " ++ k.view "e.v" ++ " {e.after}")
  check s!"through_{g.tag}" (g.decls ++ [cellDecl, openDecl, fillDecl, refillDecl]) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} q = open_cell(c);", s!"{k.ty} w = {k.run b};", s!"{s.ty} e = fill_cell(5, w);"]
    value k a "q"
    emit [row]
    expect s!"5 {k.shown b} 77"
    emit ["refill_cell(&e, q);", row]
    expect s!"5 {k.shown a} 78"

/-! ## 置き場所 -/

def placeCases (g : Arg) : List ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  let decls := g.decls ++ [cellDecl]
  let holder := s!"struct Holder_{g.tag} \{ tiny first; {s.ty} mid; long last; }"
  let single := isScalar k
  [ check s!"place_field_{g.tag}" (decls ++ [holder]) do
      emit [s!"Holder_{g.tag} h;", "h.first = 3 as tiny;", "h.last = 7000000001;"]
      store "h.mid" (blank s)
      copy s "z" "h.mid"
      display s "z" "z."
      declare s "c"
      fill s "c" "c." a
      assign "h.mid" "c"
      copy s "d" "h.mid"
      display s "d" "d."
      put s "c" "c." "v" b true
      emit [s!"Holder_{g.tag} i = h;"]
      store "i.mid" (← object "h.mid")
      assign "h.mid" "c"
      copy s "e" "i.mid"
      display s "e" "e."
      assign "e" "h.mid"
      display s "e" "e."
      emit [say "{h.first} {h.last} {i.first} {i.last}"]
      expect "3 7000000001 3 7000000001",
    check s!"place_array_{g.tag}" decls do
      declare s "c"
      fill s "c" "c." a
      emit [s!"{s.ty}[3] cs;", "int i = 2;"]
      for j in [0, 1, 2] do store s!"cs[{j}]" (blank s)
      assign "cs[1]" "c"
      unless isSlice k do displayAt s "cs[0]" "cs[0]" "t0"
      displayAt s "cs[1]" "cs[1]" "t1"
      put s "c" "c." "v" b true
      move "cs[2]" "cs[i]" "c"
      assign "cs[0]" "cs[2]"
      put s "cs[2]" "cs[i]." "after" outer2.2
      if single then put s "cs[2]" "cs[i]." "v" a
      displayAt s "cs[0]" "cs[i - 2]" "t2"
      displayAt s "cs[1]" "cs[i - 1]" "t3"
      displayAt s "cs[2]" "cs[i]" "t4",
    check s!"place_slice_{g.tag}" decls do
      emit [s!"{s.ty}[] xs;"]
      declare s "c"
      fill s "c" "c." a
      emit ["xs.push(c);"]
      store "xs[0]" (← object "c")
      put s "c" "c." "v" b true
      emit ["xs.push(c);"]
      store "xs[1]" (← object "c")
      displayAt s "xs[0]" "xs[0]" "t0"
      displayAt s "xs[1]" "xs[1]" "t1"
      put s "c" "c." "after" outer2.2
      assign "xs[0]" "c"
      if single then
        put s "xs[0]" "xs[0]." "v" a
        put s "xs[0]" "xs[0]." "before" outer2.1
      displayAt s "xs[0]" "xs[0]" "t2"
      displayAt s "xs[1]" "xs[1]" "t3"
      emit [say "{xs.len()}"]
      expect "2",
    check s!"place_static_{g.tag}" (decls ++ [fn s!"{s.ty} next_{g.tag}({k.ty} v)" [s!"static {s.ty} s;", s!"{s.ty} old = s;", "s.v = v;", "s.after = s.after + 1;", "return old;"]]) do
      emit [s!"{s.ty} r0 = next_{g.tag}({argument k a});", s!"{s.ty} r1 = next_{g.tag}({k.run b});", s!"{s.ty} r2 = next_{g.tag}({argument k a});"]
      emit [say ("{r0.before} " ++ k.zero.1 "r0.v" ++ " {r0.after}"), say ("{r1.before} " ++ k.view "r1.v" ++ " {r1.after}"), say ("{r2.before} " ++ k.view "r2.v" ++ " {r2.after}")]
      expect s!"0 {k.zero.2} 0"
      expect s!"0 {k.shown a} 1"
      expect s!"0 {k.shown b} 2",
    check s!"place_pointer_{g.tag}" decls do
      declare s "c"
      fill s "c" "c." a
      declare s "d"
      fill s "d" "d." b
      put s "d" "d." "before" outer2.1
      emit [s!"{s.ty}* p = &c;"]
      displayAt s "c" "(*p)" "t0"
      move "c" "*p" "d"
      display s "c" "c."
      put s "c" "p->" "before" outer1.1
      put s "c" "(*p)." "after" outer2.2
      if single then put s "c" "p->" "v" a
      display s "c" "c."
      emit [s!"{s.ty} e = *p;"]
      store "e" (← object "c")
      display s "e" "e."
      display s "d" "d."
      if single then display s "c" "p->" ]

/-! ## `T*`、`T[]`、`T[3]` のフィールド -/

def refsCase (g : Arg) : ExecCase :=
  let k := g.kind
  let (a, b) := k.picks
  check s!"refs_{g.tag}" (g.decls ++ [refsDecl]) do
    emit [s!"{k.ty} x = {k.lit a};", s!"{k.ty} y = {k.run b};", s!"{applied "Refs" [g]} r;", "r.n = 4;", "r.tail = 7000000002;", say "{r.at == null}", "r.at = &x;", s!"{k.ty} old = *(r.at);"]
    expect "true"
    value k a "old"
    emit ["*(r.at) = y;"]
    value k b "x"
    emit [s!"{applied "Refs" [g]} s = r;", s!"*(s.at) = old;"]
    value k a "x"
    emit ["s.at = &y;", s!"{k.ty} back = *(r.at);", s!"{k.ty} other = *(s.at);"]
    value k a "back"
    value k b "other"
    emit [say "{r.n} {r.tail} {s.n} {s.tail}"]
    expect "4 7000000002 4 7000000002"

def listCase (g : Arg) : ExecCase :=
  let k := g.kind
  let (a, b) := k.picks
  check s!"list_{g.tag}" (g.decls ++ [listDecl]) do
    emit [s!"{k.ty} x = {k.lit a};", s!"{k.ty} y = {k.run b};", s!"{applied "Bag" [g]} g;", "g.n = 5;", "g.tail = 7000000003;", say "{g.items.len()}", "g.items.push(x);", "g.items.push(y);", "g.items.push(x);"]
    expect "0"
    emit [say ("{g.items.len()} " ++ k.view "g.items[0]" ++ " " ++ k.view "g.items[1]" ++ " " ++ k.view "g.items[2]")]
    expect s!"3 {k.shown a} {k.shown b} {k.shown a}"
    if isScalar k then emit ["g.items[0] = y;"]
    emit [s!"{k.ty} first = g.items[0];", s!"{k.ty} last = y;", s!"for ({k.ty} e in g.items) \{ last = e; }", say (k.view "first" ++ " " ++ k.view "last" ++ " {g.n} {g.tail}")]
    expect s!"{k.shown (if isScalar k then b else a)} {k.shown a} 5 7000000003"

def rowsCase (g : Arg) : ExecCase :=
  let k := g.kind
  let (a, b) := k.picks
  check s!"rows_{g.tag}" (g.decls ++ [rowsDecl]) do
    emit [s!"{k.ty} x = {k.lit a};", s!"{k.ty} y = {k.run b};", s!"{applied "Rows" [g]} r;", "r.n = 6 as tiny;", "r.tail = 7000000004;", say (k.zero.1 "r.row[0]" ++ " " ++ k.zero.1 "r.row[2]")]
    expect s!"{k.zero.2} {k.zero.2}"
    emit ["r.row[0] = x;", "r.row[1] = y;", "int i = 2;", "r.row[i] = x;", s!"{applied "Rows" [g]} s = r;", "r.row[0] = y;"]
    emit [say (k.view "r.row[0]" ++ " " ++ k.view "r.row[1]" ++ " " ++ k.view "r.row[i]" ++ " {r.n} {r.tail}"), say (k.view "s.row[0]" ++ " " ++ k.view "s.row[1]" ++ " " ++ k.view "s.row[i]" ++ " {s.n} {s.tail}")]
    expect s!"{k.shown b} {k.shown b} {k.shown a} 6 7000000004"
    expect s!"{k.shown a} {k.shown b} {k.shown a} 6 7000000004"

/-! ## 2つと3つの型パラメータ -/

/-- 特殊化の `__sizeof__`（スライスのフィールドを持つものは、別の検査で確かめる） -/
def sizes (ss : List Special) : Build Unit := do
  for s in ss do
    unless s.fields.any (isSlice ·.2) do
      emit [say (hole ("__sizeof__(" ++ s.ty ++ ")"))]
      expect (toString s.size)

def duoCase (g : Arg) : ExecCase :=
  let k := g.kind
  let (a, b) := k.picks
  let s := duo g (plain tiny)
  let t := duo (plain long) g
  let decls := (g.decls ++ tiny.decls ++ long.decls ++ [duoDecl])
  check s!"duo_{g.tag}" decls do
    literal s "p" "Duo" [6, a, 7, 8, 9]
    declare t "q"
    for (f, n) in [("head", 5), ("left", 6), ("mid", 8), ("right", b), ("tail", 10)] do put t "q" "q." f n
    display s "p" "p."
    display t "q" "q."
    put s "p" "p." "left" b true
    put t "q" "q." "right" a
    display s "p" "p."
    display t "q" "q."
    sizes [s, t]

/-- 3つの型引数の組 -/
def trios : List (Kind × Kind × Kind) := [
  (tiny, long, short), (long, tiny, text), (text, bool, double), (float, text, tiny), (record "l3" [long, ulong, long], tiny, char), (short, record "t1" [tiny], long),
  (bool, record "mix" [tiny, double, short, float, long, bool], text), (shape, tiny, long), (tiny, shape, either), (tone, double, record "li" [long, int]), (ulong, uint, ushort), (utiny, box "box_text" text, int),
  (slice "ints" int, tiny, text), (ref, bool, long), (int, int, int), (text, text, text) ]

def trioCases : List ExecCase := trios.map fun (a, b, c) =>
  let s := trio a b c
  check s!"trio_{a.tag}_{b.tag}_{c.tag}" (a.decls ++ b.decls ++ c.decls ++ [trioDecl]) do
    literal s "p" "Trio" [c.picks.1, 6, a.picks.1, b.picks.1]
    display s "p" "p."
    put s "p" "p." "x" a.picks.2 true
    display s "p" "p."
    put s "p" "p." "y" b.picks.2 true
    display s "p" "p."
    put s "p" "p." "z" c.picks.2 true
    display s "p" "p."
    copy s "q" "p"
    put s "p" "p." "gap" 9
    put s "p" "p." "x" a.picks.1
    display s "q" "q."
    display s "p" "p."
    sizes [s]

/-- 1つの型引数の、フィールドの検査（`T[]` と `T[3]` の要素がスライスのものと、スライスと配列の型引数を式に書くものは、代表だけを別に置く） -/
def fieldCases (g : Arg) : List ExecCase :=
  let k := g.kind
  [fieldCase g, literalCase g, passCase g, refsCase g, duoCase g] ++ placeCases g
    ++ (if isSlice k || isArray k then [] else [explicitCase g]) ++ (if isArray k then [] else [throughCase g]) ++ (if isSlice k then [] else [listCase g, rowsCase g])

end CmVerify.Items.Cm.Gen02
