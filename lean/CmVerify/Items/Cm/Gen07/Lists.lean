import CmVerify.Items.Cm.Gen07.Base

/-!
# CM-GEN-07 の、配列とスライスのマクロの検査

`list_<形>_<型>_<書き方>` で、固定長配列（`macro long[5] L_… = [...];`）とスライス（`macro long[] L_… = [...];`）のマクロの、全ての要素を読む。
要素の初期化子は、宣言の要素の型の値になる（`const` の宣言と同じ）。

- `array`、`slice`: 補間に要素を直接書く
- `copied`: スライスのマクロを、変数へ入れてから読む

`array` と `slice` は、型の最小値から順に並べ、`copied` は、小さい値から始める。
並びの型を最初の要素のリテラルから決めると、どちらかの順序で値が変わる。
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 並びの形 -/
structure Shape where
  name : String
  /-- 要素の数から、型の後ろに付ける大きさを作る -/
  size : Nat → String
  /-- 値を並べる順序 -/
  order : List Expr → List Expr := id
  /-- 型の名前とマクロの名前から、読む前に書く文と、読む並びの名前を作る -/
  read : String → String → List String × String := fun _ m => ([], m)
  deriving Inhabited

def shapes : List Shape := [
  { name := "array", size := fun n => s!"[{n}]" },
  { name := "slice", size := fun _ => "[]" },
  { name := "copied", size := fun _ => "[]", order := fun vs => vs.drop 1 ++ vs.take 1, read := fun t m => ([s!"{t}[] xs = {m};"], "xs") } ]

/-- 1つの形と型の、並びのマクロの検査 -/
def listCase (s : Shape) (t : Ty) (f : Form) : ExecCase :=
  let vs := s.order (valuesOf t)
  let name := s!"L_{s.name}_{t.name}" ++ (if f == .made then "_m" else "")
  let (body, xs) := s.read t.name name
  { name := s!"list_{s.name}_{t.name}_{f.tag}"
    decls := s!"macro {t.name}{s.size vs.length} {name} = [{", ".intercalate (vs.map (initText f))}];" :: helpers t
    body := body ++ [s!"println(\"\{{xs}.len()}\");"] ++ vs.zipIdx.map fun (_, i) => printOf t s!"{xs}[{i}]"
    expect := .exact (toString vs.length) "要素の数" :: vs.map fun e => lineFor t e }

def listCases : List ExecCase := shapes.flatMap fun s => Form.all.flatMap fun f => types.map (listCase s · f)

#guard (listCase (shapes.getD 0 default) (.int .tiny) .bare).decls == ["macro tiny[5] L_array_tiny = [-128, -1, 0, 7, 127];"]
#guard (listCase (shapes.getD 2 default) (.int .short) .bare).decls == ["macro short[] L_copied_short = [-1, 0, 7, 32767, -32768];"]
#guard (listCase (shapes.getD 2 default) (.int .long) .made).body.take 2 == ["long[] xs = L_copied_long_m;", "println(\"{xs.len()}\");"]
#guard (listCase (shapes.getD 1 default) .bool .made).expect.map (·.text) == ["2", "true", "false"]

end CmVerify.Items.Cm.Gen07
