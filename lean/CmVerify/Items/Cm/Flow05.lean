import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow05.Heads
import CmVerify.Items.Cm.Flow05.Nested
import CmVerify.Items.Cm.Flow05.Once
import CmVerify.Items.Cm.Flow05.Patterns
import CmVerify.Items.Cm.Flow05.Places
import CmVerify.Items.Cm.Flow05.Receivers
import CmVerify.Items.Cm.Flow05.Refused
import CmVerify.Str

/-!
# CM-FLOW-05 式形式の `match`

値を返す `match` が、アームを上から順に調べて最初に一致したアームの値になること、判別式を1回だけ評価すること、選ばれなかったアームの式を評価しないことを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | チュートリアルと仕様書の例 | `Refused.lean` |
| `<型>_<場所>` | アームの値の型と、`match` を書く場所 | `Places.lean` |
| `by_*` | 判別式の型と、パターンの種類 | `Heads.lean` |
| `order_*` | アームとガードを調べる順 | `Once.lean` |
| `call_*`、`later_*`、`ternary_*`、`inside_*`、`plain_*` | 判別式を評価する回数と、束縛の値 | `Once.lean` |
| `arms_*` | アームの数 | `Once.lean` |
| `step_*`、`method_*` | `++` を含む判別式と、`Option` と `Result` のメソッドのレシーバ | `Receivers.lean` |
| `refused_*` | コンパイルエラーになる形 | `Refused.lean` |
| `refused_name_*`、`accepted_name_*`、`alias_*`、`own_*`、`undecided_*` | パターンに書く名前とリテラル | `Patterns.lean` |
| `undecided_nested_*`、`nested_block_*` | アームの値の中に書いた `match` | `Nested.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 関数のソースのうち、式形式の `match` を含む行の数 -/
def selectLines (p : Prog) : Nat := ((p.fns.flatMap fun f => (fnText f).splitOn "\n").filter (Str.hasSub · "match (")).length

/-- 疑似乱数で作る関数のうち、式形式の `match` を2つ以上の行に含むもの（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { selects := true, ternary := true, early := true, loops := true }
  let choose := fun (s n : Nat) => ((programs g "random" s (n * 3)).filter (selectLines · ≥ 2)).take n
  match level with
  | .quick => choose 20261228 40
  | .full => choose (20261228 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 小さい言語で書いた検査（アームの多いものは、コンパイルに時間がかかるので、1つずつ別のプログラムにする） -/
def scenes : List (String × Nat × List Prog) :=
  [("order", 8, orderScenes), ("calls", 12, callScenes), ("later", 6, laterScenes ++ ternaryScenes), ("inside", 16, insideScenes ++ plainScenes), ("arms", 1, armsScenes)]

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "examples", cases := exampleCases }] ++ grouped "places" 26 placeCases ++ [{ name := "others", cases := otherCases }] ++ grouped "heads" 13 dialCases ++
  scenes.flatMap (fun (name, n, ps) => grouped name n (ps.filterMap (·.toCase))) ++
  [{ name := "steps", cases := stepCases }, { name := "methods", cases := methodCases ++ methodStepCases }, { name := "methods-inside", cases := methodInsideCases },
    { name := "refused", cases := refusedCases }] ++
  grouped "names" 13 nameCases ++ grouped "aliases" 1 aliasCases ++ grouped "own" 1 ownCases ++
  grouped "nested-block" 1 nestedBlocks ++ [{ name := "names-refused", cases := nameRefusals ++ mixedCases ++ nestedCases }] ++
  grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-05"
    minCases := 393
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (scenes.flatMap (·.2.2)).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow05
