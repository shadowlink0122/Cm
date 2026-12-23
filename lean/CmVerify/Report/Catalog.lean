import CmVerify.Str

/-!
# 検証項目の一覧

`docs/design/v0.18.0/lean-verification-items.md` の表を読み、バックエンドが対象にする検証項目を並べる。
一覧を文書とLeanの両方に書くとずれるので、文書だけを元にする。

報告には、実装していない項目も含めて全ての項目を出す。
-/

namespace CmVerify.Report.Catalog

/-- 検証項目の一覧の文書（`lean/` から見た場所） -/
def docPath : System.FilePath := "../docs/design/v0.18.0/lean-verification-items.md"

/-- 一覧の1件 -/
structure Entry where
  /-- 検証項目の番号 -/
  id : String
  /-- 確かめること -/
  title : String
  /-- 方法（`証明、実行` の形） -/
  methods : String
  /-- 関連するissue（検出するはずの不具合） -/
  issues : List Nat
  deriving Repr, Inhabited

/-- 表の行をセルに分ける（`\|` は区切りにしない） -/
def cells (line : String) : List String :=
  let rec go : List Char → List Char → List String → List String
    | [], cur, acc => (String.ofList cur.reverse :: acc).reverse
    | '\\' :: '|' :: rest, cur, acc => go rest ('|' :: cur) acc
    | '|' :: rest, cur, acc => go rest [] (String.ofList cur.reverse :: acc)
    | c :: rest, cur, acc => go rest (c :: cur) acc
  ((go line.toList [] []).map Str.trim).filter (!·.isEmpty)

/-- 文字列の中の `#123` の形の番号を全て取り出す -/
def issueNumbers (s : String) : List Nat :=
  (s.splitOn "#").drop 1 |>.filterMap fun part =>
    let digits := part.toList.takeWhile Char.isDigit
    if digits.isEmpty then none else (String.ofList digits).toNat?

/-- 文書から、共通の項目と、バックエンドに固有の項目を取り出す -/
def parse (text : String) (backend : String) : List Entry :=
  let wanted := ["共通の項目", s!"{backend} に固有の項目"]
  let (out, _) := (text.splitOn "\n").foldl (init := (([] : List Entry), "")) fun (out, sec) line =>
    if line.startsWith "## " then (out, Str.trim (Str.dropFirst line 3))
    else if wanted.contains sec && line.startsWith "| `" then
      match cells line with
      | id :: title :: methods :: rest =>
        let id := String.ofList (id.toList.filter (· != '`'))
        (out ++ [{ id, title, methods, issues := issueNumbers (rest.getLast?.getD "") }], sec)
      | _ => (out, sec)
    else (out, sec)
  out

/-- 文書を読む -/
def load (backend : String) : IO (List Entry) := do
  if !(← docPath.pathExists) then
    throw (IO.userError s!"検証項目の一覧が無い: {docPath}")
  pure (parse (← IO.FS.readFile docPath) backend)

end CmVerify.Report.Catalog
