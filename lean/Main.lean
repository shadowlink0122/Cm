import CmVerify

/-!
# `cmverify` コマンド

- `cmverify meta`: 検証の仕組みのソースの規則を検査する
- `cmverify native [オプション]`: nativeバックエンドを検証する

`lean/` を作業ディレクトリにして `./.lake/build/bin/cmverify ...` で動かす（`make verify-native` から呼ぶ）。
-/

open CmVerify CmVerify.Gen CmVerify.Report CmVerify.Backend CmVerify.Backend.Native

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
  /-- 道具を使う検査を動かすかどうか -/
  tool : Bool := true
  /-- 検証する項目の番号（空なら、実装した全ての項目） -/
  items : List String := []

def usage : String :=
  "使い方:
  cmverify meta
  cmverify native [--cm PATH] [--work DIR] [--level quick|full] [--seed N] [--opt 0,3]
                  [--jobs N] [--timeout 秒] [--only proof|exec|tool] [--item 番号,番号] [--check-issues]"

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
  | "--only" :: "proof" :: r, c => parseArgs r { c with exec := false, tool := false }
  | "--only" :: "exec" :: r, c => parseArgs r { c with proof := false, tool := false }
  | "--only" :: "tool" :: r, c => parseArgs r { c with proof := false, exec := false }
  | "--item" :: v :: r, c => parseArgs r { c with items := c.items ++ Str.splitTrim v "," }
  | "--check-issues" :: r, c => parseArgs r { c with checkIssues := true }
  | x :: _, _ => .error s!"知らない引数: {x}\n{usage}"

/-- 2回以上現れる要素 -/
def duplicates (xs : List String) : List String :=
  dedup (xs.filter fun x => (xs.filter (· == x)).length > 1)

/-- 検証項目の定義の誤りを調べる（番号、検査の名前の重複、目印と紛れる出力） -/
def validate (catalog : List Catalog.Entry) (all : List Item) (batches : List (Item × List Batch)) : List String :=
  let unknown := (all.filter fun it => !catalog.any (·.id == it.id)).map fun it =>
    s!"検証項目の一覧に無い番号の項目がある: {it.id}"
  let perItem := batches.flatMap fun (it, bs) =>
    let cases := bs.flatMap (·.cases)
    let dupCases := (duplicates (cases.map (·.name))).map fun n => s!"{it.id}: 同じ名前の検査が2つ以上ある: {n}"
    let dupProofs := (duplicates (it.proof.map (·.name))).map fun n => s!"{it.id}: 同じ名前の証明の対象が2つ以上ある: {n}"
    let dupBatches := (duplicates (bs.map (·.name))).map fun n => s!"{it.id}: 同じ名前のまとまりが2つ以上ある: {n}"
    let markers := (cases.filter fun c => c.whole.isNone && c.expect.any fun l => !l.isUnspec && l.text.startsWith "#").map fun c =>
      s!"{it.id}: 検査 {c.name} の期待する出力に、`#` で始まる行がある（検査の区切りの目印と紛れる）"
    let rejects := cases.filterMap fun c =>
      match c.ending with
      | .reject diags =>
        if !c.expect.isEmpty then some s!"{it.id}: 検査 {c.name} はコンパイラが拒否するはずなのに、期待する出力がある"
        else if diags.isEmpty || diags.any (·.isEmpty) then
          some s!"{it.id}: 検査 {c.name} に、診断に含まれるはずの文字列が無い（別の誤りで失敗しても成功になってしまう）"
        else none
      | _ => none
    let cNames := bs.flatMap fun b =>
      let names := b.cSources.map (·.1)
      ((duplicates names).map fun n => s!"{it.id}: まとまり {b.name} に、同じ名前のCのソースが2つ以上ある: {n}") ++
        (names.filter fun n => !n.endsWith ".c" || fileName n != n).map fun n =>
          s!"{it.id}: まとまり {b.name} のCのソースの名前が、`.c` で終わらないか、ファイル名に使えない文字を含む: {n}"
    dupCases ++ dupProofs ++ dupBatches ++ markers ++ rejects ++ cNames
  unknown ++ perItem

/-- issueが閉じているかどうか -/
def issueClosed (n : Nat) : IO (Option Bool) := do
  let r ← run "gh" #["issue", "view", toString n, "--json", "state", "--jq", ".state"] (timeoutMs := 30000)
  if r.code != some 0 then pure none else pure (some (Str.trim r.stdout == "CLOSED"))

def runNative (c : Config) : IO UInt32 := do
  let root : System.FilePath := "."
  let cm := (← IO.FS.realPath c.cm).toString
  IO.FS.createDirAll c.work
  let catalog ← Catalog.load "native"
  -- 同じ番号の項目は、複数のモジュールに分けて書いてあっても1つにまとめる
  let all := mergeItems Items.all
  let unknownArgs := c.items.filter fun id => !all.any (·.id == id)
  if !unknownArgs.isEmpty then
    IO.eprintln s!"実装していない検証項目: {", ".intercalate unknownArgs}"
    return 2
  -- 検証項目の一覧の順に並べる
  let wanted := if c.items.isEmpty then all else all.filter (c.items.contains ·.id)
  let items := (catalog.filterMap fun e => wanted.find? (·.id == e.id)) ++ wanted.filter fun it => !catalog.any (·.id == it.id)
  -- 前の実行の結果が残らないように、検証する項目の作業ディレクトリを空にする
  for it in items do
    let dir := c.work / it.id
    if ← dir.pathExists then IO.FS.removeDirAll dir
  -- 方法の一部だけを動かしたときは、件数の下限などの項目ごとの確認をしない
  let whole := c.proof && c.exec && c.tool
  let known ← loadKnown (root / "known-failures" / "native")
  let mutants ← loadMutants (root / "mutants" / "native")
  let batches := items.map fun it => (it, it.exec c.level c.seed)
  let mut errors : List String := (← Meta.check root) ++ validate catalog all batches
  for id in dedup (known.map (·.item) ++ mutants.map (·.item)) do
    if !all.any (·.id == id) then
      errors := errors ++ [s!"実装していない検証項目の、既知の失敗か変異の登録がある: {id}"]
  let selected := items.map (·.id)
  -- 既知の失敗は、検証する項目のもののうち、この機械で使うものだけを判定に使う
  let allKnown := known.filter (selected.contains ·.item)
  let myKnown := allKnown.filter (·.appliesTo platform)
  let myMutants := mutants.filter (selected.contains ·.item)
  let mut rows : List Row := []
  let mut mres : List MutantResult := []
  if c.proof then
    let n := (items.map (·.proof.length)).foldl (· + ·) 0
    IO.println s!"証明: {n} 個の関数 × 最適化 {c.opts}"
    let (r, m, e) ← proveItems { cm, root, work := c.work, opts := c.opts, jobs := c.jobs, timeout := c.proofTimeout } items myMutants
    rows := rows ++ r
    mres := mres ++ m
    errors := errors ++ e
  if c.exec then
    let tasks := batches.flatMap fun (it, bs) => bs.map fun b => (it, b)
    let n := (tasks.map (·.2.cases.length)).foldl (· + ·) 0
    IO.println s!"実行: {n} 個の検査（{tasks.length} 個のまとまり）× 最適化 {c.opts}"
    for opt in c.opts do
      let outs ← parMap c.jobs tasks fun (it, b) =>
        let names := (myKnown.filter fun k => k.item == it.id && k.opt.contains opt && k.method != some .proof && k.method != some .tool).map (·.case)
        runBatch { cm, dir := c.work / it.id / s!"exec-O{opt}", opt } it.id names b
      rows := rows ++ outs.flatten
      -- わざと壊したソースは、検出できる（照合が不一致になる）ことを確かめる
      for mu in myMutants.filter (·.kind == .source) do
        let mine := (batches.filter (·.1.id == mu.item)).flatMap (·.2)
        let (detected, detail) ← runSourceMutant { cm, dir := c.work / mu.item / s!"mutant-O{opt}", opt } mine mu
        mres := mres ++ [{ mutant := mu, opt := some opt, detected, detail }]
  if c.tool then
    for it in items do
      let ctx : ToolCtx := { cm, work := c.work / it.id / "tool", opts := c.opts, level := c.level, seed := c.seed, jobs := c.jobs }
      if let some f := it.tool then
        IO.println s!"検査: {it.id}"
        rows := rows ++ (← f ctx)
      -- わざと壊した出力を検査に渡し、検出できることを確かめる
      if let some f := it.negative then
        for n in ← f ctx do
          let mu : Mutant := { item := it.id, name := n.name, kind := .tool, case := "-", find := "", replace := "", why := n.why }
          mres := mres ++ [{ mutant := mu, opt := none, detected := n.detected, detail := n.detail }]
  let merged := mergeRows rows
  let classified := merged.map fun r => (r, classify myKnown r)
  let mut stale : List Known := []
  let mut closed : List Known := []
  if whole then
    -- 今回動かした最適化レベルについて、当たる結果が1件も無い登録を探す
    stale := myKnown.filter fun k => (k.opt.filter c.opts.contains).any fun o =>
      !merged.any fun r => r.opt == o && k.matches r
    for it in items do
      -- 1件も検証せずに成功になるのを防ぐ
      for opt in c.opts do
        let n := (classified.filter fun (r, st) => r.item == it.id && r.opt == opt &&
          (match st with | .ok | .knownFail _ => true | _ => false)).length
        if n < it.minCases then
          errors := errors ++ [s!"{it.id} -O{opt}: 検証した組み合わせが {n} 件で、下限の {it.minCases} 件を下回る"]
      if !mres.any (·.mutant.item == it.id) then
        errors := errors ++ [s!"{it.id}: わざと壊した出力が1件も登録されていない（検証が誤りを見逃さないことを確かめられない）"]
  if c.checkIssues then
    -- 他の機械だけで使う登録のissueも確かめる（issueごとに1回だけ問い合わせる）
    for n in dedup (allKnown.map (·.issue)) do
      match ← issueClosed n with
      | some true => closed := closed ++ allKnown.filter (·.issue == n)
      | some false => pure ()
      | none => errors := errors ++ [s!"#{n} の状態を確かめられない"]
  let summary : Summary := {
    catalog, implemented := all.map (·.id), selected, known := allKnown
    rows := classified, mutants := mres, stale, closed, issuesChecked := c.checkIssues, errors }
  let version ← run cm #["--version"] (env := cleanEnv)
  let scope := if whole then "" else "\n- 方法の一部だけを動かした（件数の下限、変異の有無、どの組み合わせにも当たらない既知の失敗は確かめていない）"
  let methods := (if c.proof then ["証明"] else []) ++ (if c.exec then ["実行"] else []) ++ (if c.tool then ["検査"] else [])
  let settings := s!"- `cm`: {Str.trim version.stdout}\n- 機械: {platform}\n- 量: {if c.level == .quick then "quick" else "full"}、種: {c.seed}、最適化: {", ".intercalate (c.opts.map (s!"-O{·}"))}\n- 方法: {"、".intercalate methods}{scope}"
  let report := c.work / "report.md"
  IO.FS.writeFile report (summary.markdown "native" settings)
  -- CIのジョブのサマリーには大きさの上限があるので、件数にまとめた概要を別のファイルに書く
  let digest := c.work / "summary.md"
  IO.FS.writeFile digest (summary.digest "native" settings)
  IO.println summary.console
  IO.println s!"報告: {report}"
  IO.println s!"概要: {digest}"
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
