import CmVerify.Item
import CmVerify.Gen.Basic
import CmVerify.Spec.Int
import CmVerify.Target.Llvm.Translate

/-!
# 全ての入力についての定理を書き出す

`cm` が出したIRの関数を `Translate` でLeanの定義にし、Cmの意味論（`Spec`）と比べる定理を作る。
定理は次の4つを全ての入力について主張する。

1. 未定義の動作にならず、poison を返さない
2. 実行時エラーで止まるのは、Cmの意味論で実行時エラーになるときだけである
3. 実行時エラーのときは、終了コードが `1` で、Cmの意味論のメッセージだけを出力する
4. それ以外のときは何も出力せず、値を規定する場合は、戻り値がCmの意味論の値に等しい

証明は両方の定義を展開し、条件で場合を分けてから `bv_decide` に渡す。
展開の後に、`if` の条件を判定するインスタンスの中も展開する（`dsimp +instances`）。
これをしないと、インスタンスの中に展開の前の式が残り、`bv_decide` がその `if` を扱えずに、見かけだけの反例を出すことがある。
`bv_decide` の前に、負の定数との乗算の符号を外へ出す（`Proof/Norm.lean`）。
`bv_decide` はSATソルバの出したLRATの証明をLeanのカーネルで確かめる。
-/

namespace CmVerify.Proof

open CmVerify.Gen CmVerify.Llvm

/-- 実行時エラーのときの終了コード -/
def panicCode : Nat := 1

/-- 1つの定理 -/
structure Thm where
  /-- 検証項目の番号 -/
  item : String
  case : ProofCase
  opt : Nat
  /-- 名前空間（ファイルの中で一意） -/
  ns : String
  text : String
  deriving Inhabited

/-- 定理の本文 -/
def theoremText (ns : String) (c : ProofCase) (r : Translate.Result) (timeout : Nat) : String :=
  let binders := " ".intercalate (c.binders.map fun (n, t) => s!"({n} : {t})")
  let args := " ".intercalate c.irArgs
  let (panic, unspec, val) := (c.panic, c.unspec, c.val)
  let pid := r.outId [Spec.divZeroMsg]
  s!"namespace {ns}

{r.defs}
theorem correct {binders} :
    bad {args} = false ∧
    exits {args} = {panic} ∧
    ({panic} = true → code {args} = {panicCode}#32 ∧ printed {args} = {pid}#8) ∧
    ({panic} = false → printed {args} = 0#8 ∧
      ({unspec} = false → ret {args} = {val})) := by
  simp only [bad, exits, code, printed, ret, cm_spec, llvm_sem]
  try dsimp +instances only [cm_spec, llvm_sem]
  repeat' split
  all_goals (try simp only [Proof.mulNegLit, BitVec.reduceSignExtend, Nat.reduceMul]) <;>
    bv_decide (config := \{ acNf := true, timeout := {timeout} })

end {ns}

#print axioms {ns}.correct
"

/-- ファイルの先頭（`imports` は、定理が使う追加のモジュール） -/
def header (imports : List String) : String :=
  let extra := "".intercalate (imports.map (s!"import {·}\n"))
  s!"-- cmverify が生成した定理（手で直さない）
import CmVerify.Spec.Int
import CmVerify.Target.Llvm.Sem
import CmVerify.Proof.Norm
{extra}import Std.Tactic.BVDecide

set_option linter.unusedVariables false
set_option maxHeartbeats 4000000

open CmVerify
"

/-- 複数の定理を1つのファイルにまとめる -/
def assemble (thms : List Thm) : String :=
  header (dedup (thms.flatMap (·.case.imports))) ++ "\n" ++ "\n".intercalate (thms.map (·.text))

/-- 証明に使うIRを作るためのプログラム（全ての関数を1回ずつ呼ぶ） -/
def proofModule (cases : List ProofCase) : String :=
  "\n".intercalate (
    [banner, "import std::io::println;", ""] ++ dedup (cases.flatMap (·.decls)) ++
    ["", "int main() {"] ++ cases.map (s!"    {·.call}") ++ ["    return 0;", "}", ""])

/-- ファイルの中で、それぞれの定理が始まる行と終わる行（1始まり）を探す -/
def ranges (text : String) (thms : List Thm) : List (Thm × Nat × Nat) :=
  let lines := (text.splitOn "\n").zipIdx
  thms.map fun t =>
    let s := (lines.find? (·.1 == s!"namespace {t.ns}")).map (·.2 + 1) |>.getD 0
    let e := (lines.find? (·.1 == s!"#print axioms {t.ns}.correct")).map (·.2 + 1) |>.getD 0
    (t, s, e)

end CmVerify.Proof
