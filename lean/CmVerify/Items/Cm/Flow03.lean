import CmVerify.Items.Cm.Flow03.Known
import CmVerify.Items.Cm.Flow03.Texts
import CmVerify.Spec.Switch.Test

/-!
# CM-FLOW-03 `switch`

`switch` が、当たる `case` の枝だけを実行し、どれにも当たらなければ `else` の枝を実行することを確かめる。

- どの枝を選ぶかの定義は `Spec/Switch.lean` にある（`case` を書いた順に調べて、最初に当たったものを選ぶ）
- 全ての入力についての証明（`Flow03/Forms.lean` の `passProof`）と、実行の照合の両方で確かめる
- `case` の並びの表は `Flow03/Tables.lean`、枝の形は `Flow03/Forms.lean` にある
- 判別する値の出どころと `switch` を置く場所は `Flow03/Values.lean`、enumと文字列と文書の例は `Flow03/Names.lean` にある
- 判別する文字列の、値の型の書き方と、値を読む式は `Flow03/Texts.lean` にある
- 今の `cm` で誤る形は `Flow03/Known.lean` にある
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen

/-- `n` 件ずつに分ける -/
def pieces (n : Nat) (xs : List α) : List (List α) :=
  (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/-- 検査の並びを、`n` 件ずつのまとまりにする -/
def batchesOf (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (pieces n cs).zipIdx.map fun (xs, i) => { name := s!"{name}-{i + 1}", cases := xs }

/-- まとまりの全て -/
def batches : List Batch :=
  batchesOf "type" 14 typeCases ++ batchesOf "form" 16 formCases ++ batchesOf "place" 16 placeAll ++
  batchesOf "many" 6 manyCases ++ batchesOf "name" 16 (enumCases ++ textCases) ++
  -- 例は、同じ名前のenumを違う形で宣言するので、1件ずつ別のプログラムにする
  batchesOf "example" 1 exampleCases ++ batchesOf "reject" 1 rejectCases ++
  batchesOf "const" 16 constCases ++ batchesOf "range" 16 (edgeCases ++ wideCases ++ crossCases) ++
  -- コンパイルできない形は、1件ずつ別のプログラムにする
  batchesOf "negative" 1 negativeCases ++
  batchesOf "beyond" 16 beyondCases ++ batchesOf "text-or" 16 textOrCases ++
  batchesOf "text-from" 16 (textFromCases.filter (!textFromAlone ·)) ++ batchesOf "text-kind" 1 (textFromCases.filter textFromAlone)

def item : Item :=
  { id := "CM-FLOW-03"
    minCases := 479
    proof := proofs
    exec := fun _ _ => batches }

#guard proofs.length + (batches.map (·.cases.length)).foldl (· + ·) 0 == item.minCases

end CmVerify.Items.Cm.Flow03
