import CmVerify.Spec.Generic

/-!
# ジェネリック関数の型引数の意味論の確認

仕様書の10.9節とチュートリアルの例の、束縛と診断の文面を確かめる。
-/

namespace CmVerify.Spec.Generic

private def t : Ty := .param "T"
private def u : Ty := .param "U"
private def int : Ty := .named "int"
private def long : Ty := .named "long"
private def double : Ty := .named "double"
private def string : Ty := .named "string"
private def point : Ty := .named "Point"

/-- `<T> T second(T a, T b)` -/
private def second : Sig := ⟨"second", ["T"], [t, t], t⟩
/-- `<T> void copy_to(T* dst, T* src)` -/
private def copyTo : Sig := ⟨"copy_to", ["T"], [.pointer t, .pointer t], .named "void"⟩
/-- `<T, U> U[] mapv(T[] xs, U*(T) f)` -/
private def mapv : Sig := ⟨"mapv", ["T", "U"], [.slice t, .func u t], .slice u⟩
/-- `<T> T[] zeros(int n)` -/
private def zeros : Sig := ⟨"zeros", ["T"], [int], .slice t⟩

private def bound (f : Sig) (explicit : List Ty) (args : List Arg) (target : Option Ty := none) : Option (List Ty) :=
  match infer f explicit args target with
  | .ok ts => some ts
  | .error _ => none

private def message (f : Sig) (explicit : List Ty) (args : List Arg) : Option String :=
  match infer f explicit args with
  | .ok _ => none
  | .error e => e.text f.name

/-! ## チュートリアルの「ポインタ・配列引数からの型推論」「関数ポインタ引数のシグネチャからの型推論」 -/

#guard bound ⟨"swap", ["T"], [.pointer t, .pointer t], .named "void"⟩ [] [.typed (.pointer int), .typed (.pointer int)] == some [int]
#guard bound ⟨"first", ["T"], [.slice t], t⟩ [] [.typed (.slice int)] == some [int]
#guard bound mapv [] [.typed (.slice int), .typed (.func double int)] == some [int, double]
#guard instantiate mapv [int, double] == ([.slice int, .func double int], .slice double)

/-! ## 10.9節と、チュートリアルの「型パラメータの束縛と実引数の変換」 -/

-- `second(half, n)` は `T = double`、`second(1, big)` と `second(big, 1)` は `T = long`
#guard bound second [] [.typed double, .typed int] == some [double]
#guard bound second [] [.int 1, .typed long] == some [long]
#guard bound second [] [.typed long, .int 1] == some [long]
-- `second(p, {x: 1, y: 2})` は `T = Point`
#guard bound second [] [.typed point, .anon] == some [point]
-- リテラル同士では浮動小数を優先し、整数は幅の広い型を優先する
#guard bound second [] [.int 1, .real] == some [double]
#guard bound second [] [.int 1, .int 3000000000] == some [long]
#guard bound second [] [.int 3000000000, .int 1] == some [long]
#guard bound second [] [.int 1, .int 2] == some [int]
-- リテラルだけの配列リテラルは、他の実引数で決まった束縛を期待型とする
#guard bound ⟨"append", ["T"], [.slice t, .slice t], .slice t⟩ [] [.ints [1, 2], .typed (.slice long)] == some [long]
#guard bound ⟨"first", ["T"], [.slice t], t⟩ [] [.ints [1, 3000000000]] == some [long]
-- 明示した型引数は、単一化より優先される
#guard bound second [double] [.typed int, .typed long] == some [double]
#guard bound mapv [int, double] [.typed (.slice int), .typed (.func double int)] == some [int, double]
-- 戻り値の型だけに現れる型パラメータは、代入先の型から決まる
#guard bound zeros [] [.int 4] (some (.slice long)) == some [long]
#guard bound zeros [] [.int 4] == none
#guard bound zeros [string] [.int 4] == some [string]

/-! ## 診断の文面 -/

#guard message second [] [.int 1, .typed string] ==
  some "Conflicting types for type parameter 'T' in call to generic function 'second': 'int' from argument 1, but 'string' from argument 2"
#guard message copyTo [] [.typed (.pointer int), .typed (.pointer long)] ==
  some "Conflicting types for type parameter 'T' in call to generic function 'copy_to': 'int' from argument 1, but 'long' from argument 2"
#guard message second [int] [.int 1, .typed string] ==
  some "Conflicting types for type parameter 'T' in call to generic function 'second': explicitly specified as 'int', but 'string' from argument 2"
#guard message mapv [] [.typed (.slice int), .null] == some "Cannot infer type parameter 'U' in call to generic function 'mapv'"

/-! ## 型の書き方 -/

#guard (Ty.array (.array int 2) 3).text == "int[2][3]"
#guard (Ty.app "Box" (.app2 "Pair" int string)).text == "Box<Pair<int, string>>"
#guard (Ty.func double (.pointer int)).text == "double*(int*)"
-- 数値の変換は、型パラメータそのものの位置だけで起きる
#guard converts int double && converts double int && converts (.named "uint") (.named "tiny")
#guard !converts int string && !converts (.named "bool") int && !converts (.named "char") int && !converts (.pointer int) (.pointer long)

end CmVerify.Spec.Generic
