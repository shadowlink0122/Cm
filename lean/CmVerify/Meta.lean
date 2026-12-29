import CmVerify.Str

/-!
# 検証の仕組み自体の規則の検査

`lean/` のLeanのソースに、証明を素通りさせる書き方が無いことを確かめる。
注釈と文字列の中身は除いてから調べる。

- どこにも書いてはいけないもの: `sorry`、`admit`、`axiom`、`native_decide`、`unsafe`、`implemented_by`、`extern` の属性、`decide +native`
- `Spec/` と `Target/` に書いてはいけないもの: `partial`（停止しない定義は意味論にしない）
- `Challenge/`（人が確かめる命題）は、証明を書かないので、定理の証明としての `:= sorry` だけを許す
- `Challenge/` の外から `Challenge` を取り込んではいけない（証明の無い命題を、証明に使えないようにする）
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

/-- どこにも書いてはいけない単語 -/
def forbiddenEverywhere : List String :=
  ["sorry", "admit", "axiom", "native_decide", "unsafe", "implemented_by", "extern"]

/-- 人が確かめる命題のファイル（`Challenge/` の下と、その一覧の `Challenge.lean`）かどうか（`path` は `lean/` から見たパス） -/
def isChallenge (path : String) : Bool :=
  path == "Challenge.lean" || path.startsWith "Challenge/"

/-- `Challenge` を取り込んでいるかどうか -/
def importsChallenge (code : String) : Bool :=
  (code.splitOn "\n").any fun line =>
    match (line.splitOn " ").filter (!·.isEmpty) with
    | "import" :: m :: _ => m == "Challenge" || m.startsWith "Challenge."
    | _ => false

/-- 1つのファイルの違反（`path` は `lean/` から見たパス） -/
def violations (path : String) (text : String) : List String :=
  let code := stripCommentsAndStrings text
  let challenge := isChallenge path
  let semantic := !challenge && (Str.hasSub path "/Spec/" || Str.hasSub path "/Target/")
  let words := forbiddenEverywhere ++ (if semantic then ["partial"] else [])
  -- 命題のファイルでは、定理の証明としての `:= sorry` を除いてから調べる
  let scanned := if challenge then code.replace ":= sorry" "" else code
  let found := words.filter (hasWord scanned ·)
  let native := if Str.hasSub code "+native" then ["decide +native"] else []
  let imported := if !challenge && importsChallenge code then [s!"{path}: `Challenge` を取り込んではいけない"] else []
  (found ++ native).map (fun w => s!"{path}: `{w}` を書いてはいけない") ++ imported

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
  pure out

end CmVerify.Meta
