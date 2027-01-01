import CmVerify.Bnf.Check
import CmVerify.Bnf.Keyword
import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Example
import CmVerify.Bnf.Broken
import CmVerify.Bnf.Parse.Corpus
import CmVerify.Bnf.Parse.Sample
import CmVerify.Bnf.Output.Sample
import CmVerify.Bnf.Source
import CmVerify.Bnf.Matrix
import CmVerify.Str

/-!
# `cmbnf check`

次の10個を順に確かめ、問題を全て出してから、1件でもあれば失敗で終わる。

1. `docs/bnf/` の文法の読み込みと検査
2. 字句解析の実装の予約語の表と、字句の文法の `keyword` の照合
3. 字句の文法の例（`Bnf/Example.lean`）が、決めた通りの字句に分かれること
4. リポジトリの `.cm` を、字句の文法で全て字句に分けられること
5. 構文の文法の例（`Bnf/Parse/Sample.lean`）が、決めた通りに、読めるか、決めた位置で止まること
6. リポジトリの `.cm` を、構文の文法で全て構文解析できること（`Bnf/Parse/Corpus.lean`）
7. 出力の文法の例（`Bnf/Output/Sample.lean`）が、決めた通りに、読めるか、決めた位置で止まること
8. 誤りを含む小さい文法（`Bnf/Broken.lean`）の誤りを、検査が報告すること
9. バックエンドの対応表の欄と、バックエンドの文法の `@reject` が、食い違わないこと（`Bnf/Matrix.lean`）
10. バックエンドで動かすテストの `.cm` を、そのバックエンドの文法（`@reject` を付けたままの形）で全て構文解析できること
-/

namespace CmVerify.Bnf.Run

/-- 設定 -/
structure Config where
  /-- 文法のディレクトリ -/
  root : System.FilePath := "../docs/bnf"
  /-- コンパイラのソースのディレクトリ -/
  src : System.FilePath := "../src"
  /-- `.cm` を集めるディレクトリ（空なら、`defaultCorpus`） -/
  corpus : List System.FilePath := []
  /-- 除外の一覧（無ければ、文法のディレクトリの `excludeName`） -/
  exclude : Option System.FilePath := none
  /-- 構文解析に使う文法の名前 -/
  grammar : String := "common.decl"
  /-- 構文のコーパスでの確認で、対象から外す、名前の先頭（除外の一覧のパスと同じ形で書く。ディレクトリは、後ろに `/` を付ける） -/
  skips : List String := []
  /-- 構文のコーパスでの確認の、除外の一覧（無ければ、文法のディレクトリの `parseExcludeName`） -/
  parseExclude : Option System.FilePath := none
  /-- バックエンドの対応表 -/
  matrix : System.FilePath := "../docs/design/backend_support_matrix.md"
  /-- 対応表の行と、文法の選択肢の対応づけ（無ければ、文法のディレクトリの `Matrix.mapName`） -/
  matrixMap : Option System.FilePath := none

/-- `--corpus` を渡さないときに `.cm` を集めるディレクトリ -/
def defaultCorpus : List System.FilePath := ["../tests", "../libs", "../examples"]

/-- 除外の一覧のファイル名（文法のディレクトリに置く） -/
def excludeName : String := "corpus-exclude.txt"

/-- 構文のコーパスでの確認の、除外の一覧のファイル名（文法のディレクトリに置く） -/
def parseExcludeName : String := "parse-exclude.txt"

def usage : String :=
  "  cmbnf check [--root 文法のディレクトリ] [--src コンパイラのソースのディレクトリ] [--corpus .cm を集めるディレクトリ]... [--exclude 字句の除外の一覧]\n" ++
  "              [--grammar 構文解析に使う文法の名前] [--syntax-skip 構文解析の対象から外す名前の先頭]... [--parse-exclude 構文の除外の一覧]\n" ++
  "              [--matrix バックエンドの対応表] [--matrix-map 対応表との対応づけ]"

/-- 末尾の `/` を除く（ファイルの名前を、ディレクトリからのパスにするため） -/
def clean (path : String) : System.FilePath :=
  let trimmed := String.ofList (path.toList.reverse.dropWhile (· == '/')).reverse
  if trimmed.isEmpty then path else trimmed

/-- 引数を読む -/
def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--root" :: v :: r, c => parseArgs r { c with root := clean v }
  | "--src" :: v :: r, c => parseArgs r { c with src := clean v }
  | "--corpus" :: v :: r, c => parseArgs r { c with corpus := c.corpus ++ [clean v] }
  | "--exclude" :: v :: r, c => parseArgs r { c with exclude := some v }
  | "--grammar" :: v :: r, c => parseArgs r { c with grammar := v }
  | "--syntax-skip" :: v :: r, c =>
    if v.isEmpty then .error "`--syntax-skip` には、空でない名前を渡す" else parseArgs r { c with skips := c.skips ++ [v] }
  | "--parse-exclude" :: v :: r, c => parseArgs r { c with parseExclude := some v }
  | "--matrix" :: v :: r, c => parseArgs r { c with matrix := v }
  | "--matrix-map" :: v :: r, c => parseArgs r { c with matrixMap := some v }
  | x :: _, _ => .error s!"知らない引数か、値の無い引数: {x}"

/-- 文法のディレクトリの下の `.bnf` を、パスの順に読む（返すのは、ディレクトリからのパスと中身） -/
def loadGrammars (root : System.FilePath) : IO (List (String × ByteArray)) := do
  let all ← root.walkDir
  let named := (all.filter (·.extension == some "bnf")).qsort (·.toString < ·.toString)
  let paths ← named.toList.filterM fun p => do pure !(← p.isDir)
  paths.mapM fun p => do
    pure (Str.dropFirst p.toString (root.toString.length + 1), ← IO.FS.readBinFile p)

/-- 問題を1件出す -/
def report (message : String) : IO Unit := IO.println s!"❌ {message}"

/-- 文法の読み込みと検査（返すのは、検査の結果と、問題の数） -/
def checkGrammars (c : Config) : IO (Checked × Nat) := do
  IO.println s!"文法の検査（{c.root}）"
  if !(← c.root.isDir) then
    report s!"文法のディレクトリが無い: {c.root}"
    return (default, 1)
  let files ← loadGrammars c.root
  if files.isEmpty then
    report s!"文法のファイル（`.bnf`）が1つも無い: {c.root}"
    return (default, 1)
  let checked := check files
  for g in checked.grammars do
    let alts := ((g.rules.filter (·.kind == .rule)).map (·.alts.length)).sum
    let imports := if g.imports.isEmpty then "" else s!"、取り込み {", ".intercalate (g.imports.map (·.1))}"
    let added := if g.extensions.isEmpty then "" else s!"、`@extend` {g.extensions.length} 個"
    let rejected := if g.rejects.isEmpty then "" else s!"、`@reject` {g.rejects.length} 個"
    IO.println s!"- {g.name}（{g.file}）: 構文の規則 {g.count .rule} 個（選択肢 {alts} 個）、字句の規則 {g.count .token} 個、読み飛ばす字句の規則 {g.count .skip} 個、部品 {g.count .fragment} 個{added}{rejected}{imports}"
  for p in checked.problems do
    report s!"{c.root}/{p.text}"
  if checked.problems.isEmpty then
    IO.println s!"- 文法 {checked.grammars.length} 個に、誤りは無い"
  pure (checked, checked.problems.length)

/-- 予約語の照合（返すのは、問題の数） -/
def checkKeywords (c : Config) (checked : Checked) : IO Nat := do
  let path := c.src / Keyword.sourcePath
  IO.println s!"予約語の照合（{path}）"
  if !(← path.pathExists) then
    report s!"字句解析の実装が無い: {path}"
    return 1
  match Keyword.parse (← IO.FS.readFile path) with
  | .error es =>
    for e in es do report e
    pure es.length
  | .ok table =>
    let outcome := Keyword.compare table checked
    for line in outcome.passed do IO.println s!"- {line}"
    let errors := outcome.texts s!"{c.root}/"
    for e in errors do report e
    pure errors.length

/-- 字句の文法の例の確認（返すのは、問題の数） -/
def checkExamples (checked : Checked) : IO Nat := do
  IO.println s!"字句の例の確認（{Keyword.grammarName} で、結果を決めてある入力を字句に分ける）"
  let some lx := checked.lexers.lookup Keyword.grammarName
    | do
      report s!"文法 {Keyword.grammarName} の字句解析器を作れないので、確かめられない（文法の誤りを直す）"
      return 1
  let mismatches := Example.all.filterMap (Example.mismatch lx)
  for m in mismatches do report m
  let total := Example.all.length
  let stops := (Example.all.filter fun e => match e.expect with
    | .stop _ _ => true
    | .tokens _ => false).length
  IO.println s!"- 例 {total} 個のうち {total - mismatches.length} 個が、決めた通りになった（字句に分けられる入力 {total - stops} 個、分けられない入力 {stops} 個）"
  if total == 0 then
    report "字句の例が1つも無い"
    return 1
  pure mismatches.length

/-- コーパスでの確認（返すのは、問題の数） -/
def checkCorpus (c : Config) (checked : Checked) : IO Nat := do
  IO.println s!"コーパスでの確認（{Keyword.grammarName} で、`.cm` を字句に分ける）"
  let some lx := checked.lexers.lookup Keyword.grammarName
    | do
      report s!"文法 {Keyword.grammarName} の字句解析器を作れないので、確かめられない（文法の誤りを直す）"
      return 1
  let mut problems := 0
  -- 除外の一覧
  let listPath := c.exclude.getD (c.root / excludeName)
  let mut excludes : List Corpus.Excluded := []
  if ← listPath.pathExists then
    let (entries, errors) := Corpus.parseExcludes (← IO.FS.readFile listPath)
    excludes := entries
    for e in errors do report s!"{listPath}: {e}"
    problems := problems + errors.length
  else if c.exclude.isSome then
    report s!"除外の一覧が無い: {listPath}"
    problems := problems + 1
  -- ファイルを集める
  let mut sources : List Corpus.Source := []
  for dir in (if c.corpus.isEmpty then defaultCorpus else c.corpus) do
    if !(← dir.isDir) then
      report s!"`.cm` を集めるディレクトリが無い: {dir}"
      problems := problems + 1
      continue
    let (found, withError) ← Corpus.collect dir
    IO.println s!"- {dir}: {found.length} 個のファイル（ほかに、`.error` があって対象にしないもの {withError} 個）"
    for (label, path) in found do
      sources := { label, bytes := ← IO.FS.readBinFile path } :: sources
  let r := Corpus.run lx excludes sources.reverse
  for e in r.errors do report e
  problems := problems + r.errors.length
  IO.println s!"- 字句に分けたファイル {r.files} 個、字句 {r.tokens} 個（ほかに、読み飛ばした字句 {r.skipped} 個）"
  let counts := (lx.names.toList.zip r.counts.toList).map fun (name, n) => s!"{name} {n}"
  IO.println s!"- 種類ごとの字句の数: {"、".intercalate counts}"
  IO.println s!"- 除外したファイル {r.excluded.length} 個（{listPath}）"
  for (label, place, reason) in r.excluded do
    IO.println s!"  - {label}（{place}で止まる）: {reason}"
  pure problems

/-- 除外の一覧を読む（返すのは、読めた件と、問題の数。引数で場所を渡したときは、無ければ誤りにする。`noun` は、行の先頭に書くものの呼び方） -/
def loadExcludes (required : Bool) (path : System.FilePath) (noun : String := "パス") : IO (List Corpus.Excluded × Nat) := do
  if ← path.pathExists then
    let (entries, errors) := Corpus.parseExcludes (← IO.FS.readFile path) noun
    for e in errors do report s!"{path}: {e}"
    pure (entries, errors.length)
  else if required then
    report s!"除外の一覧が無い: {path}"
    pure ([], 1)
  else pure ([], 0)

/-- 文法 `name` の、構文解析の表と字句解析器（作れなければ、理由を報告する） -/
def parserOf (c : Config) (checked : Checked) (name : String) : IO (Option (Parse.Table × Lexer)) := do
  let some view := checked.views.find? (·.grammar.name == name)
    | do
      report s!"文法 {name} が、{c.root} に無いか、誤りがあって読めない"
      return none
  let some lx := checked.lexers.lookup name
    | do
      report s!"文法 {name} の字句解析器を作れないので、確かめられない（文法の誤りを直す）"
      return none
  match Parse.Table.make view lx with
  | .ok table => pure (some (table, lx))
  | .error es =>
    for e in es do report s!"文法 {name} から、構文解析の表を作れない: {e}"
    pure none

/-- ミリ秒を、秒の小数1桁にする -/
def seconds (ms : Nat) : String := s!"{ms / 1000}.{ms % 1000 / 100}"

/-- 構文の文法の例の確認（返すのは、問題の数） -/
def checkSamples (c : Config) (checked : Checked) : IO Nat := do
  IO.println s!"構文の例の確認（{Parse.Sample.grammarName} で、結果を決めてある入力を構文解析する）"
  let started ← IO.monoMsNow
  let some (table, lx) ← parserOf c checked Parse.Sample.grammarName | return 1
  let mismatches := Parse.Sample.all.filterMap (Parse.Sample.mismatch table lx)
  for m in mismatches do report m
  let total := Parse.Sample.all.length
  let stops := (Parse.Sample.all.filter (·.stop.isSome)).length
  IO.println s!"- 例 {total} 個のうち {total - mismatches.length} 個が、決めた通りになった（読める入力 {total - stops} 個、読めない入力 {stops} 個）"
  IO.println s!"- かかった時間 {seconds ((← IO.monoMsNow) - started)} 秒"
  if total == 0 then
    report "構文の例が1つも無い"
    return 1
  pure mismatches.length

/-- 構文解析する `.cm` を集める（ディレクトリが無いことは、字句のコーパスでの確認が報告する） -/
def collectSources (c : Config) : IO (List Corpus.Source) := do
  let mut sources : List Corpus.Source := []
  for dir in (if c.corpus.isEmpty then defaultCorpus else c.corpus) do
    if ← dir.isDir then
      for (label, path) in (← Corpus.collect dir).1 do
        sources := { label, bytes := ← IO.FS.readBinFile path } :: sources
  pure sources.reverse

/-- 構文のコーパスでの確認（返すのは、問題の数） -/
def checkSyntax (c : Config) (checked : Checked) : IO Nat := do
  IO.println s!"構文のコーパスでの確認（{c.grammar} で、`.cm` を構文解析する）"
  let started ← IO.monoMsNow
  let some (table, lx) ← parserOf c checked c.grammar | return 1
  let listPath := c.parseExclude.getD (c.root / parseExcludeName)
  let (excludes, listErrors) ← loadExcludes c.parseExclude.isSome listPath
  let r := Parse.Corpus.run table lx excludes c.skips (← collectSources c) (parallel := true)
  for (name, files, parses, tokens) in r.groups do
    IO.println s!"- {name}: ファイル {files} 個、構文解析 {parses} 回、字句 {tokens} 個"
  for e in r.errors do report e
  for (name, files) in r.skipped do
    IO.println s!"- 対象から外したもの（`--syntax-skip`）: {name}（ファイル {files} 個）"
  IO.println s!"- 構文解析できたファイル {r.files} 個、構文解析 {r.parses} 回、字句 {r.tokens} 個（条件付きコンパイルの名前を含むファイル {r.conditional} 個は、名前の組み合わせごとに構文解析する）"
  IO.println s!"- 除外したファイル {r.excluded.length} 個（{listPath}）"
  for (label, place, reason) in r.excluded do
    IO.println s!"  - {label}（{place}で止まる）: {reason}"
  let unused := Parse.Corpus.unused table r
  IO.println s!"- 文法の選択肢 {table.alts.size} 個のうち、1回も使われなかったもの {unused.length} 個{if unused.isEmpty then "" else "（失敗にはしない）: " ++ "、".intercalate unused}"
  let twice := Parse.Corpus.ambiguous table r
  IO.println s!"- 入力に2通りの導出があったときに、取り出さなかった方の導出が使った選択肢 {twice.length} 個{if twice.isEmpty then "" else "（文法が曖昧な所。失敗にはしない）"}"
  for (name, n, first) in twice do
    IO.println s!"  - {name}: 構文解析 {n} 回（初めは {first}）"
  IO.println s!"- かかった時間 {seconds ((← IO.monoMsNow) - started)} 秒"
  pure (listErrors + r.errors.length)

/-- 出力の文法の例の確認（返すのは、問題の数） -/
def checkOutputSamples (c : Config) (checked : Checked) : IO Nat := do
  let name := Output.Sample.grammarName
  IO.println s!"出力の例の確認（{name} で、結果を決めてあるIRを読む）"
  let some view := checked.views.find? (·.grammar.name == name)
    | do
      report s!"文法 {name} が、{c.root} に無いか、誤りがあって読めない"
      return 1
  let some lx := checked.lexers.lookup name
    | do
      report s!"文法 {name} の字句解析器を作れないので、確かめられない（文法の誤りを直す）"
      return 1
  match Output.Table.make view lx with
  | .error es =>
    for e in es do report s!"文法 {name} から、出力の構文解析の表を作れない: {e}"
    pure es.length
  | .ok table =>
    -- 先読みで決められない所は、文法の検査が報告している（表が引けないので、例は読めない）
    if !table.conflicts.isEmpty || !table.cycles.isEmpty then
      report s!"文法 {name} に、先読みで決められない所があるので、出力の例を確かめられない（文法の検査が報告した誤りを直す）"
      return 1
    let mismatches := Output.Sample.all.filterMap (Output.Sample.mismatch table lx)
    for m in mismatches do report m
    let total := Output.Sample.all.length
    let stops := (Output.Sample.all.filter (·.stop.isSome)).length
    IO.println s!"- 例 {total} 個のうち {total - mismatches.length} 個が、決めた通りになった（読めるIR {total - stops} 個、読めないIR {stops} 個）"
    if total == stops || stops == 0 then
      report "出力の例に、読めるIRか、読めないIRが、1つも無い"
      return mismatches.length + 1
    pure mismatches.length

/-- 誤りを検出できることの確認（返すのは、問題の数） -/
def checkBroken : IO Nat := do
  IO.println "誤りを検出できることの確認（誤りを含む小さい文法を、検査に通す）"
  let missed := Broken.all.filter (!·.detected)
  for b in missed do
    report s!"決めた誤りだけを報告しなかった: {b.name}（報告した誤り {repr b.found}、決めた誤り {repr b.expect}）"
  let total := Broken.all.length
  IO.println s!"- 誤りを含む文法 {total} 個のうち {total - missed.length} 個で、決めた誤りだけを、決めたファイルと行に報告した"
  for group in groups do
    let n := (Broken.all.filter fun b => (b.expect.head?.map (·.1.group)) == some group).length
    IO.println s!"  - {group}: {n} 個"
  -- 誤りの種類ごとに、それを報告させる文法が1つはあること
  let uncovered := Broken.uncovered
  for k in uncovered do
    report s!"誤りの種類 {repr k} を報告させる文法が、1つも無い（`lean/CmVerify/Bnf/Broken.lean` に足す）"
  IO.println s!"- 誤りの種類 {Kind.all.length} 個のうち {Kind.all.length - uncovered.length} 個に、それを報告させる文法がある"
  pure (missed.length + uncovered.length)

/-- 合成した文法の、名前のある選択肢（`規則.名前`） -/
def namedAlts (v : View) : List String :=
  (v.rules.filter (·.kind == .rule)).flatMap fun r => r.alts.filterMap fun a => a.name.map fun n => s!"{r.name}.{n}"

/-- 対応表との照合（返すのは、問題の数） -/
def checkMatrix (c : Config) (checked : Checked) : IO Nat := do
  let mapPath := c.matrixMap.getD (c.root / Matrix.mapName)
  IO.println s!"対応表との照合（{c.matrix} の欄と、バックエンドの文法の `@reject` を、{mapPath} の対応づけで比べる）"
  for path in [c.matrix, mapPath] do
    if !(← path.pathExists) then
      report s!"ファイルが無い: {path}"
      return 1
  let sheet := Matrix.parse (← IO.FS.readFile c.matrix)
  for e in sheet.errors do report s!"{c.matrix}: {e}"
  let (entries, mapErrors) := Matrix.parseMap (← IO.FS.readFile mapPath)
  for e in mapErrors do report s!"{mapPath}: {e}"
  -- 比べるのは、バックエンドが受け付ける構文の文法（選択肢の名前は、それらの文法と、構文解析に使う文法のもの）
  let sources := checked.views.filterMap fun v => (Source.backendOf v.grammar).map fun backend => (v, backend)
  let known := ((checked.views.filter (·.grammar.name == c.grammar)) ++ sources.map (·.1)).flatMap namedAlts
  let backends := sources.map fun (v, backend) =>
    ({ name := backend, grammar := v.grammar.name, rejected := (Source.refusals v).map (·.label) } : Matrix.Backend)
  let outcome := Matrix.compare sheet entries known.eraseDups backends
  for line in outcome.lines do IO.println line
  for e in outcome.errors do report e
  if sheet.rows.isEmpty then
    report s!"{c.matrix}: バックエンドの列がある表の行が、1つも無い"
    return sheet.errors.length + mapErrors.length + outcome.errors.length + 1
  pure (sheet.errors.length + mapErrors.length + outcome.errors.length)

/--
バックエンドのテストの確認（返すのは、問題の数）。
バックエンドで動かすテスト（`Source.tests`）を、そのバックエンドの文法（`@reject` を付けたままの形）で構文解析する。
読めないファイルがあれば、バックエンドが受け付けている構文を、文法が `@reject` にしている。
バックエンドでは動かさないテストは、理由と一緒に、文法のファイルと同じディレクトリの除外の一覧（`parseExcludeName`）に書く。
-/
def checkBackendTests (c : Config) (checked : Checked) : IO Nat := do
  IO.println "バックエンドのテストの確認（バックエンドで動かすテストの `.cm` を、そのバックエンドの文法で構文解析する。読めないファイルがあれば、受け付ける構文を `@reject` にしている）"
  let started ← IO.monoMsNow
  let found := checked.views.filterMap fun v => (Source.backendOf v.grammar).map fun backend => (v, backend)
  if found.isEmpty then
    IO.println "- バックエンドが受け付ける構文の文法が無いので、確かめるものが無い"
    return 0
  let sources ← collectSources c
  let mut problems := 0
  for (v, backend) in found do
    let name := v.grammar.name
    let some dirs := Source.tests.lookup backend
      | do
        report s!"{name}: バックエンド {backend} で動かすテストのディレクトリを、決めていない（`lean/CmVerify/Bnf/Source.lean` の `tests` に足す）"
        problems := problems + 1
        continue
    let some (table, lx) ← parserOf c checked name
      | do
        problems := problems + 1
        continue
    let listPath := ((c.root / v.grammar.file).parent.getD c.root) / parseExcludeName
    let (excludes, listErrors) ← loadExcludes false listPath
    let targets := sources.filter fun s => dirs.any fun d => s.label.startsWith d
    -- 1つのディレクトリの名前が変わっても、残りだけを調べて成功しないようにする
    let empty := dirs.filter fun d => !targets.any fun s => s.label.startsWith d
    for d in empty do
      report s!"{name}: バックエンド {backend} で動かすテストの {d} のファイルが、調べたファイルの中に1つも無い（`--corpus` の指定と、`Source.tests` を確かめる）"
    let r := Parse.Corpus.run table lx excludes [] targets (parallel := true) (always := [])
    for e in r.errors do report s!"{name}: {e}"
    IO.println s!"- {backend}（{name}）: {"、".intercalate dirs} のファイル {targets.length} 個のうち、構文解析できたもの {r.files} 個（構文解析 {r.parses} 回、字句 {r.tokens} 個）"
    if ← listPath.pathExists then
      IO.println s!"- 除外したファイル {r.excluded.length} 個（{listPath}）"
      for (label, place, reason) in r.excluded do
        IO.println s!"  - {label}（{place}で止まる）: {reason}"
    else IO.println s!"- 除外の一覧（{listPath}）は、無い"
    problems := problems + listErrors + empty.length + r.errors.length
  IO.println s!"- かかった時間 {seconds ((← IO.monoMsNow) - started)} 秒"
  pure problems

/-- 全ての確認を動かし、終了コードを返す -/
def run (c : Config) : IO UInt32 := do
  let (checked, grammar) ← checkGrammars c
  let keywords ← checkKeywords c checked
  let examples ← checkExamples checked
  let corpus ← checkCorpus c checked
  let samples ← checkSamples c checked
  let parsed ← checkSyntax c checked
  let output ← checkOutputSamples c checked
  let broken ← checkBroken
  let matrix ← checkMatrix c checked
  let backendTests ← checkBackendTests c checked
  let problems := grammar + keywords + examples + corpus + samples + parsed + output + broken + matrix + backendTests
  if problems == 0 then
    IO.println "✅ BNFの検査に成功した"
    pure 0
  else
    IO.println s!"❌ BNFの検査に失敗した（{problems} 件）"
    pure 1

end CmVerify.Bnf.Run
