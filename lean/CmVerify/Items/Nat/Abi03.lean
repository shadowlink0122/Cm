import CmVerify.Gen.Program
import CmVerify.Items.Nat.Abi03.Calls
import CmVerify.Spec.NarrowAbi

/-!
# NAT-ABI-03: Cの関数との、`int` より狭い整数の受け渡し

`extern "C"` の関数との境界で、`int` より狭い整数が、Cの呼び出し規約のとおりに拡張されて、どちらの側でも正しい値として読めることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-abi-03.md` にある。

方法は、次の2つである。

- 証明: 規約のとおりに拡張した値が、元の値と同じ整数になること（`CmVerify/Spec/NarrowAbi.lean`）と、Cから呼ばれるCmの関数と同じ形の関数が、全ての引数で正しい値を返すこと
- 実行の照合: Cで書いた相手側の関数とリンクして、型の全ての値で、受け渡した値を比べる
-/

namespace CmVerify.Items.Nat.Abi03

open CmVerify.Spec CmVerify.Gen

/-- 証明の対象（Cへ関数ポインタで渡す関数と同じ形の、狭い整数を受け取る関数と返す関数） -/
def proofs : List ProofCase :=
  let types : List VTy := [.int .tiny, .int .utiny, .int .short, .int .ushort, .int .char, .bool]
  let renamed (op : Op) (name : String) : ProofCase :=
    let p := op.proofCase
    { p with name, decls := p.decls.map (·.replace op.fname name), call := p.call.replace op.fname name, confirm := fun _ => none }
  types.map (fun t => renamed (.cast t (.int .int)) s!"taken_{t.name}") ++ types.map fun t => renamed (.cast (.int .long) t) s!"given_{t.name}"

def batches (_ : Level) (_ : Nat) : List Batch :=
  narrows.map (fun n => { name := s!"narrow-{n.tag}", cases := everything n ++ placed n, cSources := [cSource] }) ++ [{ name := "tutorial", cases := [tutorial], cSources := [cSource] }]

/-- 検証項目 -/
def item : Item := { id := "NAT-ABI-03", minCases := 79, proof := proofs, exec := batches }

#guard proofs.length + ((batches .quick 1).map (·.cases.length)).sum == item.minCases

end CmVerify.Items.Nat.Abi03
