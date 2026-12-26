import Lean.Meta.Tactic.Simp
import Std.Tactic.BVDecide

/-!
# 証明の前の書き換え

LLVMは、定数の倍数を引く計算（`p - n * 12`）を、負の定数の倍数を足す計算（`p + n * -12`）に変える。
負の定数は上位のビットがほとんど立っているので、64ビットの幅では、そのまま `bv_decide` に渡すとSATソルバが時間切れになる。
`mulNegLit` は、この乗算の符号を外へ出し（`-(n * 12)`）、仕様の側と同じ小さい定数の乗算にする。

書き換えた式が元の式と等しいことは、定理と同じように、Leanのカーネルが確かめる。
-/

namespace CmVerify.Proof

open Lean Meta Simp

theorem mul_eq_neg_mul_neg (x y : BitVec w) : x * y = -(x * -y) := by
  rw [BitVec.mul_neg, BitVec.neg_neg]

/-- 負の定数との乗算の符号を、外へ出す（最小値は、符号を反転しても負のままなので、書き換えない） -/
simproc_decl mulNegLit ((_ : BitVec _) * _) := fun e => do
  let_expr HMul.hMul _ _ _ _ x y := e | return .continue
  let some ⟨w, v⟩ ← getBitVecValue? y | return .continue
  if !v.msb || v == BitVec.intMin w then return .continue
  let e' ← mkAppM ``Neg.neg #[← mkAppM ``HMul.hMul #[x, toExpr (-v)]]
  return .visit { expr := e', proof? := some (mkApp3 (mkConst ``mul_eq_neg_mul_neg) (toExpr w) x y) }

-- 定数の倍数の減算と、最適化の後の形
example (p n : BitVec 64) : p + n * 18446744073709551604#64 = p - n * 12#64 := by
  simp only [mulNegLit]
  bv_decide

-- 最小値と、正の定数は、書き換えない
example (n : BitVec 8) : n * 128#8 = n <<< 7#8 := by
  fail_if_success simp only [mulNegLit]
  bv_decide

example (n : BitVec 8) : n * 3#8 = n + n + n := by
  fail_if_success simp only [mulNegLit]
  bv_decide

end CmVerify.Proof
