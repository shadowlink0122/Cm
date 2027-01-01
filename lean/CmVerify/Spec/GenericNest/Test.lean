import CmVerify.Spec.GenericNest

/-!
# 入れ子にしたジェネリックな型の意味論の確認

チュートリアルの「ネストした特殊化を型引数に持つ構造体」と「Result/Option」の例を確かめる。
-/

namespace CmVerify.Spec.GenericNest

open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericStruct (Template)

private def int : Ty := .named "int"
private def string : Ty := .named "string"
private def u : Ty := .param "U"

/-- 例の宣言と、型パラメータを使う型のフィールドを持つ構造体 -/
private def ds : List Template := [
  ⟨"Box", ["T"], [("v", .param "T")]⟩, ⟨"Pair", ["A", "B"], [("first", .param "A"), ("second", .param "B")]⟩,
  ⟨"Seg", ["U"], [("a", .app "Box" u), ("b", .app2 "Pair" u int), ("row", .array u 2)]⟩, ⟨"Holder", [], [("n", int), ("b", .app "Box" string)]⟩]

/-! ## 葉の並び（規則1） -/

#guard leaves ds 4 (.app2 "Pair" (.app "Box" int) (.app "Box" string)) == [(["first", "v"], int), (["second", "v"], string)]
#guard leaves ds 4 (.app "Box" (.app2 "Pair" int string)) == [(["v", "first"], int), (["v", "second"], string)]
#guard leaves ds 4 (.app "Box" (.app "Box" (.app "Box" int))) == [(["v", "v", "v"], int)]
#guard leaves ds 4 (.app "Seg" string) == [(["a", "v"], string), (["b", "first"], string), (["b", "second"], int), (["row"], .array string 2)]
#guard leaves ds 4 (.named "Holder") == [(["n"], int), (["b", "v"], string)] && leaves ds 4 int == [([], int)]

/-! ## 値の中の値（規則2から4） -/

/-- `Pair { first: Box { v: 42 }, second: Box { v: "deep" } }` -/
private def nested : Nest String := Nest.under ["first"] [(["v"], "42")] ++ Nest.under ["second"] [(["v"], "deep")]

#guard nested.leaf ["first", "v"] == some "42" && nested.leaf ["second", "v"] == some "deep" && nested.leaf ["first"] == none
#guard nested.inner ["second"] == [(["v"], "deep")] && nested.inner ["third"] == []
#guard nested.write ["first"] [(["v"], "7")] == [(["first", "v"], "7"), (["second", "v"], "deep")]
#guard nested.write ["second", "v"] [([], "x")] == [(["first", "v"], "42"), (["second", "v"], "x")]

/-- `Option::Some(Option::Some(5))` と `Option::Some(Option::None)` -/
private def some5 : Nest Nat := Nest.under ["Some"] (Nest.under ["Some"] [([], 5)])
private def someNone : Nest Nat := Nest.under ["Some"] [(["None"], 0)]

#guard (some5.inner ["Some"]).inner ["Some"] == [([], 5)] && (some5.inner ["Some"]).inner ["None"] == [] && some5.inner ["None"] == []
#guard (someNone.inner ["Some"]).inner ["Some"] == [] && (someNone.inner ["Some"]).inner ["None"] == [([], 0)]

end CmVerify.Spec.GenericNest
