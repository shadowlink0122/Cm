import CmVerify.Items.Cm.Call06.Kinds

/-!
# CM-CALL-06 の、メソッドの型ごとの検査

- `arg_` — 引数の型ごとに、インターフェースを通して値を渡す
- `ret_` — 戻り値の型ごとに、インターフェースを通して値を受け取る
- `field_` — フィールドの型ごとに、インターフェースを通して、フィールドの値を返し、書き換える
- `arity_` — 引数の並びごとに、インターフェースを通して値を渡す

どの検査も、2つの型で実装したメソッドを、値から変換したインターフェース値と、ポインタから変換したインターフェースのポインタを通して呼ぶ。
メソッドは、自分を呼ぶ枝（使う実引数では通らない）を持つので、最適化でインライン展開されず、引数と戻り値が呼び出しの規約どおりに渡る。
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-- 2つの型の名前と、宣言 -/
structure Pair' where
  /-- 番号 `0` の型（4バイト） -/
  a : String
  /-- 番号 `1` の型（16バイト） -/
  b : String
  iface : String

def Pair'.of (word tag : String) : Pair' := { a := s!"{word}A_{tag}", b := s!"{word}B_{tag}", iface := s!"{word}I_{tag}" }

/-- `self` の `n` の値 -/
def selfOf (i : Nat) : Int := if i == 0 then -7 else -8

/-- 2つの型の宣言 -/
def Pair'.structs (p : Pair') : List String := [s!"struct {p.a} \{ int n; }", s!"struct {p.b} \{ tiny pad; long n; }"]

/-- 2つの型の変数と、値から変換した2つのインターフェース値と、ポインタから変換したポインタ -/
def Pair'.setup (p : Pair') : List String := [
  s!"{p.a} a = {p.a}\{n: {selfOf 0}};", s!"{p.b} b = {p.b}\{pad: -1, n: {selfOf 1}};", s!"{p.iface} va = a;", s!"{p.iface} vb = b;", s!"{p.iface}* pb = &b;"]

/-- 呼び出しの書き方と、型の番号 -/
def receivers : List (String × Callee × Nat) := [("va", dot "va", 0), ("vb", dot "vb", 1), ("pb", arrow "pb", 1)]

/-- 意味の状態（値 `0`、`1`、`2` は `va`、`vb`、`pb`） -/
def setupOps (p : Pair') : List (Upcast.Step Int) :=
  let ta : Upcast.Table := { type := p.a, iface := p.iface }
  let tb : Upcast.Table := { type := p.b, iface := p.iface }
  [.declare (selfOf 0), .declare (selfOf 1), .upcastValue 0 ta, .upcastValue 1 tb, .upcastPointer 1 tb]

/-- 呼び出しの並びの、戻り値と出力の並び（`impls` は、型の番号ごとの、名前と意味の組） -/
def runPair (p : Pair') (impls : Nat → List (String × Dispatch.Method Int α (List String))) (calls : List (Nat × String × α)) : List String :=
  let table := fun (t : Nat) => ({ type := if t == 0 then p.a else p.b, iface := p.iface } : Upcast.Table)
  let all : List (Dispatch.Impl Int α (List String)) := [0, 1].map fun t => { table := table t, methods := impls t }
  match Dispatch.run all {} ((setupOps p).map .step ++ calls.map fun (v, n, x) => .invoke v n x) with
  | some (rs, _) => rs.flatten
  | none => ["規定しない"]

/-! ## 引数 -/

/-- `take` の引数（値の番号と、前後の整数） -/
structure ArgIn where
  before : Int
  v : Nat
  after : Int

/-- `take` の意味（`self` と全ての引数を出力して、`after + 1` を返す。戻り値も、呼び出した側で出力する） -/
def takeOf (k : Kind) (t : Nat) : Dispatch.Method Int ArgIn (List String) :=
  Dispatch.reads fun n x => [s!"{["a", "b"].getD t ""} {n} {x.before} {x.after}", k.shown x.v, toString (x.after + 1)]

/-- 引数の型ごとの検査 -/
def argCase (k : Kind) : ExecCase :=
  let p := Pair'.of "Arg" k.tag
  let take := fun (w : String) => block s!"long take(int before, {k.param} x, long after)" [
    "if (before > 9999) { return self.take(before - 10000, x, after); }", say (w ++ " {self.n} {before} {after}"), say (k.view "x"), "return after + 1;"]
  let other := block "int other(int v)" ["return -v;"]
  let calls := k.picks.zipIdx.flatMap fun (n, i) => receivers.zipIdx.map fun (r, j) => (n, i, r, j)
  let arg := fun (n i j : Nat) => ({ before := 11 + i * 3 + j, v := n, after := -4294967298 - (i * 3 + j : Nat) } : ArgIn)
  { name := "arg_" ++ k.tag
    decls := k.all ++ [block s!"interface {p.iface}" ["int other(int v);", s!"long take(int before, {k.param} x, long after);"]] ++ p.structs ++
      [block s!"impl {p.a} for {p.iface}" [take "a", other], block s!"impl {p.b} for {p.iface}" [other, take "b"]]
    -- 番号を1つおきに、実行時に決まる値と、リテラルで初期化したローカル変数にする
    body := p.setup ++ (k.picks.zipIdx.map fun (n, i) => s!"{k.ty} x{i} = {if i % 2 == 0 then k.gen n else k.lit n};") ++
      calls.flatMap fun (n, i, (_, callee, _), j) => let x := arg n i j; [s!"long r{i}{j} = {callee "take"}({x.before}, x{i}, {x.after});", say (hole s!"r{i}{j}")]
    expect := lines (runPair p (fun t => [("take", takeOf k t), ("other", Dispatch.reads fun _ _ => [])]) (calls.map fun (n, i, _, j) => (j, "take", arg n i j))) }

/-! ## 戻り値 -/

/-- 型 `t` の `make` が返す値の番号（型 `1` は、次の番号の値を返す） -/
def returned (k : Kind) (t i : Nat) : Nat := k.picks.getD ((i + t) % k.picks.length) 0

/-- `make` の意味（`self` と引数を出力して、値を返す。戻り値も、呼び出した側で出力する） -/
def makeOf (k : Kind) (t : Nat) : Dispatch.Method Int (Nat × Int) (List String) :=
  Dispatch.reads fun n (i, z) => [s!"{["a", "b"].getD t ""} {n} {i} {z}", k.shown (returned k t i)]

/-- 戻り値の型ごとの検査（最後に、レシーバと元の変数が壊れていないことを確かめる） -/
def retCase (k : Kind) : ExecCase :=
  let p := Pair'.of "Ret" k.tag
  let make := fun (w : String) (t : Nat) => block s!"{k.ty} make(int i, long z)" (
    ["if (i > 9999) { return self.make(i - 10000, z); }", say (w ++ " {self.n} {i} {z}")] ++
    ((List.range (k.picks.length - 1)).map fun i => s!"if (i == {i}) \{ return {k.gen (returned k t i)}; }") ++ [s!"return {k.gen (returned k t (k.picks.length - 1))};"])
  let other := block "long other(int v)" ["return (self.n as long) * 100 + (v as long);"]
  let calls := (List.range k.picks.length).flatMap fun i => receivers.zipIdx.map fun (r, j) => (i, r, j)
  let z := fun (i j : Nat) => (-5000000001 - (i * 3 + j : Nat) : Int)
  let otherOf : Dispatch.Method Int (Nat × Int) (List String) := Dispatch.reads fun n (i, _) => [toString (n * 100 + i)]
  let impls := fun t => [("make", makeOf k t), ("other", otherOf)]
  { name := "ret_" ++ k.tag
    decls := k.all ++ [block s!"interface {p.iface}" ["long other(int v);", s!"{k.ty} make(int i, long z);"]] ++ p.structs ++
      [block s!"impl {p.a} for {p.iface}" [make "a" 0, other], block s!"impl {p.b} for {p.iface}" [other, make "b" 1]]
    body := p.setup ++ (calls.flatMap fun (i, (_, callee, _), j) => [s!"{k.ty} r{i}{j} = {callee "make"}({i}, {z i j});", say (k.view s!"r{i}{j}")]) ++
      (receivers.zipIdx.map fun ((_, callee, _), j) => say (hole (callee "other" ++ s!"({j + 1})"))) ++ [say "{a.n} {b.pad} {b.n}"]
    expect := lines (runPair p impls ((calls.map fun (i, _, j) => (j, "make", (i, z i j))) ++ receivers.zipIdx.map fun (_, j) => (j, "other", (j + 1, 0))) ++ [s!"{selfOf 0} -1 {selfOf 1}"]) }

/-! ## フィールド -/

/-- `field_` の検査の `self`（番号の値を持つフィールドと、その前後の整数） -/
structure Host where
  a : Int
  v : Nat
  z : Int

/-- `field_` の検査のメソッドの意味 -/
def fieldMethods (k : Kind) : List (String × Dispatch.Method Host Nat (List String)) := [
  ("get", Dispatch.reads fun h _ => [k.shown h.v]), ("put", fun h v => ([], { h with v })), ("ends", Dispatch.reads fun h _ => [s!"{h.a} {h.z}"])]

/-- フィールドの型ごとの検査 -/
def fieldCase (k : Kind) : ExecCase :=
  let ty := "Field_" ++ k.tag
  let iface := "FieldI_" ++ k.tag
  let table : Upcast.Table := { type := ty, iface }
  let n := fun i => k.picks.getD (i % k.picks.length) 0
  let ops : List (Dispatch.Op Host Nat) := [.step (.declare { a := 81, v := n 0, z := -5000000001 }), .step (.upcastValue 0 table), .step (.upcastPointer 0 table),
    .invoke 0 "get" 0, .invoke 0 "put" (n 1), .invoke 0 "get" 0, .invoke 0 "ends" 0, .invoke 1 "get" 0, .invoke 1 "put" (n 2), .invoke 1 "get" 0, .invoke 1 "ends" 0, .invoke 0 "get" 0]
  let (outs, last) := match Dispatch.run [{ table, methods := fieldMethods k }] {} ops with
    | some (rs, s) => (rs.flatten, (s.cells[0]?).map fun (h : Host) => k.shown h.v)
    | none => (["規定しない"], none)
  { name := "field_" ++ k.tag
    decls := k.all ++ [block s!"interface {iface}" ["void put(int i);", s!"{k.ty} get();", "string ends();"], s!"struct {ty} \{ int a; {k.ty} v; long z; }",
      block s!"impl {ty} for {iface}" [
        block s!"{k.ty} get()" ["if (self.a > 9999) { self.a = self.a - 10000; return self.get(); }", "return self.v;"], block "string ends()" ["return \"{self.a} {self.z}\";"],
        block "void put(int i)" ["if (self.a > 9999) { self.a = self.a - 10000; self.put(i); return; }", s!"self.v = gen_{k.tag}(i);"]]]
    body := [s!"{ty} h = {ty}\{a: 81, v: {k.gen (n 0)}, z: -5000000001};", s!"{iface} v = h;", s!"{iface}* p = &h;", s!"{k.ty} r0 = v.get();", say (k.view "r0"), s!"v.put({n 1});",
      s!"{k.ty} r1 = v.get();", say (k.view "r1"), say "{v.ends()}", s!"{k.ty} r2 = p->get();", say (k.view "r2"), s!"p->put({n 2});", s!"{k.ty} r3 = p->get();", say (k.view "r3"),
      say "{p->ends()}", s!"{k.ty} r4 = v.get();", say (k.view "r4"), s!"{k.ty} r5 = h.v;", say (k.view "r5")]
    expect := lines (outs ++ last.toList) }

/-! ## 引数の並び -/

/-- 引数の並びの表（名前、仮引数の型、戻り値の型） -/
def rows : List (String × List Kind × Kind) :=
  let mixed := [Kind.tiny, .double, .ushort, .text, .float, .long, .bool, .ulong]
  ((List.range 9).map fun n => (toString n, ((List.range n).map fun i => [Kind.int, .long, .tiny].getD (i % 3) default), Kind.int)) ++
  [ ("long12", List.replicate 12 .long, .ulong), ("double10", List.replicate 10 .double, .double), ("float10", List.replicate 10 .float, .float), ("tiny12", List.replicate 12 .tiny, .tiny),
    ("short12", List.replicate 12 .ushort, .short), ("bool10", List.replicate 10 .bool, .bool), ("mixed16", mixed ++ mixed, .text), ("strings10", List.replicate 10 .text, .long),
    ("pointers10", List.replicate 5 .ref ++ List.replicate 5 (Kind.slice "ints" Kind.int), .uint), ("stack_mix", List.replicate 8 .long ++ [.tiny, .double, .bool, .float, .short, .text, .char, .int], .isize) ]

/-- 引数の並び1つの検査（引数ごとに違う番号の値を渡し、全ての引数を順に出力する） -/
def rowCase (row : String × List Kind × Kind) : ExecCase :=
  let (tag, ks, ret) := row
  let p := Pair'.of "Row" tag
  let params := ", ".intercalate (ks.zipIdx.map fun (k, i) => s!"{k.param} a{i}")
  let names := ", ".intercalate (ks.zipIdx.map fun (_, i) => s!"a{i}")
  let number := fun i => i + 3
  let last := fun t => number ks.length + t
  let small := fun (t : Nat) => t == 0
  let take := fun (w : String) (t : Nat) => block s!"{ret.ty} take({params})" (
    [s!"if (self.n > 9999) \{ self.n = self.n - 10000; return self.take({names}); }", say (w ++ " {self.n}")] ++ (ks.zipIdx.map fun (k, i) => say (s!"a{i}=" ++ k.view s!"a{i}")) ++
    [s!"{ret.ty} r = {ret.lit (last t)};", "return r;"])
  let other := block "int other(int v)" ["return -v;"]
  let takeOf := fun (t : Nat) => (Dispatch.reads fun n _ =>
    s!"{if small t then "a" else "b"} {n}" :: (ks.zipIdx.map fun (k, i) => s!"a{i}=" ++ k.shown (number i)) ++ [ret.shown (last t)] : Dispatch.Method Int Unit (List String))
  { name := "arity_" ++ tag
    decls := ks.flatMap (·.uses) ++ ret.uses ++ (ks.zipIdx.map fun (k, _) => { k with picks := (List.range 16).map number }.genDecl) ++
      [block s!"interface {p.iface}" ["int other(int v);", s!"{ret.ty} take({params});"]] ++ p.structs ++
      [block s!"impl {p.a} for {p.iface}" [take "a" 0, other], block s!"impl {p.b} for {p.iface}" [other, take "b" 1]]
    body := p.setup ++ (ks.zipIdx.map fun (k, i) => s!"{k.ty} x{i} = {k.gen (number i)};") ++
      receivers.zipIdx.flatMap fun ((_, callee, _), j) => [s!"{ret.ty} r{j} = {callee "take"}({", ".intercalate (ks.zipIdx.map fun (_, i) => s!"x{i}")});", say (ret.view s!"r{j}")]
    expect := lines (runPair p (fun t => [("take", takeOf t)]) (receivers.zipIdx.map fun (_, j) => (j, "take", ()))) }

/--
デフォルト引数を持つメソッドを、インターフェースの値とポインタから呼ぶ検査。

- 宣言と2つの実装に、同じデフォルト引数の値を書く
- `full` なら全ての実引数を書き、そうでなければ、後ろから1つか2つを省く（どちらも、同じ結果になる）
-/
def defaultCase (full : Bool) : ExecCase :=
  let i := if full then "_full" else ""
  let take := "int take(int v, int w = 5, int x = 70)"
  let tool := fun (name : String) (scale : Nat) => [s!"struct {name}{i} \{ int k; }", block s!"impl {name}{i} for Dtake{i}" [take ++ s!" \{ return v * {scale} + w * 1000 + x + self.k; }"]]
  let rest := fun (given : List String) => ", ".intercalate (given ++ if full then ["5", "70"].drop (given.length - 1) else [])
  { name := "arity_default" ++ i
    decls := [s!"interface Dtake{i} \{ {take}; }"] ++ tool "Dtool" 100000 ++ tool "Dgear" 200000
    body := [s!"Dtool{i} m = Dtool{i}\{k: 1};", s!"Dgear{i} n = Dgear{i}\{k: 2};", s!"Dtake{i} t = m;", s!"int a = t.take({rest ["3"]});", s!"int b = t.take({rest ["3", "6"]});", "t = n;", s!"int c = t.take({rest ["3"]});",
      "int d = t.take(3, 6, 80);", s!"Dtake{i}* p = &m;", s!"int e = p->take({rest ["4"]});", say "{a} {b} {c} {d} {e}"]
    expect := lines ["305071 306071 605072 606082 405071"] }

/-! ## まとまり -/

def argCases : List ExecCase := Kind.every.map argCase
def retCases : List ExecCase := Kind.every.map retCase
def fieldCases : List ExecCase := Kind.every.map fieldCase
def arityCases : List ExecCase := rows.map rowCase ++ [defaultCase true, defaultCase false]

end CmVerify.Items.Cm.Call06
