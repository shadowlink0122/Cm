import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# Cの関数との境界での、`int` より狭い整数の拡張

多くのCの呼び出し規約では、`int` より狭い整数を渡す側が、32ビットに拡張した値を渡し、受け取る側は、拡張されているとみなして読む。
拡張の仕方は、型の符号で決まる（`docs/tutorials/ja/advanced/ffi.md` の「intより狭い整数の受け渡し」）。

- 符号のある型（`tiny`、`short`）は、符号拡張
- 符号のない型（`utiny`、`ushort`、`char`、`bool`）は、ゼロ拡張

ここでは、このとおりに拡張した値を、受け取った側が32ビットの整数として読むと、元の値と同じ整数になることを証明する。
-/

namespace CmVerify.Spec.NarrowAbi

/-- 拡張の仕方（LLVMの `signext` と `zeroext`） -/
inductive Extension where
  | sign
  | zero
  deriving DecidableEq, Repr, Inhabited

/-- 型の符号から決まる拡張 -/
def extensionOf (signed : Bool) : Extension := if signed then .sign else .zero

/-- 渡す側がレジスタに入れる32ビットの値 -/
def passed (e : Extension) (v : BitVec w) : BitVec 32 :=
  match e with
  | .sign => v.signExtend 32
  | .zero => v.zeroExtend 32

/-- 型の値としての整数 -/
def valueOf (signed : Bool) (v : BitVec w) : Int := if signed then v.toInt else v.toNat

/-- 正しく拡張した値を `int` として読むと、元の値と同じ整数になる -/
theorem read_passed (signed : Bool) (v : BitVec w) (narrow : w < 32) : (passed (extensionOf signed) v).toInt = valueOf signed v := by
  cases signed
  · have small : v.toNat < 2 ^ 31 := Nat.lt_of_lt_of_le v.isLt (Nat.pow_le_pow_right (by decide) (by omega))
    have keep : (v.zeroExtend 32).toNat = v.toNat := by
      rw [BitVec.zeroExtend_eq_setWidth, BitVec.toNat_setWidth]
      exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le small (by decide))
    simp only [extensionOf, passed, valueOf, Bool.false_eq_true, ite_false]
    rw [BitVec.toInt_eq_toNat_of_lt (by rw [keep]; omega), keep]
  · simp only [extensionOf, passed, valueOf, ite_true]
    exact BitVec.toInt_signExtend_of_le (by omega)

witness read_passed true 5#8 (by decide)

/-- 正しく拡張した値は、Cmの `as int` の値と同じである -/
theorem passed_eq_cast (signed : Bool) (v : BitVec w) (_ : w < 32) : passed (extensionOf signed) v = Spec.Int.cast signed 32 v := by
  cases signed <;> simp [extensionOf, passed, Spec.Int.cast] <;> omega

witness passed_eq_cast true 5#8 (by decide)

/-- 逆の拡張をすると、最上位のビットが立った値は、別の整数になる -/
theorem wrong_extension : (passed .zero (0x9c#8)).toInt = 156 ∧ (passed .sign (0x9c#8)).toInt = -100 := by decide

end CmVerify.Spec.NarrowAbi
