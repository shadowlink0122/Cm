import CmVerify.Items.Cm.Mem07.Checks

/-!
# CM-MEM-07 の、ポインタの出どころごとの検査

同じ値の並びを、いろいろな記憶域に置き、そこを指すポインタ `p` を作って、同じ読み書きをする。
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Pointer (Ptr Memory)

/-- 出どころ1つ分の表 -/
structure Place where
  name : String
  /-- 宣言 -/
  decls : Kind → List String := fun _ => []
  /-- `T* p` を作るまでの文 -/
  setup : Kind → List String
  /-- ポインタを使わずに `i` 番目の要素を読む式（無いときは、`p` から読む） -/
  elem : String → String

/-- 並びの初期値 -/
def Kind.init (k : Kind) : String := k.arr (List.range size)

/-- 要素を1つずつ入れる文 -/
def fillLoop (k : Kind) (l : String) : String := s!"for (int k = 0; k < {size}; k++) \{ {l} = gen_{k.tag}(k); }"

/-- ポインタの出どころの全て -/
def places : List Place := [
  { name := "decay", setup := fun k => [declare k "a", s!"{k.ptr} p = a;"], elem := fun i => s!"a[{i}]" },
  { name := "global", decls := fun k => [s!"{k.ty}[{size}] g_{k.tag} = {k.init};", s!"{k.ty} peek_{k.tag}(int i) \{ return g_{k.tag}[i]; }"]
    setup := fun k => [s!"{k.ptr} p = &g_{k.tag}[0];"], elem := fun i => s!"peek_TAG({i})" },
  { name := "globalptr", decls := fun k => [s!"{k.ty}[{size}] h_{k.tag} = {k.init};", s!"{k.ptr} hp_{k.tag} = &h_{k.tag}[2];"]
    setup := fun k => [s!"hp_{k.tag} = hp_{k.tag} + 1;", s!"hp_{k.tag} = hp_{k.tag} - 3;", s!"{k.ptr} p = hp_{k.tag};"], elem := fun i => s!"h_TAG[{i}]" },
  { name := "field", decls := fun k => [s!"struct Hold_{k.tag} \{ tiny pad; {k.ty}[{size}] cells; tiny tail; }"]
    setup := fun k => [s!"Hold_{k.tag} h;", "h.pad = 1;", "h.tail = 2;", fillLoop k "h.cells[k]", s!"{k.ptr} p = &h.cells[0];"], elem := fun i => s!"h.cells[{i}]" },
  { name := "cursor", decls := fun k => [s!"struct Cur_{k.tag} \{ tiny pad; {k.ptr} at; {k.ptr} end; }"]
    setup := fun k => [declare k "a", s!"Cur_{k.tag} c = Cur_{k.tag}\{pad: 1, at: &a[3], end: &a[0] + {size}};", "c.at = c.at + 2;", "c.at = c.at - 5;",
      "println(\"{c.end - c.at}\");", s!"{k.ptr} p = c.at;"], elem := fun i => s!"a[{i}]" },
  { name := "returned", decls := fun k => [s!"{k.ptr} give_{k.tag}({k.ptr} p, int n) \{\n    return p + n;\n}"]
    setup := fun k => [declare k "a", s!"{k.ptr} p = give_{k.tag}(give_{k.tag}(&a[0], 5), -5);"], elem := fun i => s!"a[{i}]" },
  { name := "heap", decls := fun _ => ["use libc { void* malloc(ulong n); void free(void* p); }"]
    setup := fun k => [s!"{k.ptr} p = malloc(1024) as {k.ptr};", fillLoop k "*(p + k)"], elem := fun i => s!"*(p + {i})" },
  { name := "slice", setup := fun k => [s!"{k.ty}[] xs = {k.init};", s!"{k.ptr} p = &xs[0];"], elem := fun i => s!"xs[{i}]" },
  { name := "boxed", decls := fun _ => ["struct Buf<T> { T* data; int len; }"]
    setup := fun k => [declare k "a", s!"Buf<{k.ty}> b;", "b.data = &a[0];", "b.len = 7;", s!"{k.ptr} p = b.data;"], elem := fun i => s!"a[{i}]" },
  { name := "chosen", decls := fun k => [s!"{k.ptr} pick_{k.tag}(bool c, {k.ptr} x, {k.ptr} y) \{\n    return c ? x : y + 0;\n}"]
    setup := fun k => [declare k "z" [40, 41], declare k "a", s!"{k.ptr} p = pick_{k.tag}(false, &z[0], &a[0]);"], elem := fun i => s!"a[{i}]" }]

/-- 書く位置と、値の番号 -/
def placeWrites : List (Int × Nat) := [(2, 20), (5, 21), (0, 22), (6, 23)]

/-- 1つの出どころと、1つの型の検査 -/
def placeCase (pl : Place) (k : Kind) : ExecCase :=
  let elem := fun (i : String) => (pl.elem i).replace "TAG" k.tag
  let m := written block placeWrites
  { name := s!"{pl.name}_{k.tag}", decls := k.base ++ readers k ++ writers k ++ walkers k ++ pl.decls k
    body := pl.setup k ++ collect "s1" "i1" "0" "7" (k.text "*(p + i1)") ++ collect "s2" "i2" "0" "7" (k.text "p[6 - i2]") ++
      [s!"*(p + 2) = {k.make 20};", s!"assign_{k.tag}(p, 5, {k.make 21});", s!"{k.ptr} q = p + 6;", s!"*(q - 6) = {k.make 22};", s!"*q = {k.make 23};"] ++
      dump k "s3" elem ++ [s!"println(forward_{k.tag}(p, q, 2));", "println(\"{q - p} {(q - 6) == p}\");"]
    expect := exacts ((if pl.name == "cursor" then ["7"] else []) ++
      [collected ((List.range size).map fun (i : Nat) => seen k (Pointer.index block (at_ 0) i)), collected ((List.range size).map fun (i : Nat) => seen k (Pointer.index block (at_ 0) (6 - i))),
        dumped k m, ((Pointer.walk (at_ 6) 2 9 (at_ 0)).map fun ps => collected (ps.map fun p => seen k (Pointer.load m p))).getD "@",
        s!"{((Pointer.diff (at_ 6) (at_ 0)).getD 0)} true"]) }

/-- 出どころを確かめる型 -/
def placeKinds : List Kind := kinds.filter fun k => ["tiny", "long", "string", "tri"].contains k.tag

/-- 出どころの検査のまとまり -/
def placeBatches : List Batch := places.map fun pl => { name := s!"at-{pl.name}", cases := placeKinds.map (placeCase pl) }

#guard placeKinds.length == 4 && places.length == 10
#guard placeKinds.all fun k => changing k block placeWrites

end CmVerify.Items.Cm.Mem07
