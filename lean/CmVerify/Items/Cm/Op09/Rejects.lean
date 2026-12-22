import CmVerify.Item

/-!
# CM-OP-09 の、型エラーになる複合代入

`docs/design/CANONICAL_SPEC.md` の10.3節は、複合代入を代入的文脈に含め、`int` と `char`、`int` と `bool` の間の変換を「`as` 必須（型エラー）」と定めている。
左辺と右辺の片方が整数で、もう片方が `char` か `bool` の複合代入を、コンパイラが型エラーとして拒否することを確かめる。

- `reject_<演算>_<左辺の型>_<右辺の型>`: コンパイルが失敗し、診断が型の不一致のエラーであること

`char` どうし、`bool` どうしの複合代入は、受理するかどうかを定めた文書が無いので、確かめない。
-/

namespace CmVerify.Items.Cm.Op09

/-- 拒否されるはずの複合代入（演算の名前、演算子、左辺の型、左辺の初期値、右辺の型、右辺の初期値） -/
def rejected : List (String × String × String × String × String × String) := [
  ("add", "+=", "int", "1", "char", "'b'"),
  ("add", "+=", "char", "'a'", "int", "1"),
  ("sub", "-=", "int", "1", "bool", "true"),
  ("mul", "*=", "bool", "true", "int", "1"),
  ("and", "&=", "int", "1", "bool", "true"),
  ("or", "|=", "bool", "true", "int", "1"),
  ("shl", "<<=", "int", "1", "char", "'b'"),
  ("mod", "%=", "char", "'a'", "int", "2") ]

/-- 型エラーとして拒否されることを確かめる検査 -/
def rejectCases : List ExecCase :=
  rejected.map fun (opName, sym, ta, va, tb, vb) =>
    { name := s!"reject_{opName}_{ta}_{tb}"
      body := [s!"{ta} a = {va};", s!"{tb} b = {vb};", s!"a {sym} b;"]
      expect := []
      ending := .reject ["error: ", "type mismatch"] }

end CmVerify.Items.Cm.Op09
