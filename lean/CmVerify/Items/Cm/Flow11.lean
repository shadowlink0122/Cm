import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow11.Places
import CmVerify.Items.Cm.Flow11.Watch

/-!
# CM-FLOW-11 `must` で囲んだ代入が最適化で消えない

`must` の中の書き込みが、結果を使わないものでも行われることと、`must` で囲んでも文の意味が変わらないことを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `order_*`、`count_*`、`owner_*` | ポインタを通した書き込みが、1回ずつ、書いた順に行われること | `Watch.lean` |
| `keep_*`、`clear_*` | ローカル変数への書き込みが、関数の終わりまでに行われること | `Watch.lean` |
| `put_*` | 代入先の種類と、値の型の組み合わせ | `Places.lean` |
| `form_*` | `must` の中に書く文と、`must` を書く場所 | `Places.lean` |
| `example_*`、`other_*` | 文書の例と、表に入らないもの | `Places.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow11

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- `must` のブロックの数 -/
def musts (p : Prog) : Nat := ((p.fns.map fnText).map fun s => (s.splitOn "must {").length - 1).foldl (· + ·) 0

/-- 疑似乱数で作った関数のうち、`must` を2つ以上含むもの（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { early := true, loops := true, ternary := true, arms := true, switches := true, calls := true, defers := true, musts := true }
  let choose := fun (s n : Nat) => ((programs g "random" s (n * 4)).filter fun p => musts p ≥ 2).take n
  match level with
  | .quick => choose 20261231 40
  | .full => choose (20261231 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) (cSources : List (String × String) := []) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n, cSources }

def batches (level : Level) (seed : Nat) : List Batch :=
  let c := [("watch.c", watchSource)]
  grouped "order" 12 orderCases c ++ grouped "count" 8 countCases c ++ grouped "owner" 7 ownerCases c ++ grouped "keep" 17 keepCases c ++ grouped "clear" 10 clearCases c ++
  grouped "put" 13 putCases ++ grouped "form" 16 (formProgs.filterMap (·.toCase)) ++ grouped "example" 3 exampleCases [("thread.c", threadSource)] ++ grouped "other" 7 otherCases ++
  grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-11"
    minCases := 224
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard formProgs.all fun p => p.toCase.isSome
-- 疑似乱数で作った関数の数は、`quick` では40個である
#guard (randoms .quick 1).length == 40
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow11
