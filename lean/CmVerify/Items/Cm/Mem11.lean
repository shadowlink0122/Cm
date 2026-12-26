import CmVerify.Items.Cm.Mem11.Extras

/-!
# CM-MEM-11: 多段の左辺値への代入が、隣のデータを変えない

フィールドと添字を続けた左辺へ代入し、代入した場所が新しい値になり、ほかの場所の値が全て元のままであることを、実行して確かめる。

- 期待値: 値の木 `Spec.Place.Val` の `set?` で作る。`set?` が、書いた場所の値だけを変えることは、定理 `get_set_same` と `get_set_other` で示してある
- 隣のデータ: 代入の前と、代入のたびに、根元の変数の全ての葉と、値の直前と直後に置いた番兵（`near` のフィールドか、配列の前後の要素）を表示する
- `Base.lean`: 葉の型と、型の木
- `Script.lean`: 根元の書き方、添字の書き方、代入の種類から、1つの検査を作る
- `Tables.lean`: 表から作る検査と、疑似乱数の検査
- `Extras.lean`: 文書の例などの、表に入らない検査と、今の `cm` で誤る形の検査
-/

namespace CmVerify.Items.Cm.Mem11

open CmVerify.Gen

/-- 並びを、`n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/-- 表から作る検査のまとまり -/
def tableBatches : List Batch :=
  grouped "root" 16 rootCases ++ leafCases.zipIdx.map (fun (cs, i) => { name := s!"leaf-{i}", cases := cs }) ++ grouped "item" 20 itemCases ++
  grouped "op" 16 updateCases ++ grouped "scale" 19 (scaleCases ++ arrayCases) ++ grouped "each" 12 eachCases ++ grouped "whole" 14 wholeCases ++
  grouped "swap" 14 (swapCases ++ sliceCases) ++ grouped "index" 12 indexCases

/-- 表に入らない検査のまとまり -/
def extraBatches : List Batch :=
  [{ name := "example", cases := exampleCases ++ aliasCases ++ wideCases }, { name := "loop", cases := loopCases ++ miscCases }, { name := "big", cases := bigCases }]

/-- 今の `cm` で誤る形の検査（1件ずつ別のプログラムにする） -/
def oddBatches : List Batch := oddCases.map fun c => { name := s!"odd-{c.name}", cases := [c] }

/-- 疑似乱数の検査のまとまり -/
def randomBatches (level : Level) (seed : Nat) : List Batch := grouped "random" 12 ((List.range (randomCount level)).map (randomCase seed))

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-MEM-11", minCases := 398, exec := fun level seed => tableBatches ++ extraBatches ++ oddBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length = item.minCases && (item.exec .quick 1).length = 59
-- 検査の名前は重ならない
#guard (allCases.map (·.name)).eraseDups.length = allCases.length
-- 期待する値を定められなかった検査は無い（疑似乱数の検査は、別の種でも確かめる）
#guard ((item.exec .quick 1 ++ item.exec .quick 2 ++ item.exec .full 3).flatMap (·.cases)).all fun c => !c.expect.isEmpty
-- 期待する行に、検査の区切りの行と紛れるものは無い
#guard allCases.all fun c => c.expect.all fun
  | .exact s _ => !s.startsWith "#"
  | _ => false
-- 今の `cm` で誤る形の検査は、1件ずつ別のプログラムにある
#guard oddBatches.all (·.cases.length = 1)

end CmVerify.Items.Cm.Mem11
