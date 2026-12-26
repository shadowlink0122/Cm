import CmVerify.Items.Cm.Call03.Kinds

/-!
# CM-CALL-03 の、型と引数の並びごとの検査

- `arg_`、`field_`、`static_`、`make_` — 引数、フィールド、戻り値の型ごとに、インスタンスメソッドと静的メソッドを呼ぶ
- `arity_` — 引数の並びごとに、インスタンスメソッドと静的メソッドを呼ぶ
- `shape_` — レシーバの構造体の大きさごとに、全てのフィールドを読み、`self` を返し、連鎖する

メソッドは、自分を呼ぶ通らない枝を持つので、最適化でインライン展開されず、レシーバと引数が呼び出しの規約どおりに渡る。
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen
open CmVerify.Spec

/-- 期待する行を並べる -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-! ## 型ごとの検査 -/

/-- 型 `k` のフィールドを、`int` と `long` のフィールドで挟んだ構造体の値（`v` は、値の番号） -/
structure Host where
  a : Int
  v : Nat
  z : Int
  deriving BEq

/-- 型ごとの検査で呼ぶメソッドの引数 -/
structure Args where
  before : Int := 0
  v : Nat := 0
  after : Int := 0

/-- `echo` の意味（`self` のフィールドと引数を出力して、引数を返す） -/
def echo (k : Kind) : Method.Method Host Args (List String) :=
  Method.reads fun h x => [s!"{h.a} {x.before} {x.after} {h.z}", k.shown x.v]

/-- `get` の意味（フィールドを返す） -/
def get (k : Kind) : Method.Method Host Args (List String) := Method.reads fun h _ => [k.shown h.v]

/-- `put` の意味（フィールドへ引数を入れて、前後のフィールドを出力する） -/
def put : Method.Method Host Args (List String) := fun h x => ([s!"{h.a} {h.z}"], { h with v := x.v })

/-- `pass` の意味（2つの引数を出力して、1つ目を返す静的メソッド） -/
def pass (k : Kind) : Method.Static Args (List String) := fun x => [s!"{x.after}", k.shown x.v]

/-- `make` の意味（引数から構造体を作る静的メソッド） -/
def make : Method.Static Args Host := fun x => { a := x.before, v := x.v, z := x.after }

/-- 型ごとの構造体と `impl` の宣言 -/
def hostDecls (k : Kind) : List String :=
  let h := "Host_" ++ k.tag
  k.uses ++ [k.genDecl, s!"struct {h} \{ int a; {k.ty} v; long z; }",
    block s!"impl {h}" [
      block s!"{k.ty} echo(int before, {k.ty} x, long after)" [
        "if (before > 9999) { return self.echo(before - 10000, x, after); }", say "{self.a} {before} {after} {self.z}", "return x;"],
      block s!"{k.ty} get()" ["if (self.a > 9999) { self.a = self.a - 10000; return self.get(); }", "return self.v;"],
      block s!"void put({k.ty} x)" ["if (self.a > 9999) { self.a = self.a - 10000; self.put(x); return; }", say "{self.a} {self.z}", "self.v = x;"],
      block s!"static {k.ty} pass({k.ty} x, long after)" [s!"if (after == 0) \{ return {h}::pass(x, 1); }", say "{after}", "return x;"],
      block s!"static {h} make(int before, {k.ty} x, long after)" [
        s!"if (before > 9999) \{ return {h}::make(before - 10000, x, after); }", s!"return {h}\{a: before, v: x, z: after};"]]]

/-- 型 `k` についての4つの検査 -/
def kindCases (k : Kind) : List ExecCase :=
  let h := "Host_" ++ k.tag
  let decls := hostDecls k
  let ns := k.picks.zipIdx
  let first : Host := { a := -7, v := k.picks.headD 0, z := -5000000001 }
  let host := s!"{h} h = {h}\{a: {first.a}, v: gen_{k.tag}({first.v}), z: {first.z}};"
  -- 番号を1つおきに、実行時に決まる値と、リテラルで初期化したローカル変数にする
  let value := fun (n i : Nat) => if i % 2 == 0 then s!"gen_{k.tag}({n})" else k.lit n
  let args := fun (n i : Nat) => ({ before := 11 + i, v := n, after := -4294967298 - (i : Int) } : Args)
  let flat := fun (r : Option (List (List String) × Host)) => (r.map (·.1.flatten)).getD ["規定しない"]
  [ { name := "arg_" ++ k.tag, decls
      body := [host] ++ ns.flatMap fun (n, i) =>
        let x := args n i
        [s!"{k.ty} x{i} = {value n i};", s!"{k.ty} r{i} = h.echo({x.before}, x{i}, {x.after});", say (k.view s!"r{i}")]
      expect := lines (flat (Method.run .record first (ns.map fun (n, i) => (echo k, args n i)))) },
    { name := "field_" ++ k.tag, decls
      body := [host, s!"{k.ty} r = h.get();", say (k.view "r")] ++ (ns.drop 1).flatMap fun (n, i) =>
        [s!"{k.ty} x{i} = {value n i};", s!"h.put(x{i});", s!"{k.ty} r{i} = h.get();", say (k.view s!"r{i}")]
      expect := lines (flat (Method.run .record first ((get k, {}) :: (ns.drop 1).flatMap fun (n, i) => [(put, args n i), (get k, {})]))) },
    { name := "static_" ++ k.tag, decls
      body := ns.flatMap fun (n, i) => [s!"{k.ty} x{i} = {value n i};", s!"{k.ty} r{i} = {h}::pass(x{i}, {(args n i).after});", say (k.view s!"r{i}")]
      expect := lines (ns.flatMap fun (n, i) => pass k (args n i)) },
    { name := "make_" ++ k.tag, decls
      body := ns.flatMap fun (n, i) =>
        let x := args n i
        [s!"{k.ty} x{i} = {value n i};", s!"{h} m{i} = {h}::make({x.before}, x{i}, {x.after});", say (hole s!"m{i}.a" ++ " " ++ hole s!"m{i}.z"),
          say (k.view s!"m{i}.v"), s!"{k.ty} r{i} = {h}::make(1, x{i}, 2).get();", say (k.view s!"r{i}")]
      expect := lines (ns.flatMap fun (n, i) =>
        let m := make (args n i)
        [s!"{m.a} {m.z}", k.shown m.v] ++ (Method.call .record (get k) (make { before := 1, v := n, after := 2 }) {}).1) } ]

/-! ## 引数の並び -/

/-- 引数の並びの表（名前、仮引数の型、戻り値の型） -/
def rows : List (String × List Kind × Kind) :=
  let mixed := [tiny, double, ushort, text, float, long, bool, ulong]
  ((List.range 9).map fun n => (toString n, ((List.range n).map fun i => [int, long, tiny][i % 3]!), int)) ++
  [ ("mixed8", mixed, long), ("long8", List.replicate 8 long, ulong), ("double9", List.replicate 9 double, double), ("tiny10", List.replicate 10 tiny, tiny),
    ("wide_result", mixed.take 7, record "l5" [long, long, long, long, int]),
    ("wide_args", [record "l5" [long, long, long, long, int], tiny, record "li" [long, int], double, array "int3" int 3], text) ]

/-- 引数の並び1つを、インスタンスメソッドか静的メソッドで呼ぶ検査（引数ごとに違う番号の値を渡し、全ての引数を順に出力する） -/
def rowCase (isStatic : Bool) (row : String × List Kind × Kind) : ExecCase :=
  let (tag, ks, ret) := row
  let host := (if isStatic then "Srow_" else "Irow_") ++ tag
  let params := ks.zipIdx.map fun (k, i) => s!"{k.ty} a{i}"
  let names := ks.zipIdx.map fun (_, i) => s!"a{i}"
  let recv := if isStatic then s!"{host}::" else "self."
  let number := fun i => i + 4
  let last := number ks.length
  -- 静的メソッドは、グローバル変数で、通らない枝を選ぶ
  let guard := if isStatic then s!"again_{tag}" else "self.again"
  { name := (if isStatic then "arity_static_" else "arity_method_") ++ tag
    decls := ks.flatMap (·.uses) ++ ret.uses ++ ks.map ({ · with picks := (List.range 10).map number } |>.genDecl) ++
      (if isStatic then [s!"int again_{tag} = 0;"] else []) ++
      [s!"struct {host} \{ int again; long mark; }",
        block s!"impl {host}" [
          block ((if isStatic then "static " else "") ++ s!"{ret.ty} take({", ".intercalate params})")
            ([s!"if ({guard} > 0) \{ {guard} = {guard} - 1; return {recv}take({", ".intercalate names}); }"] ++
              (if isStatic then [] else [say "{self.mark}"]) ++ (ks.zipIdx.map fun (k, i) => say (s!"a{i}=" ++ k.view s!"a{i}")) ++
              [s!"{ret.ty} r = {ret.lit last};", "return r;"])]]
    body := (ks.zipIdx.map fun (k, i) => s!"{k.ty} x{i} = gen_{k.tag}({number i});") ++
      (if isStatic then [] else [s!"{host} h = {host}\{again: 0, mark: -5000000001};"]) ++
      [s!"{ret.ty} r = {if isStatic then host ++ "::" else "h."}take({", ".intercalate (ks.zipIdx.map fun (_, i) => s!"x{i}")});", say (ret.view "r")]
    expect := lines ((if isStatic then [] else ["-5000000001"]) ++ (ks.zipIdx.map fun (k, i) => s!"a{i}=" ++ k.shown (number i)) ++ [ret.shown last]) }

/-! ## レシーバの大きさ -/

/-- レシーバの構造体のフィールドの型の並び -/
def receivers : List (String × List Kind) := [
  ("b1", [tiny]), ("b2", [tiny, tiny]), ("b4", [int]), ("b8", [long]), ("b12", [int, int, int]), ("b16", [long, ulong]), ("b17", List.replicate 17 tiny),
  ("b24", [long, long, long]), ("b32", [double, double, double, double]), ("b40", [text, long, double, tiny, text]), ("b128", List.replicate 16 long),
  ("nest", [record "li" [long, int], array "int3" int 3, ushort])]

/-- レシーバの大きさ1つの検査（`dump` は全てのフィールドを出力し、`same` は `self` を返し、`tail` は最後のフィールドだけを替えた値を返す） -/
def receiverCase (row : String × List Kind) : ExecCase :=
  let (tag, fs) := row
  let ty := "Recv_" ++ tag
  let lastKind := fs.getLastD int
  let at' := fun (last : Nat) => fs.zipIdx.map fun (k, i) => (k, if i + 1 == fs.length then last else i + 4)
  let same : Method.Method Nat Nat Nat := Method.reads fun s _ => s
  let tail : Method.Method Nat Nat Nat := Method.reads fun _ x => x
  let dumped := fun (last : Nat) => "|".intercalate ((at' last).map fun (k, n) => k.shown n)
  let start := fs.length + 3
  { name := "shape_" ++ tag
    decls := fs.flatMap (·.uses) ++ [s!"struct {ty} \{ " ++ " ".intercalate (fs.zipIdx.map fun (k, i) => s!"{k.ty} f{i};") ++ " }",
      block s!"impl {ty}" [
        block "void dump(int n)" ["if (n > 9999) { self.dump(n - 10000); return; }",
          say ("{n}:" ++ "|".intercalate (fs.zipIdx.map fun (k, i) => k.view s!"self.f{i}"))],
        block s!"{ty} same(int n)" ["if (n > 9999) { return self.same(n - 10000); }", "return self;"],
        block s!"{ty} tail({lastKind.ty} x)" [
          s!"return {ty}\{" ++ ", ".intercalate (fs.zipIdx.map fun (_, i) => if i + 1 == fs.length then s!"f{i}: x" else s!"f{i}: self.f{i}") ++ "};"]]]
    body := [s!"{ty} s = {ty}\{" ++ ", ".intercalate ((at' start).zipIdx.map fun ((k, n), i) => s!"f{i}: {k.lit n}") ++ "};",
      "s.dump(1);", s!"{ty} t = s.same(0);", "t.dump(2);", s!"{lastKind.ty} x = {lastKind.lit 9};", s!"{lastKind.ty} y = {lastKind.lit 10};",
      "s.tail(x).dump(3);", "s.tail(x).same(0).tail(y).same(1).dump(4);", "s.dump(5);"]
    expect := lines [s!"1:{dumped start}", s!"2:{dumped (Method.chain start [(same, 0)])}", s!"3:{dumped (Method.chain start [(tail, 9)])}",
      s!"4:{dumped (Method.chain start [(tail, 9), (same, 0), (tail, 10), (same, 1)])}", s!"5:{dumped start}"] }

end CmVerify.Items.Cm.Call03
