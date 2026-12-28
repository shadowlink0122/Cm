import CmVerify.Proof.Run

/-!
# 生成した定理の公理の確認

ビルドのときに、許していない公理を使った証明が、失敗になることを確かめる。
-/

namespace CmVerify.Proof.Run.Test

open CmVerify.Report

/-- 確認に使う定理（名前空間 `T0`） -/
def thm : Thm := { (default : Thm) with item := "CM-OP-01", ns := "T0" }

/-- 公理の一覧を出した `lean` の出力 -/
def printed (axioms : String) : String := s!"'T0.correct' depends on axioms: [{axioms}]"

/-- `lean` の出力から決まる、定理の結果 -/
def outcome (out : String) : List Outcome :=
  (verdicts out [(thm, 1, 2)]).map fun (t, v) => (toRow 0 t v).outcome

-- 標準の公理と、その定理の `bv_decide` の公理だけなら、成功にする
#guard outcome (printed "propext, Classical.choice, Quot.sound, T0.correct._native.bv_decide.ax_1") == [.pass]
#guard outcome "'T0.correct' does not depend on any axioms" == [.pass]

-- それ以外の公理を使っていれば、失敗にする
#guard outcome (printed "propext, cheat") == [.fail]
#guard (toRow 0 thm (.proved ["propext", "cheat"])).detail == "許していない公理に依存する: cheat"
-- `sorry` の公理は、許さない
#guard outcome (printed "sorryAx") == [.fail]
-- 別の定理の `bv_decide` の公理は、許さない
#guard outcome (printed "T1.correct._native.bv_decide.ax_1") == [.fail]

-- 公理の一覧が出力に無ければ、証明できたことにしない
#guard outcome "" == [.fail]
#guard outcome "'T1.correct' depends on axioms: [propext]" == [.fail]

end CmVerify.Proof.Run.Test
