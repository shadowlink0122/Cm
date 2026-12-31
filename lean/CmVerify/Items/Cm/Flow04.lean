import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow04.Arms
import CmVerify.Items.Cm.Flow04.Heads
import CmVerify.Items.Cm.Flow04.Patterns
import CmVerify.Items.Cm.Flow04.Refused
import CmVerify.Str

/-!
# CM-FLOW-04 `match` 文

文として書いた `match` が、アームを上から順に調べて最初に一致したアームだけを実行すること、束縛した名前に正しい値が入ること、判別式を1回だけ評価することを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | チュートリアルの例 | `Examples.lean` |
| `by_*` | 判別する値の型と、パターンの種類 | `Heads.lean` |
| `bind_*` | 束縛する値の型と、束縛する場所 | `Heads.lean` |
| `order_*` | アームとガードを調べる順 | `Arms.lean` |
| `body_*` | アームの本体に書く文 | `Arms.lean` |
| `once_*` | 判別式を評価する回数 | `Arms.lean` |
| `keep_*`、`change_*` | 判別式の元になった変数を、ガードが書き換えるもの | `Arms.lean` |
| `arms_*` | アームの数 | `Arms.lean` |
| `place_*` | `match` を書く場所 | `Arms.lean` |
| `refused_*`、`accepted_*` | コンパイルエラーになる形と、名前の規則 | `Refused.lean` |
| `refused_pattern_*`、`accepted_pattern_*` | パターンの1か所だけが違う、誤った形と正しい形の対 | `Patterns.lean` |
| `alias_*`、`own_*` | 別名のenumと、組み込みの名前で自分で宣言したenum | `Patterns.lean` |
| `undecided_*` | 浮動小数の値と整数のパターンの組と、その逆（拒否してもよい） | `Patterns.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow04

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 関数のソースのうち、`match` の文の行の数 -/
def matchLines (p : Prog) : Nat := ((p.fns.flatMap fun f => (fnText f).splitOn "\n").filter (Str.hasSub · "match (")).length

/-- 疑似乱数で作った関数から、`match` の多いものを選ぶ（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { arms := true, loops := true, early := true, ternary := true, calls := true }
  let choose := fun (s n : Nat) => ((programs g "random" s (n * 6)).mergeSort fun p q => matchLines p ≥ matchLines q).take n
  match level with
  | .quick => choose 20261227 40
  | .full => choose (20261227 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 小さい言語で書いた検査（アームの多いものは、コンパイルに時間がかかるので、1つずつ別のプログラムにする） -/
def scenes : List (String × Nat × List Prog) :=
  [("order", 11, orderScenes), ("body", 10, bodyScenes), ("once", 8, onceScenes), ("keep", 8, keepScenes ++ changeScenes), ("places", 10, placeScenes), ("arms", 1, armsScenes)]

def batches (level : Level) (seed : Nat) : List Batch :=
  exampleGroups.zipIdx.map (fun (cs, i) => { name := s!"examples-{i + 1}", cases := cs }) ++ grouped "heads" 13 dialCases ++ grouped "binds" 20 bindCases ++
  -- 今の `cm` ではコンパイルできない検査は、1つずつ別のプログラムにする
  [{ name := "functions-bound", cases := functionCases ++ nestedCases }, { name := "function-guard", cases := functionGuardCases },
    { name := "nested-struct", cases := nestedStructCases }, { name := "enum-or", cases := enumOrCases }] ++
  scenes.flatMap (fun (name, n, ps) => grouped name n (ps.filterMap (·.toCase))) ++
  [{ name := "steps", cases := stepCases }, { name := "changes", cases := writtenChanges }, { name := "functions", cases := placeCases }, { name := "names", cases := acceptedCases ++ refusedCases },
    { name := "patterns", cases := patternCases ++ patternRefusals }] ++
  grouped "alias" 1 aliasCases ++ grouped "own" 1 ownCases ++ grouped "mixed" 1 mixedCases ++
  grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-04"
    minCases := 380
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (scenes.flatMap (·.2.2)).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 疑似乱数で作った関数は、どれも `match` を含む
#guard (randoms .quick 1).all fun p => matchLines p ≥ 1
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow04
