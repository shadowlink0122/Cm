import Solution.Restate

/-!
# 命題と定理の突き合わせの確認

ビルドのときに、合わない命題（弱めた命題、命題の無い定理、定理の無い命題）を、`stmtProblems` が見つけることを確かめる。
-/

namespace SolutionTest

-- 命題と定理が同じ
theorem same (n : Nat) : n + 0 = n := Nat.add_zero n
theorem same.stmt (n : Nat) : n + 0 = n := Nat.add_zero n

-- 命題を弱めた
theorem weak (n : Nat) : n + 0 = n := Nat.add_zero n
theorem weak.stmt (n : Nat) : n + 0 = n ∨ n = 1 := .inl (Nat.add_zero n)

-- 命題が無い
theorem lone : True := trivial

-- 定理が無い
theorem gone.stmt : True := trivial

-- 命題が定理でない
theorem kind : True := trivial
set_option linter.defProp false in
def kind.stmt : True := trivial

-- `stmt` という名前の構成子は、命題として数えない
inductive Shape where
  | stmt
  | expr

end SolutionTest

open Lean Elab Command in
/-- `#expect_stmt_problems 名前空間 [始まり, …]`: 突き合わせで合わないものが、書いた始まりの文字列と、この順で一致することを確かめる -/
elab "#expect_stmt_problems " ns:ident " [" expected:str,* "]" : command => do
  let (_, problems) ← Solution.stmtProblems ns.getId
  let want := expected.getElems.map (·.getString)
  unless problems.size == want.size && (problems.zip want).all (fun (got, w) => got.startsWith w) do
    throwError "期待と違う: {problems}"

open Lean in
/-- 確認用の定理の情報（環境には足さない） -/
def fakeTheorem (name : Name) (value : Expr) : ConstantInfo :=
  .thmInfo { name, levelParams := [], type := mkConst ``True, value }

open Lean in
/-- `sorry` だけの証明と同じ形の式 -/
def sorryProof : Expr := mkApp2 (mkConst ``sorryAx [Level.zero]) (mkConst ``True) (mkConst ``false)

open Lean in
/-- 仮引数を1つ取る `sorry` だけの証明と同じ形の式 -/
def sorryFun : Expr := .lam `n (mkConst ``Nat) sorryProof .default

-- 命題のモジュールに置ける宣言は、名前空間の中の、証明が `sorry` だけの `.stmt` の定理だけ
#guard Solution.declProblem `CmVerify `CmVerify.A.t.stmt (fakeTheorem `CmVerify.A.t.stmt sorryProof) == none
#guard Solution.declProblem `CmVerify `CmVerify.A.t.stmt (fakeTheorem `CmVerify.A.t.stmt sorryFun) == none
#guard Solution.declProblem `CmVerify `CmVerify.A.t.stmt (fakeTheorem `CmVerify.A.t.stmt (Lean.mkConst ``True.intro)) ==
  some "CmVerify.A.t.stmt: 命題の証明は、`sorry` だけにする"
#guard Solution.declProblem `CmVerify `Compiler.correct.stmt (fakeTheorem `Compiler.correct.stmt sorryProof) ==
  some "Compiler.correct.stmt: 命題が、名前空間 `CmVerify` の外にある（合う定理を探せない）"
#guard Solution.declProblem `CmVerify `CmVerify.A.helper (fakeTheorem `CmVerify.A.helper sorryProof) ==
  some "CmVerify.A.helper: 命題の名前は、`.stmt` で終える"
#guard (Solution.declProblem `CmVerify `CmVerify.A.t.stmt
    (.opaqueInfo { name := `CmVerify.A.t.stmt, levelParams := [], type := Lean.mkConst ``True, value := sorryProof,
                   isUnsafe := false, all := [] })).isSome

-- このファイルは `CmVerify` の定理を取り込んでいないので、突き合わせは、合格にせずにエラーにする（設定のファイルは書かない）
/-- error: 命題と定理の突き合わせ: 定理が1個も無い（`CmVerify` の全体を取り込んで使う） -/
#guard_msgs in
#stmt_check "/dev/null"

#expect_stmt_problems SolutionTest [
  "SolutionTest.gone.stmt: 命題に合う定理（SolutionTest.gone）が無い",
  "SolutionTest.kind: 命題（SolutionTest.kind.stmt）を、`theorem` で書く",
  "SolutionTest.lone: 命題（SolutionTest.lone.stmt）が無い",
  "SolutionTest.weak: 命題が、証明した定理と違う（定理だけが使う定数: #[]、命題だけが使う定数: #[Or]）"]
