import CmVerify.Items.Cm.Builtin01.Extras
import CmVerify.Str

/-!
# CM-BUILTIN-01: スライスの組み込みメソッド（要素の型ごと）

スライスと固定長配列の、関数を受け取らない組み込みメソッドの結果が、要素の型ごとに、文書の定めるとおりになることを確かめる。
意味論の定義は `CmVerify/Spec/SliceOps.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-01.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 値を比べられる15個の要素の型の検査と、集約の型など10個の要素の型の検査（`Script.lean`。値の表は `Gen/Elements.lean` にある）
- 要素の型の表に入らない検査と、今の `cm` で誤る形の検査（`Extras.lean`）
-/

namespace CmVerify.Items.Cm.Builtin01

open CmVerify.Gen
open CmVerify.Gen.Elements

/-- 並びを、2つずつの組に分ける -/
def pairs : List α → List (List α)
  | [] => []
  | [a] => [[a]]
  | a :: b :: rest => [a, b] :: pairs rest

/-- 要素の型ごとの検査のまとまり（1つのプログラムに、2つの型を入れる） -/
def kindBatches : List Batch :=
  (pairs scalars).map (fun ks => { name := "-".intercalate (ks.map (·.tag)), cases := ks.flatMap scalarCases }) ++
    (pairs groups).map fun ks => { name := "-".intercalate (ks.map (·.tag)), cases := ks.flatMap groupCases }

/-- 要素の型の表に入らない検査のまとまり -/
def extraBatches : List Batch := [
  { name := "receiver", cases := receiverCases long ++ [literalReceiver, chainCase long] },
  { name := "chain-string", cases := (receiverCases text).filter (["receiver_result_string", "receiver_field_string", "receiver_element_string"].contains ·.name) ++ [chainCase text] },
  { name := "large", cases := [tiny, int, usize].map lengthCase ++ [tiny, int, usize].map growCase ++ [growCase text] },
  { name := "own", cases := scalars.map (ownCase · true) },
  { name := "own-group", cases := groups.map (ownCase · false) },
  { name := "idiom", cases := [long, utiny, double].flatMap (fun k => [stackCase k, usesCase k]) ++ queueCases },
  { name := "idiom-string", cases := [stackCase text, usesCase text] },
  { name := "example", cases := exampleCases ++ [dimCase, getCase long, getCase text] },
  { name := "alias", cases := aliasCases ++ rowEnds ++ toneCases },
  { name := "reject", cases := rejectCases }]

/-- 今の `cm` で誤る形の検査（1件ずつ別のプログラムにする） -/
def oddBatches : List Batch := oddCases.map fun c => { name := "odd-" ++ c.name.map fun x => if x == '_' then '-' else x, cases := [c] }

def randomBatches (level : Level) (seed : Nat) : List Batch :=
  let cs := (List.range (randomCount level)).map (randomCase seed)
  (List.range ((cs.length + 14) / 15)).map fun i => { name := s!"random-{i}", cases := (cs.drop (i * 15)).take 15 }

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "CM-BUILTIN-01", minCases := 434, exec := fun level seed => kindBatches ++ extraBatches ++ oddBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length == item.minCases && (item.exec .quick 1).length ≤ 60
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 値を定めない操作の目印は無く、コンパイルエラーを期待する検査の他は、1行以上を出力する（疑似乱数の検査は、別の種でも確かめる）
#guard ((item.exec .quick 1 ++ randomBatches .full 2).flatMap (·.cases)).all fun c =>
  (!c.expect.isEmpty || c.name.startsWith "reject_") && c.expect.all fun l => l.text != "@" && !l.text.startsWith "#"
-- 今のコンパイラで誤る形の検査は、1つのまとまりに1つだけある
#guard oddBatches.all (·.cases.length == 1)

end CmVerify.Items.Cm.Builtin01
