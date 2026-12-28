import CmVerify.Item

/-!
# CM-OP-14 の、構造体と数値の比較

構造体の値と数値を比べる式が、型エラーになることを確かめる。

- `docs/tutorials/ja/types/structs.md` の「構造体の直接比較」は、構造体の `==` と `!=` に `Eq` の実装が必須で、未実装の比較はコンパイルエラーになると定めている
- 構造体と数値を比べる `Eq` の実装は無く、`default` の付いたフィールドの無い構造体と数値の間の変換を定めた文書も無い
- 構造体の `<` は `Ord` の実装で定まり（`docs/tutorials/ja/advanced/with-keyword.md`）、構造体と数値を比べる実装は無い
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen

/-- 構造体と数値の比較が、型エラーになる検査（構造体は、`Eq` と `Ord` を実装しないものと、`Eq` を導出したもの） -/
def numberCases : List ExecCase :=
  let plain := "struct Wrap { int v; }"
  let derived := "struct Wrap with Eq { int v; }"
  [ ("eq_struct_int", plain, "w == n"), ("eq_int_struct", plain, "n == w"), ("ne_struct_int", plain, "w != n"), ("lt_struct_int", plain, "w < n"),
    ("eq_derived_int", derived, "w == n") ].map fun (word, decl, expr) =>
    { name := s!"reject_number_{word}"
      decls := [decl]
      body := ["Wrap w = Wrap{v: 5};", "int n = 5;", s!"bool r = {expr};", "println(\"{r}\");"]
      expect := []
      ending := .reject ["error: ", " --> "] }

/-- 同じ値を使い、フィールドと数値を比べると、受理されて動く検査 -/
def numberAccepted : ExecCase :=
  { name := "accept_number_field"
    decls := ["struct WrapField { int v; }"]
    body := ["WrapField w = WrapField{v: 5};", "int n = 5;", "bool r = w.v == n;", "println(\"{r}\");"]
    expect := [.exact "true"] }

#guard numberCases.length == 5

end CmVerify.Items.Cm.Op14
