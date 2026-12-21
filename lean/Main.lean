import CmVerify

/-!
# `cmverify` コマンド

- `cmverify meta`: 検証の仕組みのソースの規則を検査する
- `cmverify native [オプション]`: nativeバックエンドを検証する

`lean/` を作業ディレクトリにして `lake exe cmverify ...` で動かす（`make verify-native` から呼ぶ）。
-/

open CmVerify CmVerify.Gen CmVerify.Report CmVerify.Backend CmVerify.Proof

/-- 設定 -/
structure Config where
  cm : String := "../cm"
  work : System.FilePath := "../.tmp/verify/native"
  level : Level := .quick
  seed : Nat := 1
  opts : List Nat := [0, 3]
  jobs : Nat := 4
  /-- 1つの定理の `bv_decide` の上限（秒） -/
  proofTimeout : Nat := 60
  checkIssues : Bool := false
  proof : Bool := true
  exec : Bool := true

def usage : String :=
  "使い方:
  cmverify meta
  cmverify native [--cm PATH] [--work DIR] [--level quick|full] [--seed N] [--opt 0,3]
                  [--jobs N] [--timeout 秒] [--only proof|exec] [--check-issues]"

/-- 引数を読む -/
def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--cm" :: v :: r, c => parseArgs r { c with cm := v }
  | "--work" :: v :: r, c => parseArgs r { c with work := v }
  | "--level" :: "quick" :: r, c => parseArgs r { c with level := .quick }
  | "--level" :: "full" :: r, c => parseArgs r { c with level := .full }
  | "--seed" :: v :: r, c =>
    match v.toNat? with
    | some n => parseArgs r { c with seed := n }
    | none => .error s!"--seed には数を渡す: {v}"
  | "--opt" :: v :: r, c =>
    match (v.splitOn ",").mapM String.toNat? with
    | some os => parseArgs r { c with opts := os }
    | none => .error s!"--opt には 0,3 の形で渡す: {v}"
  | "--jobs" :: v :: r, c =>
    match v.toNat? with
    | some n => parseArgs r { c with jobs := max n 1 }
    | none => .error s!"--jobs には数を渡す: {v}"
  | "--timeout" :: v :: r, c =>
    match v.toNat? with
    | some n => parseArgs r { c with proofTimeout := n }
    | none => .error s!"--timeout には秒数を渡す: {v}"
  | "--only" :: "proof" :: r, c => parseArgs r { c with exec := false }
  | "--only" :: "exec" :: r, c => parseArgs r { c with proof := false }
  | "--check-issues" :: r, c => parseArgs r { c with checkIssues := true }
  | x :: _, _ => .error s!"知らない引数: {x}\n{usage}"

/-- 関数の定義の部分だけで文字列を置き換える -/
def mutateFunction (ir : String) (fname : String) (find replace : String) : Except String String := do
  let lines := ir.splitOn "\n"
  let some start := lines.findIdx? fun l => l.startsWith "define " && Str.hasSub l s!"@{fname}("
    | throw s!"IRに関数 @{fname} が無い"
  let some len := (lines.drop start).findIdx? (· == "}")
    | throw s!"関数 @{fname} の終わりが無い"
  let body := "\n".intercalate ((lines.drop start).take (len + 1))
  if !Str.hasSub body find then throw s!"関数 @{fname} に「{find}」が無い（IRの形が変わったので、変異を直す）"
  let body' := replace.intercalate (body.splitOn find)
  pure ("\n".intercalate (lines.take start ++ [body'] ++ lines.drop (start + len + 1)))

/-- 反例を実行で確かめ、結果の説明を返す -/
def confirm (c : Config) (cm : String) (opt : Nat) (op : Op) (args : List Val) : IO String := do
  let p := confirmProgram s!"confirm-{op.fname}" op args
  let o ← Native.compileRun { cm, dir := c.work / s!"confirm-O{opt}", opt } p
  match Native.judge o with
  | [(_, some why)] => pure s!"実行でも違う（{p.checks.headD default |>.describe}: {why}）"
  | [(_, none)] => pure "実行では一致した（意味論か変換の誤りを疑う）"
  | _ => pure "実行で確かめられない"

/-- 定理のファイルを書き、確かめる -/
def proveFiles (c : Config) (root : System.FilePath) (dir : System.FilePath) (groups : List (String × List Thm)) :
    IO (List (Thm × Verdict)) := do
  let files ← groups.mapM fun (name, thms) => do
    let path := dir / s!"{name}.lean"
    IO.FS.writeFile path (assemble thms)
    pure (path, thms)
  let results ← parMap c.jobs files fun (path, thms) => do
    checkFile root (← IO.FS.realPath path) thms ((thms.length * c.proofTimeout * 2 + 300) * 1000)
  pure results.flatten

/-- 全ての入力についての証明と、わざと壊した出力の検出 -/
def proveNative (c : Config) (root : System.FilePath) (cm : String) (ops : List Op) (mutants : List Mutant) :
    IO (List Row × List MutantResult × List String) := do
  let dir := c.work / "proof"
  IO.FS.createDirAll dir
  let src := dir / "module.cm"
  IO.FS.writeFile src (proofModule ops)
  let mut rows : Array Row := #[]
  let mut mres : Array MutantResult := #[]
  let mut errors : Array String := #[]
  for opt in c.opts do
    let odir := dir / s!"O{opt}"
    match ← Native.emitIr cm odir opt src with
    | .error e =>
      errors := errors.push s!"-O{opt}: {e}"
    | .ok ir =>
      let (m, _) := Llvm.Parse.parseModule ir
      let mut thms : Array Thm := #[]
      for (op, i) in ops.zipIdx do
        match Llvm.Translate.translate m op.fname with
        | .ok r =>
          let ns := s!"T{i}"
          thms := thms.push { op, opt, ns, text := theoremText ns op r c.proofTimeout }
        | .error e =>
          let row : Row := { item := op.item, case := op.fname, opt, method := .proof, outcome := .notRun,
                             detail := s!"IRを変換できない: {e}" }
          rows := rows.push row
      let items := dedup (thms.toList.map (·.op.item))
      let groups := items.map fun it => (it.toLower, thms.toList.filter (·.op.item == it))
      for (t, v) in ← proveFiles c root odir groups do
        let mut row := toRow opt t v
        if let .counterexample assign _ := v then
          match counterArgs t.op assign with
          | some args => row := { row with detail := row.detail ++ "。" ++ (← confirm c cm opt t.op args) }
          | none => pure ()
        rows := rows.push row
      -- わざと壊した出力は、検出できる（証明が通らない）ことを確かめる
      let mut mthms : Array (Mutant × Thm) := #[]
      for (mu, j) in mutants.zipIdx do
        match ops.find? (·.fname == mu.case) with
        | none => mres := mres.push { mutant := mu, opt, detected := false, detail := s!"演算の表に {mu.case} が無い" }
        | some op =>
          match mutateFunction ir mu.case mu.find mu.replace with
          | .error e => mres := mres.push { mutant := mu, opt, detected := false, detail := e }
          | .ok ir' =>
            let (m', _) := Llvm.Parse.parseModule ir'
            match Llvm.Translate.translate m' mu.case with
            | .error e => mres := mres.push { mutant := mu, opt, detected := true, detail := s!"変換で止まる: {e}" }
            | .ok r =>
              let ns := s!"M{j}"
              mthms := mthms.push (mu, { op, opt, ns, text := theoremText ns op r c.proofTimeout })
      if !mthms.isEmpty then
        for (t, v) in ← proveFiles c root odir [("mutants", mthms.toList.map (·.2))] do
          let some (mu, _) := mthms.toList.find? (·.2.ns == t.ns) | pure ()
          let (detected, detail) := match v with
            | .proved _ => (false, "証明が通ってしまう")
            | .counterexample assign _ => (true, s!"反例 {", ".intercalate (assign.map fun (n, x) => s!"{n} = {x}")}")
            | .timeout => (false, "証明が時間切れ")
            | .error msg => (true, s!"証明が通らない: {msg}")
          mres := mres.push { mutant := mu, opt, detected, detail }
  pure (rows.toList, mres.toList, errors.toList)

/-- 実行して照合する -/
def execNative (c : Config) (cm : String) (ops : List Op) : IO (List Row) := do
  let progs := programs ops c.level c.seed
  let mut rows : Array Row := #[]
  for opt in c.opts do
    let outs ← parMap c.jobs progs (Native.compileRun { cm, dir := c.work / s!"exec-O{opt}", opt })
    rows := rows ++ (outs.flatMap (Native.rows opt)).toArray
  pure rows.toList

/-- issueが閉じているかどうか -/
def issueClosed (n : Nat) : IO (Option Bool) := do
  let r ← run "gh" #["issue", "view", toString n, "--json", "state", "--jq", ".state"] (timeoutMs := 30000)
  if r.code != some 0 then pure none else pure (some (Str.trim r.stdout == "CLOSED"))

def runNative (c : Config) : IO UInt32 := do
  let root : System.FilePath := "."
  let cm ← IO.FS.realPath c.cm
  IO.FS.createDirAll c.work
  let ops := allOps
  let mut rows : List Row := []
  let mut mres : List MutantResult := []
  let mut errors : List String := (← Meta.check root)
  let mutants ← loadMutants (root / "mutants" / "native.json")
  if c.proof then
    IO.println s!"証明: {ops.length} 個の関数 × 最適化 {c.opts}"
    let (r, m, e) ← proveNative c root cm.toString ops mutants
    rows := rows ++ r
    mres := m
    errors := errors ++ e
  if c.exec then
    IO.println s!"実行: {(programs ops c.level c.seed).length} 個のプログラム × 最適化 {c.opts}"
    rows := rows ++ (← execNative c cm.toString ops)
  let merged := mergeRows rows
  let known ← loadKnown (root / "known-failures" / "native.json")
  let classified := merged.map fun r => (r, classify known r)
  let stale := known.filter fun k => k.opt.any fun o => !merged.any fun r => r.item == k.item && r.case == k.case && r.opt == o
  let mut closed : List Known := []
  if c.checkIssues then
    for k in known do
      match ← issueClosed k.issue with
      | some true => closed := closed ++ [k]
      | some false => pure ()
      | none => errors := errors ++ [s!"#{k.issue} の状態を確かめられない"]
  let summary : Summary := { rows := classified, mutants := mres, stale, closed, issuesChecked := c.checkIssues, errors }
  let version ← run cm.toString #["--version"] (env := Native.cleanEnv)
  let settings := s!"- `cm`: {Str.trim version.stdout}\n- 量: {if c.level == .quick then "quick" else "full"}、種: {c.seed}、最適化: {", ".intercalate (c.opts.map (s!"-O{·}"))}\n- 方法: {if c.proof then "証明 " else ""}{if c.exec then "実行" else ""}"
  let report := c.work / "report.md"
  IO.FS.writeFile report (summary.markdown "native" settings)
  IO.println summary.console
  IO.println s!"報告: {report}"
  if summary.problems == 0 then
    IO.println "✅ 検証に成功した"
    pure 0
  else
    IO.println s!"❌ 検証に失敗した（{summary.problems} 件）"
    pure 1

def main (args : List String) : IO UInt32 := do
  match args with
  | ["meta"] =>
    let v ← Meta.check "."
    for x in v do IO.eprintln x
    if v.isEmpty then
      IO.println "✅ 検証の仕組みのソースに禁止した書き方は無い"
      pure 0
    else pure 1
  | "native" :: rest =>
    match parseArgs rest {} with
    | .ok c => runNative c
    | .error e =>
      IO.eprintln e
      pure 2
  | _ =>
    IO.eprintln usage
    pure 2
