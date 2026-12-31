import CmVerify.Item

/-!
# CM-CALL-10 の検査を作る部品

1つの検査は、取り込まれるモジュールのファイルと、取り込む側のプログラムの組である。
モジュールの名前と、その中の宣言の名前が検査ごとに重なるので、検査ごとに別のプログラムにする（`Program`）。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 期待する行を並べる -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-- モジュールのファイルと、取り込む側のプログラムの組 -/
structure Program where
  name : String
  /-- モジュールのファイル（拡張子を除いた相対パスと、行） -/
  files : List (String × List String)
  /-- 取り込む側の `import` の右側 -/
  imports : List String
  decls : List String := []
  body : List String
  expect : List String
  ending : Ending := .normal
  deriving Inhabited

/-- モジュールのファイルの内容 -/
def source (ls : List String) : String := "\n".intercalate (ls ++ [""])

def Program.batch (p : Program) : Batch :=
  { name := p.name.replace "_" "-"
    modules := p.files.map fun (path, ls) => (path ++ ".cm", source ls)
    cases := [{ name := p.name, imports := p.imports, decls := p.decls, body := p.body, expect := lines p.expect, ending := p.ending }] }

/-- 宣言に `export` を付ける（実装のまとまりと `macro` には付けられない） -/
def exported (decl : String) : String := if decl.startsWith "impl" || decl.startsWith "macro" then decl else "export " ++ decl

end CmVerify.Items.Cm.Call10
