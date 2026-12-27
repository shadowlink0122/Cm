import CmVerify.Item

/-!
# CM-OP-15 の、インターフェースへのポインタの `==` と `!=`

インターフェースの型へのポインタ（`I*`）どうしの比較が、指す先が同じかどうかで決まることを確かめる。

- `docs/design/CANONICAL_SPEC.md` の10.7節がコンパイルエラーと定めているのは、インターフェース値どうしの比較で、ポインタの比較は含まない
- 同じ文書の10.18節は、構造体のアドレスを `I*` へ変換したポインタが、元の構造体を指すと定めている
- `docs/tutorials/ja/basics/pointers.md` の説明は、ポインタの指す先の型を区別していない

指す先は、インターフェースの型の変数と、構造体の変数である。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen

/-- インターフェースと、それを実装する構造体 -/
def namedDecls : List String := [
  "interface Named { long id(); }",
  "struct Dog { long n; long m; }",
  "impl Dog for Named { long id() { return self.n * 10 + self.m; } }" ]

/-- 内容の同じ2つの変数 `a`、`b` を用意する文（指す先の型ごと） -/
def interfaceTargets : List (String × List String) := [
  ("value", ["Named a = Dog{n: 4, m: 1};", "Named b = Dog{n: 4, m: 1};"]),
  ("struct", ["Dog a = Dog{n: 4, m: 1};", "Dog b = Dog{n: 4, m: 1};"]) ]

/-- インターフェースへのポインタどうしを比べる検査（同じ変数を指す2つのポインタ、同じポインタ、別の変数を指すポインタ） -/
def interfacePtrCases : List ExecCase :=
  interfaceTargets.flatMap fun (word, setup) =>
    let make := fun (name : String) (more : List String) (left right out : String) =>
      ({ name := s!"iptr_{word}_{name}", decls := namedDecls
         body := setup ++ ["Named* p = &a;"] ++ more ++ [s!"bool same = {left} == {right};", s!"bool other = {left} != {right};", "println(\"{same} {other}\");"]
         expect := [.exact out] } : ExecCase)
    [ make "same" ["Named* q = &a;"] "p" "q" "true false",
      make "itself" [] "p" "p" "true false",
      make "different" ["Named* q = &b;"] "p" "q" "false true" ]

#guard interfacePtrCases.length == 6

end CmVerify.Items.Cm.Op15
