import CmVerify.Items.Cm.Call07Operand.Compare

/-!
# CM-CALL-07 への追加: 構造体に定義した演算子の、右の値の書き方と変換

組み込みの演算子インターフェース（`Add` など）の右辺の型は、実装ごとに異なってよい（`docs/design/CANONICAL_SPEC.md` の4.2節）。
右の値が、宣言した型の仮引数へ、関数の引数と同じように渡ることを、右の型と書き方の表と、演算子の組で確かめる。

- `Call07Operand/Operand.lean` — 右の値の表と、算術、ビット、シフトの演算子と、その複合代入
- `Call07Operand/Compare.lean` — 左と違う型を右に取る比較の演算子、自分で定義した `>`、`<=`、`>=`、`!=`、enumに定義した演算子

検証項目の説明は `docs/design/v0.18.0/lean-items/operator-rules.md` にある。
-/

namespace CmVerify.Items.Cm.Call07Operand

open CmVerify.Gen

def batches (_ : Level) (_ : Nat) : List Batch :=
  Gen.batched "operand-scalar" 120 (casesOf scalarRights) ++ Gen.batched "operand-array" 120 (casesOf arrayRights) ++ Gen.batched "operand-named" 120 (casesOf namedRights) ++ Gen.batched "operand-compare" 120 compareCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CALL-07", minCases := 1276, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Call07Operand
