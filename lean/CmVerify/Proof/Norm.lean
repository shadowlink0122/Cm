import CmVerify.Witness
import Lean.Meta.Tactic.Simp
import Std.Tactic.BVDecide

/-!
# 証明の前の書き換え

64ビットの乗算と除算を含む式は、そのまま `bv_decide` に渡すと、SATソルバが時間切れになることがあるので、次の2つを先に書き換える。

- 負の定数との乗算
  - LLVMは、定数の倍数を引く計算（`p - n * 12`）を、負の定数の倍数を足す計算（`p + n * -12`）に変える
  - 負の定数は、上位のビットがほとんど立っているので、時間がかかる
  - `mulNegLit` は、この乗算の符号を外へ出し（`-(n * 12)`）、仕様の側と同じ小さい定数の乗算にする
- 符号拡張した値を割った余りを、元の幅へ切り詰めてから、符号拡張した式
  - `signExtend_setWidth_srem` は、切り詰めと符号拡張を取り除き、仕様の側と同じ余りの式にする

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

/-- 符号拡張した値を割った余りは、割られる数の絶対値を超えないので、元の幅へ切り詰めて符号拡張しても変わらない -/
theorem signExtend_setWidth_srem {v w : Nat} (h : v ≤ w) (a : BitVec v) (b : BitVec w) :
    (((a.signExtend w).srem b).setWidth v).signExtend w = (a.signExtend w).srem b := by
  have lo := BitVec.le_two_mul_toInt (x := a)
  have hi := BitVec.two_mul_toInt_lt (x := a)
  have pos := Int.tmod_nonneg (a := a.toInt) b.toInt
  have neg := Int.tmod_nonneg (a := -a.toInt) b.toInt
  have small : (a.toInt.tmod b.toInt).natAbs ≤ a.toInt.natAbs := Int.natAbs_tmod .. ▸ Nat.mod_le ..
  rw [Int.neg_tmod] at neg
  apply BitVec.eq_of_toInt_eq
  rw [BitVec.toInt_signExtend_of_le h, BitVec.toInt_setWidth, ← Int.bmod_bmod_of_dvd (Nat.pow_dvd_pow 2 h),
    ← BitVec.toInt_eq_toNat_bmod, BitVec.toInt_srem, BitVec.toInt_signExtend_of_le h]
  apply Int.bmod_eq_of_le_mul_two <;> rw [Int.natCast_pow, Int.cast_ofNat_Int] <;> omega
witness signExtend_setWidth_srem (v := 32) (w := 64) (by decide) 7 3

-- 幅がリテラルなら、前提は `simp` が判定する
example (a : BitVec 32) (b : BitVec 64) :
    (((a.signExtend 64).srem b).setWidth 32).signExtend 64 = (a.signExtend 64).srem b := by
  simp only [signExtend_setWidth_srem, Nat.reduceLeDiff]

end CmVerify.Proof
