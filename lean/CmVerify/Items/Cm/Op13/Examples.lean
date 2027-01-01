import CmVerify.Items.Cm.Op13.Builds

/-!
# CM-OP-13 の、チュートリアルの例

`docs/tutorials/ja/advanced/slices.md` の「スライスの比較」の例を、書かれたとおりの文で確かめる。
期待する行は、スライスの内容をLeanの `List` で求めてから `CmVerify/Spec/Sequence.lean` の定義で求め、チュートリアルの注釈と同じであることをビルドのときに確かめる。
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- 「スライスの比較」の例 -/
def exampleSlices : ExecCase :=
  let a : List Int := [1, 2, 3]
  let b : List Int := [1, 2, 3]
  let c : List Int := [1, 2]
  let lit : List Int := []
  let filtered := a.filter (· > 10)
  let popped := ([1] : List Int).dropLast
  let text := fun (r : Res Bool) => boolText r.val
  { name := "example_slices"
    body := [
      "int[] a = [1, 2, 3];",
      "int[] b = [1, 2, 3];",
      "int[] c = [1, 2];",
      "println(\"{a == b} {a == c} {a != c}\");",
      "int[] lit = [];",
      "int[] filtered = a.filter((int x) => { return x > 10; });",
      "int[] popped = [1];",
      "popped.pop();",
      "println(\"{lit == filtered} {lit == popped}\");" ]
    expect := [
      Line.exact s!"{text (relInts .eq a b)} {text (relInts .eq a c)} {text (relInts .ne a c)}" "a == b、a == c、a != c",
      Line.exact s!"{text (relInts .eq lit filtered)} {text (relInts .eq lit popped)}" "lit == filtered、lit == popped" ] }

-- チュートリアルの注釈は `true false true` と `true true` である
#guard exampleSlices.expect.map (·.text) == ["true false true", "true true"]

/-- チュートリアルの例の検査 -/
def exampleCases : List ExecCase := [exampleSlices]

end CmVerify.Items.Cm.Op13
