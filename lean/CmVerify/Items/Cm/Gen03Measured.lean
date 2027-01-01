import CmVerify.Gen.Batches
import CmVerify.Spec.Layout

/-!
# CM-GEN-03 への追加: ジェネリック関数の中の `sizeof` は、型引数を含むどの型でも、特殊化した型の大きさを返す

ジェネリック関数とジェネリック構造体のメソッドの中では、`sizeof(Node<Duo<T, int>>)` のように、型引数を含む型の大きさを求められる。
値は、領域の確保と、要素の位置の計算に使うので、小さすぎると、隣の値を書き換える。

- 検査の名前は `measured_<型の形>_<型引数>_<書く場所>` である
- 期待値は、`Spec/Layout.lean` の配置の規則で求める
- 書く場所の `outside` は、ジェネリックでない関数の中に、型引数を置き換えた型を書く形で、対照に使う
-/

namespace CmVerify.Items.Cm.Gen03Measured

open CmVerify.Gen
open CmVerify.Spec

/-- 型引数にする型 -/
structure Arg where
  tag : String
  type : String
  value : String
  layout : Layout.Ty

def args : List Arg := [
  { tag := "tiny", type := "tiny", value := "1 as tiny", layout := .prim .tiny },
  { tag := "short", type := "short", value := "1 as short", layout := .prim .short },
  { tag := "int", type := "int", value := "1", layout := .prim .int },
  { tag := "long", type := "long", value := "1 as long", layout := .prim .long },
  { tag := "double", type := "double", value := "1.5", layout := .prim .double },
  { tag := "string", type := "string", value := "\"ab\"", layout := .text },
  { tag := "small", type := "Small", value := "Small{x: 1, y: 2, z: 3}", layout := .struct [.prim .tiny, .prim .tiny, .prim .tiny] },
  { tag := "big", type := "Big", value := "Big{x: 1, y: 2, z: 3}", layout := .struct [.prim .long, .prim .long, .prim .long] } ]

def nodeOf (t : Layout.Ty) : Layout.Ty := .struct [t, .prim .int]
def duoOf (a b : Layout.Ty) : Layout.Ty := .struct [a, b]
def midOf (t : Layout.Ty) : Layout.Ty := .struct [.prim .tiny, t, .prim .tiny]

/-- 大きさを求める型（`%` は型引数） -/
structure Form where
  tag : String
  type : String
  layout : Layout.Ty → Layout.Ty

def forms : List Form := [
  { tag := "node", type := "Node<%>", layout := nodeOf },
  { tag := "duo_first", type := "Duo<%, tiny>", layout := fun t => duoOf t (.prim .tiny) },
  { tag := "duo_last", type := "Duo<int, %>", layout := duoOf (.prim .int) },
  { tag := "duo_both", type := "Duo<%, %>", layout := fun t => duoOf t t },
  { tag := "mid", type := "Mid<%>", layout := midOf },
  { tag := "node_duo", type := "Node<Duo<%, int>>", layout := fun t => nodeOf (duoOf t (.prim .int)) },
  { tag := "node_node", type := "Node<Node<%>>", layout := fun t => nodeOf (nodeOf t) },
  { tag := "mid_node", type := "Mid<Node<%>>", layout := fun t => midOf (nodeOf t) },
  { tag := "duo_node_first", type := "Duo<Node<%>, %>", layout := fun t => duoOf (nodeOf t) t },
  { tag := "duo_node_last", type := "Duo<tiny, Node<%>>", layout := fun t => duoOf (.prim .tiny) (nodeOf t) },
  { tag := "duo_duo", type := "Duo<%, Duo<%, %>>", layout := fun t => duoOf t (duoOf t t) },
  { tag := "deep", type := "Node<Node<Node<%>>>", layout := fun t => nodeOf (nodeOf (nodeOf t)) },
  { tag := "node_pointer", type := "Node<%*>", layout := fun _ => nodeOf .pointer },
  { tag := "duo_pointer", type := "Duo<%*, %>", layout := duoOf .pointer },
  { tag := "node_row", type := "Node<%[3]>", layout := fun t => nodeOf (.array t 3) },
  { tag := "rows", type := "Node<%>[2]", layout := fun t => .array (nodeOf t) 2 },
  { tag := "pointer", type := "Node<%>*", layout := fun _ => .pointer },
  { tag := "fixed", type := "Node<Duo<int, long>>", layout := fun _ => nodeOf (duoOf (.prim .int) (.prim .long)) } ]

/-- 型を書く場所（`@F` は型引数を `T` で書いた型、`@C` は実際の型を書いた型、`@A` は型引数の型、`@V` はその値） -/
structure Place where
  tag : String
  decls : List String := []
  body : List String := []
  expr : String

def places : List Place := [
  { tag := "function", decls := ["<T> uint size_@TAG(T x) { return sizeof(@F); }"], expr := "size_@TAG(@V)" },
  { tag := "dunder", decls := ["<T> ulong size_@TAG(T x) { return __sizeof__(@F); }"], expr := "size_@TAG(@V)" },
  { tag := "constant", decls := ["<T> uint size_@TAG(T x) { const uint SIZE = sizeof(@F); return SIZE; }"], expr := "size_@TAG(@V)" },
  { tag := "variable", decls := ["<T> uint size_@TAG(T x) { @F v; return sizeof(v); }"], expr := "size_@TAG(@V)" },
  { tag := "method", decls := ["struct Tool_@TAGx<T> { T v; }", "impl<T> Tool_@TAGx<T> { uint size() { return sizeof(@F); } }"]
    body := ["Tool_@TAGx<@A> tool = Tool_@TAGx<@A>{v: @V};"], expr := "tool.size()" },
  { tag := "outside", expr := "sizeof(@C)" } ]

def shared : List String := [
  "struct Small { tiny x; tiny y; tiny z; }", "struct Big { long x; long y; long z; }",
  "struct Node<T> { T value; int next; }", "struct Duo<A, B> { A first; B second; }", "struct Mid<T> { tiny head; T value; tiny tail; }" ]

def measuredCase (f : Form) (a : Arg) (p : Place) : ExecCase :=
  let s := s!"measured_{f.tag}_{a.tag}_{p.tag}"
  let fill (t : String) : String := [("@F", f.type.replace "%" "T"), ("@C", f.type.replace "%" a.type), ("@A", a.type), ("@V", a.value), ("@TAG", s)].foldl (fun t (k, v) => t.replace k v) t
  { name := s
    decls := shared ++ p.decls.map fill
    body := p.body.map fill ++ ["uint size = " ++ fill p.expr ++ (if p.tag == "dunder" then " as uint;" else ";"), "println(\"{size}\");"]
    expect := [.exact (toString ((Layout.sizeOf (f.layout a.layout)).getD 0)) s!"`{fill "@C"}` の大きさ"] }

def cases : List ExecCase := forms.flatMap fun f => args.flatMap fun a => places.map (measuredCase f a)

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "measured" 144 cases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-GEN-03", minCases := 864, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases
-- 大きさを規定しない型（`getD` の `0`）が、期待値に混ざっていない
#guard forms.all fun f => args.all fun a => (Layout.sizeOf (f.layout a.layout)).isSome
-- 型引数によって大きさが変わる形では、2種類より多くの期待値がある（`duo_pointer` は、8バイトまでの型引数が同じ大きさになるので、2種類である）
#guard forms.all fun f => ["node_pointer", "pointer", "fixed"].contains f.tag || (args.map fun a => Layout.sizeOf (f.layout a.layout)).eraseDups.length ≥ (if f.tag == "duo_pointer" then 2 else 3)

end CmVerify.Items.Cm.Gen03Measured
