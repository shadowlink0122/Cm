import CmVerify.Items.Cm.Gen03.Enums

/-!
# CM-GEN-03 の、フィールドの型に現れる特殊化の検査

型パラメータを使った型（`Cell<U>`、`Both<U, int>`、`U[2]`、`U[]`）をフィールドに持つジェネリック構造体と、特殊化をフィールドに持つ、ジェネリックでない構造体を確かめる。

ジェネリック構造体の検査は、書き込みと読み出しのどちらかを、必ずメソッドの中で行い、もう一方の書き方だけを変える。

- `inside_`: メソッドの中で書き、メソッドの中で読む。複製、受け渡しの後も確かめる
- `write_out_`: 外からフィールドの先へ代入する
- `read_out_`: 外からフィールドの先を読む
- `part_out_`: 外から、フィールドの構造体を変数へ写して読む
- `built_`: 入れ子のリテラルで作る
- `holder_`: ジェネリックでない構造体のフィールドの先へ外から代入し、変数へ写して読む
- `spot_`: ジェネリックでない構造体のフィールドの先を、外から直接読む
- `only_`: 特殊化を、ジェネリックでない構造体のフィールドの型としてだけ使う
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path)
open CmVerify.Spec.GenericStruct (Template)
open Build

/-! ## 型パラメータを使った型を、フィールドにする構造体 -/

/-- 型引数にする葉の型 -/
def leafKinds : List Kind := [
  tiny, short, int, long, double, bool, char, text, tone, ref, record "li" [long, int], record "l3" [long, ulong, long], array "arr_int3" int 3, slice "ints" int, shape, option int, result int text ]

def derived (name : String) (k : Kind) : Nested := { tag := s!"{name.toLower}_{k.tag}", ty := .app name k.spec, known := k :: scalars }

def derivedNests : List Nested := derivedForms.flatMap fun f => leafKinds.map (derived f.name)

/-- 型パラメータのままの葉（道と、Cmでの型の名前） -/
private def openLeaves (name : String) : List (Path × String) := (Spec.GenericNest.leaves templates 8 (.app name (.param "U"))).map fun (p, l) => (p, l.text)

/-- 全ての葉を書くメソッドと、葉を1つずつ読むメソッド -/
def insideImpl (name : String) : String :=
  let ls := (openLeaves name).zipIdx
  fn s!"impl<U> {name}<U>" (
    ["void fill(" ++ ", ".intercalate (ls.map fun ((_, l), i) => s!"{l} a{i}") ++ ") { " ++ " ".intercalate (ls.map fun ((p, _), i) => s!"{at' "self" p} = a{i};") ++ " }"]
      ++ ls.map fun ((p, l), i) => s!"{l} at{i}() \{ return {at' "self" p}; }")

private def nameOf (t : Nested) : String := match t.ty with | .app n _ => n | _ => ""

private def withInside (t : Nested) : List String := t.decls ++ [insideImpl (nameOf t)]

/-- メソッドで、全ての葉を書く（実引数は、変数に入れてから渡す） -/
private def fillInside (t : Nested) (x : String) (n : Nat) (late : Bool := false) : Build Unit := do
  emit (t.leaves.zipIdx.map fun ((_, k), i) => s!"{k.ty} g{n + i} = {valueText k (n + i) late};")
  emit [s!"{x}.fill(" ++ ", ".intercalate (t.leaves.zipIdx.map fun (_, i) => s!"g{n + i}") ++ ");"]
  store x (filled t n)

/-- メソッドで、葉を1つずつ読む -/
private def showInside (t : Nested) (x : String) (mark : String := "") : Build Unit := do
  for ((p, k), i) in t.leaves.zipIdx do
    emit [s!"{k.ty} r{mark}{i} = {x}.at{i}();", say (k.view s!"r{mark}{i}")]
    expect (shownOf k (((← look x).leaf p).getD none))

def insideCase (t : Nested) : ExecCase :=
  let ty := t.text
  check ("inside_" ++ t.tag) (withInside t ++ [fn s!"{ty} give_{t.tag}({ty} v)" [s!"{ty} r = v;", "return r;"]]) do
    declare t "x"
    fillInside t "x" 5
    bind t "y" "x" (← look "x")
    fillInside t "x" 22 true
    showInside t "y" "a"
    bind t "w" s!"give_{t.tag}(x)" (← look "x")
    showInside t "w" "b"

def writeOutCase (t : Nested) : ExecCase := check ("write_out_" ++ t.tag) (withInside t) do
  declare t "x"
  fill t "x" "x" 5 true
  showInside t "x"

def readOutCase (t : Nested) : ExecCase := check ("read_out_" ++ t.tag) (withInside t) do
  declare t "x"
  fillInside t "x" 5
  display t "x" "x"

def partOutCase (t : Nested) : ExecCase := check ("part_out_" ++ t.tag) (withInside t) do
  declare t "x"
  fillInside t "x" 5
  for (p, i) in t.inners.zipIdx do
    load t s!"i{i}" "x" "x" p
    display ((t.at? p).getD default) s!"i{i}" s!"i{i}"

def builtCase (t : Nested) : ExecCase := check ("built_" ++ t.tag) (withInside t) do
  make t "x" 5
  showInside t "x"

/-! ## 特殊化をフィールドに持つ、ジェネリックでない構造体 -/

/-- 特殊化 `t` をフィールドに持つ構造体 -/
def holder (t : Nested) : Nested :=
  let name := "Hold_" ++ t.tag
  { t with ty := .named name, plain := [⟨name, [], [("n", tiny.spec), ("s", t.ty), ("z", long.spec)]⟩] }

/-- 外からフィールドの先へ代入し、変数へ写してから読む -/
def holderCase (t : Nested) : ExecCase := check ("holder_" ++ t.tag) (holder t).decls do
  make t "x" 5
  declare (holder t) "h"
  put (holder t) "h" "h" ["n"] 7
  put (holder t) "h" "h" ["z"] 9
  let show' : String → Build Unit := fun y => do
    load (holder t) y "h" "h" ["s"]
    display t y y
    emit [say (tiny.view "h.n" ++ " " ++ long.view "h.z")]
    expect (tiny.shown 7 ++ " " ++ long.shown 9)
  save "h" "h" ["s"] "x"
  show' "y"
  for ((p, _), i) in t.leaves.zipIdx do put (holder t) "h" "h" ("s" :: p) (20 + i) true
  show' "w"
  display t "x" "x"

/-- 外からフィールドの先を直接読む（8バイトより小さいフィールドは、今の `cm` の `-O3` では未定義の値になるので、読まない） -/
def spotCases : List ExecCase :=
  let cc := holder { tag := "spot_cells", ty := .app "Cell" (.app "Cell" long.spec), known := scalars }
  let both := holder { tag := "spot_both", ty := .app2 "Both" tiny.spec long.spec, known := scalars }
  [check "spot_cells" cc.decls do
      declare { cc with ty := .app "Cell" (.app "Cell" long.spec) } "x"
      declare cc "h"
      save "h" "h" ["s"] "x"
      fill cc "h" "h" 5
      emit [say "{h.s.n} {h.s.v.n} {h.s.v.v}"]
      expect s!"{long.shown 6} {long.shown 7} {long.shown 8}",
    check "spot_both" both.decls do
      declare { both with ty := .app2 "Both" tiny.spec long.spec } "x"
      declare both "h"
      save "h" "h" ["s"] "x"
      fill both "h" "h" 5
      emit [say "{h.s.a} {h.s.b}"]
      expect s!"{tiny.shown 6} {long.shown 7}"]

/-- 特殊化を、フィールドの型としてだけ使う -/
def onlyCase (t : Nested) : ExecCase := check ("only_" ++ t.tag) (holder t).decls do
  declare (holder t) "h"
  fill (holder t) "h" "h" 5 true
  display (holder t) "h" "h"

end CmVerify.Items.Cm.Gen03
