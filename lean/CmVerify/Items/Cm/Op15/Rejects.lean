import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、コンパイラが拒否する比較の検査

`docs/design/CANONICAL_SPEC.md` の10.7節が、型検査のコンパイルエラーと定めている比較を確かめる。

- インターフェースを変種に持つユニオンどうしの `==` と `!=`
  - 「組込みの比較がインターフェース値へ到達する値の `==` / `!=` も、同じく型検査のコンパイルエラーになる」
  - 到達する値の例に「インターフェースを変種に持つユニオン」が挙がっている
  - 診断は `Cannot compare values of type '<型名>' with '==': the comparison reaches a value of interface type '<インターフェース名>', which has no built-in equality` である

診断のうち、比べた値の型の名前の部分は、確かめない（`typedef` で付けた名前が出るのか、変種を並べた表記が出るのかを、10.7節は定めていない）。
10.7節の診断の文面は `==` の形で書かれているので、`!=` の検査では、型の名前より前の部分と、演算子より後ろの部分を別々に探す。

インターフェースと、それを実装する構造体は、10.7節の文面に出てくる `Shape` と、`area` のメソッドを持つ形にする。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- インターフェースと、それを実装する構造体 -/
def shapeDecls : List String := [
  "interface Shape { int area(); }",
  "struct Sq { int s; }",
  "impl Sq for Shape { int area() { return self.s * self.s; } }" ]

/-- インターフェースを先頭の変種に持つユニオン -/
def firstUnionDecl : String := "typedef SU = Shape | int;"

/-- インターフェースを2番目の変種に持つユニオン -/
def secondUnionDecl : String := "typedef US = int | Shape;"

/-- 診断のうち、型の名前より前の部分 -/
def reachHead : String := "Cannot compare values of type '"

/-- 診断のうち、演算子より後ろの部分 -/
def reachTail : String := "the comparison reaches a value of interface type 'Shape', which has no built-in equality"

/-- 診断に含まれるはずの文字列（`==` は、10.7節の文面どおりに、演算子から後ろを続けて探す） -/
def reachDiags (rel : Rel) : List String :=
  match rel with
  | .eq => [reachHead, s!"' with '==': {reachTail}"]
  | .ne => [reachHead, reachTail]

/-- インターフェースを変種に持つユニオンのローカル変数どうしを比べる（`ty` はユニオンの名前、`sx` は検査の名前の末尾） -/
def rejectLocal (rel : Rel) (sx ty unionDecl : String) : ExecCase :=
  { name := s!"reject_interface_{rel.name}_{sx}"
    decls := shapeDecls ++ [unionDecl]
    body := [
      s!"{ty} a = 1 as {ty};",
      s!"{ty} b = 1 as {ty};",
      printExprs [s!"a {rel.symbol} b"] ]
    expect := []
    ending := .reject (reachDiags rel) }

/-- インターフェースを変種に持つユニオンを仮引数で受け取り、関数の中で比べる（値を1つも作らなくても拒否される） -/
def rejectParam (rel : Rel) : ExecCase :=
  { name := s!"reject_interface_{rel.name}_param"
    decls := shapeDecls ++ [firstUnionDecl, s!"bool compare_su(SU a, SU b) \{ return a {rel.symbol} b; }"]
    body := ["println(\"unreachable\");"]
    expect := []
    ending := .reject (reachDiags rel) }

/-- コンパイラが拒否する比較の検査 -/
def rejectCases : List ExecCase :=
  Rel.all.flatMap fun rel => [
    rejectLocal rel "local" "SU" firstUnionDecl,
    rejectLocal rel "second" "US" secondUnionDecl,
    rejectParam rel ]

-- どの検査も、単独のプログラムにして動かし、診断に含まれるはずの文字列を2つ持つ
#guard rejectCases.all fun c => c.alone && c.expect.isEmpty &&
  (match c.ending with
   | .reject diags => diags.length == 2 && diags.all (!·.isEmpty)
   | _ => false)
#guard reachDiags .eq == [
  "Cannot compare values of type '",
  "' with '==': the comparison reaches a value of interface type 'Shape', which has no built-in equality" ]
#guard (rejectLocal .ne "second" "US" secondUnionDecl).body == ["US a = 1 as US;", "US b = 1 as US;", "println(\"{a != b}\");"]

end CmVerify.Items.Cm.Op15
