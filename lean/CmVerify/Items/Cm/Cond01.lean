import CmVerify.Items.Cm.Cond01.Errors
import CmVerify.Items.Cm.Cond01.Forms
import CmVerify.Items.Cm.Cond01.Kinds
import CmVerify.Items.Cm.Cond01.Platform
import CmVerify.Items.Cm.Cond01.Symbols
import CmVerify.Items.Cm.Cond01.Targets
import CmVerify.Items.Cm.Cond01.Trees

/-!
# CM-COND-01: 条件付きコンパイル

`#ifdef` の行、`#[target(…)]` の属性、`//! platform:` の行が、どの行と宣言を残すかを確かめる。
意味と定理は `lean/CmVerify/Spec/Conditional.lean` に置く。

- `Trees.lean`: `#ifdef` のブロックの入れ子の総当たり
- `Places.lean`: ディレクティブを書く場所と、捨てる行の中身
- `Forms.lean`: ディレクティブの書式
- `Symbols.lean`: 組み込みのシンボルと、`-D` で定義したシンボル
- `Errors.lean`: 対応しないディレクティブと、診断の行番号
- `Targets.lean`: `#[target(…)]` の条件の総当たり
- `Kinds.lean`: `#[target(…)]` を付ける宣言の種類
- `Platform.lean`: `//! platform:` の条件
-/

namespace CmVerify.Items.Cm.Cond01

/-- `size` 件ずつのまとまりに分ける -/
def grouped (name : String) (size : Nat) (cs : List ExecCase) (flags : List String := []) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", flags, cases := (cs.drop (i * size)).take size }

def batches (level : Gen.Level) (_ : Nat) : List Batch :=
  let on := ["-DCMV_ON"]
  grouped "tree" 60 (treeCases level) on ++ grouped "place" 24 placeCases on ++ grouped "drop" 24 dropCases on ++ grouped "symbol" 12 symbolCases ++ defineBatches ++
  grouped "form" 20 formCases ++ grouped "unpaired" 20 unpairedCases ++ grouped "located" 20 locatedCases ++
  grouped "target" 40 (targetCases ++ targetFormCases) ++ grouped "kind" 20 (kindCases ++ testCases) ++ grouped "reject-kind" 20 rejectKindCases ++ grouped "platform" 40 platformCases

def item : Item := { id := "CM-COND-01", minCases := 981, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Cond01
