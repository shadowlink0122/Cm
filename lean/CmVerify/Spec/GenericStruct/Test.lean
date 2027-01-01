import CmVerify.Spec.GenericStruct

/-!
# ジェネリック構造体の意味論の確認

チュートリアルと仕様書の例の、特殊化のフィールドと、別名の展開を確かめる。
-/

namespace CmVerify.Spec.GenericStruct

open CmVerify.Spec.Generic (Ty)

private def int : Ty := .named "int"
private def string : Ty := .named "string"
private def t : Ty := .param "T"

/-- `struct Box<T> { T value; }` -/
private def box : Template := ⟨"Box", ["T"], [("value", t)]⟩
/-- `struct Pair<T, U> { T first; U second; }` -/
private def pair : Template := ⟨"Pair", ["T", "U"], [("first", t), ("second", .param "U")]⟩

/-! ## チュートリアルの「ジェネリック構造体」「複数の型パラメータ」「ジェネリック構造体のリテラル構築」 -/

#guard box.fieldsWith [int] == [("value", int)] && box.fieldsWith [string] == [("value", string)]
#guard pair.fieldsWith [int, string] == [("first", int), ("second", string)]
-- `Pair<Box<int>, Box<string>>` と `Box<Pair<int, string>>`
#guard pair.fieldsWith [.app "Box" int, .app "Box" string] == [("first", .app "Box" int), ("second", .app "Box" string)]
#guard box.fieldsWith [.app2 "Pair" int string] == [("value", .app2 "Pair" int string)]
-- 型の内側の型パラメータも置き換わり、決まった型のフィールドは変わらない
#guard (⟨"Node", ["T"], [("data", t), ("next", .pointer (.app "Node" t)), ("items", .slice t), ("row", .array t 3), ("n", int)]⟩ : Template).fieldsWith [string]
  == [("data", string), ("next", .pointer (.app "Node" string)), ("items", .slice string), ("row", .array string 3), ("n", int)]

-- `int_box.value = 42;`
#guard (Obj.set [("value", 0)] "value" 42).get "value" == some 42
#guard (Obj.set [("first", 1), ("second", 2)] "second" 5) == [("first", 1), ("second", 5)]

/-! ## 仕様書の5節（`typedef Int32 = int;`、`typedef StringList = Vec<string>;`）と、別名の別名 -/

private def aliases : Aliases := [("Int32", int), ("StringList", .app "Vec" string), ("Names", .named "StringList"), ("Count", .named "Int32")]

#guard same aliases (.named "Int32") int && same aliases (.named "StringList") (.app "Vec" string)
#guard same aliases (.named "Names") (.app "Vec" string) && same aliases (.app "Vec" (.named "Count")) (.app "Vec" int)
#guard !same aliases (.app "Vec" (.named "Int32")) (.app "Vec" string) && !same aliases (.named "Int32") string

end CmVerify.Spec.GenericStruct
