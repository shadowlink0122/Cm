import CmVerify.Items.Cm.Mem04.Checked
import CmVerify.Items.Cm.Mem04.Owned

/-!
# CM-MEM-04: 範囲の検査（添字、`get`）

範囲の外の添字による読み書きと、範囲を確かめる読み出し（`get`）の結果が、文書の定める既定の動作のとおりであることと、範囲の外への書き込みが他のデータを変えないことを確かめる。
意味論の定義は `CmVerify/Spec/Bounds.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-04.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 要素の型ごとの検査: `Mem04/Elems.lean`（読み出し、容量の中の添字、書き込み、削除、空のスライス、`get`）
- 書き込みの形、添字の形、スライスを置く場所、`get` の使い方: `Mem04/Forms.lean`
- `--sanitize=bounds`: `Mem04/Checked.lean`
- `Option` を自分で宣言したプログラムの `get`: `Mem04/Owned.lean`

今の `cm` で失敗する検査は、検査ごとに別のまとまり（別のプログラム）にして、他の検査を巻き込まないようにする。
-/

namespace CmVerify.Items.Cm.Mem04

/-- 検査を、1件ずつ別のまとまりにする -/
def apart (cases : List ExecCase) (flags : List String := []) : List Batch :=
  cases.map fun c => { name := c.name, cases := [c], flags }

/-- `--sanitize=bounds` を付けるまとまりの指定 -/
def boundsFlag : List String := ["--sanitize=bounds"]

/-- 全てのまとまり -/
def batches : List Batch := ownBatches ++ [
  { name := "read", cases := readable.map readCase },
  { name := "stale", cases := readable.map staleCase },
  { name := "write", cases := elems.map writeCase },
  { name := "remove-empty", cases := elems.map removeCase ++ elems.map emptyCase },
  { name := "get", cases := elems.map (getCase · false) ++ elems.map (getCase · true) },
  { name := "forms", cases := formCases },
  { name := "places", cases := placeCases ++ getUseCases },
  { name := "checked-inside", cases := safeCases, flags := boundsFlag },
  { name := "checked-slice", cases := sliceStops, flags := boundsFlag },
  { name := "checked-array", cases := arrayStops, flags := boundsFlag } ] ++
  apart (stepCases ++ sinkCases ++ [emptyTextCase]) ++ apart (checkedSteps ++ checkedRows ++ checkedUnused ++ checkedInner) boundsFlag

/-- 項目の定義 -/
def item : Item := { id := "CM-MEM-04", minCases := 386, exec := fun _ _ => batches }

-- 組み合わせの名前は重ならない
#guard let names := batches.flatMap fun b => b.cases.map (·.name)
  (Gen.dedup names).length == names.length

end CmVerify.Items.Cm.Mem04
