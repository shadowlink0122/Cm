import CmVerify.Bnf.Lex
import CmVerify.Str

/-!
# コーパスでの確認

リポジトリの `.cm` を、字句の文法で全て字句に分けられることを確かめる。

- 対象は、渡したディレクトリの下の全ての `.cm` のうち、同じ場所に同じ名前の `.error` が無いもの
- 字句に分けられないことが分かっているファイルは、理由と一緒に、除外の一覧に書く
- 一覧にあるのに字句に分けられたファイルと、対象の中に無いファイルは、失敗にする（一覧が古くなったことに気づくため）
-/

namespace CmVerify.Bnf.Corpus

/-- 除外の一覧の1件 -/
structure Excluded where
  /-- パス（調べるディレクトリの名前から。`../tests` の下なら `tests/…`） -/
  path : String
  reason : String
  /-- 一覧の中の行 -/
  line : Nat
  deriving Repr, BEq, Inhabited

/--
除外の一覧を読む。
1行に、パスと理由を空白で区切って書く（`#` で始まる行と空行は読み飛ばす）。
`noun` は、行の先頭に書くものの呼び方で、書式の誤りの文に使う（パスでないものを書く一覧のため）。
返すのは、読めた件と、書式の誤りである。
-/
def parseExcludes (text : String) (noun : String := "パス") : List Excluded × List String :=
  (text.splitOn "\n").zipIdx.foldl (init := (([] : List Excluded), ([] : List String))) fun (out, errors) (raw, i) =>
    let line := Str.trim raw
    if line.isEmpty || line.startsWith "#" then (out, errors)
    else
      let path := String.ofList (line.toList.takeWhile (!·.isWhitespace))
      let reason := Str.trim (Str.dropFirst line path.length)
      if reason.isEmpty then (out, errors ++ [s!"{i + 1} 行: 理由が無い（{noun}の後ろに、空白で区切って書く）: {path}"])
      else if out.any (·.path == path) then (out, errors ++ [s!"{i + 1} 行: 同じ{noun}が2回ある: {path}"])
      else (out ++ [{ path, reason, line := i + 1 }], errors)

/-- 調べるファイル -/
structure Source where
  /-- 報告に出す名前（除外の一覧のパスと同じ形） -/
  label : String
  bytes : ByteArray

/-- 確認の結果 -/
structure Result where
  /-- 字句に分けたファイルの数 -/
  files : Nat := 0
  /-- 字句の数（読み飛ばした字句は含まない） -/
  tokens : Nat := 0
  /-- 読み飛ばした字句の数 -/
  skipped : Nat := 0
  /-- 規則ごとの字句の数（字句解析器の規則の順） -/
  counts : Array Nat := #[]
  /-- 除外したファイル（名前、止まった位置、理由） -/
  excluded : List (String × String × String) := []
  errors : List String := []
  deriving Inhabited

/-- ファイルを字句に分け、結果に足す -/
def step (lx : Lexer) (excludes : List Excluded) (r : Result) (s : Source) : Result :=
  let (found, stopped) := lx.dfa.lexemes s.bytes
  let listed := excludes.find? (·.path == s.label)
  match stopped, listed with
  | some pos, some e =>
    let stop := Lexer.errorAt s.bytes pos
    { r with excluded := r.excluded ++ [(s.label, s!"{stop.line} 行 {stop.col} 列の {stop.char}", e.reason)] }
  | some pos, none =>
    let stop := Lexer.errorAt s.bytes pos
    { r with errors := r.errors ++ [s!"{s.label}:{stop.line}:{stop.col}: どの字句の規則にも一致しない: {stop.char}"] }
  | none, some e =>
    { r with errors := r.errors ++ [s!"{s.label}: 除外の一覧（{e.line} 行）にあるのに、字句に分けられた（一覧から消す）"] }
  | none, none =>
    let counts := found.foldl (fun counts x => counts.modify x.rule (· + 1)) r.counts
    let skipped := (found.filter fun x => lx.skips[x.rule]!).size
    { r with files := r.files + 1, tokens := r.tokens + (found.size - skipped), skipped := r.skipped + skipped, counts }

/-- ファイルの集まりを字句に分ける -/
def run (lx : Lexer) (excludes : List Excluded) (sources : List Source) : Result :=
  let r := sources.foldl (step lx excludes) { counts := Array.replicate lx.names.size 0 }
  let missing := (excludes.filter fun e => !sources.any (·.label == e.path)).map fun e =>
    s!"除外の一覧（{e.line} 行）の {e.path} が、調べたファイルの中に無い（ファイルが無いか、`.error` がある）"
  let nothing := if sources.isEmpty then ["調べたファイルが0個である（ディレクトリの指定を確かめる）"] else []
  { r with errors := r.errors ++ missing ++ nothing }

/--
ディレクトリの下の `.cm` を集める（パスの順）。
返すのは、同じ名前の `.error` が無いファイルと、`.error` があって対象にしなかったファイルの数である。
-/
def collect (dir : System.FilePath) : IO (List (String × System.FilePath) × Nat) := do
  let base := dir.toString
  let top := dir.fileName.getD base
  let all ← dir.walkDir
  let cms := (all.filter (·.extension == some "cm")).qsort (·.toString < ·.toString)
  let mut out := []
  let mut withError := 0
  for p in cms do
    if ← p.isDir then continue
    if ← (p.withExtension "error").pathExists then
      withError := withError + 1
    else
      out := (s!"{top}{Str.dropFirst p.toString base.length}", p) :: out
  pure (out.reverse, withError)

end CmVerify.Bnf.Corpus
