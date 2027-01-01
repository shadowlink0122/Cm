import CmVerify.Items.Cm.Mem09.Extras
import CmVerify.Items.Cm.Mem09.Generics
import CmVerify.Items.Cm.Mem09.Proofs
import CmVerify.Str

/-!
# CM-MEM-09: ペイロード付きenumの配置（ペイロードの大きさごと、入れ子）

ペイロード付きのenumの大きさとアライメントが、文書の規則のとおりであることと、どの大きさのペイロードも、入れた値がそのまま取り出せて、隣のデータを壊さないことを確かめる。
意味論の定義は `CmVerify/Spec/Layout.lean` と `CmVerify/Spec/Layout/Enum.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-09.md` にある。

方法は、証明と、実行の照合である。

- 証明（`Proofs.lean`）: `__sizeof__` と `__alignof__` の値を返すだけの関数が、規則から求めた値を返す
- 実行の照合
  - enumごとの検査（`Checks.lean`）: 32個のenumについて、大きさと間隔、バイトの位置、構築と取り出し、入れ直し、置く場所ごとの読み書き
  - ジェネリックenum（`Generics.lean`）: 値が保たれること
  - 文書の例と、入れ子の置き場所（`Extras.lean`）
  - 今の `cm` で誤る形の検査は、検査ごとに別のまとまり（別のプログラム）にする
-/

namespace CmVerify.Items.Cm.Mem09

open CmVerify.Gen

/-- 並びを、2つずつの組に分ける -/
def pairs : List α → List (List α)
  | [] => []
  | [a] => [[a]]
  | a :: b :: rest => [a, b] :: pairs rest

/-- enumごとの検査のまとまり（1つのプログラムに、2つのenumを入れる） -/
def sumBatches : List Batch := (pairs sums).map fun es => { name := "-".intercalate (es.map (·.tag)), cases := es.flatMap casesOf }

/-- 今の `cm` で誤る形の検査 -/
def oddCases : List ExecCase := genericOdd ++ plainOdd

/-- 全てのまとまり（検査の量と種によらない） -/
def batches : List Batch :=
  sumBatches ++
  [ { name := "generic-small", cases := smallCases }, { name := "generic-big", cases := bigCases },
    { name := "example", cases := exampleCases ++ [orderControl] }, { name := "place", cases := placeCases ++ [tagCase, treeCase] } ] ++
  oddCases.map fun c => { name := "odd-" ++ c.name.replace "_" "-", cases := [c] }

/-- 全ての検査 -/
def allCases : List ExecCase := batches.flatMap (·.cases)

/-- 検証項目 -/
def item : Item := { id := "CM-MEM-09", minCases := 397, proof := proofCases, exec := fun _ _ => batches }

/-- 検査のソースの全ての行（組み込みのキーワードを除く） -/
def sourceLines (c : ExecCase) : List String :=
  (c.decls ++ c.body).flatMap fun l => (((l.replace "__sizeof__" "sizeof").replace "__alignof__" "alignof").splitOn "\n")

-- 最低の組み合わせの数は、証明の対象と検査の数の合計と同じである
#guard item.minCases == proofCases.length + allCases.length
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup (batches.map (·.name))).length == batches.length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !Str.hasSub l "__"
-- 期待する行は、1行以上あり、`#` で始まらない
#guard allCases.all fun c => !c.expect.isEmpty && c.expect.all fun l => !l.text.startsWith "#"
-- 全てのenumが、7つ以上の形の検査を持つ
#guard sums.all fun e => (casesOf e).length ≥ 7

end CmVerify.Items.Cm.Mem09
