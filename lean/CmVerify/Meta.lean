import CmVerify.Str

/-!
# 検証の仕組み自体の規則の検査

`lean/` のLeanのソースに、証明を素通りさせる書き方が無いことを確かめる。
注釈と文字列の中身は除いてから調べる。

- どこにも書いてはいけないもの: `sorry`、`admit`、`axiom`、`native_decide`、`unsafe`、`implemented_by`、`extern` の属性、`decide +native`
- `Spec/` と `Target/` に書いてはいけないもの: `partial`（停止しない定義は意味論にしない）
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

/-- 1つのファイルの違反 -/
def violations (path : String) (text : String) : List String :=
  let code := stripCommentsAndStrings text
  let semantic := Str.hasSub path "/Spec/" || Str.hasSub path "/Target/"
  let words := forbiddenEverywhere ++ (if semantic then ["partial"] else [])
  let found := words.filter (hasWord code ·)
  let native := if Str.hasSub code "+native" then ["decide +native"] else []
  (found ++ native).map fun w => s!"{path}: `{w}` を書いてはいけない"

/-- ディレクトリの下の `.lean` を集める -/
partial def leanFiles (dir : System.FilePath) : IO (List System.FilePath) := do
  let mut out := []
  for e in ← dir.readDir do
    if ← e.path.isDir then
      out := out ++ (← leanFiles e.path)
    else if e.path.extension == some "lean" then
      out := out ++ [e.path]
  pure out

/-- `lean/` のソースを検査し、違反の一覧を返す -/
def check (root : System.FilePath) : IO (List String) := do
  let files := (← leanFiles (root / "CmVerify")) ++ [root / "Main.lean", root / "CmVerify.lean"]
  let mut out := []
  for f in files do
    if ← f.pathExists then
      out := out ++ violations f.toString (← IO.FS.readFile f)
  pure out

end CmVerify.Meta
