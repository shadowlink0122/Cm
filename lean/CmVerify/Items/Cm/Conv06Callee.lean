import CmVerify.Items.Cm.Conv06Callee.Returns
import CmVerify.Items.Cm.Conv06Callee.Shapes

/-!
# CM-CONV-06 への追加: 呼び出し先の種類ごとの、数値の暗黙の変換

元の `CM-CONV-06` は、値を使う場所を変えて、数値の暗黙の変換を確かめている。
実引数の変換は、呼び出し先の種類と戻り値の種類によって、別の処理を通るので、それらを変えて確かめる。

- `Conv06Callee/Shapes.lean` — 演算子の右の値、ジェネリック構造体の型パラメータを含まない仮引数、大きい構造体を返す関数の実引数
- `Conv06Callee/Returns.lean` — 戻り値の種類、呼ぶもの、後ろの実引数の型の組

検証項目の説明は `docs/design/v0.18.0/lean-items/operand-rules.md` にある。
-/

namespace CmVerify.Items.Cm.Conv06Callee

open CmVerify.Gen
open CmVerify.Items.Cm.Conv06

def batches (level : Level) (seed : Nat) : List Batch :=
  shapeBatches "callee-operator-all" 120 [operatorMatrix] allPairs level seed ++
  shapeBatches "callee-operator" 120 operatorShapes repPairs level seed ++
  shapeBatches "callee-fixed" 120 fixedShapes repPairs level seed ++
  shapeBatches "callee-large" 120 largeShapes allPairs level seed ++
  returnBatches

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CONV-06", minCases := 1834, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Conv06Callee
