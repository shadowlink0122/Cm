import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Prepare
import CmVerify.Bnf.Parse.Earley

/-!
# 構文のコーパスでの確認

リポジトリの `.cm` を、構文の文法で全て構文解析できることを確かめる。

- 対象は、字句のコーパスでの確認と同じ集め方のファイルから、引数で外したもの（共通でない構文を使うディレクトリなど）を除いたもの
- 字句に分ける前に、実装と同じ書き換えをする（`Bnf/Prepare.lean`）
- 条件付きコンパイルの名前は、定義されている、いないの組み合わせの全てで構文解析する
- 構文解析できないことが分かっているファイルは、理由と一緒に、除外の一覧に書く
- 一覧にあるのに構文解析できたファイルと、対象の中に無いファイルは、失敗にする（一覧が古くなったことに気づくため）
-/

namespace CmVerify.Bnf.Parse.Corpus

open CmVerify.Bnf.Corpus (Excluded Source)

/-- 構文解析できなかった場所と理由 -/
structure Failure where
  /-- 止まった場所（除外の一覧の表示に使う） -/
  place : String
  /-- 誤りとして出す文 -/
  message : String
  deriving Repr, BEq, Inhabited

/-- 1つのファイルを構文解析した結果 -/
structure Read where
  /-- 構文解析の回数（条件付きコンパイルの名前の組み合わせの数） -/
  parses : Nat := 0
  /-- 構文解析した字句の数（組み合わせごとに数える） -/
  tokens : Nat := 0
  /-- 条件付きコンパイルの指示に出てくる名前の数 -/
  names : Nat := 0
  /-- 選択肢ごとの、導出が使った回数 -/
  uses : Array Nat := #[]
  /-- 選択肢ごとの、入力に別の導出もあり、その導出がこの選択肢を使う構文解析の回数 -/
  twice : Array Nat := #[]
  /-- 構文解析できなかったとき（初めの1件） -/
  failure : Option Failure := none
  deriving Inhabited

/-- 条件付きコンパイルの名前の決め方の説明（名前が無いファイルでは、何も足さない） -/
def note (names : Nat) (defined : List String) : String :=
  if names == 0 then ""
  else if defined.isEmpty then "（条件付きコンパイルの名前を、全て定義されていないとしたとき）"
  else s!"（条件付きコンパイルの名前のうち、{"、".intercalate defined} を定義されているとしたとき）"

/-- 定義されている名前を `defined` として、ファイルを1回構文解析する -/
def readWith (t : Table) (lx : Lexer) (s : Source) (r : Read) (defined : List String) : Read :=
  if r.failure.isSome then r
  else
    let applied := Prepare.apply defined s.bytes
    let why := note r.names defined
    match applied.issues with
    | issue :: _ =>
      { r with failure := some { place := "条件付きコンパイルの指示", message := s!"{s.label}: 条件付きコンパイルの指示に誤りがある（{issue}）" } }
    | [] =>
      match lx.tokenize applied.bytes with
      | .error e =>
        { r with failure := some {
            place := s!"{e.line} 行 {e.col} 列の {e.char}"
            message := s!"{s.label}:{e.line}:{e.col}: どの字句の規則にも一致しない: {e.char}{why}" } }
      | .ok tokens =>
        match t.parse tokens with
        | .ok uses twice =>
          { r with parses := r.parses + 1, tokens := r.tokens + tokens.size
                   uses := uses.foldl (fun counts a => counts.modify a (· + 1)) r.uses
                   twice := twice.foldl (fun counts a => counts.modify a (· + 1)) r.twice }
        | .stop index expected =>
          let place := match tokens[index]? with
            | some tok => s!"{tok.line} 行 {tok.col} 列の `{tok.text}`"
            | none => "入力の終わり"
          { r with failure := some { place, message := describe s.label tokens index expected ++ why } }

/-- ファイルを、条件付きコンパイルの名前の組み合わせの全てで構文解析する -/
def read (t : Table) (lx : Lexer) (s : Source) : Read :=
  let start : Read := {
    names := (Prepare.names s.bytes).length, uses := Array.replicate t.alts.size 0, twice := Array.replicate t.alts.size 0 }
  match Prepare.combinations s.bytes with
  | .error why => { start with failure := some { place := "条件付きコンパイルの指示", message := s!"{s.label}: {why}" } }
  | .ok combos => combos.foldl (readWith t lx s) start

/-- 並びを、`size` 個ずつに分ける -/
def pieces (size : Nat) (xs : List α) : List (List α) :=
  if size == 0 then [xs]
  else (List.range ((xs.length + size - 1) / size)).map fun k => (xs.drop (k * size)).take size

/-- ファイルを順に構文解析する（`parallel` なら、8個ずつ、別々のスレッドで進める。結果は同じである） -/
def readAll (t : Table) (lx : Lexer) (sources : List Source) (parallel : Bool := false) : List Read :=
  if parallel then
    let tasks := (pieces 8 sources).map fun piece => Task.spawn fun _ => piece.map (read t lx)
    tasks.flatMap (·.get)
  else sources.map (read t lx)

/-- 対象から外せないディレクトリ（この下のファイルを引数で外すと、誤りにする） -/
def required : List String := ["tests/common/", "libs/", "examples/"]

/-- 引数で対象から外す、名前の先頭（ディレクトリは、後ろに `/` を付けて渡す）のうち、ファイルに当てはまる初めのもの -/
def skippedBy (skips : List String) (label : String) : Option String :=
  skips.find? fun p => label.startsWith p

/-- ファイルを数えるときの、ディレクトリの名前（調べるディレクトリと、その直下のディレクトリ） -/
def group (label : String) : String :=
  match label.splitOn "/" with
  | top :: sub :: _ :: _ => s!"{top}/{sub}"
  | top :: _ => top
  | [] => label

/-- 確認の結果 -/
structure Result where
  /-- 構文解析できたファイルの数 -/
  files : Nat := 0
  parses : Nat := 0
  tokens : Nat := 0
  /-- 条件付きコンパイルの名前を含むファイルの数 -/
  conditional : Nat := 0
  /-- ディレクトリごとの、ファイルの数、構文解析の回数、字句の数 -/
  groups : List (String × Nat × Nat × Nat) := []
  /-- 選択肢ごとの、使った回数 -/
  uses : Array Nat := #[]
  /-- 選択肢ごとの、入力に別の導出もあり、その導出がこの選択肢を使う構文解析の回数 -/
  twice : Array Nat := #[]
  /-- 選択肢ごとの、その構文解析が初めにあったファイル（無ければ、空の文字列） -/
  firsts : Array String := #[]
  /-- 引数で対象から外した名前ごとの、ファイルの数 -/
  skipped : List (String × Nat) := []
  /-- 除外したファイル（名前、止まった場所、理由） -/
  excluded : List (String × String × String) := []
  errors : List String := []
  deriving Inhabited

/-- ディレクトリごとの数に、ファイル1つを足す -/
def count (groups : List (String × Nat × Nat × Nat)) (name : String) (r : Read) : List (String × Nat × Nat × Nat) :=
  if groups.any (·.1 == name) then
    groups.map fun (n, files, parses, tokens) =>
      if n == name then (n, files + 1, parses + r.parses, tokens + r.tokens) else (n, files, parses, tokens)
  else groups ++ [(name, 1, r.parses, r.tokens)]

/-- 構文解析した結果を、除外の一覧と照らして、まとめる（`reads` は、対象のファイルの名前と結果） -/
def tally (alts : Nat) (excludes : List Excluded) (reads : List (String × Read)) : Result :=
  let start : Result := { uses := Array.replicate alts 0, twice := Array.replicate alts 0, firsts := Array.replicate alts "" }
  reads.foldl (init := start) fun out (label, r) =>
    match r.failure, excludes.find? (·.path == label) with
    | some f, some e => { out with excluded := out.excluded ++ [(label, f.place, e.reason)] }
    | some f, none => { out with errors := out.errors ++ [f.message] }
    | none, some e =>
      { out with errors := out.errors ++ [s!"{label}: 除外の一覧（{e.line} 行）にあるのに、構文解析できた（一覧から消す）"] }
    | none, none =>
      { out with
        files := out.files + 1, parses := out.parses + r.parses, tokens := out.tokens + r.tokens
        conditional := out.conditional + (if r.names == 0 then 0 else 1)
        groups := count out.groups (group label) r
        uses := (out.uses.zip r.uses).map fun (a, b) => a + b
        twice := (out.twice.zip r.twice).map fun (a, b) => a + b
        firsts := (out.firsts.zip r.twice).map fun (first, n) => if first.isEmpty && n != 0 then label else first }

/--
ファイルの集まりを構文解析する。
`skips` は、対象から外す、名前の先頭（除外の一覧のパスと同じ形で書く）で、`always` は、対象から外せないディレクトリである。
-/
def run (t : Table) (lx : Lexer) (excludes : List Excluded) (skips : List String) (sources : List Source)
    (parallel : Bool := false) (always : List String := required) : Result :=
  let targets := sources.filter fun s => (skippedBy skips s.label).isNone
  let r := tally t.alts.size excludes ((targets.map (·.label)).zip (readAll t lx targets parallel))
  let skipped := skips.map fun p => (p, (sources.filter fun s => skippedBy skips s.label == some p).length)
  let unused := (skipped.filter (·.2 == 0)).map fun (p, _) =>
    s!"対象から外す {p} に当てはまるファイルが、1つも無い（引数を確かめる）"
  let forbidden := always.filterMap fun dir =>
    (sources.find? fun s => s.label.startsWith dir && (skippedBy skips s.label).isSome).map fun s =>
      s!"対象から外せない {dir} のファイルを、外している: {s.label}（引数を確かめる）"
  let missing := (excludes.filter fun e => !targets.any (·.label == e.path)).map fun e =>
    s!"除外の一覧（{e.line} 行）の {e.path} が、調べたファイルの中に無い（ファイルが無いか、`.error` があるか、対象から外してある）"
  let nothing := if targets.isEmpty then ["調べたファイルが0個である（ディレクトリの指定を確かめる）"] else []
  { r with skipped, errors := r.errors ++ unused ++ forbidden ++ missing ++ nothing }

/-- 文法の選択肢のうち、1回も使われなかったもの（`規則.名前` の形） -/
def unused (t : Table) (r : Result) : List String :=
  (t.alts.toList.zip r.uses.toList).filterMap fun (a, n) => if n == 0 then some a.label else none

/--
入力に2通りの導出があったときに、取り出さなかった方の導出が使った選択肢（`規則.名前`、その構文解析の回数、初めにあったファイル）。
文法が曖昧な所を表す（読める入力は変わらないので、失敗にはしない）。
-/
def ambiguous (t : Table) (r : Result) : List (String × Nat × String) :=
  (t.alts.toList.zip (r.twice.toList.zip r.firsts.toList)).filterMap fun (a, n, first) =>
    if n == 0 then none else some (a.label, n, first)

end CmVerify.Bnf.Parse.Corpus
