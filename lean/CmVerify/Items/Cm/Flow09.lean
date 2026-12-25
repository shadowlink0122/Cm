import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow09.Forms
import CmVerify.Items.Cm.Flow09.Places
import CmVerify.Items.Cm.Flow09.Refused
import CmVerify.Items.Cm.Flow09.Values
import CmVerify.Str

/-!
# CM-FLOW-09 `?` 演算子による途中での復帰

`?` を付けた式が、`Ok` か `Some` なら中の値になり、`Err` か `None` なら、囲む関数からそのまま復帰することを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | チュートリアルの例 | `Forms.lean` |
| `take_*` | 取り出す値の型 | `Values.lean` |
| `fail_*` | 呼び出し元へ渡す失敗の値の型 | `Values.lean` |
| `carry_*`、`none_*` | 値の型の大きさの組み合わせ | `Values.lean` |
| `at_*` | `?` を書く場所（`int` だけで書けるもの） | `Places.lean` |
| `stop_*` | 入れ子のブロックの中から復帰するもの | `Places.lean` |
| `chain_*` | 続けて書いた `?` と、何段もの関数 | `Places.lean` |
| `use_*` | `?` を書く場所（他の型を使うもの） | `Forms.lean` |
| `from_*` | `?` を付ける式 | `Forms.lean` |
| `owner_*` | `?` を書く関数の種類 | `Forms.lean` |
| `own_*` | 自分で定義した `Option` と `Result` | `Forms.lean` |
| `after_*`、`enclosed_*` | `?` の直後に、式の始まりにもなる記号を書くもの | `Forms.lean` |
| `refused_*` | コンパイルエラーになる形 | `Refused.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow09

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 関数のソースのうち、`?` の数 -/
def attemptMarks (p : Prog) : Nat := (p.fns.map fun f => ((fnText f).splitOn ")?").length - 1).foldl (· + ·) 0

/-- 疑似乱数で作った関数から、`?` の多いものを選ぶ（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { attempts := true, early := true, loops := true, ternary := true, arms := true, switches := true, calls := true }
  let choose := fun (s n : Nat) => ((programs g "random" s (n * 4)).mergeSort fun p q => attemptMarks p ≥ attemptMarks q).take n
  match level with
  | .quick => choose 20261228 40
  | .full => choose (20261228 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 小さい言語で書いた検査 -/
def scenes : List (String × Nat × List Prog) := [("at", 16, atProgs), ("stop", 10, stopProgs), ("chain", 5, chainProgs)]

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "examples", cases := exampleCases }] ++ grouped "take" 15 takeCases ++ [{ name := "fail", cases := failCases }] ++ grouped "carry" 16 carryCases ++ [{ name := "none", cases := noneCases }] ++
  scenes.flatMap (fun (name, n, ps) => grouped name n (ps.filterMap (·.toCase))) ++
  grouped "use" 16 (useCases ++ operatorCases) ++ [{ name := "from", cases := fromCases }, { name := "owner", cases := ownerCases }, { name := "enclosed", cases := enclosedCases }] ++
  -- 名前の重なるenumを定義する検査と、今の `cm` ではコンパイルできない検査は、1つずつ別のプログラムにする
  grouped "own" 1 ownCases ++ grouped "after" 1 afterCases ++ [{ name := "refused", cases := refusedCases ++ refusedErrorCases }] ++
  grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-09"
    minCases := 370
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (scenes.flatMap (·.2.2)).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 疑似乱数で作った関数は、どれも `?` を2つ以上含む
#guard (randoms .quick 1).all fun p => attemptMarks p ≥ 2
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow09
