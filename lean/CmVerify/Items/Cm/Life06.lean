import CmVerify.Gen.Drop.Random
import CmVerify.Items.Cm.Life06.Defects
import CmVerify.Items.Cm.Life06.Examples
import CmVerify.Spec.Drop.Test

/-!
# CM-LIFE-06 デストラクタの回数と順序

デストラクタを持つ値が、どの経路でも、ちょうど1回だけ、文書の定める時点と順序で破棄されることを確かめる。
デストラクタは、値の番号を出力するだけにして、本体の行の間に破棄の行がどう並ぶかを照合する。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | チュートリアルの例 | `Life06/Examples.lean` |
| `<場面>_<型>` | 11個の場面と、20個の型（`Gen/Drop/Types.lean`） | `Life06/Scenes.lean` |
| `temp_*`、`param_*`、`return_*`、`place_*`、`enum_*`、`build_*`、`copy_*`、`attempt_*` など | 形ごとの検査 | `Life06/Forms.lean` |
| `route_<作り方>_<使い方>`、`position_*`、`arm_*`、`chain_*`、`built_*` | 一時の値の作り方と、書く場所 | `Life06/Routes.lean` |
| `home_*`、`member_*` | 本体の置き場所と、自分のフィールドの操作 | `Life06/Homes.lean` |
| `show_*`、`generic_*`、`kept_*` | インターフェース型の変数、ジェネリック関数の引数、破棄しない値 | `Life06/Kept.lean` |
| `array_*`、`update_*`、`question_*`、`part_*`、`operand_*`、`result_*`、`operator_*`、`rebind_*`、`nested_*`、`literal_*`、`payload_*`、`exit_*`、`global_*` | 今の `cm` で誤る形 | `Life06/Defects.lean` |
| `random_*` | 疑似乱数で作った関数 | `Gen/Drop/Random.lean` |

期待する行は、`CmVerify/Spec/Drop.lean` の評価器で求める。
意味論の言語で書けない形だけは、期待する行を直接書く（`raw`）。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Gen.Drop.Forms

/-- 疑似乱数で作った関数の検査 -/
def randomCases (level : Level) (seed : Nat) : List ExecCase := Gen.Drop.Random.cases (if level == .full then 400 else 40) seed

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "example", cases := exampleCases }] ++ grouped "scene" 20 sceneCases ++ grouped "form" 12 formCases ++ grouped "route" 40 routeCases ++
  [{ name := "position", cases := positionCases }, { name := "chain", cases := chainCases }, { name := "home", cases := homeCases }, { name := "member", cases := memberCases },
    { name := "show", cases := showCases }, { name := "generic", cases := genericCases }, { name := "kept", cases := keptCases }, { name := "defect", cases := defectCases }] ++
  grouped "alone" 1 aloneCases ++ grouped "random" 8 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-06"
    minCases := 519
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard (batches .full 2).flatMap (·.cases.map (·.name)) |> fun ns => (dedup ns).length == ns.length
-- 期待する行を定められなかった検査は無い
#guard (batches .full 2).all (·.cases.all (!·.expect.isEmpty))

end CmVerify.Items.Cm.Life06
