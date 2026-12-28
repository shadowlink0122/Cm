import Lean

/-!
# `theorem` で宣言した定理の一覧

証明の検査（命題の照合と、前提を満たす具体例の確認）は、人やAIが `theorem` で書いた定理だけを対象にする。
Leanが自動で作る定理（等式の補題など）と、検査のために機械的に宣言した定理は、対象にしない。
名前空間の外の定理、`private` の定理、`def` で書いた証明は、検査の対象から外れるので、書いてあれば見つける（`strays`）。
-/

open Lean Elab Command

namespace CmVerify.Theorems

/--
`theorem` で宣言した定理かどうか。
Leanが自動で作る定理、命題の構造体の射影、`private` の定理、ソースの位置を持たない定理（命令が機械的に宣言したもの）は含めない。
-/
def isWritten (name : Name) : CommandElabM Bool := do
  let env ← getEnv
  match env.find? name with
  | some (.thmInfo _) =>
    if name.isInternal || isReservedName env name || (env.getProjectionFnInfo? name).isSome then return false
    return (← findDeclarationRanges? name).isSome
  | _ => return false

/-- 名前が `pre` で始まる、`theorem` で宣言した定理（名前の順） -/
def written (pre : Name) : CommandElabM (Array Name) := do
  let mut names : Array Name := #[]
  for (name, _) in (← getEnv).constants.toList do
    if pre.isPrefixOf name && (← isWritten name) then
      names := names.push name
  return names.qsort (fun a b => a.toString < b.toString)

/--
検査の対象から外れる宣言と、その理由を返す。
名前が `pre` で始まるモジュール（`skip` に書いたものを除く）と、今のファイルに書いた宣言のうち、次のものを返す。

- 名前が `pre` で始まらない定理
- `private` の定理
- 定理でないのに、命題を型に持つ定義（`def` で書いた証明）
-/
def strays (pre : Name) (skip : List Name := []) : CommandElabM (Array String) := do
  let env ← getEnv
  let mut found : Array String := #[]
  for (name, info) in env.constants.toList do
    let inScope := match env.getModuleIdxFor? name with
      | some idx =>
        let mod := env.header.moduleNames[idx.toNat]!
        pre.isPrefixOf mod && !skip.contains mod
      | none => true
    unless inScope do continue
    let user := (privateToUserName? name).getD name
    if user.isInternal || isReservedName env name || (env.getProjectionFnInfo? name).isSome then continue
    unless (← findDeclarationRanges? name).isSome do continue
    match info with
    | .thmInfo _ =>
      if isPrivateName name then found := found.push s!"{user}: `private` が付いている"
      else if !pre.isPrefixOf name then found := found.push s!"{name}: 名前空間 `{pre}` の外にある"
    | .defnInfo _ | .opaqueInfo _ =>
      if ← liftTermElabM <| Meta.isProp info.type then
        found := found.push s!"{user}: 命題の証明を、`theorem` でなく定義として書いている"
    | _ => pure ()
  return found.qsort (· < ·)

end CmVerify.Theorems
