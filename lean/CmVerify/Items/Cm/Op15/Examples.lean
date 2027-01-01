import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、チュートリアルの例

チュートリアルに載っている、ユニオンの `==` と `!=` の例を、書かれたとおりの宣言と文で確かめる。

- 期待する行は、例の値をLeanの値に書き直して `CmVerify/Spec/Variant.lean` の定義で求め、例の注釈と同じであることを、ビルドのときに確かめる
- 例が結果を出力しないときは、結果を出力する文を足す

`docs/tutorials/ja/basics/pointers.md` の「Null ポインタ」の例は、`Pointers.lean` に置いた。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 結果の表記（例の値は、どれも結果が決まる） -/
def shown (r : Res Bool) : String := boolText r.val

/-- `int` の中身 -/
def i32 (v : Int) : Variant.Payload := .int 32 v

/--
`docs/tutorials/ja/types/typedef.md` の「ユニオンの等値比較」の例（比較の式ごとに、結果を出力する文にした）。

例の注釈は、順に「true（同変種・同値）」「false（同変種・値不一致）」「false（変種違い）」「true（変種値との直接比較）」「true」である。
-/
def exampleUnionEquality : ExecCase :=
  let a : Variant.Value := { tag := 0, payload := i32 1 }
  let b : Variant.Value := { tag := 0, payload := i32 1 }
  let c : Variant.Value := { tag := 0, payload := i32 2 }
  let s : Variant.Value := { tag := 1, payload := .text "hello" }
  { name := "example_union_equality"
    decls := ["typedef IU = int | string;"]
    body := [
      "IU a = 1 as IU;",
      "IU b = 1 as IU;",
      "IU c = 2 as IU;",
      "IU s = \"hello\" as IU;",
      "println(\"{a == b}\");",
      "println(\"{a == c}\");",
      "println(\"{a == s}\");",
      "println(\"{a == 1}\");",
      "println(\"{a != c}\");" ]
    expect := [
      Line.exact (shown (Variant.eq a b)) "a == b（同変種・同値）",
      Line.exact (shown (Variant.eq a c)) "a == c（同変種・値不一致）",
      Line.exact (shown (Variant.eq a s)) "a == s（変種違い）",
      Line.exact (shown (Variant.eqWith a 0 (i32 1))) "a == 1（変種値との直接比較）",
      Line.exact (shown (Variant.ne a c)) "a != c" ] }

#guard exampleUnionEquality.expect.map (·.text) == ["true", "false", "false", "true", "true"]

/--
`docs/tutorials/ja/advanced/with-keyword.md` の「ユニオン・動的スライスの型引数」の例。

`Box<T>` は、フィールドが1つの、`Eq` を導出した構造体なので、構造体どうしの比較は、フィールドの値どうしの比較と同じ結果になる。
例の注釈は、順に「true（同変種・同値）」「false（変種違い）」「true（スライスは内容比較）」である。
-/
def exampleBoxUnion : ExecCase :=
  let a : Variant.Value := { tag := 0, payload := i32 1 }
  let b : Variant.Value := { tag := 0, payload := i32 1 }
  let s : Variant.Value := { tag := 1, payload := .text "x" }
  let p : Variant.Payload := .seq [i32 1, i32 2, i32 3]
  let q : Variant.Payload := .seq [i32 1, i32 2, i32 3]
  { name := "example_box_union"
    decls := ["typedef IU = int | string;", "#[derive(Eq)]\nstruct Box<T> { T v; }"]
    body := [
      "Box<IU> a = { v: 1 };",
      "Box<IU> b = { v: 1 };",
      "Box<IU> s = { v: \"x\" };",
      "println(\"{a == b}\");",
      "println(\"{a == s}\");",
      "Box<int[]> p = { v: [1, 2, 3] };",
      "Box<int[]> q = { v: [1, 2, 3] };",
      "println(\"{p == q}\");" ]
    expect := [
      Line.exact (shown (Variant.allEqual [Variant.eq a b])) "a == b（同変種・同値）",
      Line.exact (shown (Variant.allEqual [Variant.eq a s])) "a == s（変種違い）",
      Line.exact (shown (Variant.allEqual [Variant.payloadEq p q])) "p == q（スライスは内容比較）" ] }

#guard exampleBoxUnion.expect.map (·.text) == ["true", "false", "true"]

/-- チュートリアルの例の検査 -/
def exampleCases : List ExecCase := [exampleUnionEquality, exampleBoxUnion]

end CmVerify.Items.Cm.Op15
