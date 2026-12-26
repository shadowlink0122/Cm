import CmVerify.Attr

/-!
# LLVM IRの整数とポインタの命令の意味論

[LLVM Language Reference](https://releases.llvm.org/17.0.1/docs/LangRef.html) の記述に合わせる。
値の計算はLeanの `BitVec` の演算そのものを使い、ここでは次の条件だけを定める。

- poison になる条件（`nsw`、`nuw`、`exact` の付いた命令、幅以上のシフト量）
- 未定義の動作になる条件（ゼロ除算、符号付きの最小値を `-1` で割る除算）

poison は、値と別に「poison かどうか」の真偽値で追う（`Translate.lean`）。
`undef` は poison と同じに扱う（どちらも、結果に影響するなら失敗とみなすので、より厳しい側になる）。

ポインタの値は、`ptrWidth` ビットのアドレスとして扱う。
ポインタの比較（`icmp`）と、整数との変換（`ptrtoint`、`inttoptr`）は、アドレスを整数として扱う命令なので、`BitVec` の演算がそのまま使える。
ポインタが指すメモリの中身は扱わない（`Translate.lean` が、ポインタを通した読み書きを見つけたら変換を失敗させる）。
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

/-- ポインタの幅（nativeのターゲットは、どれも64ビットである） -/
def ptrWidth : Nat := 64

/--
添字が1つの、`inbounds` の無い `getelementptr` が返すアドレス（`size` は、1つ分のバイト数）。
添字は符号つきの整数として、ポインタの幅へ符号拡張するか切り詰める。
ずらす量の計算とアドレスへの加算は、2の補数で折り返す。
-/
@[llvm_sem] def gepAddr (base : BitVec 64) (size : Nat) (idx : BitVec w) : BitVec 64 :=
  base + idx.signExtend 64 * BitVec.ofNat 64 size

end CmVerify.Llvm
