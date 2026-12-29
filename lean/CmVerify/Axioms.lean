import CmVerify.Theorems

/-!
# 宣言が使う公理と、実装の差し替えの確認

`sorry` と書かなくても、公理に頼る証明は書ける（`sorryAx` を直接書く、`stop` で証明を打ち切る、命令で公理を宣言する、など）。
そこで、ビルドした全ての宣言について、使っている公理を調べ、Leanの標準の3つの公理以外があれば見つける。
Linuxでは `lake check` も同じことを確かめるが、この確認はどのOSでも動く。

動かすときの実装を、証明に使う定義と別のものにする宣言（`extern`、`implemented_by`、`unsafe`）も、ここで見つける。
禁止した書き方の検査（`cmverify meta`）は文面を調べるので、属性を別の書き方で付けたものは、ビルドした結果で見つける。
-/

open Lean Elab Command

namespace CmVerify.Axioms

/-- 使ってよい公理（Leanの標準の公理） -/
def permitted : List Name := [``propext, ``Quot.sound, ``Classical.choice]

/-- Leanが、帰納型の構成子の番号（`ctorIdx`）の実装として自動で作る宣言（`型.ctorIdx._impl`）かどうか -/
def isCtorIdxImpl (env : Environment) : Name → Bool
  | .str (.str type "ctorIdx") "_impl" => (env.find? type).any (· matches .inductInfo _)
  | _ => false

/-- 宣言が、動かすときの実装を、証明に使う定義と別のものにしていれば、その説明を返す -/
def replaced (env : Environment) (name : Name) (info : ConstantInfo) : Option String :=
  if isExtern env name then some "`extern` で、Leanの外の実装を使っている"
  else if info.isUnsafe && !isCtorIdxImpl env name then some "`unsafe` で書いている"
  else match Compiler.getImplementedBy? env name with
    | some target =>
      if target == .str name "_impl" && isCtorIdxImpl env target then none
      else some s!"`implemented_by` で、実装を {target} に差し替えている"
    | none => none

/--
このパッケージのモジュールと、今のファイルの、全ての宣言について、使っている公理と、実装の差し替えを調べる。
調べた宣言の数と、問題のある宣言の説明（名前の順）を返す。
-/
def problems : CommandElabM (Nat × Array String) := do
  let env ← getEnv
  let mut count := 0
  let mut found : Array String := #[]
  for (name, info) in env.constants.toList do
    unless (Theorems.ownModule? env name).isSome do continue
    count := count + 1
    let bad := (← collectAxioms name).filter (!permitted.contains ·)
    unless bad.isEmpty do
      found := found.push s!"{name}: 使ってはいけない公理を使っている: {bad.toList}"
    if let some why := replaced env name info then
      found := found.push s!"{name}: {why}"
  return (count, found.qsort (· < ·))

/-- 1回に示す宣言の数の上限（1つの定義が公理に頼ると、それを使う宣言が全て挙がるため） -/
def shownLimit : Nat := 20

/-- `#axiom_check`: このパッケージの全ての宣言が、標準の3つの公理だけを使い、実装を差し替えていないことを確かめる -/
elab "#axiom_check" : command => do
  let (count, found) ← problems
  if found.isEmpty then
    logInfo m!"✅ 公理: {count} 個の宣言の全てが、標準の3つの公理だけを使っている\n✅ 実装の差し替え（`extern`、`implemented_by`、`unsafe`）は無い"
  else
    let shown := found.toList.take shownLimit
    throwError "公理か、実装の差し替えに問題のある宣言が {found.size} 個ある（先頭の {shown.length} 個を示す）\n{"\n".intercalate shown}"

end CmVerify.Axioms
