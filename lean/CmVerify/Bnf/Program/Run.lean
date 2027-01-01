import CmVerify.Bnf.Run
import CmVerify.Bnf.Program
import CmVerify.Backend.Process

/-!
# `cmbnf programs`

文法の選択肢ごとの最小のプログラムを作り、実装（`cm check`）が構文エラーにしないことを確かめる。
文法が、実装より広くないことの確認である（`cm` が要るので、`cmbnf check` と分けてある）。

1. 文法を読み、選択肢と、選択肢の中の分かれ方ごとに、入力を作る（`Bnf/Program.lean`）
2. 作った入力が、この構文解析で読めることを確かめる
3. 作った入力を `cm check` に読ませ、構文解析の段階を通ることを確かめる
4. 通らない選択肢が、除外の一覧に理由と一緒に書いてあることを確かめる

一覧にあるのに通る選択肢と、文法に無い選択肢は、失敗にする（一覧が古くなったことに気づくため）。

`--pairs` を渡すと、選択肢の組み合わせの入力も作って、実装に読ませる。
文法を変えたときに、実装が受け付けない形を探すためのもので、通らない入力は一覧に出すだけにする（先読みで読み方を決める形は、文法で表せないため）。
-/

namespace CmVerify.Bnf.Program.Run

open CmVerify.Bnf.Run (report)

/-- 設定 -/
structure Config where
  /-- 文法のディレクトリ -/
  root : System.FilePath := "../docs/bnf"
  /-- 入力を作る文法の名前 -/
  grammar : String := "common.decl"
  /-- `cm` の場所 -/
  cm : System.FilePath := "../cm"
  /-- 作ったプログラムを置くディレクトリ（無ければ、一時的なディレクトリに置いて、終わったら消す） -/
  work : Option System.FilePath := none
  /-- 除外の一覧（無ければ、文法のディレクトリの `excludeName`） -/
  exclude : Option System.FilePath := none
  /-- 同時に動かす `cm` の数 -/
  jobs : Nat := 4
  /-- `cm` を1回動かす時間の上限（ミリ秒） -/
  timeoutMs : Nat := 30000
  /-- 選択肢の組み合わせの入力も作るかどうか（探索） -/
  pairs : Bool := false

/-- 除外の一覧のファイル名（文法のディレクトリに置く） -/
def excludeName : String := "programs-exclude.txt"

/-- 作ったプログラムと結果の一覧のファイル名（`--work` のディレクトリに置く） -/
def listName : String := "programs.txt"

def usage : String :=
  "  cmbnf programs [--root 文法のディレクトリ] [--grammar 文法の名前] [--cm cm の場所] [--work 作ったプログラムを置くディレクトリ] [--exclude 除外の一覧] [--jobs 同時に動かす数] [--pairs]"

/-- 引数を読む -/
def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--root" :: v :: r, c => parseArgs r { c with root := Bnf.Run.clean v }
  | "--grammar" :: v :: r, c => parseArgs r { c with grammar := v }
  | "--cm" :: v :: r, c => parseArgs r { c with cm := v }
  | "--work" :: v :: r, c => parseArgs r { c with work := some (Bnf.Run.clean v) }
  | "--exclude" :: v :: r, c => parseArgs r { c with exclude := some v }
  | "--pairs" :: r, c => parseArgs r { c with pairs := true }
  | "--jobs" :: v :: r, c =>
    match v.toNat? with
    | some n => if n == 0 then .error "`--jobs` には、1以上の数を渡す" else parseArgs r { c with jobs := n }
    | none => .error s!"`--jobs` の値が数でない: {v}"
  | x :: _, _ => .error s!"知らない引数か、値の無い引数: {x}"

/--
入力を置くファイルの名前（`#` は、シェルで扱いにくいので `-` にする）。
先頭に通し番号を付ける（大文字と小文字だけが違う名前の2つが、それを区別しないファイルシステムで、同じファイルにならないようにする）。
-/
def fileName (index : Nat) (label : String) : String :=
  let number := toString (index + 1)
  String.ofList (List.replicate (5 - number.length) '0') ++ number ++ "-" ++ label.replace "#" "-" ++ ".cm"

/-- 1つの入力を確かめた結果 -/
structure Outcome where
  program : Program
  /-- 入力を置いたファイルの名前 -/
  file : String
  /-- この構文解析で読めなかったときの理由 -/
  unparsed : Option String
  verdict : Verdict

/-- 通らなかった理由の表記 -/
def refusal : Verdict → String
  | .accepted => ""
  | .refused kind detail => if detail.isEmpty then kind else s!"{kind}: {detail}"

/-- 一覧のファイルの1行（ファイルの名前、結果、入力、この入力を使う名前） -/
def Outcome.line (o : Outcome) : String :=
  let result := match o.unparsed, o.verdict with
    | some _, _ => "文法で読めない"
    | none, .accepted => "通った"
    | none, v => s!"通らない（{refusal v}）"
  s!"{o.file}\t{result}\t{o.program.source}\t{" ".intercalate o.program.labels}"

/--
入力を置く場所を作る。
入力は、全ての識別子が同じ名前（識別子の例）になるので、`import` の入力が取り込めるように、同じ名前のモジュールを、
入力と同じディレクトリ、その下の同じ名前のディレクトリ、上のディレクトリ（`work` まで）に置く。
前の実行の入力が残っていると、今の入力と区別できないので、入力を置くディレクトリの `.cm` は、先に消す。
`table` は、入力を作るのに使った、字句の種類ごとの例である。
返すのは、入力を置くディレクトリである。
-/
def prepare (work : System.FilePath) (table : List (String × String) := examples) : IO System.FilePath := do
  let dir := work / "outer" / "inner" / "programs"
  if ← dir.isDir then
    for entry in ← dir.readDir do
      if entry.fileName.endsWith ".cm" && !(← entry.path.isDir) then IO.FS.removeFile entry.path
  if let some name := table.lookup "identifier" then
    IO.FS.createDirAll (dir / name)
    for d in [dir, dir / name, work / "outer" / "inner", work / "outer", work] do
      IO.FS.writeFile (d / s!"{name}.cm") ("export int " ++ name ++ "() { return 0; }\n")
  else IO.FS.createDirAll dir
  pure dir

/-- 入力を1つ確かめる -/
def examine (c : Config) (table : Parse.Table) (lx : Lexer) (cm : String) (dir : System.FilePath)
    (numbered : Program × Nat) : IO Outcome := do
  let (program, index) := numbered
  let file := fileName index (program.labels.headD "input")
  IO.FS.writeFile (dir / file) (program.source ++ "\n")
  let out ← Backend.run cm #["check", "--lang=en", file] (cwd := some dir) (timeoutMs := c.timeoutMs)
  pure { program, file, unparsed := parses table lx file program.source
         verdict := judge out.code out.halt.text out.stdout out.stderr }

/-- 文法のファイルごとの、選択肢と分かれ方の数と、そのうち実装が受け付けたものの数 -/
def breakdown (cases : List Case) (accepted : String → Bool) : List String :=
  let files := (cases.map (·.file)).eraseDups
  files.map fun file =>
    let count := fun (origin : Origin) =>
      let own := cases.filter fun c => c.file == file && c.origin == origin
      (own.length, (own.filter fun c => accepted c.label).length)
    let (alts, altsOk) := count .alt
    let (parts, partsOk) := count .part
    s!"{file}: 選択肢 {alts} 個のうち {altsOk} 個、選択肢の中の分かれ方 {parts} 個のうち {partsOk} 個"

/-- 確かめて、終了コードを返す -/
def run (c : Config) : IO UInt32 := do
  let started ← IO.monoMsNow
  let base : Bnf.Run.Config := { root := c.root, grammar := c.grammar }
  let (checked, grammarProblems) ← Bnf.Run.checkGrammars base
  IO.println s!"最小のプログラムの確認（{c.grammar} の選択肢ごとに、それを使う一番短い入力を作り、`cm check` に読ませる）"
  let fail := fun (n : Nat) => do
    IO.println s!"❌ 最小のプログラムの確認に失敗した（{n} 件）"
    pure (1 : UInt32)
  if grammarProblems != 0 then return ← fail grammarProblems
  let some (table, lx) ← Bnf.Run.parserOf base checked c.grammar | fail 1
  if !(← c.cm.pathExists) then
    report s!"`cm` が無い: {c.cm}（先に make build を実行する）"
    return ← fail 1
  let cm := (← IO.FS.realPath c.cm).toString
  let made := cases table lx (pairs := c.pairs)
  for e in made.errors do report e
  let listPath := c.exclude.getD (c.root / excludeName)
  let (excludes, listErrors) ← Bnf.Run.loadExcludes c.exclude.isSome listPath "選択肢の名前"
  let mut problems := made.errors.length + listErrors
  let programs := distinct made.cases
  let count := fun (origin : Origin) => (made.cases.filter (·.origin == origin)).length
  let explored := if c.pairs then s!"、選択肢の組み合わせ {count .pair} 個" else ""
  IO.println s!"- 選択肢 {count .alt} 個と、選択肢の中の分かれ方（省略できる部分、繰り返し、`( )` の中の選択） {count .part} 個{explored}から、プログラム {programs.length} 個を作った（同じ入力は、1つにまとめる）"
  if programs.isEmpty then
    report "作ったプログラムが0個である"
    return ← fail (problems + 1)
  -- 動かす
  let work ← match c.work with
    | some w => pure w
    | none => IO.FS.createTempDir
  let dir ← prepare work
  let outcomes ← Backend.parMap c.jobs programs.zipIdx (examine c table lx cm dir)
  if c.work.isNone then IO.FS.removeDirAll work
  else
    IO.FS.writeFile (work / listName) ("\n".intercalate (outcomes.map (·.line)) ++ "\n")
    IO.println s!"- 作ったプログラムの場所: {dir}（結果の一覧は {work / listName}）"
  -- この構文解析で読めること
  for o in outcomes do
    if let some why := o.unparsed then
      report s!"作ったプログラムを、文法で読めない: {why}: `{o.program.source}`（{"、".intercalate o.program.labels}）"
      problems := problems + 1
  IO.println s!"- 文法で読めたプログラム {(outcomes.filter (·.unparsed.isNone)).length} 個"
  -- 実装が受け付けること
  let listed := fun (label : String) => excludes.find? (·.path == label)
  let mut excluded : List String := []
  let mut found : List String := []
  for o in outcomes do
    match o.verdict with
    | .accepted =>
      for label in o.program.labels do
        if let some e := listed label then
          report s!"{label}: 除外の一覧（{e.line} 行）にあるのに、実装が受け付けた（一覧から消す）: `{o.program.source}`"
          problems := problems + 1
    | v =>
      if o.program.explore then
        found := found ++ [s!"`{o.program.source}`（{refusal v}。{"、".intercalate o.program.labels}）"]
      else
        let unlisted := o.program.labels.filter fun label => (listed label).isNone
        if !unlisted.isEmpty then
          report s!"実装が受け付けない（{refusal v}）: `{o.program.source}`（{"、".intercalate unlisted}）"
          problems := problems + 1
        for label in o.program.labels do
          if let some e := listed label then
            excluded := excluded ++ [s!"{label}（`{o.program.source}`。{refusal v}）: {e.reason}"]
  for e in excludes do
    if !made.cases.any (fun k => k.label == e.path && k.origin != .pair) then
      report s!"除外の一覧（{e.line} 行）の {e.path} が、文法の選択肢に無い（名前を確かめる）"
      problems := problems + 1
  let passed := outcomes.filter fun o => o.verdict == .accepted
  let passedLabels : Std.HashSet String := passed.foldl (fun m o => o.program.labels.foldl (·.insert ·) m) {}
  IO.println s!"- 実装が構文エラーにしなかったプログラム {passed.length} 個"
  for line in breakdown made.cases passedLabels.contains do IO.println s!"  - {line}"
  IO.println s!"- 除外した選択肢 {excluded.length} 個（{listPath}）"
  for line in excluded do IO.println s!"  - {line}"
  if c.pairs then
    IO.println s!"- 選択肢の組み合わせのうち、実装が受け付けなかったもの {found.length} 個（失敗にはしない。文法で表せない形かどうかを、確かめる）"
    for line in found do IO.println s!"  - {line}"
  IO.println s!"- かかった時間 {Bnf.Run.seconds ((← IO.monoMsNow) - started)} 秒"
  if problems == 0 then
    IO.println "✅ 最小のプログラムの確認に成功した"
    pure 0
  else fail problems

end CmVerify.Bnf.Program.Run
