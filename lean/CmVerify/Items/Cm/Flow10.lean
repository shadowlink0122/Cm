import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow10.Owners
import CmVerify.Items.Cm.Flow10.Paths
import CmVerify.Items.Cm.Flow10.Special

/-!
# CM-FLOW-10 `return` の無い経路の戻り値

戻り値の型が `void` でない関数で、`return` を実行せずに末尾へ到達したときに、戻り値が型ごとのゼロ値になることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | 文書の例 | `Special.lean` |
| `function_*`、`empty_*`、`loop_*`、`method_*`、`interface_*`、`generic_*`、`lambda_*`、`receive_*` | 戻り値の型と、関数の種類、戻り値の受け取り方の組み合わせ | `Owners.lean` |
| `path_*`、`after_*`、`use_*` | 末尾へ到達する経路の形と、戻り値を使う場所（`int` だけで書けるもの） | `Paths.lean` |
| `main_*`、`string_*`、`drop_*`、`derived_*`、`generic_slice_*`、`higher_*`、`operator_*`、`large_*`、`other_*`、`function_pointer_*` | 表に入らないもの | `Special.lean` |
| `random_*` | 疑似乱数で作った関数から、最後の `return` を除いたもの | このファイル |
-/

namespace CmVerify.Items.Cm.Flow10

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 呼び出す関数の本体から、直下の `return` を除く -/
def leakEnd (p : Prog) : Prog :=
  { p with fns := p.fns.map fun f => if f.name == p.entry then { f with body := f.body.filter fun s => match s with | .ret _ => false | _ => true } else f }

/-- 末尾へ到達する呼び出しと、`0` でない値を返す呼び出しの両方があるかどうか -/
def mixed (p : Prog) : Bool :=
  match p.outcomes with
  | some (outs, _) => outs.any (·.getLast? == some "= 0") && outs.any (·.getLast? != some "= 0")
  | none => false

/-- 疑似乱数で作った関数から、最後の `return` を除いたもの（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { early := true, loops := true, ternary := true, arms := true, switches := true, calls := true, defers := true }
  let choose := fun (s n : Nat) => (((programs g "random" s (n * 8)).map leakEnd).filter mixed).take n
  match level with
  | .quick => choose 20261230 40
  | .full => choose (20261230 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 小さい言語で書いた検査 -/
def scenes : List (String × Nat × List Prog) := [("path", 15, pathProgs), ("after", 12, afterProgs), ("use", 13, useProgs)]

/-- 型の表に入らない検査 -/
def specials : List (String × List ExecCase) := [
  ("main", mainCases), ("string", stringCases), ("drop", dropCases), ("derived", derivedCases), ("higher", higherCases), ("operator", operatorCases), ("large", largeCases), ("other", otherCases)]

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "examples", cases := exampleCases }] ++ ownerCases.flatMap (fun (name, cs) => grouped name 17 cs) ++
  scenes.flatMap (fun (name, n, ps) => grouped name n (ps.filterMap (·.toCase))) ++ specials.map (fun (name, cs) => { name, cases := cs }) ++
  -- 今の `cm` では異常終了する検査があるので、1つずつ別のプログラムにする
  grouped "function-pointer" 1 functionPointerCases ++ grouped "generic-slice" 1 genericSliceCases ++ grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-10"
    minCases := 584
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (scenes.flatMap (·.2.2)).all fun p => p.toCase.isSome
-- 手で書いたプログラムは、どれも、末尾へ到達する関数を含む
#guard (pathProgs ++ afterProgs).all mixed
-- 疑似乱数で作った関数の数は、`quick` では40個である
#guard (randoms .quick 1).length == 40
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow10
