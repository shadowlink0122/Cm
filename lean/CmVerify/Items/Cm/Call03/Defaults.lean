import CmVerify.Gen.Defaults
import CmVerify.Items.Cm.Call03.Extras

/-!
# CM-CALL-03 の、メソッドのデフォルト引数の値の検査

- `default_value_` — 値の式の形ごとの検査。式の表は、関数の検査（`CM-CALL-01`）と同じものを使う
- `default_owner_` — 構造体でない型と、インターフェースと、ジェネリック構造体への実装の、デフォルト引数の値
- `reject_default_param_` — ほかの仮引数を、変換や補間の中に書いた値

値の型が、仮引数の型と違うものとして扱われると出力が変わるように、レシーバのフィールドと、省かない引数も出力する。
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen

/-- 値の式の形ごとの検査 -/
def valueCase (f : Defaults.Form) : ExecCase :=
  let tool := "Tool_" ++ f.name
  { name := "default_value_" ++ f.name
    decls := f.uses ++ [s!"struct {tool} \{ int k; }", block s!"impl {tool}" [s!"void take(int v, {f.ty} w = {f.value}) \{ println(\"\{self.k} \{v} {f.view}\"); }"]]
    body := f.setup ++ [s!"{tool} t = {tool}\{k: 6};", "t.take(4);"]
    expect := lines [s!"6 4 {f.shown}"] }

/-- 今の `cm` で値が変わるか、コンパイルできない形（ほかの検査を巻き込まないように、1つずつ別のプログラムにする） -/
def brokenForms : List String :=
  (["call", "element", "choice"].flatMap fun way => ["long", "ulong", "isize", "usize", "float", "double", "ufloat", "udouble", "string"].map fun t => s!"{way}_{t}") ++
  ["constant_product", "literal_sum", "global_product", "call_sum", "text_interpolation_call", "text_length", "text_upper", "struct_call", "struct_anonymous", "struct_method",
    "array_call", "array_long", "array_string", "array_struct", "slice_long"]

/--
今の `cm` で、値の受け渡しの形が崩れて、決まっていない場所を読み書きする形。
結果はレジスタやメモリに残った値で決まり、偶然に期待と一致しうるので、関数の検査（`CM-CALL-01`）だけで確かめる。
-/
def unsettledForms : List String := ["wide_call", "slice_range", "slice_call", "slice_string", "payload_call"]

def valueForms : List Defaults.Form := Defaults.forms.filter (!unsettledForms.contains ·.name)

/-- 今の `cm` で一致する形の検査と、一致しない形の検査 -/
def soundValueCases : List ExecCase := (valueForms.filter (!brokenForms.contains ·.name)).map valueCase
def brokenValueCases : List ExecCase := (valueForms.filter (brokenForms.contains ·.name)).map valueCase

-- 形の名前は、どれも表にある
#guard (brokenForms ++ unsettledForms).all fun n => Defaults.forms.any (·.name == n)

/-- 構造体でない型への実装、インターフェースの実装、メソッドの中とポインタからの呼び出しの検査（値は、どれも `long` を返す関数の呼び出しである） -/
def ownerRows : List Row :=
  let far := "long far_own() { return 5000000001; }"
  let take := fun (self : String) => s!"void take_own(int v, long w = far_own()) \{ println(\"{self} \{v} \{w}\"); }"
  let made := "Owner w = Owner{k: 6};"
  [ ("default_owner_primitive", [far, "impl int { " ++ take "{self + 1}" ++ " }"], ["int n = 6;", "n.take_own(4);"], ["7 4 5000000001"]),
    ("default_owner_enum", [far, "enum Tone_own { Low = 3, High = 250 }", "impl Tone_own { " ++ take "{self as int}" ++ " }"], ["Tone_own t = Tone_own::High;", "t.take_own(4);"], ["250 4 5000000001"]),
    ("default_owner_interface", [far, "interface Takes_own { void take_own(int v, long w); }", "struct Impl_own { int k; }", "impl Impl_own for Takes_own { " ++ take "{self.k}" ++ " }"], ["Impl_own t = Impl_own{k: 6};", "t.take_own(4);"], ["6 4 5000000001"]),
    ("default_owner_inside", [far, "struct Owner { int k; }", "impl Owner { " ++ take "{self.k}" ++ " void again() { self.take_own(5); } }"], [made, "Owner* p = &w;", "p->take_own(4);", "w.again();"], ["6 4 5000000001", "6 5 5000000001"]) ]

/-- ほかの仮引数を、変換、補間、切り出し、`match` の中に書いた値（書く場所の全体は、関数の検査で確かめる） -/
def paramRejects : List (String × List String × List String × List String) :=
  let base := ["struct Calc { int base; }", "int[] pool_def = [1, 2, 3];"]
  [("cast", "long", "v as long"), ("text", "string", "\"item {v}\""), ("range", "int[]", "pool_def[0:v]"), ("match", "int", "match (v) { 2 => 30, _ => -1 }")].map fun (tag, ty, value) =>
    ("default_param_" ++ tag, base ++ [s!"impl Calc \{ void take(int v, {ty} w = {value}) \{ println(\"taken\"); } }"], ["Calc c = Calc{base: 1};", "c.take(2);"], located)

/-- 1つずつ別のプログラムにする検査 -/
def argumentCases : List ExecCase := brokenValueCases ++ ownerRows.map Row.case ++ paramRejects.map rejectCase

end CmVerify.Items.Cm.Call03
