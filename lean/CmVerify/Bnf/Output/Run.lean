import CmVerify.Bnf.Run
import CmVerify.Bnf.Output.Usage
import CmVerify.Backend.Process

/-!
# `cmbnf output`

実装が出力するLLVM IRが、出力の文法に合うことと、文法の形が全て出力に現れることを確かめる。
`cm` が要るので、`cmbnf check` と分けてある。

1. `tests/common` の `.cm`（同じ名前の `.error` が無いもの）を、`cm compile --lir-opt -O0` でIRにする
2. IRの前の見出しの行と、後ろの区切りの行を、決まった文字列として取り除き、残りを出力の文法で読む
3. 文法の選択肢と、選択肢の中の分かれ方が、どれかのIRに1回は現れることを確かめる（`Output/Usage.lean`）

`cm` が失敗するファイルは、IRが無いので読まない（コンパイルできるかどうかは、この確認の対象でない）。
ただし、IRにできたファイルが対象の半分に満たなければ、失敗にする（`cm` が壊れていて、何も確かめていない状態を見逃さないため）。

`--ir` を渡すと、`cm` を動かさずに、前もって作ったIRのディレクトリを読む（別のOSで作ったIRを確かめるのに使う。`--os` で、そのOSを渡す）。
-/

namespace CmVerify.Bnf.Output.Run

open CmVerify.Bnf.Run (report seconds clean)

/-- 設定 -/
structure Config where
  /-- 文法のディレクトリ -/
  root : System.FilePath := "../docs/bnf"
  /-- 出力の文法の名前 -/
  grammar : String := "native.output"
  /-- `cm` の場所 -/
  cm : System.FilePath := "../cm"
  /-- `.cm` を集めるディレクトリ -/
  tests : System.FilePath := "../tests/common"
  /-- 現れない形の一覧（渡さなければ、文法のディレクトリの `unusedName`） -/
  unused : Option System.FilePath := none
  /-- 作ったIRと実行ファイルを置くディレクトリ（無ければ、一時的なディレクトリに置いて、終わったら消す） -/
  work : Option System.FilePath := none
  /-- 前もって作ったIRのディレクトリ（あれば、`cm` を動かさない） -/
  ir : Option System.FilePath := none
  /-- 一覧のどのOSの行を使うか（無ければ、動かしているOS） -/
  os : Option String := none
  /-- 同時に動かす `cm` の数 -/
  jobs : Nat := 2
  /-- `cm` を1回動かす時間の上限（ミリ秒） -/
  timeoutMs : Nat := 60000

/-- 現れない形の一覧のファイル名（文法のディレクトリに置く） -/
def unusedName : String := "output-unused.txt"

def usage : String :=
  "  cmbnf output [--root 文法のディレクトリ] [--grammar 文法の名前] [--cm cm の場所] [--tests .cm を集めるディレクトリ] [--unused 現れない形の一覧]\n" ++
  "               [--work 作ったIRを置くディレクトリ] [--jobs 同時に動かす数] [--ir 前もって作ったIRのディレクトリ] [--os macos|linux]"

/-- 引数を読む -/
def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--root" :: v :: r, c => parseArgs r { c with root := clean v }
  | "--grammar" :: v :: r, c => parseArgs r { c with grammar := v }
  | "--cm" :: v :: r, c => parseArgs r { c with cm := v }
  | "--tests" :: v :: r, c => parseArgs r { c with tests := clean v }
  | "--unused" :: v :: r, c => parseArgs r { c with unused := some v }
  | "--work" :: v :: r, c => parseArgs r { c with work := some (clean v) }
  | "--ir" :: v :: r, c => parseArgs r { c with ir := some (clean v) }
  | "--os" :: v :: r, c =>
    if systems.contains v then parseArgs r { c with os := some v }
    else .error s!"`--os` には、{" か ".intercalate systems} を渡す: {v}"
  | "--jobs" :: v :: r, c =>
    match v.toNat? with
    | some n => if n == 0 then .error "`--jobs` には、1以上の数を渡す" else parseArgs r { c with jobs := n }
    | none => .error s!"`--jobs` の値が数でない: {v}"
  | x :: _, _ => .error s!"知らない引数か、値の無い引数: {x}"

/-- 動かしているOSの名前（一覧に書く名前） -/
def hostOs : String := if System.Platform.isOSX then "macos" else "linux"

/-- 1つのファイルを確かめた結果 -/
structure Outcome where
  /-- 名前（`.cm` を集めるディレクトリからのパス。IRのディレクトリを読むときは、そのディレクトリからのパス） -/
  label : String
  /-- `cm` が失敗した理由（IRが無い） -/
  failed : Option String := none
  /-- IRを読めなかった理由 -/
  unread : Option String := none
  /-- 生成規則ごとの使った回数 -/
  uses : Array Nat := #[]
  /-- 字句の数 -/
  tokens : Nat := 0
  deriving Inhabited

/-- `cm` の標準出力か、IRのファイルの中身を、文法で読む -/
def readIr (table : Table) (lexer : Lexer) (label : String) (bytes : ByteArray) : Outcome :=
  match body bytes with
  | .error why => { label, unread := some s!"{label}: {why}" }
  | .ok ir =>
    match parseBytes table lexer label ir with
    | .ok (uses, tokens) => { label, uses, tokens }
    | .error why => { label, unread := some why }

/-- `cm` の出力の初めの行（失敗の理由に使う） -/
def firstLine (text : String) : String :=
  let lines := ((text.splitOn "\n").map Str.trim).filter fun l => !l.isEmpty && !l.startsWith "ld: warning"
  String.ofList ((lines.headD "").toList.take 120)

/-- `.cm` を1つIRにして、文法で読む（`saved` があれば、IRをそこに置く） -/
def examine (c : Config) (table : Table) (lexer : Lexer) (cm : String) (exeDir : System.FilePath) (saved : Option System.FilePath)
    (item : (String × System.FilePath) × Nat) : IO Outcome := do
  let ((label, path), index) := item
  let exe := exeDir / s!"program-{index}"
  let some dir := path.parent | return { label, failed := some "ファイルの場所が分からない" }
  let some name := path.fileName | return { label, failed := some "ファイルの名前が分からない" }
  -- テストの実行と同じに、ファイルのあるディレクトリで動かす
  let out ← Backend.run cm #["compile", "--lang=en", "--lir-opt", "-O0", "-o", exe.toString, name] (cwd := some dir) (timeoutMs := c.timeoutMs)
  for made in [exe, exe.withExtension "o"] do
    if ← made.pathExists then IO.FS.removeFile made
  if out.halted then return { label, failed := some out.halt.text }
  if out.code != some 0 then
    return { label, failed := some s!"終了コード {(out.code.map toString).getD "?"}: {firstLine (out.stderr ++ out.stdout)}" }
  if let some dir := saved then
    let file := dir / s!"{label}.ll"
    if let some parent := file.parent then IO.FS.createDirAll parent
    IO.FS.writeFile file out.stdout
  pure (readIr table lexer s!"{label}.ll" out.stdout.toUTF8)

/-- ディレクトリの下の `.ll` を集める（パスの順。返すのは、ディレクトリからのパスと、場所） -/
def collectIr (dir : System.FilePath) : IO (List (String × System.FilePath)) := do
  let all ← dir.walkDir
  let named := (all.filter (·.extension == some "ll")).qsort (·.toString < ·.toString)
  let files ← named.toList.filterM fun p => do pure !(← p.isDir)
  pure (files.map fun p => (Str.dropFirst p.toString (dir.toString.length + 1), p))

/-- 前の実行のIRを消す（今のIRと区別できなくなるため） -/
def clear (dir : System.FilePath) : IO Unit := do
  if ← dir.isDir then
    for p in ← dir.walkDir do
      if p.extension == some "ll" && !(← p.isDir) then IO.FS.removeFile p

/-- 名前の並びの、初めの数個（残りは数だけ） -/
def firstFew (names : List String) (limit : Nat := 5) : String :=
  "、".intercalate (names.take limit) ++ (if names.length > limit then s!" ほか {names.length - limit} 個" else "")

/-- 確かめて、終了コードを返す -/
def run (c : Config) : IO UInt32 := do
  let started ← IO.monoMsNow
  let base : Bnf.Run.Config := { root := c.root }
  let (checked, grammarProblems) ← Bnf.Run.checkGrammars base
  let os := c.os.getD hostOs
  let source := match c.ir with
    | some dir => s!"{dir} のIRを読む"
    | none => s!"{c.tests} の `.cm` を、`cm compile --lir-opt -O0` でIRにして読む"
  IO.println s!"出力での確認（{c.grammar} で、{source}。一覧は {os} の行を使う）"
  let fail := fun (n : Nat) => do
    IO.println s!"❌ 出力での確認に失敗した（{n} 件）"
    pure (1 : UInt32)
  if grammarProblems != 0 then return ← fail grammarProblems
  let some view := checked.views.find? (·.grammar.name == c.grammar)
    | do
      report s!"文法 {c.grammar} が、{c.root} に無い"
      fail 1
  let some lexer := checked.lexers.lookup c.grammar
    | do
      report s!"文法 {c.grammar} の字句解析器を作れない"
      fail 1
  let table ← match Table.make view lexer with
    | .ok t => pure t
    | .error es => do
      for e in es do report s!"文法 {c.grammar} から、出力の構文解析の表を作れない: {e}"
      return ← fail es.length
  -- 現れない形の一覧
  let listPath := c.unused.getD (c.root / unusedName)
  let mut problems := 0
  let mut unused : List Unused := []
  if ← listPath.pathExists then
    let (entries, errors) := parseUnused (← IO.FS.readFile listPath)
    unused := entries
    for e in errors do report s!"{listPath}: {e}"
    problems := problems + errors.length
  else
    report s!"現れない形の一覧が無い: {listPath}（書く形が無くても、ファイルは置く）"
    problems := problems + 1
  -- IRを作って読む
  let mut outcomes : List Outcome := []
  match c.ir with
  | some dir =>
    if !(← dir.isDir) then
      report s!"IRのディレクトリが無い: {dir}"
      return ← fail (problems + 1)
    let files ← collectIr dir
    IO.println s!"- IRのファイル {files.length} 個"
    if files.isEmpty then
      report s!"IRのファイル（`.ll`）が1つも無い: {dir}"
      return ← fail (problems + 1)
    outcomes ← Backend.parMap c.jobs files fun (label, path) => do pure (readIr table lexer label (← IO.FS.readBinFile path))
  | none =>
    if !(← c.cm.pathExists) then
      report s!"`cm` が無い: {c.cm}（先に make build を実行する）"
      return ← fail (problems + 1)
    if !(← c.tests.isDir) then
      report s!"`.cm` を集めるディレクトリが無い: {c.tests}"
      return ← fail (problems + 1)
    let cm := (← IO.FS.realPath c.cm).toString
    let (found, withError) ← Corpus.collect c.tests
    -- 名前は、集めるディレクトリからのパスにする
    let top := (c.tests.fileName.getD c.tests.toString).length + 1
    let files := found.map fun (label, path) => (Str.dropFirst label top, path)
    IO.println s!"- 対象のファイル {files.length} 個（ほかに、`.error` があって対象にしないもの {withError} 個）"
    let work ← match c.work with
      | some w => pure w
      | none => IO.FS.createTempDir
    IO.FS.createDirAll (work / "bin")
    let exeDir ← IO.FS.realPath (work / "bin")
    let saved := c.work.map (· / "ir")
    if let some dir := saved then clear dir
    outcomes ← Backend.parMap c.jobs files.zipIdx (examine c table lexer cm exeDir saved)
    if c.work.isNone then IO.FS.removeDirAll work
    else if let some dir := saved then IO.println s!"- 作ったIRの場所: {dir}"
    let failed := outcomes.filter (·.failed.isSome)
    let made := outcomes.length - failed.length
    let names := failed.map fun o => s!"{o.label}（{o.failed.getD ""}）"
    IO.println s!"- IRにできたファイル {made} 個（`cm` が失敗して、読まなかったもの {failed.length} 個{if failed.isEmpty then "" else ": " ++ firstFew names}）"
    if 2 * made < files.length then
      report s!"IRにできたファイルが、対象の半分に満たない（{files.length} 個のうち {made} 個。`cm` を確かめる）"
      problems := problems + 1
  -- 読めたかどうか
  let irs := outcomes.filter (·.failed.isNone)
  let unread := irs.filterMap (·.unread)
  for e in unread.take 20 do report e
  if unread.length > 20 then report s!"ほかに、読めないIRが {unread.length - 20} 個ある"
  problems := problems + unread.length
  let read := irs.filter (·.unread.isNone)
  -- 形ごとの現れた回数
  let mut uses := Array.replicate table.prods.size 0
  let mut first := Array.replicate table.prods.size ""
  for o in read do
    for n in o.uses, q in [0:o.uses.size] do
      if n != 0 then
        if uses[q]! == 0 then first := first.set! q o.label
        uses := uses.modify q (· + n)
  let definitions := (definitionProds table).foldl (fun n q => n + uses[q]!) 0
  let tokens := (read.map (·.tokens)).sum
  IO.println s!"- 文法で読めたIR {read.length} 個（定義 {definitions} 個、字句 {tokens} 個）"
  if read.isEmpty then
    report "読めたIRが0個である"
    return ← fail (problems + 1)
  let fs := forms table
  let judged := if unread.isEmpty then judge fs uses first unused os else {}
  if !unread.isEmpty then
    IO.println "- 読めないIRがあるので、文法の形が現れたかどうかは、判定しない"
  else
    for e in judged.errors do report e
    problems := problems + judged.errors.length
    let alts := (fs.filter (·.isAlt)).size
    IO.println s!"- 文法の選択肢 {alts} 個のうち、現れたもの {judged.alts} 個。選択肢の中の分かれ方（`?`、`*`、`+`、`( )`） {fs.size - alts} 個のうち、現れたもの {judged.parts} 個"
    let counted := (fs.filter (·.isAlt)).map fun f => (f.label, f.count uses, first[f.prod]!)
    let most := (counted.qsort fun a b => a.2.1 > b.2.1).toList.take 10
    IO.println s!"- 現れた回数の多い選択肢: {"、".intercalate (most.map fun (label, n, _) => s!"{label} {n} 回")}"
    let least := ((counted.filter (·.2.1 != 0)).qsort fun a b => a.2.1 < b.2.1).toList.take 10
    IO.println s!"- 現れた回数の少ない選択肢: {"、".intercalate (least.map fun (label, n, file) => s!"{label} {n} 回（{file}）")}"
    IO.println s!"- 一覧にあって、現れなかった形 {judged.listed.length} 個（{listPath}）"
    for (label, reason) in judged.listed do IO.println s!"  - {label}: {reason}"
  IO.println s!"- かかった時間 {seconds ((← IO.monoMsNow) - started)} 秒"
  if problems == 0 then
    IO.println "✅ 出力での確認に成功した"
    pure 0
  else fail problems

end CmVerify.Bnf.Output.Run
