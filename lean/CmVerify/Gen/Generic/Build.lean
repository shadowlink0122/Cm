import CmVerify.Gen.Generic
import CmVerify.Spec.Generic.Test
import CmVerify.Spec.GenericStruct
import CmVerify.Spec.GenericStruct.Test

/-!
# ジェネリック構造体の検査の、プログラムと期待値を同時に作る部品

ジェネリック構造体を扱う検証項目（`CM-GEN-02` など）が使う。
構造体の変数への操作（宣言、リテラル、フィールドへの代入、複製）を1つずつ行い、Cmの文と、`Spec/GenericStruct.lean` の `Obj` で求めた状態を、同時に積み上げる。
変数の全てのフィールドを出力する操作で、その時点の状態を、期待する行にする。

- フィールドの値は、型引数の表（`Kind`）の番号で表す。`none` は、ゼロ値である
- フィールドを指す式は、変数の名前のほかに、ポインタの先や配列の要素の書き方も使える
-/

namespace CmVerify.Gen.Generic

open CmVerify.Gen
open CmVerify.Spec.GenericStruct (Obj Template)

/-- そのまま書いた検査 -/
def written (name : String) (decls body expect : List String) : ExecCase := { name, decls, body, expect := lines expect }

/-- 検査の並びを、`n` 件ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 型引数の書き方（`nicks` があれば、`typedef` の別名で書く。2つ目からは、1つ前の別名の別名である） -/
structure Arg where
  kind : Kind
  nicks : List String := []
  deriving Inhabited

namespace Arg

/-- 型引数として書く文字列 -/
def text (g : Arg) : String := g.nicks.getLast?.getD g.kind.ty

/-- 検査の名前に使う語 -/
def tag (g : Arg) : String := if g.nicks.isEmpty then g.kind.tag else s!"{g.kind.tag}_alias{g.nicks.length}"

/-- 型の宣言と、番号から値を作る関数と、別名の宣言（関数と変数の型は、元の型で書く） -/
def decls (g : Arg) : List String :=
  g.kind.decls ++ (g.nicks.zip (g.kind.ty :: g.nicks)).map fun (n, t) => s!"typedef {n} = {t};"

end Arg

/-- 型引数をそのまま書く -/
def plain (k : Kind) : Arg := { kind := k }

/-- 特殊化の型の書き方（`>` の直後に `>` が続かないように、空白を入れる） -/
def applied (name : String) (args : List Arg) : String :=
  let inner := (", ".intercalate (args.map (·.text))).replace ">>" "> >"
  name ++ "<" ++ inner ++ (if inner.endsWith ">" then " >" else ">")

/-! ## 型引数の種類 -/

/-- 1つの値だけの型（数値、`bool`、`char`、`string`、ポインタ、値だけのenum） -/
def isScalar (k : Kind) : Bool := (scalars ++ [ref, recordRef, tone]).any (·.tag == k.tag)

def isSlice (k : Kind) : Bool := slices.any (·.tag == k.tag)
def isArray (k : Kind) : Bool := arrays.any (·.tag == k.tag)

/-- スライスか固定長配列を含む型（ポインタや要素を通して使うときは、ローカル変数へ写してから読む） -/
def holdsRow (k : Kind) : Bool := isSlice k || isArray k || ["slc", arrayRecord.tag].contains k.tag

/-- LLVMの型にポインタが現れる型かどうか（`long` の値を返す関数と、ポインタを返す同じ形の関数は、同じプログラムに置かない） -/
partial def holdsAddress : Spec.Layout.Ty → Bool
  | .text | .pointer | .slice | .function => true
  | .struct ts => ts.any holdsAddress
  | .array t _ => holdsAddress t
  | _ => false

/-- 実引数に書く式（スライスは、配列リテラルでなく、スライスを返す関数の呼び出しにする） -/
def argument (k : Kind) (n : Nat) : String := if isSlice k then k.run n else k.lit n

/-- 検査に使う型引数（関数ポインタは、別の項目で扱う） -/
def kinds : List Kind := allKinds.filter (·.tag != func.tag)

/-- 特殊化した構造体（Cmでの型の名前と、宣言の順のフィールド） -/
structure Special where
  ty : String
  fields : List (String × Kind)
  deriving Inhabited

/-- 大きさ（`Spec/Layout.lean` の規則で求める） -/
def Special.size (s : Special) : Nat := (Spec.Layout.sizeOf (.struct (s.fields.map (·.2.layout)))).getD 0

/-- ひな形の、Cmでの宣言 -/
def source (t : Template) : String := s!"struct {t.name}<{", ".intercalate t.params}> \{ " ++ " ".intercalate (t.fields.map fun (f, ty) => s!"{ty.text} {f};") ++ " }"

/-- 型引数を当てはめた特殊化（フィールドの型は、`Spec/GenericStruct.lean` の規則1で求める。型パラメータのほかは、数値の型と `string` だけを使う） -/
def special (t : Template) (args : List Arg) : Special :=
  let known := args.map (·.kind) ++ scalars
  { ty := applied t.name args, fields := (t.fieldsWith (args.map (·.kind.spec))).map fun (f, ty) => (f, (known.find? (·.spec == ty)).getD default) }

/-- フィールドの値（`none` は、ゼロ値） -/
abbrev Val := Option Nat

def viewOf (k : Kind) (v : Val) (p : String) : String := if v.isSome then k.view p else k.zero.1 p
def shownOf (k : Kind) : Val → String
  | none => k.zero.2
  | some n => k.shown n

/-- 途中の状態（書いた文、期待する行、変数の値） -/
structure World where
  src : List String := []
  out : List String := []
  objs : List (String × Obj Val) := []

abbrev Build := StateM World

namespace Build

def emit (ls : List String) : Build Unit := modify fun w => { w with src := w.src ++ ls }
def expect (l : String) : Build Unit := modify fun w => { w with out := w.out ++ [l] }
def object (x : String) : Build (Obj Val) := return ((← MonadState.get).objs.find? (·.1 == x)).map (·.2) |>.getD []
def store (x : String) (o : Obj Val) : Build Unit := modify fun w => { w with objs := (x, o) :: w.objs.filter (·.1 != x) }

/-- 全てのフィールドがゼロ値の構造体 -/
def blank (s : Special) : Obj Val := s.fields.map fun (f, _) => (f, none)

/-- 初期化子なしの宣言 -/
def declare (s : Special) (x : String) : Build Unit := do
  emit [s!"{s.ty} {x};"]
  store x (blank s)

/-- リテラルの、`{` から後ろ（フィールドの値は番号で表す） -/
def braces (s : Special) (ns : List Nat) : String :=
  "{" ++ ", ".intercalate ((s.fields.zip ns).map fun ((f, k), n) => s!"{f}: {k.lit n}") ++ "}"

/-- リテラルでの宣言（`head` は、`{` の前に書く型の名前） -/
def literal (s : Special) (x head : String) (ns : List Nat) : Build Unit := do
  emit [s!"{s.ty} {x} = {head}{braces s ns};"]
  store x ((s.fields.zip ns).map fun ((f, _), n) => (f, some n))

/-- フィールドへの代入（`place` は、変数 `x` を指す式。`late` は、実行時に決まる値を書く） -/
def put (s : Special) (x place f : String) (n : Nat) (late : Bool := false) : Build Unit := do
  let k := ((s.fields.find? (·.1 == f)).map (·.2)).getD default
  emit [s!"{place}{f} = {if late then k.run n else k.lit n};"]
  store x ((← object x).set f (some n))

/-- 変数 `y` の値での宣言（構造体の複製） -/
def copy (s : Special) (x y : String) : Build Unit := do
  emit [s!"{s.ty} {x} = {y};"]
  store x (← object y)

/-- 構造体の代入（`place` は、変数 `x` を指す式） -/
def move (x place y : String) : Build Unit := do
  emit [s!"{place} = {y};"]
  store x (← object y)

def assign (x y : String) : Build Unit := move x x y

/-- 全てのフィールドを1行に出力する（`place` は、変数 `x` を指す式） -/
def display (s : Special) (x place : String) : Build Unit := do
  let o ← object x
  let cells := s.fields.map fun (f, k) => (k, (o.get f).getD none, place ++ f)
  emit [say (" ".intercalate (cells.map fun (k, v, p) => viewOf k v p))]
  expect (" ".intercalate (cells.map fun (k, v, _) => shownOf k v))

/-- ポインタの先か要素の、変数 `x` を指す式 `place` の全てのフィールドを出力する（スライスか配列を含むときは、変数 `t` へ写してから読む） -/
def displayAt (s : Special) (x place t : String) : Build Unit := do
  if s.fields.any (holdsRow ·.2) then
    emit [s!"{s.ty} {t} = {place};"]
    display s x (t ++ ".")
  else display s x (place ++ ".")

/-- 1つの式を出力する -/
def value (k : Kind) (v : Val) (e : String) : Build Unit := do
  emit [say (viewOf k v e)]
  expect (shownOf k v)

/-- 検査にする -/
def check (name : String) (decls : List String) (b : Build Unit) : ExecCase :=
  let w := (b.run {}).2
  written name (dedup decls) w.src w.out

end Build

end CmVerify.Gen.Generic
