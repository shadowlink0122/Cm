import CmVerify.Gen.Drop.Random
import CmVerify.Items.Cm.Life05.Callees
import CmVerify.Items.Cm.Life05.Defects
import CmVerify.Items.Cm.Life05.Examples
import CmVerify.Items.Cm.Life05.Frames
import CmVerify.Items.Cm.Life05.Places
import CmVerify.Items.Cm.Life05.Rejects
import CmVerify.Items.Cm.Life05.Rules
import CmVerify.Items.Cm.Life05.Values
import CmVerify.Spec.Drop.Test
import CmVerify.Spec.Move.Test

/-!
# `CM-LIFE-05`: `move` の後の状態と、条件の分岐の中の `move`

`move` した値が移動先で1回だけ破棄されること、取り出した場所にゼロ値が残ること、分岐の中で `move` したときに、どの経路でも値が1回だけ破棄されることを、実行の照合で確かめる。
`move` した変数の使用など、規則に反するプログラムがコンパイルエラーになることも確かめる。

破棄の行は、`CmVerify/Spec/Drop.lean` の意味論で求める。
使い方の規則は、`CmVerify/Spec/Move.lean` にある。
検証項目の説明は、`docs/design/v0.18.0/lean-items/cm-life-05.md` にある。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | 文書の例 | `Life05/Examples.lean` |
| `hit_*`、`miss_*`、`loop_*` | 分岐、ブロック、ループの中の `move` | `Life05/Frames.lean` |
| `callee_*` と、`hit_*`、`miss_*` の一部 | 値を受け取る関数の種類と、残りの移動先 | `Life05/Callees.lean` |
| `part_*`、`pointer_*`、`field_*`、`elem_*`、`deep_*`、`refill_*`、`index_*`、`self_field*`、`binding_*` | 値の一部の取り出し | `Life05/Places.lean` |
| `value_*`、`convert_*` | デストラクタの無い値と、型の変換 | `Life05/Values.lean` |
| `rule_*` | 操作の並びから作る、使い方の規則 | `Life05/Rules.lean` |
| `accept_*`、`reject_*` | 書き方と使い方ごとの、使い方の規則 | `Life05/Rejects.lean` |
| `deref_*`、`self_move*`、`global_not_called` と、`reject_*` の一部 | 今の `cm` で誤る形 | `Life05/Defects.lean` |
| `random_*` | 疑似乱数で作った関数 | `Gen/Drop/Random.lean` |
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Gen.Drop.Forms

/-- 疑似乱数で作った関数の検査（内側のブロックと分岐の中の `move` を含む） -/
def randomCases (level : Level) (seed : Nat) : List ExecCase := Gen.Drop.Random.cases (if level == .full then 300 else 30) seed true

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "example", cases := exampleCases }, { name := "example-reject", cases := exampleRejects }] ++ frameBatches ++ calleeBatches ++ placeBatches ++ valueBatches ++ ruleBatches ++ rejectBatches ++ defectBatches ++
  grouped "random" 8 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-05"
    minCases := 775
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard (batches .full 2).flatMap (·.cases.map (·.name)) |> fun ns => (dedup ns).length == ns.length
-- 受理される検査で、期待する行を定められなかったものは無い
#guard (batches .full 2).all fun b => b.cases.all fun c => !c.expect.isEmpty || (match c.ending with | .reject _ => true | _ => false)

end CmVerify.Items.Cm.Life05
