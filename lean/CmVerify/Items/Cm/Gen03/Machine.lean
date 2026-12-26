import CmVerify.Gen.Generic.Build
import CmVerify.Spec.GenericNest
import CmVerify.Spec.GenericNest.Test
import CmVerify.Gen.Generic.Keep

/-!
# CM-GEN-03 の、検査のプログラムと期待値を同時に作る仕組み

入れ子にしたジェネリックな型の変数への操作を1つずつ行い、Cmの文と、`Spec/GenericNest.lean` の `Nest` で求めた値を、同時に積み上げる。
変数の全ての葉を出力する操作で、その時点の値を、期待する行にする。

- 構造体のひな形（`templates`）から、Cmの宣言と、意味論の葉の並びの両方を作る
- 葉の値は、型引数の表（`Kind`）の番号で表す。`none` は、ゼロ値である
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path fieldsOf)
open CmVerify.Spec.GenericStruct (Template)

/-! ## 構造体のひな形 -/

private def u : Ty := .param "U"

/-- 型パラメータをそのままフィールドにするもの（前後に、決まった型のフィールドを置く） -/
def cellForm : Template := ⟨"Cell", ["U"], [("n", long.spec), ("v", u), ("z", int.spec)]⟩
def bothForm : Template := ⟨"Both", ["A", "B"], [("a", .param "A"), ("b", .param "B")]⟩

/-- 型パラメータを使った型を、フィールドにするもの -/
def derivedForms : List Template := [
  ⟨"Seg", ["U"], [("n", tiny.spec), ("c", .app "Cell" u), ("z", long.spec)]⟩,
  ⟨"Knot", ["U"], [("l", .app2 "Both" u int.spec), ("r", .app2 "Both" long.spec u)]⟩,
  ⟨"Deep", ["U"], [("s", .app "Seg" u), ("z", short.spec)]⟩,
  ⟨"Rows", ["U"], [("n", int.spec), ("row", .array u 2), ("z", long.spec)]⟩,
  ⟨"Bag", ["U"], [("n", int.spec), ("items", .slice u), ("z", long.spec)]⟩ ]

def templates : List Template := [cellForm, bothForm] ++ derivedForms

/-- 名前からひな形を探す -/
def template (name : String) : Template := (templates.find? (·.name == name)).getD default

/-- `Cell` のメソッド -/
def cellImpl : String := fn "impl<U> Cell<U>" [
  "U get() { return self.v; }",
  "void set(U v) { self.v = v; }",
  "U swap(U v) { U old = self.v; self.v = v; return old; }",
  "static Cell<U> of(long n, U v) { Cell<U> c; c.n = n; c.v = v; c.z = 31; return c; }" ]

/-- `Both` のメソッド -/
def bothImpl : String := fn "impl<A, B> Both<A, B>" [
  "A left() { return self.a; }", "B right() { return self.b; }", "void put(A a, B b) { self.a = a; self.b = b; }",
  "static Both<A, B> of(A a, B b) { Both<A, B> p; p.a = a; p.b = b; return p; }" ]

/-- 型に現れるひな形の宣言（使う順。`Seg` が使う `Cell` のような、フィールドの型の宣言も含む） -/
def declsOf : Nat → Ty → List String
  | 0, _ => []
  | d + 1, t =>
    let own := fun (n : String) => match templates.find? (·.name == n) with
      | none => []
      | some f => f.fields.flatMap (fun (_, u) => declsOf d u) ++ [source f] ++ (if n == "Cell" then [cellImpl] else if n == "Both" then [bothImpl] else [])
    match t with
    | .app n a => declsOf d a ++ own n
    | .app2 n a b => declsOf d a ++ declsOf d b ++ own n
    | .array e _ | .slice e | .pointer e => declsOf d e
    | _ => []

/-- 型の名前（`>` の間に空白を入れる。直後に `[]`、`[2]`、`*`、`,` を続けるときに使う） -/
def spacedText (t : Ty) : String := (t.text.replace ">>" "> >").replace ">>" "> >"

/-- Cmのソースでの型の名前（`>>` の直後に `,` が続く型だけ、空白を入れる） -/
def sourceText (t : Ty) : String := if (t.text.splitOn ">>,").length > 1 then spacedText t else t.text

/-- ジェネリックでない構造体の宣言 -/
def plainSource (f : Template) : String := s!"struct {f.name} \{ " ++ " ".intercalate (f.fields.map fun (n, l) => s!"{sourceText l} {n};") ++ " }"

/-! ## 入れ子の型 -/

/-- 入れ子の型（`known` は、葉になる型の表。`plain` は、この型だけが使う、ジェネリックでない構造体） -/
structure Nested where
  tag : String
  ty : Ty
  known : List Kind
  plain : List Template := []
  deriving Inhabited

namespace Nested

/-- 葉の型の表を引く（配列とスライスは、要素の型から作る） -/
def kind (t : Nested) (l : Ty) : Kind :=
  match t.known.find? (·.spec == l), l with
  | some k, _ => k
  | none, .array e n => (t.known.find? (·.spec == e)).elim default fun k => array s!"{k.tag}{n}" k n
  | none, .slice e => (t.known.find? (·.spec == e)).elim default fun k => slice s!"{k.tag}s" k
  | none, _ => default

/-- 葉の、道と型 -/
def leaves (t : Nested) : List (Path × Kind) := (Spec.GenericNest.leaves (templates ++ t.plain) 8 t.ty).map fun (p, l) => (p, t.kind l)

/-- 道 `p` の先の型 -/
def at? (t : Nested) : Path → Option Nested
  | [] => some t
  | f :: p => do
    let fs ← fieldsOf (templates ++ t.plain) t.ty
    let (_, l) ← fs.find? (·.1 == f)
    at? { t with ty := l } p
  termination_by p => p.length

def spaced (t : Nested) : String := spacedText t.ty
def text (t : Nested) : String := sourceText t.ty

/-- 宣言（葉の型と、ひな形） -/
def decls (t : Nested) : List String :=
  t.leaves.flatMap (fun (_, k) => k.uses ++ [keepDecl k]) ++ declsOf 8 t.ty
    ++ t.plain.flatMap fun f => f.fields.flatMap (fun (_, l) => declsOf 8 l) ++ [plainSource f]

/-- 途中の構造体の道（根を除く） -/
def inners (t : Nested) : List Path :=
  dedup (t.leaves.flatMap fun (p, _) => (List.range (p.length - 1)).map fun i => p.take (i + 1))

end Nested

/-! ## 式とリテラル -/

/-- 値 `x` の中の、道 `p` の先を指す式 -/
def at' (x : String) (p : Path) : String := ".".intercalate (x :: p)

/-- リテラルの書き方 -/
inductive Style where
  /-- `Cell{v: …}` -/
  | bare
  /-- `Cell<Cell<int>>{v: …}` -/
  | given
  /-- `{v: …}` -/
  | anon
  deriving DecidableEq

/-- 型 `t` のリテラル（`leaf` は、葉の道に書く式） -/
def literal (forms : List Template) (style : Style) (leaf : Path → String) : Nat → Ty → String
  | 0, _ => leaf []
  | d + 1, t =>
    match fieldsOf forms t with
    | none => leaf []
    | some fs =>
      let name := match t with | .named n | .app n _ | .app2 n _ _ => n | _ => ""
      let head := match style with | .bare => name | .given => ({ tag := "", ty := t, known := [] } : Nested).text | .anon => ""
      head ++ "{" ++ ", ".intercalate (fs.map fun (f, l) => s!"{f}: " ++ literal forms style (fun p => leaf (f :: p)) d l) ++ "}"

/-! ## 操作 -/

/-- 途中の状態（書いた文、期待する行、変数の値） -/
structure World where
  src : List String := []
  out : List String := []
  vars : List (String × Nest Val) := []

abbrev Build := StateM World

namespace Build

def emit (ls : List String) : Build Unit := modify fun w => { w with src := w.src ++ ls }
def expect (l : String) : Build Unit := modify fun w => { w with out := w.out ++ [l] }
def look (x : String) : Build (Nest Val) := return (((← MonadState.get).vars.find? (·.1 == x)).map (·.2)).getD []
def store (x : String) (v : Nest Val) : Build Unit := modify fun w => { w with vars := (x, v) :: w.vars.filter (·.1 != x) }

/-- 全ての葉がゼロ値の値 -/
def blank (t : Nested) : Nest Val := t.leaves.map fun (p, _) => (p, none)

/-- 番号 `n` から始まる値 -/
def filled (t : Nested) (n : Nat) : Nest Val := t.leaves.zipIdx.map fun ((p, _), i) => (p, some (n + i))

/-- 葉の式の表 -/
def leafText (t : Nested) (n : Nat) (late : Bool) (p : Path) : String :=
  ((t.leaves.zipIdx.find? (·.1.1 == p)).map fun ((_, k), i) => valueText k (n + i) late).getD "0"

/-- 初期化子なしの宣言 -/
def declare (t : Nested) (x : String) : Build Unit := do
  emit [s!"{t.text} {x};"]
  store x (blank t)

/-- リテラルでの宣言 -/
def make (t : Nested) (x : String) (n : Nat) (style : Style := .bare) (late : Bool := false) : Build Unit := do
  emit [s!"{t.text} {x} = {literal (templates ++ t.plain) style (leafText t n late) 8 t.ty};"]
  store x (filled t n)

/-- 葉への代入（`place` は、変数 `x` を指す式） -/
def put (t : Nested) (x place : String) (p : Path) (n : Nat) (late : Bool := false) : Build Unit := do
  let k := ((t.leaves.find? (·.1 == p)).map (·.2)).getD default
  emit [s!"{at' place p} = {valueText k n late};"]
  store x ((← look x).write p [([], some n)])

/-- 全ての葉への代入 -/
def fill (t : Nested) (x place : String) (n : Nat) (late : Bool := false) : Build Unit := do
  for ((p, _), i) in t.leaves.zipIdx do put t x place p (n + i) late

/-- 値の中の値での、変数の宣言（`place` は、変数 `x` を指す式） -/
def load (t : Nested) (y x place : String) (p : Path) : Build Unit := do
  emit [s!"{((t.at? p).getD default).text} {y} = {at' place p};"]
  store y ((← look x).inner p)

/-- 値の中への、変数 `y` の値の代入 -/
def save (x place : String) (p : Path) (y : String) : Build Unit := do
  emit [s!"{at' place p} = {y};"]
  store x ((← look x).write p (← look y))

/-- 関数などで作った値での、変数の宣言 -/
def bind (t : Nested) (x e : String) (v : Nest Val) : Build Unit := do
  emit [s!"{t.text} {x} = {e};"]
  store x v

/-- 全ての葉を、1行に出力する -/
def display (t : Nested) (x place : String) : Build Unit := do
  let v ← look x
  let cells := t.leaves.map fun (p, k) => (k, (v.leaf p).getD none, at' place p)
  emit [say (" ".intercalate (cells.map fun (k, n, e) => viewOf k n e))]
  expect (" ".intercalate (cells.map fun (k, n, _) => shownOf k n))

/-- 検査にする -/
def check (name : String) (decls : List String) (b : Build Unit) : ExecCase :=
  let w := (b.run {}).2
  written name (dedup decls) w.src w.out

end Build

end CmVerify.Items.Cm.Gen03
