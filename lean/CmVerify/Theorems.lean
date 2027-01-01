import Lean

/-!
# `theorem` で宣言した定理の一覧

証明の検査（命題の照合と、前提を満たす具体例の確認）は、人やAIが `theorem` で書いた定理だけを対象にする。
Leanが自動で作る定理（等式の補題など）と、検査のために機械的に宣言した定理は、対象にしない。
名前空間の外の定理、`private` の定理、`def` で書いた証明、Leanが自動で作る定理と見分けのつかない名前の定理、命令が機械的に宣言した定理は、検査の対象から外れるので、書いてあれば見つける（`strays`）。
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

/-- Leanに同梱のライブラリのモジュールの、名前の先頭（このパッケージは、ほかのライブラリに依存しない） -/
def toolchainRoots : List Name := [`Init, `Std, `Lean, `Lake]

/-- 宣言が、このパッケージのモジュールか、今のファイルにあれば、そのモジュールを返す（今のファイルは `Name.anonymous`） -/
def ownModule? (env : Environment) (name : Name) : Option Name :=
  match env.getModuleIdxFor? name with
  | some idx =>
    let mod := env.header.moduleNames[idx.toNat]!
    if toolchainRoots.contains mod.getRoot then none else some mod
  | none => some .anonymous

/--
Leanが自動で作る定理の名前かどうか。
ソースの位置を持たない定理のうち、これに当たらないものは、命令が機械的に宣言したものである。

- 必要になったときに作られる定理（等式の補題など）
- 構成子の `inj`、`injEq`、`sizeOf_spec`
- 帰納型の `ofNat_ctorIdx` と、帰納的に定義した命題の `brecOn`
- `brecOn` の `eq`
- 定理の `witness`（`witness` が宣言する具体例）
-/
def isAutomatic (env : Environment) (name : Name) : Bool :=
  isReservedName env name ||
  match name with
  | .str parent last =>
    match env.find? parent with
    | some (.ctorInfo _) => ["inj", "injEq", "sizeOf_spec"].contains last
    | some (.inductInfo _) => last == "ofNat_ctorIdx" || last.startsWith "brecOn"
    | some (.thmInfo _) => last == "witness"
    | some (.defnInfo _) => last == "eq" && isAuxRecursor env parent
    | _ => false
  | _ => false

/-- 名前が `pre` で始まる、`theorem` で宣言した定理（名前の順） -/
def written (pre : Name) : CommandElabM (Array Name) := do
  let mut names : Array Name := #[]
  for (name, _) in (← getEnv).constants.toList do
    if pre.isPrefixOf name && (← isWritten name) then
      names := names.push name
  return names.qsort (fun a b => a.toString < b.toString)

/--
検査の対象から外れる宣言と、その理由を返す。
このパッケージのモジュール（`skip` に書いたものを除く）と、今のファイルに書いた宣言のうち、次のものを返す。

- 名前が `pre` で始まらない定理
- `private` の定理
- 定理でないのに、命題を型に持つ定義（`def` で書いた証明）
- 名前に `_` で始まる部分のある定理と、Leanが自動で作る定理の名前を使った定理（どちらも、自動で作られた定理と見分けがつかない）
- ソースの位置を持たない定理のうち、Leanが自動で作るものでないもの（命令が機械的に宣言した定理）
-/
def strays (pre : Name) (skip : List Name := []) : CommandElabM (Array String) := do
  let env ← getEnv
  let mut found : Array String := #[]
  for (name, info) in env.constants.toList do
    let some mod := ownModule? env name | continue
    if skip.contains mod || (env.getProjectionFnInfo? name).isSome then continue
    -- 帰納型からLeanが自動で作る宣言（`casesOn` など）は、ソースの位置が帰納型と同じになるので、ここで除く
    if isAuxRecursor env name || isNoConfusion env name then continue
    let isTheorem := info matches .thmInfo _
    let isProof ← match info with
      | .thmInfo _ => pure true
      | .defnInfo _ | .opaqueInfo _ => liftTermElabM <| Meta.isProp info.type
      | _ => pure false
    unless isProof do continue
    let user := (privateToUserName? name).getD name
    if (← findDeclarationRanges? name).isSome then
      if user.isInternal then found := found.push s!"{user}: 名前に、`_` で始まる部分がある"
      else if isReservedName env name then found := found.push s!"{user}: Leanが自動で作る定理の名前を使っている"
      else if !isTheorem then found := found.push s!"{user}: 命題の証明を、`theorem` でなく定義として書いている"
      else if isPrivateName name then found := found.push s!"{user}: `private` が付いている"
      else if !pre.isPrefixOf name then found := found.push s!"{name}: 名前空間 `{pre}` の外にある"
    else if isTheorem && !user.isInternal && !isAutomatic env name then
      found := found.push s!"{name}: `theorem` で書いていない（命令が宣言した定理である）"
  return found.qsort (· < ·)

end CmVerify.Theorems
