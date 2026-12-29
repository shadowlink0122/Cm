import CmVerify.Theorems

/-!
# 証明した定理を、照合のための名前で宣言し直す

`lake comparator` は、命題のモジュール（`Challenge`）と証明のモジュール（`Solution`）にある、同じ名前の定理の命題を比べる。
定義と定理は同じファイルに書いてあるので、命題のモジュールは、定理と同じ名前を使えない（定義を取り込むと、定理も一緒に入ってくる）。
そこで、どちらのモジュールでも、定理の名前の後ろに `.stmt` を付ける（`foo` の命題は `foo.stmt`）。

- 命題のモジュールは、命題を手で書き、証明を `sorry` にする
- 証明のモジュールは、`restate_all` が、証明した定理の型をそのまま命題にし、その定理を証明にして宣言する（書き写さないので、証明した定理と食い違わない）
-/

open Lean Elab Command

namespace Solution

/-- 照合のための名前（定理の名前の後ろに `stmt` を付ける） -/
def stmtName (name : Name) : Name := .str name "stmt"

/-- 照合のための名前かどうか -/
def isStmtName : Name → Bool
  | .str _ "stmt" => true
  | _ => false

/-- `restate_all 名前空間`: 名前空間の全ての定理を、照合のための名前で宣言し直す -/
elab "restate_all " ns:ident : command => do
  let names ← CmVerify.Theorems.written ns.getId
  for name in names do
    let some info := (← getEnv).find? name | continue
    liftCoreM <| addDecl <| .thmDecl {
      name := stmtName name
      levelParams := info.levelParams
      type := info.type
      value := mkConst name (info.levelParams.map mkLevelParam)
    }
  logInfo m!"{names.size} 個の定理を、照合のための名前で宣言し直した"

/-- 式が使う定数のうち、もう一方の式が使っていないもの -/
def onlyIn (a b : Expr) : Array Name :=
  let used := b.getUsedConstants
  a.getUsedConstants.filter (!used.contains ·)

/-- 宣言のあるモジュール（今のファイルの宣言なら `none`） -/
def moduleOf (env : Environment) (name : Name) : Option Name :=
  (env.getModuleIdxFor? name).map fun idx => env.header.moduleNames[idx.toNat]!

/--
名前が `ns` で始まる定理と、その命題（定理の名前の後ろに `.stmt` を付けた定理）を突き合わせる。
返すのは、定理の名前と、合わないものの説明である。

- 命題の無い定理
- 定理の無い命題
- 型の違う命題（どこが違うかの手がかりに、片方だけが使う定数を出す）
- 置き場所の違うもの（定理は名前が `theoremRoot` で始まるモジュールに、命題は名前が `stmtRoot` で始まるモジュールに書く。今のファイルに書いたものは調べない）
-/
def stmtProblems (ns : Name) (theoremRoot : Name := `CmVerify) (stmtRoot : Name := `Challenge) :
    CommandElabM (Array Name × Array String) := do
  let env ← getEnv
  let theorems := (← CmVerify.Theorems.written ns).filter (!isStmtName ·)
  let mut problems : Array String := #[]
  for name in theorems do
    let some proved := env.find? name | continue
    if let some m := moduleOf env name then
      unless theoremRoot.isPrefixOf m do
        problems := problems.push s!"{name}: 定理が、`{theoremRoot}` のモジュールでなく、{m} にある"
    match env.find? (stmtName name) with
    | some (.thmInfo claimed) =>
      if let some m := moduleOf env (stmtName name) then
        unless stmtRoot.isPrefixOf m do
          problems := problems.push s!"{name}: 命題が、`{stmtRoot}` のモジュールでなく、{m} にある"
      if proved.type != claimed.type || proved.levelParams != claimed.levelParams then
        problems := problems.push
          s!"{name}: 命題が、証明した定理と違う（定理だけが使う定数: {onlyIn proved.type claimed.type}、命題だけが使う定数: {onlyIn claimed.type proved.type}）"
    | some _ => problems := problems.push s!"{name}: 命題（{stmtName name}）を、`theorem` で書く"
    | none => problems := problems.push s!"{name}: 命題（{stmtName name}）が無い"
  -- 定理でない宣言（`stmt` という名前の構成子など）は、命題として数えない
  for (name, info) in env.constants.toList do
    if let (.str base "stmt", .thmInfo _) := (name, info) then
      if ns.isPrefixOf name && !name.isInternal && !theorems.contains base then
        problems := problems.push s!"{name}: 命題に合う定理（{base}）が無い"
  return (theorems, problems.qsort (· < ·))

/-- 証明が `sorry` だけかどうか（`fun 仮引数… => sorry` の形） -/
def isSorryProof : Expr → Bool
  | .lam _ _ body _ => isSorryProof body
  | .mdata _ e => isSorryProof e
  | e => e.getAppFn.isConstOf ``sorryAx

/--
命題のモジュールにある宣言が、命題（名前空間 `ns` の、証明が `sorry` だけの `名前.stmt` の定理）でなければ、説明を返す。
記法、定義、インスタンスは、命題の文面を別の意味に読み替えられるので、命題のモジュールに置けないようにする。
-/
def declProblem (ns : Name) (name : Name) (info : ConstantInfo) : Option String :=
  match info with
  | .thmInfo thm =>
    if !isStmtName name then some s!"{name}: 命題の名前は、`.stmt` で終える"
    else if !ns.isPrefixOf name then some s!"{name}: 命題が、名前空間 `{ns}` の外にある（合う定理を探せない）"
    else if !isSorryProof thm.value then some s!"{name}: 命題の証明は、`sorry` だけにする"
    else none
  | _ => some s!"{name}: 命題でない宣言である（命題のモジュールには、定義、記法、インスタンスを置けない）"

/--
命題のモジュール（名前が `stmtRoot` で始まるモジュール）にある宣言のうち、命題でないものの説明を返す。
文面の形は `cmverify meta` が調べるが、ここでは、ビルドした結果で確かめる（文面の検査をすり抜けた宣言も、環境には残る）。
-/
def challengeProblems (ns : Name) (stmtRoot : Name := `Challenge) : CommandElabM (Array String) := do
  let env ← getEnv
  let mut problems : Array String := #[]
  for (name, info) in env.constants.toList do
    let some m := moduleOf env name | continue
    unless stmtRoot.isPrefixOf m do continue
    if let some problem := declProblem ns name info then
      problems := problems.push s!"{problem}（{m}）"
  return problems.qsort (· < ·)

/--
`#stmt_check "ファイル"`: 名前空間 `CmVerify` の定理と、`Challenge/` に書いた命題を突き合わせる。
`CmVerify` の全体と `Challenge` を取り込んだ環境で使う（`scripts/lean/gate/compare.sh`。命題のファイルが取り込むモジュールだけだと、命題のファイルの無いモジュールの定理を見逃す）。

- 合わないものと、命題のモジュールにある命題でない宣言があれば、エラーにする
- 無ければ、`lake comparator` の設定（照合するモジュール、定理の名前、使ってよい公理）をファイルに書く

`lake comparator` はLinuxでしか動かないので、どのOSでも食い違いが分かるように、ここでも型を比べる。
型が違う原因で多いのは、命題の中の `match` と、組を分解する `fun (a, b) => …` である（定理ごとに別の名前の補助の定義が作られるので、同じ書き方でも型が一致しない。射影などで書き換える）。
-/
elab "#stmt_check " path:str : command => do
  let (theorems, mismatched) ← stmtProblems `CmVerify
  let problems := mismatched ++ (← challengeProblems `CmVerify)
  -- 定理が1個も見えないのは、取り込みの誤りである（照合する定理が無いまま、合格にしない）
  if theorems.isEmpty then
    throwError "命題と定理の突き合わせ: 定理が1個も無い（`CmVerify` の全体を取り込んで使う）"
  if problems.isEmpty then
    let config := Json.mkObj [
      ("challenge_module", "Challenge"),
      ("solution_module", "Solution"),
      ("theorem_names", Json.arr (theorems.map fun n => Json.str (stmtName n).toString)),
      ("permitted_axioms", Json.arr #["propext", "Quot.sound", "Classical.choice"])]
    IO.FS.writeFile path.getString (config.pretty ++ "\n")
    logInfo m!"命題と定理の突き合わせ: {theorems.size} 個が一致した"
  else
    throwError "命題と定理の突き合わせ: {problems.size} 個が合わない\n{"\n".intercalate problems.toList}"

end Solution
