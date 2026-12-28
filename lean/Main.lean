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
  /-- 検証する組（無ければ、項目を分けない） -/
  shard : Option Shard := none
  /-- 検証の全体の時間の上限（分。無ければ、上限は無い） -/
  limit : Option Nat := none

def usage : String :=
  "使い方:
  cmverify meta
  cmverify native [--cm PATH] [--work DIR] [--level quick|full] [--seed N] [--opt 0,3]
                  [--jobs N] [--timeout 秒] [--only proof|exec|tool] [--item 番号,番号] [--shard 組の番号/組の数] [--limit 分] [--check-issues]"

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
    -- 同じ最適化レベルを2回渡されると、証明の準備が、同じファイルに同時に書いてしまう
    | some os => parseArgs r { c with opts := dedup os }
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
  | "--shard" :: v :: r, c =>
    match Shard.parse v with
    | some s => parseArgs r { c with shard := some s }
    | none => .error s!"--shard には、組の番号と組の数を 2/4 の形で渡す（番号は 1 から組の数まで）: {v}"
  | "--limit" :: v :: r, c =>
    match v.toNat? with
    | some (n + 1) => parseArgs r { c with limit := some (n + 1) }
    | _ => .error s!"--limit には、1 以上の分を渡す: {v}"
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
    let noDiags := fun (c : ExecCase) (diags : List String) =>
      if diags.isEmpty || diags.any (·.isEmpty) then
        some s!"{it.id}: 検査 {c.name} に、診断に含まれるはずの文字列が無い（別の誤りで失敗しても成功になってしまう）"
      else none
    let rejects := cases.filterMap fun c =>
      match c.ending with
      | .reject diags =>
        if !c.expect.isEmpty then some s!"{it.id}: 検査 {c.name} はコンパイラが拒否するはずなのに、期待する出力がある"
        else noDiags c diags
      | .rejectOr diags =>
        if c.expect.isEmpty then some s!"{it.id}: 検査 {c.name} に、受理したときに期待する出力が無い"
        else noDiags c diags
      | _ => none
    let cNames := bs.flatMap fun b =>
      let names := b.cSources.map (·.1)
      ((duplicates names).map fun n => s!"{it.id}: まとまり {b.name} に、同じ名前のCのソースが2つ以上ある: {n}") ++
        (names.filter fun n => !n.endsWith ".c" || fileName n != n).map fun n =>
          s!"{it.id}: まとまり {b.name} のCのソースの名前が、`.c` で終わらないか、ファイル名に使えない文字を含む: {n}"
    dupCases ++ dupProofs ++ dupBatches ++ markers ++ rejects ++ cNames
  unknown ++ perItem

/-- nativeバックエンドを検証する（進み具合は `p` に出力する） -/
def runNative (c : Config) (p : Progress) : IO UInt32 := do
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
  let wanted := (catalog.filterMap fun e => wanted.find? (·.id == e.id)) ++ wanted.filter fun it => !catalog.any (·.id == it.id)
  -- 何も入らない組があると、1件も検証せずに成功になってしまう
  if let some shard := c.shard then
    if shard.count > wanted.length then
      IO.eprintln s!"組の数が、検証する項目の数（{wanted.length}）より多い: --shard {shard.label}"
      return 2
  -- 方法の一部だけを動かしたときは、件数の下限などの項目ごとの確認をしない
  let whole := c.proof && c.exec && c.tool
  let known ← loadKnown (root / "known-failures" / "native")
  let mutants ← loadMutants (root / "mutants" / "native")
  let cpu := (← p.track "全体" "準備" fun t => targetCpu cm (c.work / "target") (track := some t)).getD "不明"
  p.say s!"検査を作り、定義の誤りを調べる: {wanted.length} 項目、最適化 {c.opts}、同時に {c.jobs} 個、対象のCPU {cpu}"
  -- 時間のかかる計算は、動いているものとして記録する（`IO.lazyPure` は、計算を記録の間に行わせるため）
  let generated ← p.track "全体" "検査の生成" fun _ => IO.lazyPure fun _ => wanted.map fun it => (it, it.exec c.level c.seed)
  let batches ← match c.shard with
    | none => pure generated
    | some shard => p.track "全体" "項目の組分け" fun _ => do
      let weights ← IO.lazyPure fun _ => generated.map fun (it, bs) => itemWeight c.opts known mutants it bs
      let placed := (assign shard.count weights).zip (generated.zip weights)
      let groups := (List.range shard.count).map fun k => (placed.filter (·.1 == k + 1)).map (·.2)
      let texts := groups.zipIdx.map fun (g, k) =>
        s!"{ { shard with index := k + 1 }.label }（{g.length} 項目、重さ {(g.map (·.2)).sum}）{" ".intercalate (g.map (·.1.1.id))}"
      p.say s!"組 {shard.label} を検証する。分け方: {"、".intercalate texts}"
      pure (groups[shard.index - 1]!.map (·.1))
  let items := batches.map (·.1)
  -- 前の実行の結果が残らないように、検証する項目の作業ディレクトリを空にする
  for it in items do
    let dir := c.work / it.id
    if ← dir.pathExists then IO.FS.removeDirAll dir
  let mut errors : List String ← p.track "全体" "検証の仕組みと検証項目の定義の確認" fun _ => do
    let broken ← Meta.check root
    IO.lazyPure fun _ => broken ++ validate catalog all batches
  for id in dedup (known.map (·.item) ++ mutants.map (·.item)) do
    if !all.any (·.id == id) then
      errors := errors ++ [s!"実装していない検証項目の、既知の失敗か変異の登録がある: {id}"]
  -- 変異は同時に動かすので、同じ項目に、ファイル名が同じになる変異があると、同じファイルに書いてしまう
  for id in dedup (mutants.map (·.item)) do
    for n in duplicates ((mutants.filter (·.item == id)).map (fileName ·.name)) do
      errors := errors ++ [s!"{id}: 同じ名前の変異が2つ以上ある: {n}"]
  let selected := items.map (·.id)
  -- 既知の失敗は、検証する項目のもののうち、この機械で使うものだけを判定に使う
  let allKnown := known.filter (selected.contains ·.item)
  let myKnown := allKnown.filter (·.appliesTo platform)
  let myMutants := mutants.filter (selected.contains ·.item)
  let judged := fun (r : Row) => (r, classify myKnown r)
  let tasks := batches.flatMap fun (it, bs) => bs.map fun b => (it, b)
  let sourceMutants := myMutants.filter (·.kind == .source)
  let toolItems := items.filter fun it => it.tool.isSome || it.negative.isSome
  let issues := dedup (allKnown.map (·.issue))
  -- 動かすものが無い段階は、一覧に出さず、始めもしない
  let proving := c.proof && items.any (!·.proof.isEmpty)
  let running := c.exec && !tasks.isEmpty
  let breaking := c.exec && !sourceMutants.isEmpty
  let examining := c.tool && !toolItems.isEmpty
  let asking := c.checkIssues && !issues.isEmpty
  let execName := fun (opt : Nat) => s!"実行 -O{opt}"
  let breakName := fun (opt : Nat) => s!"わざと壊したソース -O{opt}"
  let toolName := "道具を使う検査"
  let issueName := "既知の失敗のissueの確認"
  p.plan <| (if proving then proofStages else []) ++
    c.opts.flatMap (fun opt => (if running then [execName opt] else []) ++ (if breaking then [breakName opt] else [])) ++
    (if examining then [toolName] else []) ++ (if asking then [issueName] else [])
  for e in errors do p.problem .error "" "" e
  let mut rows : List Row := []
  let mut mres : List MutantResult := []
  if proving then
    let cfg : ProofConfig := { cm, root, work := c.work, opts := c.opts, jobs := c.jobs, timeout := c.proofTimeout }
    let (r, m, e) ← proveItems cfg p myKnown items myMutants
    rows := rows ++ r
    mres := mres ++ m
    errors := errors ++ e
  for opt in c.opts do
    if running then
      let n := (tasks.map (·.2.cases.length)).foldl (· + ·) 0
      let counts := (batches.filter (!·.2.isEmpty)).map fun (it, bs) => (it.id, bs.length)
      let info := s!"{n} 個の検査（{tasks.length} 個のまとまり、{counts.length} 項目）"
      let outs ← p.stage (execName opt) "まとまり" info tasks.length (items := counts) do
        parMap c.jobs tasks fun (it, b) => p.track s!"{it.id} -O{opt}" s!"{b.name} の準備と照合" fun t => do
          let names := knownCases myKnown it.id opt
          let out ← runBatch { cm, dir := c.work / it.id / s!"exec-O{opt}", opt, track := some t } it.id names b
          p.finish it.id (out.map judged)
          pure out
      rows := rows ++ outs.flatten
    if breaking then
      -- わざと壊したソースは、検出できる（照合が不一致になる）ことを確かめる
      let found ← p.stage (breakName opt) "変異" s!"{sourceMutants.length} 個の変異" sourceMutants.length do
        parMap c.jobs sourceMutants fun mu => p.track s!"{mu.item} -O{opt}" s!"mutant-{mu.name} の準備と照合" fun t => do
          let mine := (batches.filter (·.1.id == mu.item)).flatMap (·.2)
          let r : MutantResult ← match ← skipReason (some t) with
            | some why => pure { mutant := mu, opt := some opt, detected := false, detail := why, notRun := true }
            | none =>
              let (detected, detail) ← runSourceMutant { cm, dir := c.work / mu.item / s!"mutant-O{opt}", opt, track := some t } mine mu
              pure { mutant := mu, opt := some opt, detected, detail }
          p.mutant r
          p.finish mu.item []
          pure r
      mres := mres ++ found
  if examining then
    let results ← p.stage toolName "項目" s!"{toolItems.length} 項目" toolItems.length (items := toolItems.map fun it => (it.id, 1)) do
      toolItems.mapM fun it => p.track it.id "道具を使う検査" fun t => do
        if let some why ← skipReason (some t) then
          -- 検査の名前は動かすまで分からないので、最適化レベルごとに1行にまとめる
          let rows : List Row := c.opts.map fun opt =>
            { item := it.id, case := "道具を使う検査の全て", opt, method := .tool, outcome := .notRun, detail := why }
          p.finish it.id (rows.map judged)
          return (rows, [])
        let ctx : ToolCtx := { cm, work := c.work / it.id / "tool", opts := c.opts, level := c.level, seed := c.seed, jobs := c.jobs }
        let found ← match it.tool with
          | some f => f ctx
          | none => pure []
        -- わざと壊した出力を検査に渡し、検出できることを確かめる
        let negatives ← match it.negative with
          | some f => f ctx
          | none => pure []
        let broken := negatives.map fun n =>
          let mu : Mutant := { item := it.id, name := n.name, kind := .tool, case := "-", find := "", replace := "", why := n.why }
          ({ mutant := mu, opt := none, detected := n.detected, detail := n.detail } : MutantResult)
        broken.forM p.mutant
        p.finish it.id (found.map judged)
        pure (found, broken)
    rows := rows ++ results.flatMap (·.1)
    mres := mres ++ results.flatMap (·.2)
  -- 動かしていないものがあるときは、件数の下限などを確かめられない
  let complete := whole && (← p.skipReason).isNone
  let collected := rows
  let (classified, stale) ← p.track "全体" "結果の集計" fun _ => IO.lazyPure fun _ =>
    let merged := mergeRows collected
    -- 今回動かした最適化レベルについて、当たる結果が1件も無い登録を探す
    let stale := if complete then
        myKnown.filter fun k => (k.opt.filter c.opts.contains).any fun o => !merged.any fun r => r.opt == o && k.matches r
      else []
    (merged.map judged, stale)
  let mut closed : List Known := []
  if complete then
    for it in items do
      -- 1件も検証せずに成功になるのを防ぐ
      for opt in c.opts do
        let n := (classified.filter fun (r, st) => r.item == it.id && r.opt == opt &&
          (match st with | .ok | .knownFail _ => true | _ => false)).length
        if n < it.minCases then
          errors := errors ++ [s!"{it.id} -O{opt}: 検証した組み合わせが {n} 件で、下限の {it.minCases} 件を下回る"]
      if !mres.any (·.mutant.item == it.id) then
        errors := errors ++ [s!"{it.id}: わざと壊した出力が1件も登録されていない（検証が誤りを見逃さないことを確かめられない）"]
  if asking then
    -- 他の機械だけで使う登録のissueも確かめる
    let states ← p.stage issueName "問い合わせ" s!"{issues.length} 件" 1 do
      p.track "issue" "状態の判定" fun t => do
        let states ← match ← skipReason (some t) with
          | some why => pure (.error why)
          | none => Issue.fetchStates (some t)
        p.finish "" []
        pure states
    match states with
    | .error e => errors := errors ++ [s!"既知の失敗のissueの状態を確かめられない: {e}"]
    | .ok states =>
      for n in issues do
        match states[n]? with
        | some true => closed := closed ++ allKnown.filter (·.issue == n)
        | some false => pure ()
        | none => errors := errors ++ [s!"#{n} の状態を確かめられない"]
  let over ← p.settle
  if over then
    let rest := (classified.filter (·.2 == .notRun)).length
    let untried := (mres.filter (·.notRun)).length
    errors := errors ++ [s!"時間の上限（{c.limit.getD 0}分）を過ぎた（未実施の組み合わせ {rest} 件、試していない壊した出力 {untried} 件）"]
  let summary : Summary := {
    catalog, implemented := all.map (·.id), selected, known := allKnown
    rows := classified, mutants := mres, stale, closed, issuesChecked := c.checkIssues, errors }
  let version ← p.track "全体" "報告の準備" fun t => runTracked (some t) "`cm --version` の実行" cm #["--version"] (env := cleanEnv)
  let unchecked := "（件数の下限、変異の有無、どの組み合わせにも当たらない既知の失敗は確かめていない）"
  let scope := (if whole then "" else s!"\n- 方法の一部だけを動かした{unchecked}") ++
    (if over then s!"\n- 時間の上限（{c.limit.getD 0}分）を過ぎた{if complete then "" else unchecked}" else "")
  let methods := (if c.proof then ["証明"] else []) ++ (if c.exec then ["実行"] else []) ++ (if c.tool then ["検査"] else [])
  let part := match c.shard with
    | some shard => s!"\n- 組: {shard.label}（検証項目を {shard.count} 個の組に分け、{shard.index} 番目の組の {items.length} 項目だけを検証した）"
    | none => ""
  let settings := s!"- `cm`: {Str.trim version.stdout}\n- 機械: {platform}、対象のCPU: {cpu}\n- 量: {if c.level == .quick then "quick" else "full"}、種: {c.seed}、最適化: {", ".intercalate (c.opts.map (s!"-O{·}"))}\n- 方法: {"、".intercalate methods}{part}{scope}"
  let report := c.work / "report.md"
  -- CIのジョブのサマリーには大きさの上限があるので、件数にまとめた概要を別のファイルに書く
  let digest := c.work / "summary.md"
  p.track "全体" "報告の作成" fun _ => do
    IO.FS.writeFile report (← IO.lazyPure fun _ => summary.markdown "native" settings)
    IO.FS.writeFile digest (← IO.lazyPure fun _ => summary.digest "native" settings)
  IO.println summary.console
  IO.println s!"報告: {report}"
  IO.println s!"概要: {digest}"
  if summary.problems == 0 then
    IO.println "✅ 検証に成功した"
    pure 0
  else
    IO.println s!"❌ 検証に失敗した（{summary.problems} 件）"
    pure 1

/-- 引数のとおりに動かし、終了コードを返す -/
def dispatch (args : List String) : IO UInt32 := do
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
    | .ok c =>
      let p ← Progress.new c.jobs (limit := c.limit)
      p.watching (runNative c p)
    | .error e =>
      IO.eprintln e
      pure 2
  | _ =>
    IO.eprintln usage
    pure 2

/--
終わるときは、残ったスレッドを待たない。
止められなかったプロセスの出力を読むスレッドが残っていると、`main` から普通に返っても、その出力が閉じられるまでプログラムが終わらないためである。
-/
def main (args : List String) : IO UInt32 := do
  let code ← try dispatch args catch e =>
    let _ ← (IO.eprintln s!"例外で終わった: {e}").toBaseIO
    pure 1
  for stream in [← IO.getStdout, ← IO.getStderr] do
    let _ ← stream.flush.toBaseIO
  IO.Process.exit code.toUInt8
