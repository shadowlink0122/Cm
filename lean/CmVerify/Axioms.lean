import Lean

/-!
# 宣言が使う公理の確認

`sorry` と書かなくても、公理に頼る証明は書ける（`sorryAx` を直接書く、`stop` で証明を打ち切る、命令で公理を宣言する、など）。
そこで、ビルドした全ての宣言について、使っている公理を調べ、Leanの標準の3つの公理以外があれば見つける。
Linuxでは `lake check` も同じことを確かめるが、この確認はどのOSでも動く。
-/

open Lean Elab Command

namespace CmVerify.Axioms

/-- 使ってよい公理（Leanの標準の公理） -/
def permitted : List Name := [``propext, ``Quot.sound, ``Classical.choice]

/--
名前が `pre` で始まるモジュールと、今のファイルの、全ての宣言について、使っている公理を調べる。
調べた宣言の数と、使ってはいけない公理を使う宣言の説明（名前の順）を返す。
-/
def problems (pre : Name) : CommandElabM (Nat × Array String) := do
  let env ← getEnv
  let mut count := 0
  let mut found : Array String := #[]
  for (name, _) in env.constants.toList do
    let inScope := match env.getModuleIdxFor? name with
      | some idx => pre.isPrefixOf env.header.moduleNames[idx.toNat]!
      | none => true
    unless inScope do continue
    count := count + 1
    let bad := (← collectAxioms name).filter (!permitted.contains ·)
    unless bad.isEmpty do
      found := found.push s!"{name}: 使ってはいけない公理を使っている: {bad.toList}"
  return (count, found.qsort (· < ·))

/-- 1回に示す宣言の数の上限（1つの定義が公理に頼ると、それを使う宣言が全て挙がるため） -/
def shownLimit : Nat := 20

/-- `#axiom_check 名前`: 名前が `名前` で始まるモジュールの全ての宣言が、標準の3つの公理だけを使っていることを確かめる -/
elab "#axiom_check " pre:ident : command => do
  let (count, found) ← problems pre.getId
  if found.isEmpty then
    logInfo m!"✅ 公理: {count} 個の宣言の全てが、標準の3つの公理だけを使っている"
  else
    let shown := found.toList.take shownLimit
    throwError "使ってはいけない公理を使う宣言が {found.size} 個ある（先頭の {shown.length} 個を示す）\n{"\n".intercalate shown}"

end CmVerify.Axioms
