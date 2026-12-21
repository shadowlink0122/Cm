import CmVerify.Attr

/-!
# LLVM IRの整数の命令の意味論

[LLVM Language Reference](https://releases.llvm.org/17.0.1/docs/LangRef.html) の記述に合わせる。
値の計算はLeanの `BitVec` の演算そのものを使い、ここでは次の条件だけを定める。

- poison になる条件（`nsw`、`nuw`、`exact` の付いた命令、幅以上のシフト量）
- 未定義の動作になる条件（ゼロ除算、符号付きの最小値を `-1` で割る除算）

poison は、値と別に「poison かどうか」の真偽値で追う（`Translate.lean`）。
`undef` は poison と同じに扱う（どちらも、結果に影響するなら失敗とみなすので、より厳しい側になる）。
-/

namespace CmVerify.Llvm

/-- `add nsw` が poison になる -/
@[llvm_sem] def addNswPoison (a b : BitVec w) : Bool :=
  a.signExtend (w + 1) + b.signExtend (w + 1) != (a + b).signExtend (w + 1)

/-- `add nuw` が poison になる -/
@[llvm_sem] def addNuwPoison (a b : BitVec w) : Bool :=
  a.zeroExtend (w + 1) + b.zeroExtend (w + 1) != (a + b).zeroExtend (w + 1)

/-- `sub nsw` が poison になる -/
@[llvm_sem] def subNswPoison (a b : BitVec w) : Bool :=
  a.signExtend (w + 1) - b.signExtend (w + 1) != (a - b).signExtend (w + 1)

/-- `sub nuw` が poison になる -/
@[llvm_sem] def subNuwPoison (a b : BitVec w) : Bool := a.ult b

/-- `mul nsw` が poison になる -/
@[llvm_sem] def mulNswPoison (a b : BitVec w) : Bool :=
  a.signExtend (2 * w) * b.signExtend (2 * w) != (a * b).signExtend (2 * w)

/-- `mul nuw` が poison になる -/
@[llvm_sem] def mulNuwPoison (a b : BitVec w) : Bool :=
  a.zeroExtend (2 * w) * b.zeroExtend (2 * w) != (a * b).zeroExtend (2 * w)

/-- シフト量が幅以上なら、`shl`、`lshr`、`ashr` の結果は poison になる -/
@[llvm_sem] def shiftPoison (b : BitVec w) : Bool := !(b.ult (BitVec.ofNat w w))

/-- `shl nuw` が poison になる（押し出したビットに1がある） -/
@[llvm_sem] def shlNuwPoison (a b : BitVec w) : Bool := (a <<< b) >>> b != a

/-- `shl nsw` が poison になる（押し出したビットが符号のビットと違う） -/
@[llvm_sem] def shlNswPoison (a b : BitVec w) : Bool := (a <<< b).sshiftRight' b != a

/-- `lshr exact` が poison になる（押し出したビットに1がある） -/
@[llvm_sem] def lshrExactPoison (a b : BitVec w) : Bool := (a >>> b) <<< b != a

/-- `ashr exact` が poison になる（押し出したビットに1がある） -/
@[llvm_sem] def ashrExactPoison (a b : BitVec w) : Bool := (a.sshiftRight' b) <<< b != a

/-- `udiv exact` が poison になる（割り切れない） -/
@[llvm_sem] def udivExactPoison (a b : BitVec w) : Bool := a.umod b != 0#w

/-- `sdiv exact` が poison になる（割り切れない） -/
@[llvm_sem] def sdivExactPoison (a b : BitVec w) : Bool := a.srem b != 0#w

/-- `udiv` と `urem` が未定義の動作になる（ゼロ除算） -/
@[llvm_sem] def udivUb (b : BitVec w) : Bool := b == 0#w

/-- `sdiv` と `srem` が未定義の動作になる（ゼロ除算と、最小値を `-1` で割る場合） -/
@[llvm_sem] def sdivUb (a b : BitVec w) : Bool :=
  b == 0#w || (a == BitVec.intMin w && b == -1#w)

end CmVerify.Llvm
