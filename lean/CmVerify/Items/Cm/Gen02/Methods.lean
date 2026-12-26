import CmVerify.Items.Cm.Gen02.Fields

/-!
# CM-GEN-02 の、メソッドの検査

ジェネリック構造体 `Cell<A>` の `impl<A> Cell<A>` のメソッドを、型引数ごとに呼ぶ。
どの検査も、値のほかに前後のフィールドを出力するので、大きさの取り違えと、書き込みのはみ出しが分かる。

- `method_`: 値を返す、受け取る、入れ替える、選ぶメソッド
- `self_`: `self` を通したほかのメソッドの呼び出しと、再帰
- `refer_`: 型パラメータへのポインタの仮引数（配列の真ん中の要素を渡し、両隣が変わらないことも確かめる）
- `whole_`: 特殊化した構造体そのものの仮引数、ポインタの仮引数、戻り値
- `listed_`: 型引数のスライスを返すメソッドと、メソッドの中の `__sizeof__`
- `static_`: 静的メソッド（特殊化を作るものと、値をそのまま返すもの）
- `made_`: コンストラクタ（引数つき、オーバーロード、引数なし）
- `face_`: ジェネリックなインターフェースの実装
- `from_`: レシーバの形（構造体のフィールド、配列とスライスの要素、ポインタ、戻り値）
- `nest_`: 特殊化した構造体をフィールドに持つ、ジェネリック構造体のメソッド
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic
open Build

/-- `Cell<A>` のメソッド -/
def cellImpl : String := fn "impl<A> Cell<A>" [
  "A get() { return self.v; }",
  "void set(A v) { self.v = v; }",
  "A swap(A v) { A old = self.v; self.v = v; return old; }",
  "A pick(bool own, A other) { if (own) { return self.v; } return other; }",
  "A relay(A v) { self.set(v); return self.get(); }",
  "A turn(A other, int n) { if (n == 0) { return self.v; } A old = self.swap(other); return self.turn(old, n - 1); }",
  "A trade(A* p) { A old = *p; *p = self.v; self.v = old; return self.v; }",
  "Cell<A> renewed(A v) { Cell<A> c; c.before = self.before; c.v = v; c.after = self.after + 1; return c; }",
  "void take(Cell<A> other) { self.v = other.v; self.before = other.before; other.after = 0; }",
  "void give(Cell<A>* other) { other->v = self.v; other->after = other->after + 1; }",
  "A[] listed(A other) { A[] out = []; out.push(self.v); out.push(other); out.push(self.v); return out; }",
  "ulong room() { return __sizeof__(A); }",
  "static A same(A v) { return v; }",
  "static Cell<A> of(long n, A v) { Cell<A> c; c.before = n; c.v = v; c.after = 41; return c; }" ]

def cellDecls (g : Arg) : List String := g.decls ++ [cellDecl, cellImpl]

/-- `v` のフィールドを、呼び出しの結果に合わせる -/
def became (x : String) (n : Nat) : Build Unit := do store x ((← object x).set "v" (some n))

def methodCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"method_{g.tag}" (cellDecls g) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} r0 = c.get();"]
    value k a "r0"
    emit [s!"c.set({k.run b});"]; became "c" b
    display s "c" "c."
    emit [s!"{k.ty} r1 = c.swap(r0);"]; became "c" a
    value k b "r1"
    display s "c" "c."
    emit [s!"{k.ty} r2 = c.pick(true, r1);", s!"{k.ty} r3 = c.pick(false, r1);"]
    value k a "r2"
    value k b "r3"

def selfCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"self_{g.tag}" (cellDecls g) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} r0 = c.relay({k.run b});"]; became "c" b
    value k b "r0"
    display s "c" "c."
    -- 入れ替えを3回行うと渡した値が、4回行うと元の値が残る
    emit [s!"{k.ty} r1 = c.turn({argument k a}, 3);"]; became "c" a
    value k a "r1"
    display s "c" "c."
    emit [s!"{k.ty} r2 = c.turn(r0, 4);"]
    value k a "r2"
    display s "c" "c."

def referCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"refer_{g.tag}" (cellDecls g) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} old = {k.run b};", s!"{k.ty.replace ">>" "> >"}[3] xs;", "for (int i = 0; i < 3; i++) { xs[i] = old; }", s!"{k.ty} r = c.trade(&xs[1]);"]; became "c" b
    value k b "r"
    for (i, n) in [(0, b), (1, a), (2, b)] do value k n s!"xs[{i}]"
    display s "c" "c."

def wholeCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"whole_{g.tag}" (cellDecls g) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{s.ty} d = c.renewed({k.run b});"]
    store "d" [("before", some outer1.1), ("v", some b), ("after", none)]
    -- `after` は、`c` の値に `1` を足したもの
    emit [say ("{d.before} " ++ k.view "d.v" ++ " {d.after - c.after}")]
    expect s!"{long.shown outer1.1} {k.shown b} 1"
    put s "d" "d." "before" outer2.1; put s "d" "d." "after" outer2.2
    emit ["c.take(d);"]
    store "c" [("before", some outer2.1), ("v", some b), ("after", some outer1.2)]
    display s "c" "c."
    display s "d" "d."
    put s "c" "c." "v" a
    put s "d" "d." "after" 3
    emit ["c.give(&d);"]
    store "d" [("before", some outer2.1), ("v", some a), ("after", some 4)]
    display s "d" "d."
    display s "c" "c."

def listedCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"listed_{g.tag}" (cellDecls g) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} o = {k.run b};", s!"auto xs = c.listed(o);", s!"{k.ty} r0 = xs[0];", s!"{k.ty} r1 = xs[1];", s!"{k.ty} r2 = xs[2];", say "{xs.len()} {c.room()}"]
    expect s!"3 {k.size}"
    value k a "r0"
    value k b "r1"
    value k a "r2"

def staticCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"static_{g.tag}" (cellDecls g) do
    emit [s!"{k.ty} x = {k.lit a};", s!"{k.ty} r0 = {s.ty}::same(x);", s!"{k.ty} r1 = {s.ty}::same({k.run b});"]
    value k a "r0"
    value k b "r1"
    emit [s!"{s.ty} c = {s.ty}::of(-7000000005, r1);", say ("{c.before} " ++ k.view "c.v" ++ " {c.after}")]
    expect s!"-7000000005 {k.shown b} 41"

def madeDecls : List String := ["struct Made<A> { int n; A v; long tail; }",
  fn "impl<A> Made<A>" ["self() { self.n = 1; self.tail = 7000000006; }", "overload self(A v, int n) { self.v = v; self.n = n; self.tail = 7000000007; }", "A value() { return self.v; }"]]

def madeCase (g : Arg) : ExecCase :=
  let k := g.kind
  let (a, b) := k.picks
  let ty := applied "Made" [g]
  let row := fun (x : String) (view : String → String) => say ("{" ++ x ++ ".n} " ++ view (x ++ ".v") ++ " {" ++ x ++ ".tail}")
  { written s!"made_{g.tag}" (g.decls ++ madeDecls) [s!"{k.ty} x = {k.lit a};", s!"{ty} p(x, 5);", s!"{ty} q({k.run b}, 6);", s!"{ty} r();", s!"{ty} s;", row "p" k.view, row "q" k.view, row "r" k.zero.1, row "s" k.zero.1,
      s!"{k.ty} y = q.value();", say (k.view "y")]
      [s!"5 {k.shown a} 7000000007", s!"6 {k.shown b} 7000000007", s!"1 {k.zero.2} 7000000006", s!"1 {k.zero.2} 7000000006", k.shown b] with ending := .normal }

def faceDecls : List String := ["interface Keeper<A> { A kept(); void keep(A v); A change(A v); }",
  fn "impl<A> Cell<A> for Keeper<A>" ["A kept() { return self.v; }", "void keep(A v) { self.v = v; }", "A change(A v) { A old = self.v; self.keep(v); return old; }"]]

def faceCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"face_{g.tag}" (g.decls ++ [cellDecl] ++ faceDecls) do
    declare s "c"
    fill s "c" "c." a
    emit [s!"{k.ty} r0 = c.kept();", s!"c.keep({k.run b});"]; became "c" b
    value k a "r0"
    display s "c" "c."
    emit [s!"{k.ty} r1 = c.change(r0);"]; became "c" a
    value k b "r1"
    display s "c" "c."

def fromCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  let holder := s!"struct Owner_{g.tag} \{ tiny first; {s.ty} mid; long last; }"
  let makeDecl := fn s!"{s.ty} make_{g.tag}({k.ty} v)" [s!"{s.ty} c;", "c.v = v;", "return c;"]
  check s!"from_{g.tag}" (cellDecls g ++ [holder, makeDecl]) do
    emit [s!"Owner_{g.tag} h;", "h.last = 7000000008;", s!"h.mid.set({argument k a});", s!"{k.ty} r0 = h.mid.swap({k.run b});", s!"{k.ty} r1 = h.mid.get();"]
    value k a "r0"
    value k b "r1"
    emit [s!"{s.ty}[2] cs;", s!"cs[1].set({k.run b});", "int i = 1;", s!"{k.ty} r2 = cs[i].swap({argument k a});", s!"{k.ty} r3 = cs[1].get();", s!"{k.ty} z = cs[0].get();"]
    value k b "r2"
    value k a "r3"
    value k none "z"
    emit [s!"{s.ty}[] xs;", "xs.push(cs[1]);", s!"{k.ty} r4 = xs[0].swap({k.run b});", s!"{k.ty} r5 = xs[0].get();"]
    value k a "r4"
    value k b "r5"
    emit [s!"{s.ty} c;", s!"{s.ty}* p = &c;", s!"p->set({argument k a});", s!"{k.ty} r6 = (*p).swap({k.run b});", s!"{k.ty} r7 = p->get();"]
    value k a "r6"
    value k b "r7"
    emit [s!"{k.ty} r8 = make_{g.tag}({argument k a}).get();", say (k.view "r8" ++ " {h.first} {h.last}")]
    expect s!"{k.shown a} 0 7000000008"

def outerDecls : List String := ["struct Outer<A> { tiny first; Cell<A> inner; A spare; long last; }",
  fn "impl<A> Outer<A>" ["A read() { return self.inner.get(); }", "void write(A v) { self.inner.set(v); }", "A rotate(A v) { A old = self.spare; self.spare = self.inner.swap(v); return old; }",
    "Cell<A> copy() { return self.inner; }", "void put(Cell<A> c) { self.inner = c; }", "A direct() { return self.inner.v; }"]]

def nestCase (g : Arg) : ExecCase :=
  let k := g.kind
  let s := cell g
  let (a, b) := k.picks
  check s!"nest_{g.tag}" (cellDecls g ++ outerDecls) do
    emit [s!"{applied "Outer" [g]} o;", "o.first = 9 as tiny;", "o.last = 7000000009;", s!"o.write({argument k a});", s!"{k.ty} r0 = o.read();", s!"{k.ty} r1 = o.rotate({k.run b});", s!"{k.ty} r2 = o.direct();"]
    value k a "r0"
    value k none "r1"
    value k b "r2"
    value k a "o.spare"
    declare s "c"
    fill s "c" "c." a
    emit ["o.put(c);", s!"{s.ty} d = o.copy();"]
    store "d" (← object "c")
    display s "d" "d."
    emit [say "{o.first} {o.last}"]
    expect "9 7000000009"

/-- 1つの型引数の、メソッドの検査（書けない型か、正しく動かない型が多いものは、書ける型だけにする） -/
def methodCases (g : Arg) : List ExecCase :=
  let k := g.kind
  let pointer := k.tag == recordRef.tag
  [methodCase g, selfCase g, wholeCase g, madeCase g, faceCase g, fromCase g, nestCase g] ++ (if isSlice k then [] else [listedCase g])
    ++ (if isSlice k || pointer then [] else [referCase g]) ++ (if isSlice k || isArray k || pointer then [] else [staticCase g])

end CmVerify.Items.Cm.Gen02
