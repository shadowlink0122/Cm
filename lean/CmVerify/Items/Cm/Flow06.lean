import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow06.Effects
import CmVerify.Items.Cm.Flow06.Places
import CmVerify.Items.Cm.Flow06.Trees

/-!
# CM-FLOW-06 `&&`、`||`、三項演算子の右側の副作用

`&&` と `||` の右側と、三項演算子の選ばれなかった枝が、評価されないこと、評価するはずのものは1回だけ評価されることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `tree_*` | 葉が4つまでの、3つの演算子の全ての組み合わせ | `Trees.lean` |
| `deep_*` | 項の多い `&&` と `||` の連鎖 | `Trees.lean` |
| `at_*` | 式を書く場所 | `Places.lean` |
| `type_*` | 三項演算子の枝の値の型 | `Places.lean` |
| `effect_*` | 右側と枝に書く、副作用の種類 | `Effects.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow06

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 疑似乱数で作る関数（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { calls := true, ternary := true, early := true, loops := true }
  match level with
  | .quick => programs g "random" 20261229 40
  | .full => programs g "random" (20261229 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

def batches (level : Level) (seed : Nat) : List Batch :=
  grouped "trees" 16 (treeProgs.filterMap (·.toCase)) ++ grouped "deep" 2 (deepProgs.filterMap (·.toCase)) ++ grouped "places" 14 placeCases ++ grouped "types" 13 typeCases ++ [{ name := "effects", cases := effectCases },
    { name := "options", cases := optionCases }] ++ grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-06"
    minCases := 171
    exec := batches }

-- 小さい言語で書いた検査は、全て評価できる
#guard (treeProgs ++ deepProgs).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow06
