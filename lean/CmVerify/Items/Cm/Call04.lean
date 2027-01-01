import CmVerify.Items.Cm.Call04.Places
import CmVerify.Items.Cm.Call04.Branches
import CmVerify.Items.Cm.Call04.Signatures
import CmVerify.Items.Cm.Call04.Random
import CmVerify.Items.Cm.Call04.Forms

/-!
# CM-CALL-04 関数ポインタ
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen

def batches (level : Level) (seed : Nat) : List Batch :=
  grouped "straight" 32 straight ++ grouped "after-name" 6 afterNameCases ++ grouped "names" 32 nameBranches ++ grouped "values" 32 valueBranches ++
  grouped "arg" 24 argCases ++ grouped "arg-value" 7 argByValueCases ++ grouped "arg-field" 26 argFieldCases ++ grouped "arg-field-value" 6 argFieldByValueCases ++
  grouped "ret" 24 retCases ++ grouped "ret-field" 6 retFieldCases ++ grouped "ret-field-value" 6 retFieldByValueCases ++ grouped "arity" 24 arityCases ++
  grouped "random" 30 (randomCases level seed) ++ grouped "higher" 24 higherCases ++ grouped "null" 8 nullCases ++ grouped "lambda" 12 lambdaCases ++ grouped "payload" 10 payloadCases ++
  grouped "payload-call" 2 payloadExprCases ++ grouped "each" 10 (eachCases ++ copiedCases) ++ grouped "declare" 10 declareCases ++ grouped "refused" 6 refusedForms ++
  grouped "same-name" 2 sameNameReads ++ grouped "same-name-call" 7 sameNameCalls ++ grouped "namespace" 9 namespaceCases ++ grouped "bound" 4 boundCases ++ grouped "reject" 3 rejectCases ++ grouped "example" 6 exampleCases ++ grouped "example-global" 1 globalExample

/-- 検証項目 -/
def item : Item := { id := "CM-CALL-04", minCases := 563, exec := batches }

-- `minCases` は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map fun (b : Batch) => b.cases.length).sum == item.minCases
-- 検査の名前は、重ならない
#guard (dedup ((batches .full 7).flatMap fun (b : Batch) => b.cases.map (·.name))).length == ((batches .full 7).map fun (b : Batch) => b.cases.length).sum

end CmVerify.Items.Cm.Call04
