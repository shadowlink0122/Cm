import CmVerify.Bnf.Run
import CmVerify.Bnf.Source
import CmVerify.Bnf.Program.Run
import CmVerify.Backend.Process

/-!
# `cmbnf source`

バックエンドが受け付ける構文の文法（`native/source.bnf` など）の `@reject` が、実装と合うことを確かめる。
`cm` が要るので、`cmbnf check` と分けてある（`make verify-bnf-programs` が、`cmbnf programs` の後に動かす）。

1. 文法を読み、バックエンドの文法ごとに、`@reject` の選択肢と診断を並べる
2. 診断が、実装にあることを確かめる（`Bnf/Diagnostic.lean`）
3. `@reject` ごとに、その選択肢を使うプログラムを `cm compile`（最適化なし）でコンパイルし、診断を出して失敗することを確かめる
4. `@reject` の無い選択肢ごとの最小のプログラムをコンパイルし、`@reject` に書いた診断と同じ種類の診断が出ないことを確かめる

4. では、コンパイルできないプログラム（型の誤りなど）と、コンパイラの異常終了を、失敗にしない（数と、初めの数個を出す）。
手で書いた例（`reject/規則/名前.cm`）に当たる `@reject` が無いときは、失敗にする（`@reject` を消したことに気づくため）。
-/

namespace CmVerify.Bnf.Source.Run

open CmVerify.Bnf.Run (report seconds clean)

/-- 設定 -/
structure Config where
  /-- 文法のディレクトリ -/
  root : System.FilePath := "../docs/bnf"
  /-- コンパイラのソースのディレクトリ -/
  src : System.FilePath := "../src"
  /-- `cm` の場所 -/
  cm : System.FilePath := "../cm"
  /-- 作ったプログラムを置くディレクトリ（無ければ、一時的なディレクトリに置いて、終わったら消す） -/
  work : Option System.FilePath := none
  /-- 同時に動かす `cm` の数 -/
  jobs : Nat := 4
  /-- `cm` を1回動かす時間の上限（ミリ秒） -/
  timeoutMs : Nat := 60000

/-- 作ったプログラムと結果の一覧のファイル名（`--work` のディレクトリの、バックエンドごとのディレクトリに置く） -/
def listName : String := "programs.txt"

def usage : String :=
  "  cmbnf source [--root 文法のディレクトリ] [--src コンパイラのソースのディレクトリ] [--cm cm の場所] [--work 作ったプログラムを置くディレクトリ] [--jobs 同時に動かす数]"

/-- 引数を読む -/
def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--root" :: v :: r, c => parseArgs r { c with root := clean v }
  | "--src" :: v :: r, c => parseArgs r { c with src := clean v }
  | "--cm" :: v :: r, c => parseArgs r { c with cm := v }
  | "--work" :: v :: r, c => parseArgs r { c with work := some (clean v) }
  | "--jobs" :: v :: r, c =>
    match v.toNat? with
    | some n => if n == 0 then .error "`--jobs` には、1以上の数を渡す" else parseArgs r { c with jobs := n }
    | none => .error s!"`--jobs` の値が数でない: {v}"
  | x :: _, _ => .error s!"知らない引数か、値の無い引数: {x}"

/-- 実装の診断の表を読む（読めなければ、理由を報告する） -/
def loadCatalog (src : System.FilePath) : IO (Option Diagnostic.Catalog) := do
  let ids := src / Diagnostic.idsPath
  let texts := src / Diagnostic.textsPath
  for path in [ids, texts] do
    if !(← path.pathExists) then
      report s!"実装の診断の表が無い: {path}"
      return none
  match Diagnostic.Catalog.make (← IO.FS.readFile ids) (← IO.FS.readFile texts) with
  | .ok catalog => pure (some catalog)
  | .error why =>
    report s!"実装の診断の表（{ids} と {texts}）を読めない: {why}（`lean/CmVerify/Bnf/Diagnostic.lean` の読み方を直す）"
    pure none

/-- 文法 `v` の構文解析の表（作れなければ、理由を報告する。`what` は、文法の説明） -/
def tableOf (v : View) (lx : Lexer) (what : String) : IO (Option Parse.Table) := do
  match Parse.Table.make v lx with
  | .ok table => pure (some table)
  | .error es =>
    for e in es do report s!"文法 {v.grammar.name}（{what}）から、構文解析の表を作れない: {e}"
    pure none

/-- ディレクトリの下の `.cm`（ディレクトリからのパス。パスの順） -/
def exampleFiles (dir : System.FilePath) : IO (List String) := do
  if !(← dir.isDir) then return []
  let all ← dir.walkDir
  let named := (all.filter (·.extension == some "cm")).qsort (·.toString < ·.toString)
  let files ← named.toList.filterM fun p => do pure !(← p.isDir)
  pure (files.map fun p => Str.dropFirst p.toString (dir.toString.length + 1))

/-- `cm compile` を1回動かした結果 -/
structure Ran where
  result : Result
  /-- 標準エラー出力と、標準出力 -/
  output : String
  deriving Inhabited

/-- `dir` の中の `file` を、最適化なしでコンパイルする（`extra` は、バックエンドを選ぶ引数。作った実行ファイルは、すぐ消す） -/
def compile (c : Config) (cm : String) (extra : List String) (dir exe : System.FilePath) (file : String) : IO Ran := do
  let args := #["compile", "--lang=en"] ++ extra.toArray ++ #["-O0", "-o", exe.toString, file]
  let out ← Backend.run cm args (cwd := some dir) (timeoutMs := c.timeoutMs)
  for made in [exe, exe.withExtension "o"] do
    if ← made.pathExists then IO.FS.removeFile made
  let output := out.stderr ++ "\n" ++ out.stdout
  pure { result := classify out.code out.halt.text output, output }

/-- 最小のプログラムを1つ確かめた結果 -/
structure Outcome where
  program : Program.Program
  /-- プログラムを置いたファイル（識別子の例ごとのディレクトリから） -/
  file : String
  result : Result
  /-- この構文解析で読めなかったときの理由 -/
  unparsed : Option String
  /-- 出力の中の、`@reject` に書いた診断と同じ種類の診断（診断の名前と、出力の行） -/
  found : List (String × String)
  /-- 実装が、構文エラーにしたかどうか -/
  stopped : Bool

/-- 一覧のファイルの1行（ファイルの名前、結果、入力、この入力を使う名前） -/
def Outcome.line (o : Outcome) : String :=
  let result := match o.found with
    | (diag, _) :: _ => s!"診断 {diag} と同じ種類の診断が出た"
    | [] => o.result.text
  s!"{o.file}\t{result}\t{o.program.source}\t{" ".intercalate o.program.labels}"

/-- 名前の並びの、初めの数個（残りは数だけ） -/
def firstFew (names : List String) (limit : Nat := 5) : String :=
  "、".intercalate (names.take limit) ++ (if names.length > limit then s!" ほか {names.length - limit} 個" else "")

/-- 最小のプログラムを1つコンパイルする（`dir` は置く場所、`identifier` は、作るのに使った識別子の例） -/
def examine (c : Config) (cm : String) (extra : List String) (accept : Parse.Table) (lx : Lexer) (patterns : List Diagnostic.Pattern)
    (dir exeDir : System.FilePath) (identifier : String) (item : Program.Program × Nat) : IO Outcome := do
  let (program, index) := item
  let file := Program.Run.fileName index (program.labels.headD "input")
  IO.FS.writeFile (dir / file) (program.source ++ "\n")
  let ran ← compile c cm extra dir (exeDir / s!"{identifier}-{index}") file
  pure { program, file := s!"{identifier}/{file}", result := ran.result, unparsed := Program.parses accept lx file program.source
         found := hits patterns ran.output, stopped := stoppedAtSyntax ran.output }

/--
`@reject` の無い選択肢ごとの最小のプログラムに、`@reject` に書いた診断と同じ種類の診断が出ないことを確かめる（返すのは、問題の数）。
`accept` は、`@reject` を付けたままの文法の表、`base` は、プログラムを置くディレクトリである。
-/
def checkAccepted (c : Config) (cm name : String) (extra : List String) (accept : Parse.Table) (lx : Lexer)
    (patterns : List Diagnostic.Pattern) (base exeDir : System.FilePath) : IO Nat := do
  let made := Program.cases accept lx (table := examplesWith liveName)
  for e in made.errors do report s!"{name}: {e}"
  let mut problems := made.errors.length
  let programs := Program.distinct made.cases
  let count := fun (origin : Program.Origin) => (made.cases.filter (·.origin == origin)).length
  IO.println s!"  - `@reject` の無い選択肢 {count .alt} 個と、選択肢の中の分かれ方 {count .part} 個から、最小のプログラム {programs.length} 個を作った（識別子は `{liveName}` にして、関数が、使われない関数として取り除かれないようにする）"
  if programs.isEmpty then
    report s!"{name}: 作ったプログラムが0個である"
    return problems + 1
  let liveDir ← Program.Run.prepare (base / liveName) (examplesWith liveName)
  let first ← Backend.parMap c.jobs programs.zipIdx (examine c cm extra accept lx patterns liveDir exeDir liveName)
  -- 識別子の名前のために構文エラーになったものは、`cmbnf programs` と同じ識別子で作り直す
  let spare := Program.distinct (Program.cases accept lx).cases
  let again := (first.filter (·.stopped)).filterMap fun o =>
    spare.find? fun p => p.labels.contains (o.program.labels.headD "")
  let plainDir ← Program.Run.prepare (base / plainName)
  let second ← Backend.parMap c.jobs again.zipIdx (examine c cm extra accept lx patterns plainDir exeDir plainName)
  IO.println s!"  - `{liveName}` という名前のために実装が構文エラーにした {(first.filter (·.stopped)).length} 個は、識別子を `{plainName}` にして作り直した（{second.length} 個）"
  let outcomes := first.filter (!·.stopped) ++ second
  IO.FS.writeFile (base / listName) ("\n".intercalate ((first ++ second).map (·.line)) ++ "\n")
  for o in outcomes do
    let labels := "、".intercalate o.program.labels
    if let some why := o.unparsed then
      report s!"{name}: 作ったプログラムを、文法で読めない: {why}: `{o.program.source}`（{labels}）"
      problems := problems + 1
    for (diag, line) in o.found do
      report s!"{name}: `@reject` の無い選択肢のプログラムに、診断 {diag} と同じ種類の診断が出た（選択肢を `@reject` にするか、共通の文法を分け直す）: `{o.program.source}`（{labels}）: {line}"
      problems := problems + 1
    if let .halted why := o.result then
      report s!"{name}: 最小のプログラムのコンパイルが、終わりまで動かなかった（{why}）: `{o.program.source}`（{labels}）"
      problems := problems + 1
  if outcomes.length != programs.length then
    report s!"{name}: 作り直せなかったプログラムがある（{programs.length} 個のうち、確かめたのは {outcomes.length} 個）"
    problems := problems + 1
  let compiled := (outcomes.filter (·.result == .compiled)).length
  let crashed := outcomes.filterMap fun o => match o.result with
    | .crashed detail => some s!"`{o.program.source}`（{detail}）"
    | _ => none
  let failed := (outcomes.filter fun o => match o.result with
    | .failed _ _ => true
    | _ => false).length
  IO.println s!"  - コンパイルできたもの {compiled} 個、型の誤りなどの、ほかの診断で失敗したもの {failed} 個、コンパイラが異常終了したもの {crashed.length} 個（どれも、失敗にしない）"
  if !crashed.isEmpty then IO.println s!"  - 異常終了したもの: {firstFew crashed}"
  let hit := (outcomes.filter (!·.found.isEmpty)).length
  IO.println s!"  - `@reject` に書いた診断（{"、".intercalate (patterns.map (·.name))}）と同じ種類の診断が出たもの {hit} 個（結果の一覧は {base / listName}）"
  pure problems

/-- バックエンドの文法を1つ確かめる（返すのは、問題の数） -/
def checkGrammar (c : Config) (catalog : Diagnostic.Catalog) (checked : Checked) (cm : String) (work : System.FilePath)
    (v : View) (backend : String) : IO Nat := do
  let name := v.grammar.name
  let some extra := targets.lookup backend
    | do
      report s!"{name}: バックエンド {backend} を、`cm compile` のどの引数でコンパイルするかを、決めていない（`lean/CmVerify/Bnf/Source.lean` の `targets` に足す）"
      return 1
  let some lx := checked.lexers.lookup name
    | do
      report s!"文法 {name} の字句解析器を作れないので、確かめられない（文法の誤りを直す）"
      return 1
  let rejects := refusals v
  IO.println s!"- {name}（`cm compile {" ".intercalate extra} -O0` でコンパイルする）: `@reject` {rejects.length} 個"
  let some accept ← tableOf v lx "`@reject` を付けたままの形" | return 1
  let some all ← tableOf (whole v) lx "`@reject` を全て外した形" | return 1
  let mut problems := 0
  -- 診断
  let mut patterns : List (String × Diagnostic.Pattern) := []
  for diag in (rejects.map (·.diag)).eraseDups do
    match Diagnostic.Pattern.of catalog diag with
    | .ok pattern => patterns := patterns ++ [(diag, pattern)]
    | .error why =>
      report s!"{name}: {why}"
      problems := problems + 1
  -- 置く場所
  let base := work / backend
  IO.FS.createDirAll (base / "bin")
  IO.FS.createDirAll (base / exampleDir)
  let exeDir ← IO.FS.realPath (base / "bin")
  let grammarDir := ((c.root / v.grammar.file).parent).getD c.root
  -- `@reject` ごとに、その選択肢を使うプログラムが、診断を出して失敗すること
  for j in rejects, i in [0:rejects.length] do
    -- 実装に無い診断は、上で報告した
    let some pattern := patterns.lookup j.diag | continue
    let some one ← tableOf (only v j) lx s!"{j.label} の `@reject` だけを外した形"
      | do
        problems := problems + 1
        continue
    let path := grammarDir / examplePath j
    let mut origin := s!"例（{path}）"
    let mut source := ""
    if ← path.pathExists then source ← IO.FS.readFile path
    else
      match (Program.cases one lx).cases.find? fun k => k.label == j.label && k.origin == .alt with
      | some k =>
        origin := s!"最小のプログラム（`{k.source}`）"
        source := k.source ++ "\n"
      | none =>
        report s!"{name}: {j.label} を使う最小のプログラムを作れない（例を {path} に書く）"
        problems := problems + 1
        continue
    if let some why := exampleProblem all one accept lx j (examplePath j).toString source then
      report s!"{name}: {j.label} の{origin}が、{why}"
      problems := problems + 1
      continue
    let file := s!"{j.label}.cm"
    IO.FS.writeFile (base / exampleDir / file) source
    let ran ← compile c cm extra (base / exampleDir) (exeDir / s!"reject-{i}") file
    match judge pattern ran.result ran.output with
    | .ok line => IO.println s!"  - {j.label}（診断 {j.diag}）: {origin}が、診断を出して失敗した: `{line}`"
    | .error why =>
      report s!"{name}: {j.label}（診断 {j.diag}）の{origin}が、決めた通りに拒否されない: {why}"
      problems := problems + 1
  -- 手で書いた例に、当たる `@reject` があること
  for rel in ← exampleFiles (grammarDir / exampleDir) do
    let path := grammarDir / exampleDir / rel
    match exampleOf rel with
    | some (rule, alt) =>
      if !(rejects.any fun j => j.rule == rule && j.alt == alt) then
        report s!"{name}: 例 {path} に当たる `@reject {rule}.{alt}` が、文法に無い（`@reject` を書くか、例を消す）"
        problems := problems + 1
    | none =>
      report s!"{name}: 例 {path} の場所が、`{exampleDir}/規則/名前.cm` の形でない"
      problems := problems + 1
  -- `@reject` の無い選択肢に、同じ種類の診断が出ないこと
  if patterns.isEmpty then
    IO.println "  - 確かめられる `@reject` が無いので、`@reject` の無い選択肢のプログラムは、コンパイルしない"
  else
    problems := problems + (← checkAccepted c cm name extra accept lx (patterns.map (·.2)) base exeDir)
  pure problems

/-- 確かめて、終了コードを返す -/
def run (c : Config) : IO UInt32 := do
  let started ← IO.monoMsNow
  let base : Bnf.Run.Config := { root := c.root }
  let (checked, grammarProblems) ← Bnf.Run.checkGrammars base
  IO.println "`@reject` の確認（バックエンドの文法の `@reject` ごとに、その選択肢を使うプログラムを `cm compile` が診断を出して拒否することと、`@reject` の無い選択肢の最小のプログラムに、同じ種類の診断が出ないこと）"
  let fail := fun (n : Nat) => do
    IO.println s!"❌ `@reject` の確認に失敗した（{n} 件）"
    pure (1 : UInt32)
  if grammarProblems != 0 then return ← fail grammarProblems
  let found := checked.views.filterMap fun v => (backendOf v.grammar).map fun backend => (v, backend)
  if found.isEmpty then
    report s!"バックエンドが受け付ける構文の文法（名前が `{ending}` で終わり、`@start` のある文法）が、{c.root} に1つも無い"
    return ← fail 1
  if !(← c.cm.pathExists) then
    report s!"`cm` が無い: {c.cm}（先に make build を実行する）"
    return ← fail 1
  let cm := (← IO.FS.realPath c.cm).toString
  let some catalog ← loadCatalog c.src | fail 1
  IO.println s!"- 実装の診断の表: メッセージの識別子 {catalog.entries.length} 個（{c.src / Diagnostic.idsPath} と {c.src / Diagnostic.textsPath}）"
  let work ← match c.work with
    | some w => pure w
    | none => IO.FS.createTempDir
  let mut problems := 0
  for (v, backend) in found do
    problems := problems + (← checkGrammar c catalog checked cm work v backend)
  if c.work.isNone then IO.FS.removeDirAll work
  else IO.println s!"- 作ったプログラムの場所: {work}"
  IO.println s!"- かかった時間 {seconds ((← IO.monoMsNow) - started)} 秒"
  if problems == 0 then
    IO.println "✅ `@reject` の確認に成功した"
    pure 0
  else fail problems

end CmVerify.Bnf.Source.Run
