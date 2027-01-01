import CmVerify.Gen.Batches
import CmVerify.Items.Cm.Op07Same.Again
import CmVerify.Items.Cm.Op07Same.Forms

/-!
# CM-OP-07 への追加: 近くにある、よく似た2つの整数の式

最適化は、同じ式を2回計算しないように、先の結果を使い回す。
2つの式が本当に同じかどうかの判断を誤ると、後の式の値が、先の式の値に置き換わる。
検証項目の説明は `docs/design/v0.18.0/lean-items/optimizer-rules.md` にある。

- 値が同じで、型の幅だけが違う定数の式（`Widths.lean`、`Forms.lean`）
- 変数を変えた後に、もう一度書く同じ式（`Again.lean`）
-/

namespace CmVerify.Items.Cm.Op07Same

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  Gen.batched "same-width" 120 (sameSignCases ++ mixedSignCases ++ literalCases) ++ Gen.batched "same-form" 120 formCases ++ Gen.batched "same-again" 120 (againCases ++ spotCases)

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-OP-07", minCases := 620, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Op07Same
