import CmVerify.Items.Cm.Call06.Kinds

/-!
# CM-CALL-06 の、実装する型ごとの検査

- `type_` — フィールドの並び（型の大きさ）を変えた構造体で、`self` の全てのフィールドを読み、最後のフィールドを書き換える
- `named_` — ネストした型、`with` を付けた型、型の別名、ジェネリック構造体、ペイロード付きenumで、メソッドを呼ぶ
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-! ## 構造体の大きさ -/

/-- 実装する構造体のフィールドの並び -/
def layouts : List (String × List Kind) := [
  ("b0", []), ("b1", [.tiny]), ("b2", [.tiny, .tiny]), ("b4", [.int]), ("b8", [.long]), ("b12", [.int, .int, .int]), ("b16", [.long, .ulong]), ("b17", List.replicate 17 .tiny),
  ("b24", [.long, .long, .long]), ("b32", [.double, .double, .double, .double]), ("b40", [.text, .long, .double, .tiny, .text]), ("b128", List.replicate 16 .long), ("floats", [.float, .float, .float]),
  ("nest", [.record "li" [.long, .int], .array "" .int 3, .ushort]), ("slice", [.slice "ints" .int, .int]), ("enum", [.shape, .tiny]), ("option", [.option, .long]), ("union", [.either, .int]),
  ("pointer", [.ref, .recordRef, .tiny]), ("iface", [.badge, .badgeRef, .int])]

/-- 構造体の値（フィールドごとの番号） -/
abbrev Nums := List Nat

/-- `turn` の意味（最後のフィールドを、番号 `k` の値にする） -/
def turnOf : Dispatch.Method Nums Nat (List String) := fun fs k => ([], if fs.isEmpty then fs else fs.dropLast ++ [k])

/-- `dump` の意味（型の語と、全てのフィールドを出力する） -/
def dumpOf (word : String) (ks : List Kind) : Dispatch.Method Nums Nat (List String) := Dispatch.reads fun fs k => [s!"{word} {k}"] ++ (ks.zip fs).zipIdx.map fun ((kind, n), i) => s!"m{i}=" ++ kind.shown n

/--
構造体の大きさ1つの検査。

- 実行のときに決まる型の値（この構造体と、大きさの違う `Alt`）を通して、`dump`、`turn`、`dump` の順に呼ぶ
- 値から変換したインターフェース値を通した変更は、元の変数へ届かない
- ほかのフィールドで挟んだ構造体を指すポインタを通した変更は、元の場所だけへ届く
-/
def layoutCase (row : String × List Kind) : ExecCase :=
  let (tag, ks) := row
  let ty := "Ty_" ++ tag
  let alt := "Alt_" ++ tag
  let iface := "TypeI_" ++ tag
  let ofTy : Dispatch.Impl Nums Nat (List String) := { table := { type := ty, iface }, methods := [("turn", turnOf), ("dump", dumpOf "ty" ks)] }
  let ofAlt : Dispatch.Impl Nums Nat (List String) := { table := { type := alt, iface }, methods := [("dump", dumpOf "alt" [.long]), ("turn", turnOf)] }
  let first : Nums := (List.range ks.length).map (· + 3)
  let lit := fun (ns : Nums) => ty ++ "{" ++ ", ".intercalate ((ks.zip ns).zipIdx.map fun ((k, n), i) => s!"m{i}: {k.lit n}") ++ "}"
  let last := ks.getLast?
  let body := fun (word : String) (self : List Kind) => block "void dump(int k)" (
    ["if (k > 9999) { self.dump(k - 10000); return; }", say (word ++ " {k}")] ++ self.zipIdx.map fun (k, i) => say (s!"m{i}=" ++ k.view s!"self.m{i}"))
  let turn := fun (self : List Kind) => block "void turn(int k)" ("if (k > 9999) { self.turn(k - 10000); return; }" :: match self.getLast? with
    | some k => [s!"self.m{self.length - 1} = gen_{k.tag}(k);"]
    | none => [])
  let ops : List (Dispatch.Op Nums Nat) :=
    -- セル `0` は `Ty`、`1` は `Alt`、値 `0` と `1` は、そこから変換した値で、値 `2` は、挟まれた構造体（セル `4`）を指すポインタである
    [.step (.declare first), .step (.declare [3]), .step (.upcastValue 0 ofTy.table), .step (.upcastValue 1 ofAlt.table),
      .invoke 0 "dump" 1, .invoke 0 "turn" 11, .invoke 0 "dump" 2, .invoke 1 "dump" 1, .invoke 1 "turn" 11, .invoke 1 "dump" 2, .direct 0 ofTy.table "dump" 5,
      .step (.declare first), .step (.upcastPointer 4 ofTy.table), .invoke 2 "turn" 12, .invoke 2 "dump" 6, .direct 4 ofTy.table "dump" 7]
  { name := "type_" ++ tag
    decls := dedup (ks.flatMap (·.uses) ++ Kind.long.uses ++ (last.toList ++ [Kind.long]).map fun k => ({ k with picks := [3, 11, 12] } : Kind).genDecl) ++
      [block s!"interface {iface}" ["void dump(int k);", "void turn(int k);"], s!"struct {ty} \{ {" ".intercalate (ks.zipIdx.map fun (k, i) => s!"{k.ty} m{i};")} }", s!"struct {alt} \{ long m0; }",
        s!"struct Wrap_{tag} \{ long before; {ty} o; long after; }", block s!"impl {ty} for {iface}" [turn ks, body "ty" ks], block s!"impl {alt} for {iface}" [body "alt" [.long], turn [.long]],
        block s!"{iface} pick_{tag}(int k)" [s!"if (k > 99) \{ return pick_{tag}(k - 100); }", s!"if (k == 0) \{ {ty} made_ty = {lit first}; return made_ty; }",
          s!"{alt} made_alt = {alt}\{m0: {Kind.long.lit 3}};", "return made_alt;"]]
    body := ["for (int i = 0; i < 2; i++) {", s!"    {iface} w = pick_{tag}(i);", "    w.dump(1);", "    w.turn(11);", "    w.dump(2);", "}",
      s!"{ty} o = {lit first};", s!"{iface} v = o;", "v.turn(11);", "o.dump(5);",
      s!"Wrap_{tag} h = Wrap_{tag}\{before: 71, o: {lit first}, after: 72};", s!"{iface}* p = &h.o;", "p->turn(12);", "p->dump(6);", "h.o.dump(7);", say "{h.before} {h.after}"]
    expect := match Dispatch.run [ofTy, ofAlt] {} ops with
      | some (rs, _) => lines (rs.flatten ++ ["71 72"])
      | none => [] }

/-! ## 名前と宣言の形 -/

/-- 名前の付いた型の検査（`I` は `Sized`、値は `n` だけで決まる） -/
structure NamedType where
  tag : String
  /-- 型の宣言と実装 -/
  decls : List String
  /-- 変数の型の名前 -/
  ty : String
  /-- `n` の値からのリテラル -/
  lit : Int → String
  /-- `code` の戻り値から引く、型ごとの数 -/
  base : Int
  /-- `n` に当たる値の読み方（書き換えの検査をしない型は、空にする） -/
  field : String → String := fun v => v ++ ".n"

/-- `Sized` の宣言と、比べる相手の型 -/
def sizedDecls : List String := ["interface Sized { long code(int k); void grow(int d); }", "struct Plain { int n; }",
  block "impl Plain for Sized" [block "void grow(int d)" ["self.n = self.n + d;"], block "long code(int k)" ["if (k > 9999) { return self.code(k - 10000); }", "return (900000 + self.n * 10 + k) as long;"]]]

/-- `n` を持つ構造体の `impl` の本体 -/
def sizedBody (base : Int) : List String :=
  [block "long code(int k)" ["if (k > 9999) { return self.code(k - 10000); }", s!"return ({base} + self.n * 10 + k) as long;"], block "void grow(int d)" ["self.n = self.n + d;"]]

def namedTypes : List NamedType := [
  { tag := "nested", ty := "Case::Item", lit := fun n => s!"Case::Item\{z: -5000000001, n: {n}}", base := 100000
    decls := ["struct Case { struct Item { long z; int n; } int n; }", block "impl Case::Item for Sized" (sizedBody 100000), block "impl Case for Sized" (sizedBody 150000)] },
  { tag := "outer", ty := "Case", lit := fun n => s!"Case\{n: {n}}", base := 150000
    decls := ["struct Case { struct Item { long z; int n; } int n; }", block "impl Case::Item for Sized" (sizedBody 100000), block "impl Case for Sized" (sizedBody 150000)] },
  { tag := "derived", ty := "Marked", lit := fun n => s!"Marked\{z: 4, n: {n}}", base := 200000
    decls := [block "struct Marked with Eq, Ord, Clone, Debug, Hash" ["long z;", "int n;"], block "impl Marked for Sized" (sizedBody 200000)] },
  { tag := "alias", ty := "PlainAlias", lit := fun n => s!"PlainAlias\{n: {n}}", base := 900000, decls := ["typedef PlainAlias = Plain;"] },
  { tag := "built", ty := "Built", lit := fun n => s!"Built::of({n})", base := 300000
    decls := ["struct Built { long z; int n; }", block "impl Built" [block "self(int n)" ["self.z = 6;", "self.n = n;"], block "static Built of(int n)" ["return Built{z: 7, n: n};"], block "int twice()" ["return self.n * 2;"]],
      block "impl Built for Sized" (sizedBody 300000)] },
  { tag := "generic", ty := "Cell<long>", lit := fun n => s!"Cell<long>\{v: 5, n: {n}}", base := 400000, decls := ["struct Cell<T> { T v; int n; }", block "impl<T> Cell<T> for Sized" (sizedBody 400000)] },
  { tag := "generic_field", ty := "Holder2", lit := fun n => s!"Holder2\{c: Cell2<long>\{v: 5, n: {n}}, n: {n}}", base := 500000
    decls := ["struct Cell2<T> { T v; int n; }", "struct Holder2 { Cell2<long> c; int n; }", block "impl Holder2 for Sized" (sizedBody 500000)] }]

/-- 名前の付いた型1つの検査 -/
def namedCase (t : NamedType) : ExecCase :=
  let impl := fun (name : String) (base : Int) =>
    ({ table := { type := name, iface := "Sized" }, methods := [("code", Dispatch.reads fun n k => toString (base + n * 10 + k)), ("grow", fun n d => ("", n + d))] } : Dispatch.Impl Int Int String)
  let own := impl t.ty t.base
  let plain := impl "Plain" 900000
  let ops : List (Dispatch.Op Int Int) := [.step (.declare 3), .step (.declare 4), .step (.upcastValue 0 own.table), .invoke 0 "code" 1, .invoke 0 "grow" 5, .invoke 0 "code" 2,
    .step (.upcastPointer 0 own.table), .invoke 1 "code" 3, .invoke 1 "grow" 6, .invoke 1 "code" 4, .step (.assignValue 0 1 plain.table), .invoke 0 "code" 5, .step (.assignValue 0 0 own.table), .invoke 0 "code" 6]
  { name := "named_" ++ t.tag, decls := sizedDecls ++ t.decls
    body := [s!"{t.ty} o = {t.lit 3};", "Plain other = Plain{n: 4};", "Sized v = o;", say "{v.code(1)}", "v.grow(5);", say ("{v.code(2)} " ++ hole (t.field "o")), "Sized* p = &o;", say "{p->code(3)}", "p->grow(6);",
      say ("{p->code(4)} " ++ hole (t.field "o")), "v = other;", say "{v.code(5)}", "v = o;", say "{v.code(6)}"]
    expect := match Dispatch.run [own, plain] {} ops with
      | some ([a, _, b, c, _, d, e, f], _) => lines [a, b ++ " 3", c, d ++ " 9", e, f]
      | _ => [] }

/-! ## ペイロード付きenum -/

/-- `Sized` を実装するペイロード付きenum -/
def ringDecls : List String := ["enum Ring { Flat, Round(int), Named(string) }",
  block "impl Ring for Sized" [block "void grow(int d)" [say "grow {d}"],
    block "long code(int k)" ["match (self) {", "    Ring::Flat => { return k as long; },", "    Ring::Round(r) => { return (600000 + r * 10 + k) as long; },", "    Ring::Named(s) => { return (700000 + (s.len() as int) * 10 + k) as long; },", "}",
      "return -1 as long;"]]]

/-- `Ring` の値の式と、`code(k)` の値 -/
def ringValues : List (String × (Int → Int)) := [("Ring::Flat", id), ("Ring::Round(23)", fun k => 600230 + k), ("Ring::Named(\"abcd\")", fun k => 700040 + k)]

/-- ペイロード付きenumの値から変換したインターフェース値と、ポインタから変換したポインタ、仮引数を通して呼ぶ検査 -/
def ringCases : List ExecCase :=
  let vars := ringValues.zipIdx.map fun ((e, _), i) => s!"Ring r{i} = {e};"
  let each := fun (f : Nat → List String) => (List.range ringValues.length).flatMap f
  let out := fun (k : Int) => ringValues.map fun (_, f) => toString (f k)
  [ { name := "enum_value", decls := sizedDecls ++ ringDecls, body := vars ++ each fun i => [s!"Sized v{i} = r{i};", say (hole s!"v{i}.code(3)")], expect := lines (out 3) },
    { name := "enum_pointer", decls := sizedDecls ++ ringDecls, body := vars ++ each fun i => [s!"Sized* p{i} = &r{i};", say (hole s!"p{i}->code(4)")], expect := lines (out 4) },
    { name := "enum_param", decls := sizedDecls ++ ringDecls ++ [block "long code_of(int k, Sized v)" ["if (k > 9999) { return code_of(k - 10000, v); }", "return v.code(k);"]]
      body := vars ++ each fun i => [say (hole s!"code_of(5, r{i})")], expect := lines (out 5) },
    -- 対照: enumの値から直接呼ぶ
    { name := "enum_direct", decls := sizedDecls ++ ringDecls, body := vars ++ each fun i => [say (hole s!"r{i}.code(6)")], expect := lines (out 6) } ]

/-- 実装する型の検査の全て -/
def layoutCases : List ExecCase := layouts.map layoutCase
def namedCases : List ExecCase := namedTypes.map namedCase

end CmVerify.Items.Cm.Call06
