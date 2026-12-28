import CmVerify.Axioms
import CmVerify.Theorems

/-!
# 前提の付いた定理の、前提を満たす具体例

前提（命題の仮引数）の付いた定理は、前提が互いに矛盾していると、どんな結論でも証明できてしまう。
そこで、前提の付いた定理には、その定理を具体的な値に当てはめた式を1つ書く（`witness`）。
当てはめた式が書けることが、前提を同時に満たす値があることの確認になる。

前提は、命題の仮引数だけでなく、次のものも数える（`binders`）。

- 値のあることが型の形から分からない仮引数（`{n : Nat // n < 0}`、証明を持つ構造体、`Fin 0` など。値が無ければ、命題の前提が矛盾しているのと同じになる）
- 結論が、このパッケージの定義（`def P : Prop := ∀ x, 前提 → …` など）であるときの、その中の仮引数

- `witness 定理 値… 前提の証明…` は、当てはめた結果を、定理の名前の後ろに `.witness` を付けた名前で宣言する
- `#witness_check 名前空間` は、前提の付いた全ての定理に、具体例があることを確かめる（検査の対象から外れる書き方が無いことも確かめる）
-/

open Lean Meta Elab Command

namespace CmVerify.Witness

/-- 具体例の名前（定理の名前の後ろに `witness` を付ける） -/
def witnessName (name : Name) : Name := .str name "witness"

/--
値のあることが、型の形から分かるかどうか（`fuel` は、型をたどる深さの上限）。

- 型そのもの（`Type` など）と、型の変数
- 値のあることを示すインスタンス（`Nonempty`）が見つかる型
- 結果の型に値のある関数
- 構成子のどれかが、命題の引数を取らず、値のあると分かる引数だけを取る型（`visited` は、たどっている途中の型）
  - 添字を持つ型（`Vector α n` の `n` のように、構成子ごとに決まる引数を持つ型）は、その添字の値を作る構成子があるとは限らないので、分からないものとする
-/
def inhabited : Nat → List Name → Expr → MetaM Bool
  | 0, _, _ => pure false
  | fuel + 1, visited, type => do
    let type ← whnf type
    if type.isSort then return true
    if type.isForall then
      return ← forallTelescope type fun _ body => inhabited fuel visited body
    let found ← try
        pure (← synthInstance? (mkApp (mkConst ``Nonempty [← getLevel type]) type)).isSome
      catch _ => pure false
    if found then return true
    match type.getAppFn with
    | .fvar _ => return true
    | .const name us =>
      if visited.contains name then return false
      let some (.inductInfo info) := (← getEnv).find? name | return false
      if info.numIndices > 0 then return false
      let params := type.getAppArgs.extract 0 info.numParams
      for ctor in info.ctors do
        let usable ← forallTelescope (← inferType (mkAppN (mkConst ctor us) params)) fun fields _ => do
          for field in fields do
            let fieldType ← inferType field
            if (← isProp fieldType) || !(← inhabited fuel (name :: visited) fieldType) then return false
          return true
        if usable then return true
      return false
    | _ => return false

/-- 式の先頭が、このパッケージの定義なら、展開する（`∀` か `→` が現れるか、展開できなくなるまで。`fuel` は展開の回数の上限） -/
def expose : Nat → Expr → MetaM Expr
  | 0, type => pure type
  | fuel + 1, type => do
    let type ← whnfCore type
    if type.isForall then return type
    let .const name _ := type.getAppFn | return type
    let env ← getEnv
    unless (Theorems.ownModule? env name).isSome && (env.find? name matches some (.defnInfo _)) do return type
    match ← unfoldDefinition? type with
    | some unfolded => expose fuel unfolded
    | none => return type

/-- `binders` の本体（`fuel` は、結論を展開して数え直す回数の上限） -/
def bindersCore : Nat → Expr → MetaM (Nat × Nat)
  | 0, _ => pure (0, 0)
  | fuel + 1, type =>
    forallTelescope type fun xs body => do
      let mut premises := 0
      for x in xs do
        let t ← inferType x
        if (← isProp t) || !(← inhabited 8 [] t) then premises := premises + 1
      let body ← expose 16 body
      if body.isForall then
        let (arity, inner) ← bindersCore fuel body
        return (xs.size + arity, premises + inner)
      return (xs.size, premises)

/--
定理の型に並ぶ仮引数の数と、そのうちの前提の数。
前提は、命題の仮引数と、値のあることが型の形から分からない仮引数である。
結論が、このパッケージの定義なら、展開して、その中の仮引数も数える（Leanの `¬` や `≠` は展開しない）。
-/
def binders (type : Expr) : MetaM (Nat × Nat) := bindersCore 16 type

/--
式 `e` が、定理 `name` を、全ての仮引数と前提に当てはめた形であれば `none` を、そうでなければ理由を返す。
-/
def shapeProblem (name : Name) (arity : Nat) (e : Expr) : Option String :=
  match e.getAppFn with
  | .const fn _ =>
    if fn != name then some s!"定理 {name} を当てはめた式でない"
    else if e.getAppNumArgs < arity then
      some s!"仮引数と前提（{arity} 個）を全て渡す（渡したのは {e.getAppNumArgs} 個）"
    else none
  | _ => some s!"定理 {name} を当てはめた式でない"

/--
`witness 定理 値… 前提の証明…`: 定理を具体的な値に当てはめ、前提を全て満たす例があることを確かめる。

- 値と証明は、全て書く（決まらないものが残るとエラーにする）
- 変数は使えない（具体的な値だけで書く）
- 前提の証明は、`rfl`、`by decide`、`by simp` などで書く
-/
elab "witness " t:term : command => do
  let (name, type, value) ← liftTermElabM do
    let e ← Term.elabTerm t none
    Term.synthesizeSyntheticMVarsNoPostponing
    let e ← instantiateMVars e
    let .const name _ := e.getAppFn
      | throwError "定理を、値と前提の証明に当てはめた式を書く"
    let .thmInfo info ← getConstInfo name
      | throwError "{name} は定理でない"
    let (arity, premises) ← binders info.type
    if premises == 0 then throwError "{name} には前提が無いので、具体例は要らない"
    if let some problem := shapeProblem name arity e then throwError "{problem}"
    if e.hasMVar then throwError "決まっていない値がある（値を全て書く）: {e}"
    if e.hasFVar then throwError "変数を含んでいる（具体的な値だけで書く）: {e}"
    return (name, ← instantiateMVars (← inferType e), e)
  let wname := witnessName name
  let decl : Declaration := .thmDecl { name := wname, levelParams := [], type, value }
  -- 公理は、宣言を残す前に調べる（エラーにした具体例が、環境に残らないようにする）
  let bad ← withoutModifyingEnv do
    liftCoreM <| addDecl decl
    return (← liftCoreM <| collectAxioms wname).filter (!Axioms.permitted.contains ·)
  unless bad.isEmpty do
    throwError "{wname}: 使ってはいけない公理を使っている: {bad}"
  liftCoreM <| addDecl decl

/--
名前が `ns` で始まる、前提の付いた定理の数と、具体例に問題のあるものの説明を返す。

- 具体例の無い定理
- 具体例の名前（`定理.witness`）の宣言が、その定理を全ての仮引数と前提に当てはめた形でないもの（`witness` を使わずに書いたもの）
-/
def witnessProblems (ns : Name) : CommandElabM (Nat × Array String) := do
  let env ← getEnv
  let mut count := 0
  let mut problems : Array String := #[]
  for name in ← Theorems.written ns do
    let some info := env.find? name | continue
    let (arity, premises) ← liftTermElabM <| binders info.type
    if premises == 0 then continue
    count := count + 1
    match env.find? (witnessName name) with
    | some (.thmInfo w) =>
      if let some problem := shapeProblem name arity w.value then
        problems := problems.push s!"{witnessName name}: {problem}（`witness` で書く）"
    | some _ => problems := problems.push s!"{witnessName name}: `witness` で書く"
    | none => problems := problems.push s!"{name}: 前提を満たす具体例が無い（`witness {name} 値… 前提の証明…` を書く）"
  return (count, problems.qsort (· < ·))

/-- 確認用の定理を置くモジュール（わざと問題のある定理を書くので、検査の対象にしない） -/
def fixtureModules : List Name := [`CmVerify.Witness.Test]

/--
`#witness_check 名前空間`: 名前空間の、前提の付いた全ての定理に、前提を満たす具体例があることを確かめる。
検査の対象から外れる書き方（名前空間の外の定理、`private` の定理、`def` で書いた証明、自動で作られた定理と見分けのつかない定理）が無いことも確かめる。
-/
elab "#witness_check " ns:ident : command => do
  let (count, problems) ← witnessProblems ns.getId
  let outside ← Theorems.strays ns.getId fixtureModules
  let mut lines : Array String := #[]
  unless problems.isEmpty do
    lines := lines.push s!"前提の付いた定理の具体例: {count} 個のうち {problems.size} 個に問題がある" ++ problems
  unless outside.isEmpty do
    lines := lines.push s!"検査の対象から外れる書き方が {outside.size} 個ある（定理は、名前空間 `{ns.getId}` の中に、`private` を付けずに、`theorem` で書く。名前には、`_` で始まる部分と、Leanが自動で作る定理の名前を使わない）" ++ outside
  unless lines.isEmpty do
    throwError "{"\n".intercalate lines.toList}"
  logInfo m!"✅ 前提の付いた定理の具体例: {count} 個の全てにある\n✅ 検査の対象から外れる定理は無い"

end CmVerify.Witness
