import CmVerify.Items.Cm.Life02.Random
import CmVerify.Items.Cm.Life02.Special

/-!
# CM-LIFE-02 ループの反復ごとの初期化

ループの本体の中で宣言した変数が、反復ごとに、初期化子の値（書いていないときは、型のゼロ値）で始まることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `bare_*`、`given_*`、`maybe_*` | 型とループの書き方の組み合わせ（初期化子が無いもの、あるもの、ある反復でだけ値を書くもの） | `Loops.lean` |
| `method_*`、`again_*`、`layers_*`、`generic_*`、`lambda_*` | ループを置く場所 | `Uses.lean` |
| `keep_*`、`address_*`、`omitted_*`、`made_*`、`copied_*`、`loop_variable_*` | 反復ごとの変数の使い方 | `Uses.lean` |
| `from_*`、`partial_*`、`count_*`、`literal_*` など | 反復の番号から決まる初期化子、一部にだけ値を書く本体、反復の回数など | `Special.lean` |
| `random_*` | 疑似乱数で作った型 | `Random.lean` |

期待値は、`CmVerify/Spec/Iteration.lean` の定義から求める。
-/

namespace CmVerify.Items.Cm.Life02

open CmVerify.Gen
open CmVerify.Gen.Zero

def batches (level : Level) (seed : Nat) : List Batch :=
  grouped "bare" 12 (loopCases bareCase) ++ grouped "given" 12 (loopCases givenCase) ++ grouped "maybe" 12 (maybeKinds.map maybeCase) ++
  grouped "place" 12 placeCases ++ grouped "lambda" 12 lambdaCases ++ grouped "use" 12 useCases ++
  grouped "from" 11 fromCases ++ grouped "partial" 8 partialCases ++ grouped "count" 10 countCases ++ grouped "literal" 7 literalCases ++ grouped "shape" 9 shapeCases ++
  grouped "random" 6 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-02"
    minCases := 688
    exec := batches }

-- `for` では全ての型を、ほかの8つの書き方では代表の型を確かめる
#guard loops.length == 9 && (loopCases bareCase).length == kinds.length + 8 * mainKinds.length
-- どのループも、2回以上反復する
#guard loops.all fun l => l.order.length ≥ 2
-- 疑似乱数で作った型の検査は、全てのループの書き方を使う
#guard loops.all fun l => (randomCases .quick 1).any fun c => c.name.startsWith s!"random_{l.name}_"
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Life02
