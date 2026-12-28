import CmVerify.Item

/-!
# CM-OP-12 の、文字列と、文字列でない値の比較

`string` と、数値や `bool` の値を比べる式が、型エラーになることを確かめる。

- `docs/design/CANONICAL_SPEC.md` の10.3節は、代入の文脈での数値と `string` の間の変換を「`as`必須（従来どおり型エラー）」に分類している（比較でも、片方だけが暗黙に変換されることは無いとした）
- `docs/tutorials/ja/basics/operators.md` は、`bool` と数値の直接の比較を型エラーと定めていて、`string` と他の型の値を比べる例は無い
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen

/-- 文字列と、文字列でない値の比較が、型エラーになる検査 -/
def rejectCases : List ExecCase :=
  [ ("eq_text_int", "s == n"), ("ne_text_int", "s != n"), ("eq_int_text", "n == s"), ("lt_text_int", "s < n"), ("ge_int_text", "n >= s"),
    ("eq_text_double", "s == d"), ("eq_text_bool", "s == b") ].map fun (word, expr) =>
    { name := s!"reject_mixed_{word}"
      body := ["string s = \"5\";", "int n = 5;", "double d = 2.5;", "bool b = true;", s!"bool r = {expr};", "println(\"{r} {n} {d} {b}\");"]
      expect := []
      ending := .reject ["error: ", " --> "] }

/-- 同じ値を使い、同じ型どうしで比べると、受理されて動く検査 -/
def acceptCases : List ExecCase := [
  { name := "accept_mixed_same_type"
    body := ["string s = \"5\";", "int n = 5;", "double d = 2.5;", "bool b = true;",
      "bool r = s == \"5\" && n == 5 && d == 2.5 && b == true;", "println(\"{r} {n} {d} {b}\");"]
    expect := [.exact "true 5 2.5 true"] } ]

#guard rejectCases.length == 7

end CmVerify.Items.Cm.Op12
