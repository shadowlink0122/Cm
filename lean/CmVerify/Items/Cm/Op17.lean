import CmVerify.Items.Cm.Op17.Examples
import CmVerify.Items.Cm.Op17.Functions
import CmVerify.Items.Cm.Op17.Operands
import CmVerify.Items.Cm.Op17.Places
import CmVerify.Items.Cm.Op17.Random
import CmVerify.Items.Cm.Op17.Rejects
import CmVerify.Items.Cm.Op17.Uses
import CmVerify.Spec.BitSlice.Test

/-!
# CM-OP-17: 整数の部分ビットの読み書き

整数の部分ビットの読み書き（`x[7:4]`、`x[base +: 4]`、`x[base -: 4]`）が、文書の定めるとおりの値になることを確かめる。
意味論の定義は `CmVerify/Spec/BitSlice.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-17.md` にある。

- 全ての入力についての証明と、実行の照合: 読み書き1つだけの関数（`Functions.lean`）
- 実行の照合
  - 部分ビットを持つ値の置き場所（`Places.lean`）
  - 読んだ部分ビットの使い方（`Uses.lean`）と、部分ビットの演算、部分ビットへの複合代入（`Operands.lean`）
  - コンパイラが拒否する形（`Rejects.lean`）
  - 疑似乱数で作る読み書きの並び（`Random.lean`）と、よくある使い方の例（`Examples.lean`）
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen

/-- 名前と検査の一覧を、まとまりにする -/
def batchOf (p : String × List ExecCase) : Batch := { name := p.1, cases := p.2 }

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  functionBatches level seed ++
  (places.map fun p => batchOf (s!"place-{p.name.replace "_" "-"}", types.map (placeCase p))) ++
  [batchOf ("place-method", types.map methodCase), batchOf ("place-parameter", types.map parameterCase)] ++
  (useCases ++ operandBatches).map batchOf ++
  [batchOf ("rejects", rejectCases), batchOf ("accepts", acceptCases), batchOf ("random", Random.cases level seed), batchOf ("examples", exampleCases)]

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 件数の下限は、証明する関数と、実行で照合する検査の合計である（内訳は、検証項目の文書にある） -/
def item : Item := { id := "CM-OP-17", minCases := 2497, proof := proofs, exec := batches }

-- 件数の下限は、検査の数と同じである
#guard item.minCases == proofs.length + allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 証明する関数は、全て実行でも照合する
#guard proofs.all fun p => allCases.any (·.name == p.name)
-- 拒否される検査には、受理される検査が対になっている
#guard allCases.all fun c => !c.name.startsWith "reject_" || allCases.any (·.name == c.name.replace "reject_" "accept_")
-- 出力されるはずの行は、検査の区切りの目印と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#"

end CmVerify.Items.Cm.Op17
