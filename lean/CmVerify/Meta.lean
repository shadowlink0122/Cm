import CmVerify.Str

/-!
# 検証の仕組み自体の規則の検査

`lean/` のLeanのソースに、証明を素通りさせる書き方が無いことを確かめる。
注釈と文字列の中身は除いてから調べる。

- どこにも書いてはいけないもの: `sorry`、`admit`、`axiom`、`native_decide`、`unsafe`、`implemented_by`、`extern` の属性、`decide +native`、カーネルの検査を止める設定（`debug.skipKernelTC`）、書ける一覧（`allowedAttrs`）に無い属性
  - 命令、項、作戦の処理を足す属性と、取り込んだときに処理を動かす属性（`init`、`tactic`、`builtin_…` など）が多くあるので、書いてよい属性のほうを並べる
- `Spec/` と `Target/` に書いてはいけないもの: `partial`（停止しない定義は意味論にしない）
- 検査の命令を定義するファイルの外に書いてはいけないもの: 命令や項の処理を足す書き方（`elab`、`macro` など。検査の命令を差し替えられるため）と、項や作戦の中で処理を動かす書き方（`by_elab`、`run_tac`）
- 証明の道具を定義するファイル（`toolFiles`）の外に書いてはいけないもの: `simp` の中で動く処理を足す書き方（`simproc_decl` など）
- `#eval` は、`Test.lean` という名前のファイルにだけ書ける（宣言に残らない処理を、その場で動かせるため）
- `Challenge/`（人が確かめる命題）には、取り込み、名前空間、変数の宣言と、`theorem 名前.stmt … := sorry` の形の命題だけを書く（命題を文面に書かずに作る書き方と、ほかの宣言を書けないようにする）
  - 命題の中には、作戦（`by`）と、名前の直後に `%` を付けた書き方（`type_of%` など）を書けない
- `Challenge/` の外から `Challenge` を取り込んではいけない（証明の無い命題を、証明に使えないようにする）
- `CmVerify/` のファイルは、全て `CmVerify.lean` から取り込みをたどって届くこと（届かないファイルは、ビルドも検査もされない）
-/

namespace CmVerify.Meta

/-- 注釈と文字列の中身を空白に置き換える -/
def stripCommentsAndStrings (s : String) : String :=
  let rec go : Nat → List Char → Nat → Bool → Bool → List Char → List Char
    | 0, _, _, _, _, acc => acc.reverse
    | _, [], _, _, _, acc => acc.reverse
    | n + 1, c :: rest, depth, inStr, inLine, acc =>
      if inLine then
        if c == '\n' then go n rest depth inStr false ('\n' :: acc) else go n rest depth inStr true (' ' :: acc)
      else if depth > 0 then
        match c, rest with
        | '-', '/' :: r => go n r (depth - 1) inStr false (' ' :: ' ' :: acc)
        | '/', '-' :: r => go n r (depth + 1) inStr false (' ' :: ' ' :: acc)
        | '\n', r => go n r depth inStr false ('\n' :: acc)
        | _, r => go n r depth inStr false (' ' :: acc)
      else if inStr then
        match c, rest with
        | '\\', _ :: r => go n r depth true false (' ' :: ' ' :: acc)
        | '"', r => go n r depth false false ('"' :: acc)
        | '\n', r => go n r depth true false ('\n' :: acc)
        | _, r => go n r depth true false (' ' :: acc)
      else
        match c, rest with
        | '-', '-' :: r => go n r depth false true (' ' :: ' ' :: acc)
        | '/', '-' :: r => go n r (depth + 1) false false (' ' :: ' ' :: acc)
        -- 文字のリテラル（`'"'`、`'\n'`）の中身は文字列の始まりにしない
        | '\'', '\\' :: _ :: '\'' :: r => go n r depth false false (' ' :: ' ' :: ' ' :: ' ' :: acc)
        | '\'', _ :: '\'' :: r => go n r depth false false (' ' :: ' ' :: ' ' :: acc)
        | '"', r => go n r depth true false ('"' :: acc)
        | _, r => go n r depth false false (c :: acc)
  let cs := s.toList
  String.ofList (go (cs.length + 1) cs 0 false false [])

/-- 識別子の一部として続く文字 -/
def isIdentChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '.' || c == '\''

/-- 単語として現れるかどうか -/
def hasWord (s word : String) : Bool :=
  let parts := s.splitOn word
  let rec check : List String → Bool
    | a :: b :: rest =>
      let before := a.toList.getLast?.map isIdentChar |>.getD false
      let after := b.toList.head?.map isIdentChar |>.getD false
      (!before && !after) || check (b :: rest)
    | _ => false
  check parts

/-- 空白と改行で区切った語 -/
def tokens (code : String) : List String :=
  let (done, last) := code.toList.foldl (init := (([] : List String), ([] : List Char))) fun (done, word) c =>
    if c.isWhitespace then (if word.isEmpty then done else String.ofList word.reverse :: done, [])
    else (done, c :: word)
  (if last.isEmpty then done else String.ofList last.reverse :: done).reverse

/-- どこにも書いてはいけない単語 -/
def forbiddenEverywhere : List String :=
  ["sorry", "admit", "axiom", "native_decide", "unsafe", "implemented_by", "extern"]

/-- どこにも書いてはいけない文字の並びと、違反に出す名前（単語の一部でも、`«»` で囲んでも見つける） -/
def forbiddenParts : List (String × String) :=
  [("+native", "decide +native"), ("skipKernelTC", "debug.skipKernelTC")]

/--
命令や項の処理を足す単語と、項や作戦の中で処理を動かす単語（検査の命令を定義するファイルにだけ書ける）。
検査の命令を差し替えたり、文面に現れない宣言や命題を作ったりできる。
-/
def forbiddenOutsideGate : List String :=
  ["elab", "elab_rules", "macro", "macro_rules", "command_elab", "term_elab", "initialize", "builtin_initialize",
   "run_cmd", "run_meta", "run_elab", "by_elab", "run_tac"]

/-- 検査の命令を定義するファイル（`lean/` から見たパス） -/
def gateFiles : List String :=
  ["CmVerify/Axioms.lean", "CmVerify/Axioms/Test.lean", "CmVerify/Witness.lean", "CmVerify/Witness/Test.lean",
   "Solution/Restate.lean", "Solution/Test.lean"]

/-- 命題のファイルの、字下げしていない行の初めに書ける単語 -/
def challengeHeads : List String := ["import", "namespace", "end", "open", "section", "variable", "theorem"]

/-- 命題の中に書いてはいけない単語（作戦は、命題を文面に書かずに作れる） -/
def forbiddenInChallenge : List String := ["by"]

/-- 証明の道具（`simp` の中で動く書き換えの処理）を定義するファイル（`lean/` から見たパス） -/
def toolFiles : List String := ["CmVerify/Proof/Norm.lean"]

/--
書ける属性（宣言に印を付けるだけで、処理を足さないもの）。
ここに無い属性は、どのファイルにも書けない。
`init` は取り込んだときに処理を動かし、`tactic`、`command_elab`、`builtin_…` などは命令、項、作戦の処理を足すので、禁止するものを並べると漏れる。
-/
def allowedAttrs : List String :=
  ["simp", "cm_spec", "llvm_sem", "cm_spec_proc", "inline", "noinline", "always_inline", "specialize", "reducible",
   "irreducible", "ext", "grind", "instance", "match_pattern", "inherit_doc", "deprecated"]

/-- 開いた `[` に対応する `]` までの文字（`cs` は、`[` の次から） -/
def bracketBody (cs : List Char) : List Char :=
  let rec go : List Char → Nat → List Char → List Char
    | [], _, acc => acc.reverse
    | c :: rest, depth, acc =>
      if c == '[' then go rest (depth + 1) (c :: acc)
      else if c != ']' then go rest depth (c :: acc)
      else if depth == 0 then acc.reverse
      else go rest (depth - 1) (c :: acc)
  go cs 0 []

/--
属性の並び（`@[…]` と `attribute […]`）の中身。
`@[` は、前の文字が何であっても属性の始まりとして読む（Leanも、前に空白が無くても属性として読む）。
-/
def attrLists (code : String) : List String :=
  let direct := (code.splitOn "@[").drop 1
  let later := ((code.splitOn "attribute").drop 1).filterMap fun rest =>
    match rest.toList.dropWhile Char.isWhitespace with
    | '[' :: body => some (String.ofList body)
    | _ => none
  (direct ++ later).map fun body => String.ofList (bracketBody body.toList)

/-- 属性の並びを、括弧の外の `,` で分ける -/
def attrEntries (body : String) : List String :=
  let (done, last, _) := body.toList.foldl (init := (([] : List String), ([] : List Char), 0)) fun (done, cur, depth) c =>
    if c == ',' && depth == 0 then (String.ofList cur.reverse :: done, [], depth)
    else if c == '(' || c == '[' then (done, c :: cur, depth + 1)
    else if c == ')' || c == ']' then (done, c :: cur, depth - 1)
    else (done, c :: cur, depth)
  (String.ofList last.reverse :: done).reverse

/--
属性の名前（`local`、`scoped` と、属性を外すときの `-` は除く）。
英数字と `_` で始まらない語（`«init»` など）は、その語をそのまま返す（書ける属性の名前とは一致しない）。
-/
def attrName (entry : String) : String :=
  let words := match tokens entry with
    | kind :: next :: rest => if kind == "local" || kind == "scoped" then next :: rest else kind :: next :: rest
    | ts => ts
  match words with
  | [] => ""
  | word :: _ =>
    let cs := word.toList.dropWhile (· == '-')
    let name := cs.takeWhile fun c => c.isAlphanum || c == '_'
    String.ofList (if name.isEmpty then cs else name)

/-- ソースに書いてある属性の名前（同じ名前は1つにまとめる） -/
def attrNames (code : String) : List String :=
  ((((attrLists code).flatMap attrEntries).map attrName).filter (!·.isEmpty)).eraseDups

/--
名前の直後に `%` を付けた書き方（`type_of%`、`value_of%` など）があるかどうか。
項を、書いた文面と別のものに置き換えられる（剰余の `%` は、前に空白を入れて書く）。
-/
def hasElabMark (code : String) : Bool :=
  let cs := code.toList
  (cs.zip (cs.drop 1)).any fun (a, b) => b == '%' && (a.isAlphanum || a == '_')

/-- 人が確かめる命題のファイル（`Challenge/` の下と、その一覧の `Challenge.lean`）かどうか（`path` は `lean/` から見たパス） -/
def isChallenge (path : String) : Bool :=
  path == "Challenge.lean" || path.startsWith "Challenge/"

/-- 取り込むモジュールの名前（`import` の次の語と、その次の語。`«»` は外す） -/
def imports (code : String) : List String :=
  let ts := (tokens code).map fun t => (t.replace "«" "").replace "»" ""
  -- `import all 名前` のように、間に1語を挟む書き方も拾う（モジュールでない語が混ざっても、害は無い）
  ((ts.zip (ts.drop 1)) ++ (ts.zip (ts.drop 2))).filterMap fun (a, b) => if a == "import" then some b else none

/-- `Challenge` を取り込んでいるかどうか（`import` の後で改行する書き方、1行に2つ書く書き方、`«»` で囲んだ名前も調べる） -/
def importsChallenge (code : String) : Bool :=
  (imports code).any fun m => m == "Challenge" || m.startsWith "Challenge."

/-- 行の終わりの `:= sorry`（命題の証明）を除く -/
def dropProofs (code : String) : String :=
  let tail := ":= sorry".toList.reverse
  "\n".intercalate <| (code.splitOn "\n").map fun line =>
    let cs := line.toList.reverse.dropWhile Char.isWhitespace
    if cs.take tail.length == tail then String.ofList (cs.drop tail.length).reverse else line

/--
命題のファイルの形の違反を返す（`code` は、注釈と文字列の中身を除いたもの）。

- 字下げしていない行は、`challengeHeads` の単語で始める
- 命題は、行の初めの `theorem 名前.stmt` で始め、`:= sorry` で終わる行で閉じる
- 字下げした行は、命題の中にだけ書ける（命題を閉じた後の字下げした行から、別の宣言を始められないようにする）
-/
def challengeShape (code : String) : List String :=
  let (inside, found) := (code.splitOn "\n").zipIdx.foldl (init := (false, ([] : List String))) fun (inside, found) (line, i) =>
    match tokens line with
    | [] => (inside, found)
    | head :: rest =>
      let pos := s!"{i + 1} 行"
      let closes := (head :: rest).reverse.take 2 == ["sorry", ":="]
      if line.startsWith " " || line.startsWith "\t" then
        if inside then (!closes, found)
        else (false, found ++ [s!"{pos}: 字下げした行は、命題の中にだけ書ける"])
      else
        let unclosed := if inside then [s!"{pos}: 前の命題が `:= sorry` で終わっていない"] else []
        if head == "theorem" then
          let named := match rest with
            | name :: _ => if name.endsWith ".stmt" then [] else [s!"{pos}: 命題の名前（{name}）は、`.stmt` で終える"]
            | [] => [s!"{pos}: 命題の名前が無い"]
          (!closes, found ++ unclosed ++ named)
        else if !challengeHeads.contains head then
          (false, found ++ unclosed ++ [s!"{pos}: 命題のファイルに書けない行（`{head}`）"])
        else if rest.contains "theorem" then
          (false, found ++ unclosed ++ [s!"{pos}: 命題は、行の初めの `theorem` で始める"])
        else (false, found ++ unclosed)
  if inside then found ++ ["最後の命題が `:= sorry` で終わっていない"] else found

/-- 1つのファイルの違反（`path` は `lean/` から見たパス） -/
def violations (path : String) (text : String) : List String :=
  let code := stripCommentsAndStrings text
  let challenge := isChallenge path
  let gate := gateFiles.contains path
  let semantic := !challenge && (Str.hasSub path "/Spec/" || Str.hasSub path "/Target/")
  let words := forbiddenEverywhere ++ (if semantic then ["partial"] else [])
    ++ (if gate then [] else forbiddenOutsideGate)
    ++ (if challenge then forbiddenInChallenge else [])
  -- 命題のファイルでは、命題の証明としての、行の終わりの `:= sorry` を除いてから調べる
  let scanned := if challenge then dropProofs code else code
  let found := words.filter (hasWord scanned ·)
  let parts := forbiddenParts.filterMap fun (part, shown) => if Str.hasSub code part then some shown else none
  -- 証明した定理の型をそのまま取り込む書き方など（命題が、文面に現れなくなる）
  let marks := if challenge && hasElabMark code then
      [s!"{path}: 名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"] else []
  -- 検査の命令を定義するファイルには、命令や項の処理を足す属性も書ける（単語として違反にした名前は、重ねて出さない）
  let attrsOk := allowedAttrs ++ (if gate then forbiddenOutsideGate else [])
  let attrs := ((attrNames code).filter fun a => !attrsOk.contains a && !found.contains a).map fun a =>
    s!"{path}: `@[{a}]` を書いてはいけない（書ける属性は、`lean/README.md` の規則にある）"
  let procs := if !gate && !toolFiles.contains path && Str.hasSub code "simproc" then
      [s!"{path}: `simproc` を含む書き方（`simproc_decl` など）を書いてはいけない（証明の道具を定義するファイルにだけ書ける）"] else []
  let evals := if hasWord code "#eval" && !path.endsWith "/Test.lean" then
      [s!"{path}: `#eval` を書いてはいけない（`Test.lean` という名前のファイルにだけ書ける）"] else []
  let imported := if !challenge && importsChallenge code then [s!"{path}: `Challenge` を取り込んではいけない"] else []
  let shape := if challenge then (challengeShape code).map (s!"{path}: " ++ ·) else []
  (found ++ parts).map (fun w => s!"{path}: `{w}` を書いてはいけない") ++ attrs ++ procs ++ evals ++ marks ++ imported ++ shape

/-- `root` の下のディレクトリ `dir` にある `.lean` を集める（返すのは `root` から見たパス） -/
partial def leanFiles (root : System.FilePath) (dir : String) : IO (List String) := do
  let mut out := []
  for e in ← (root / dir).readDir do
    let path := s!"{dir}/{e.fileName}"
    if ← e.path.isDir then
      out := out ++ (← leanFiles root path)
    else if e.path.extension == some "lean" then
      out := out ++ [path]
  pure out

/-- 無ければ検査にならないファイルとディレクトリ（`lean/` でない場所で動かしたときに、1個も調べずに合格にしない） -/
def required : List String := ["CmVerify", "CmVerify.lean", "Main.lean"]

/-- モジュールの名前から、`lean/` から見たパスを作る -/
def modulePath (name : String) : String := name.replace "." "/" ++ ".lean"

/--
ソースの全体を見て分かる違反を返す（`files` は調べるファイルで、`lean/` から見たパス）。

- 無ければ検査にならないファイルが無い
- `CmVerify/` のファイルのうち、`CmVerify.lean` から取り込みをたどっても届かないもの
- ビルドの設定（`lakefile.toml`）の、カーネルの検査を止める設定と、設定をLeanで書いたファイル（`lakefile.lean`。任意の処理を書けるので、置かない）
-/
def overall (root : System.FilePath) (files : List String) : IO (List String) := do
  let mut out := []
  for f in required do
    unless ← (root / f).pathExists do
      out := out ++ [s!"{f}: 無い（`lean/` で動かす）"]
  let mut table : List (String × List String) := []
  for f in files do
    if ← (root / f).pathExists then
      table := (f, (imports (stripCommentsAndStrings (← IO.FS.readFile (root / f)))).map modulePath) :: table
  -- 1回に1つのファイルを取り出す（積む数は取り込みの数を超えないので、回数の上限が決まる）
  let mut seen : List String := []
  let mut todo := ["CmVerify.lean"]
  for _ in [0:files.length + table.foldl (· + ·.2.length) 0 + 1] do
    match todo with
    | [] => break
    | f :: rest =>
      todo := rest
      unless seen.contains f do
        seen := f :: seen
        todo := ((table.lookup f).getD []).filter (!seen.contains ·) ++ todo
  for f in files do
    if f.startsWith "CmVerify/" && !seen.contains f then
      out := out ++ [s!"{f}: `CmVerify.lean` から取り込まれていない（ビルドも検査もされない）"]
  if ← (root / "lakefile.toml").pathExists then
    if Str.hasSub (← IO.FS.readFile (root / "lakefile.toml")) "skipKernelTC" then
      out := out ++ ["lakefile.toml: カーネルの検査を止める設定（`debug.skipKernelTC`）を書いてはいけない"]
  if ← (root / "lakefile.lean").pathExists then
    out := out ++ ["lakefile.lean: 置いてはいけない（ビルドの設定は `lakefile.toml` に書く）"]
  pure out

/-- `lean/` のソースを検査し、違反の一覧を返す -/
def check (root : System.FilePath) : IO (List String) := do
  let mut files := ["Main.lean", "BnfMain.lean", "CmVerify.lean", "Solution.lean", "Challenge.lean"]
  for dir in ["CmVerify", "Solution", "Challenge"] do
    if ← (root / dir).isDir then
      files := files ++ (← leanFiles root dir)
  let mut out := []
  for f in files do
    if ← (root / f).pathExists then
      out := out ++ violations f (← IO.FS.readFile (root / f))
  pure (out ++ (← overall root files))

/-- 調べたファイルの数（ディレクトリごと。合格の表示に出して、調べる場所の誤りに気づけるようにする） -/
def inventory (root : System.FilePath) : IO (List (String × Nat)) := do
  let mut out := []
  for dir in ["CmVerify", "Solution", "Challenge"] do
    let mut n := 0
    if ← (root / dir).isDir then
      n := (← leanFiles root dir).length
    out := out ++ [(dir, n)]
  pure out

end CmVerify.Meta
