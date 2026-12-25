import CmVerify.Item
import CmVerify.Spec.Implicit

/-!
# CM-CONV-06 の、型エラーになる変換

`docs/design/CANONICAL_SPEC.md` の10.3節は、`int` と `char`、`int` と `bool` の間の変換を「`as` 必須（型エラー）」と定めている。
`as` を書かない変換を、宣言の初期化、代入、実引数、`return` の4つの場所に書いたプログラムを、コンパイラが型エラーとして拒否することを確かめる。

- `reject_<場所>_<変換元>_<変換先>`: コンパイルが失敗し、診断が型の不一致のエラーであること

宣言の初期化の診断は、10.16節に文面の例（`Type mismatch in variable declaration 'k': expected 'int', got 'Opt'`）があるので、型の名前まで確かめる。
他の場所の診断は、文面を定めた文書が無いので、型の不一致のエラーであることだけを確かめる。
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Spec

/-- 拒否されるはずの組（変換元の型、変換元の値、変換先の型、変換先の初期値） -/
def rejectedPairs : List (String × String × String × String) := [
  ("char", "'a'", "int", "0"),
  ("int", "65", "char", "'b'"),
  ("bool", "true", "int", "0"),
  ("int", "1", "bool", "false") ]

-- 4つの組は、意味論の定義で、`as` を書かないと受理されない組である
#guard !Implicit.accepts (.int .char) (.int .int) && !Implicit.accepts (.int .int) (.int .char)
#guard !Implicit.accepts .bool (.int .int) && !Implicit.accepts (.int .int) .bool

/-- 1つの組の検査（宣言の初期化、代入、実引数、`return`） -/
def rejectCasesOf (p : String × String × String × String) : List ExecCase :=
  let (s, sv, d, dv) := p
  let generic := Ending.reject ["error: ", "type mismatch"]
  [ { name := s!"reject_init_{s}_{d}"
      body := [s!"{s} src = {sv};", s!"{d} dst = src;", "println(\"{dst}\");"]
      expect := []
      ending := .reject ["error: ", "Type mismatch in variable declaration", s!"expected '{d}', got '{s}'"] },
    { name := s!"reject_assign_{s}_{d}"
      body := [s!"{s} src = {sv};", s!"{d} dst = {dv};", "dst = src;", "println(\"{dst}\");"]
      expect := []
      ending := generic },
    { name := s!"reject_arg_{s}_{d}"
      decls := [s!"{d} rj_takes_{d}({d} v) \{ return v; }"]
      body := [s!"{s} src = {sv};", s!"{d} dst = rj_takes_{d}(src);", "println(\"{dst}\");"]
      expect := []
      ending := generic },
    { name := s!"reject_return_{s}_{d}"
      decls := [s!"{d} rj_gives_{s}_{d}({s} v) \{ return v; }"]
      body := [s!"{s} src = {sv};", s!"{d} dst = rj_gives_{s}_{d}(src);", "println(\"{dst}\");"]
      expect := []
      ending := generic } ]

/-- 型エラーとして拒否されることを確かめる検査 -/
def rejectCases : List ExecCase := rejectedPairs.flatMap rejectCasesOf

#guard rejectCases.length == 16

end CmVerify.Items.Cm.Conv06
