import CmVerify.Items.Cm.Life09Kept.Assign
import CmVerify.Items.Cm.Life09Kept.Names
import CmVerify.Items.Cm.Life09Kept.Reset
import CmVerify.Items.Cm.Life09Kept.Temps

/-!
# CM-LIFE-09 への追加: 使っている文字列は、解放されない

`docs/architecture/memory/drop-and-ownership.md` は、文の一時の値と、代入し直す前の文字列を、どこからも使われていないときだけ解放すると定めている。
文字列をほかの場所に残してから、同じ変数へもう一度代入し、残した文字列の内容が変わらないことを確かめる。

| 名前の始まり | 形 |
|---|---|
| `kept_<場所>_` | 変数の場所（13種類）と、値を残す形（14種類） |
| `kept_<場所>_by_` | 変数を読む関数を呼んで、その中で値を残す形（15種類） |
| `kept_ways_` | グローバル変数への代入の形（1つ目と2つ目の、8種類ずつの組） |
| `kept_reset_` | 2つの代入の間に、呼んだ関数が変数の値を変える |
| `kept_flow_` | 2つ目の代入を、分岐、ループ、関数、メソッドの中に書く |
| `kept_temp_` | 名前の無い文字列を、変数へ入れるか、関数やメソッドへ渡して残す |
| `kept_named_`、`kept_given_`、`kept_passed_` | 文字列を返す関数と、受け取って残す関数の名前（`to_string` などの、ランタイムの関数に似た名前を含む） |
-/

namespace CmVerify.Items.Cm.Life09Kept

/-- 検査の多い並びは、`n` 件ずつのまとまりに分ける -/
def chunks (n : Nat) (cs : List ExecCase) : List (List ExecCase) :=
  (List.range ((cs.length + n - 1) / n)).map fun i => (cs.drop (i * n)).take n

def groups : List (String × List ExecCase) := [
  ("kept-direct", directCases), ("kept-call", callCases), ("kept-ways", wayCases), ("kept-reset", resetCases), ("kept-flow", flowCases),
  ("kept-temp", tempCases), ("kept-named", namedCases), ("kept-given", givenCases), ("kept-passed", passedCases) ]

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  groups.flatMap fun (name, cases) => (chunks 96 cases).zipIdx.map fun (cs, i) => { name := s!"{name}-{i}", cases := cs }

def cases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item := { id := "CM-LIFE-09", minCases := 1032, exec := batches }

#guard item.minCases == cases.length
#guard (groups.map (·.2.length)).foldl (· + ·) 0 == item.minCases
#guard (Gen.dedup (cases.map (·.name))).length == cases.length

end CmVerify.Items.Cm.Life09Kept
