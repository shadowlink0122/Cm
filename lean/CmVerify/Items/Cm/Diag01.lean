import CmVerify.Items.Cm.Diag01.Places
import CmVerify.Items.Cm.Diag01.Rules
import CmVerify.Gen.Basic

/-!
# CM-DIAG-01 文書がコンパイルエラーと定めている書き方を拒否する

決まりに反する形と、1か所だけを直した正しい形を対にして、反する形だけが拒否されることを、実行の照合で確かめる。

| 検査の名前（`reject_` と `accept_` の後） | 変えるもの | ファイル |
|---|---|---|
| 場所と型の名前 | 合わない型の値を書く場所（22か所）と、型の組 | `Places.lean` |
| `again_`、`twice_` | 見えている変数と同じ名前の宣言 | `Names.lean` |
| `outside_`、`later_`、`sibling_`、`hidden_`、`before_` | 名前の有効範囲 | `Names.lean` |
| `const_`、`compare_`、`payload_`、`literal_`、`field_`、`case_`、`iterator_`、`constexpr_` | 書き方の決まり | `Rules.lean` |
| `base_`（`accept_` だけ） | リテラル型の値を使う演算と文 | `Rules.lean` |
-/

namespace CmVerify.Items.Cm.Diag01

open CmVerify.Gen

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 正しい形はまとめて動かし、反する形は別にまとめる（反する形は、1件ずつコンパイルする） -/
def paired (name : String) (cs : List ExecCase) : List Batch :=
  let (right, wrong) := cs.partition (·.ending == .normal)
  grouped name 20 right ++ [{ name := s!"{name}-refused", cases := wrong }]

def batches (_ : Level) (_ : Nat) : List Batch := placeBatches ++ paired "name" nameCases ++ paired "rule" ruleCases

def item : Item :=
  { id := "CM-DIAG-01"
    minCases := 1586
    exec := batches }

-- 最低の組み合わせの数は、検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Diag01
