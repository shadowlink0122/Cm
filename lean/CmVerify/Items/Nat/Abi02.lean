import CmVerify.Items.Nat.Abi02.Calls

/-!
# NAT-ABI-02: Cの関数との、構造体の受け渡し

`extern "C"` で宣言したCの関数へ構造体を値で渡したときと、Cの関数が構造体を値で返したときに、全てのフィールドの値が正しいことを、Cで書いた相手側の関数とリンクして確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-abi-02.md` にある。
-/

namespace CmVerify.Items.Nat.Abi02

open CmVerify.Gen

def batches (_ : Level) (_ : Nat) : List Batch :=
  shapes.map (fun s => { name := s!"shape-{s.tag}", cases := checks s, cSources := [Child.source, cSource s] })
  ++ [{ name := "library", cases := library, cSources := [Child.source] }]

/-- 検証項目 -/
def item : Item := { id := "NAT-ABI-02", minCases := 216, exec := batches }

#guard ((batches .quick 1).map (·.cases.length)).sum == item.minCases

end CmVerify.Items.Nat.Abi02
