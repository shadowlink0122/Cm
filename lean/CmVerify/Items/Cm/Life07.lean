import CmVerify.Items.Cm.Life07.Elems
import CmVerify.Items.Cm.Life07.Forms
import CmVerify.Items.Cm.Life07.Places
import CmVerify.Str

/-!
# CM-LIFE-07 スライスの再代入と長さ

`xs = …` の後のスライスの長さと中身が、右辺の値と一致することを、実行して確かめる。

- 期待値は、スライスの変数の意味論（`CmVerify/Spec/Reassign.lean`）で求める
- 要素の型ごとの検査は `Life07/Elems.lean`、前の状態と置く場所の検査は `Life07/Places.lean`、式と文の形の検査は `Life07/Forms.lean` にある
- 要素の型と値の作り方は `Life07/Kinds.lean`、操作の列からCmの文と期待する行を作る関数は `Life07/Script.lean` にある
- 今の `cm` で異常終了するか、他のデータを壊す検査は、巻き込みを避けるために、1件ずつ別のプログラムにする
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen

/-- 並びを、2つずつの組に分ける -/
def pairs : List α → List (List α)
  | [] => []
  | [a] => [[a]]
  | a :: b :: rest => [a, b] :: pairs rest

/-- 要素の型ごとの検査のまとまり（1つのプログラムに、2つの型を入れる） -/
def kindBatches : List Batch := (pairs kinds).map fun ks => { name := "-".intercalate (ks.map (·.tag)), cases := ks.flatMap kindCases }

/-- 検査1つだけのまとまり（ファイル名は、検査の名前の `_` を `-` にする） -/
def single (c : ExecCase) : Batch := { name := c.name.map fun x => if x == '_' then '-' else x, cases := [c] }

/-- 検査のまとまりの一覧 -/
def batches : List Batch := kindBatches ++
  [ { name := "before", cases := befores.flatMap beforeCases }, { name := "places-long", cases := placeCases long places },
    { name := "places-named", cases := placeCases named namedPlaces }, { name := "forms", cases := formCases },
    { name := "flows", cases := flowCases ++ useCases } ] ++ oddCases.map single

/-- 検証項目 -/
def item : Item := { id := "CM-LIFE-07", minCases := 400, exec := fun _ _ => batches }

/-- 全ての検査 -/
def allCases : List ExecCase := batches.flatMap (·.cases)

-- 検査とまとまりの名前は重ならない
#guard allCases.length == item.minCases && (allCases.map (·.name)).eraseDups.length == allCases.length
#guard (batches.map (·.name)).eraseDups.length == batches.length
-- 規定しない操作（中身が決まらないスライスの出力）の目印は、期待する行に無い
#guard allCases.all fun c => !c.expect.isEmpty && c.expect.all fun l => match l with | .exact s => s != "@" && !s.startsWith "#" | _ => false
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"

end CmVerify.Items.Cm.Life07
