import CmVerify.Bnf.Check
import CmVerify.Bnf.Keyword
import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Example
import CmVerify.Bnf.Broken
import CmVerify.Str

/-!
# `cmbnf check`

次の5つを順に確かめ、問題を全て出してから、1件でもあれば失敗で終わる。

1. `docs/bnf/` の文法の読み込みと検査
2. 字句解析の実装の予約語の表と、字句の文法の `keyword` の照合
3. 字句の文法の例（`Bnf/Example.lean`）が、決めた通りの字句に分かれること
4. リポジトリの `.cm` を、字句の文法で全て字句に分けられること
5. 誤りを含む小さい文法（`Bnf/Broken.lean`）の誤りを、検査が報告すること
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

/-- `--corpus` を渡さないときに `.cm` を集めるディレクトリ -/
def defaultCorpus : List System.FilePath := ["../tests", "../libs", "../examples"]

/-- 除外の一覧のファイル名（文法のディレクトリに置く） -/
def excludeName : String := "corpus-exclude.txt"

def usage : String :=
  "  cmbnf check [--root 文法のディレクトリ] [--src コンパイラのソースのディレクトリ] [--corpus .cm を集めるディレクトリ]... [--exclude 除外の一覧]"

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

/-- 全ての確認を動かし、終了コードを返す -/
def run (c : Config) : IO UInt32 := do
  let (checked, grammar) ← checkGrammars c
  let keywords ← checkKeywords c checked
  let examples ← checkExamples checked
  let corpus ← checkCorpus c checked
  let broken ← checkBroken
  let problems := grammar + keywords + examples + corpus + broken
  if problems == 0 then
    IO.println "✅ BNFの検査に成功した"
    pure 0
  else
    IO.println s!"❌ BNFの検査に失敗した（{problems} 件）"
    pure 1

end CmVerify.Bnf.Run
