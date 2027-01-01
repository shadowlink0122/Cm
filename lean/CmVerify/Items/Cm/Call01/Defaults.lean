import CmVerify.Gen.Defaults
import CmVerify.Items.Cm.Call01.Extras

/-!
# CM-CALL-01 の、デフォルト引数の値の検査

- `default_value_` — 値の式の形ごとの検査。式の表は、メソッドの検査（`CM-CALL-03`）と同じものを使う
- `reject_default_param_` — ほかの仮引数を書いた値。仮引数を書く場所を変える

値の型が、仮引数の型と違うものとして扱われると出力が変わるように、省かない引数も出力する。
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen

/-- 値の式の形ごとの検査 -/
def valueCase (f : Defaults.Form) : ExecCase :=
  { name := "default_value_" ++ f.name
    decls := f.uses ++ [fn s!"void take_{f.name}(int v, {f.ty} w = {f.value})" [say ("{v} " ++ f.view)]]
    body := f.setup ++ [s!"take_{f.name}(4);"]
    expect := lines [s!"4 {f.shown}"] }

def valueCases : List ExecCase := Defaults.forms.map valueCase

/-- ほかの仮引数を書いた値（名前、値の前に書く仮引数、値を持つ仮引数の型、値の式、実引数） -/
def paramForms : List (String × String × String × String × String) := [
  ("sum", "int v", "int", "v + 1", "4"), ("negative", "int v", "int", "-v", "4"), ("argument", "int v", "int", "twice(v)", "4"), ("index", "int v", "int", "pool[v]", "1"),
  ("field", "Spot p", "int", "p.x", "Spot{x: 1, y: 2}"), ("element", "int v", "int[]", "[v, 1]", "4"), ("struct_field", "int v", "Spot", "Spot{x: v, y: 1}", "4"), ("condition", "int v", "int", "v > 0 ? 1 : 2", "4"),
  -- 変換、補間、切り出し、`match` の中と、呼び出す関数
  ("cast", "int v", "long", "v as long", "4"), ("cast_method", "string s", "int", "s.len() as int", "\"abc\""), ("cast_field", "Spot p", "long", "p.x as long", "Spot{x: 1, y: 2}"),
  ("cast_argument", "long v", "int", "twice(v as int)", "4"), ("cast_element", "int v", "long[]", "[v as long]", "4"), ("text", "int v", "string", "\"item {v}\"", "4"),
  ("range_end", "int v", "int[]", "pool[0:v]", "2"), ("range_base", "int[] xs", "int[]", "xs[0:1]", "[1, 2]"),
  ("match_subject", "int v", "int", "match (v) { 4 => 30, _ => -1 }", "4"), ("match_arm", "int v", "int", "match (count) { 77 => v, _ => -1 }", "4"), ("callee", "int*(int) f", "int", "f(3)", "twice") ]

def paramCases : List ExecCase := paramForms.map fun (tag, param, ty, value, arg) =>
  program ("reject_default_param_" ++ tag) ["struct Spot { int x; int y; }", "int count = 77;", "int[] pool = [1, 2, 3, 4, 5];", fn "int twice(int x)" ["return x * 2;"], fn s!"void take({param}, {ty} w = {value})" [say "taken"]]
    [s!"take({arg});"] [] (.reject typeDiags)

end CmVerify.Items.Cm.Call01
