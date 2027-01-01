import CmVerify.Item

/-!
# CM-CALL-10（モジュールの規則）の検査を作る部品

1つの検査は、モジュールのファイルと、取り込む側のプログラムの組である。
ファイルの置き場所と、`-D` などの指定も、検査ごとに変える。
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 値を返すだけの、公開した関数 -/
def gives (name : String) (n : Int) : String := s!"export int {name}() \{ return {n}; }"

/-- モジュールのファイルと、取り込む側のプログラムの組 -/
structure Probe where
  name : String
  /-- モジュールのファイル（拡張子を除いた相対パスと、行） -/
  files : List (String × List String)
  /-- 取り込む側の `import` の右側 -/
  imports : List String := []
  decls : List String := []
  body : List String := []
  /-- 取り込む側の全体の行（行番号を確かめるときに、`imports`、`decls`、`body` の代わりに書く） -/
  whole : List String := []
  expect : List String := []
  ending : Ending := .normal
  /-- Cmのソースでないファイル（相対パスと中身） -/
  others : List (String × String) := []
  flags : List String := []
  env : List (String × String) := []
  /-- `cm` を動かすフォルダ（検査のフォルダからの相対パス） -/
  start : Option String := none
  deriving Inhabited

def source (ls : List String) : String := "\n".intercalate (ls ++ [""])

def Probe.batch (p : Probe) : Batch :=
  { name := p.name.replace "_" "-"
    modules := (p.files.map fun (path, ls) => (path ++ ".cm", source ls)) ++ p.others
    flags := p.flags
    env := p.env
    start := p.start
    cases := [{ name := p.name, imports := p.imports, decls := p.decls, body := p.body, whole := if p.whole.isEmpty then none else some (source p.whole)
                expect := p.expect.map (Line.exact ·), ending := p.ending }] }

/-- 取り込みの書き方（名前、`import` の右側、使うときの修飾）。`path` は、取り込むファイルの指定である -/
def styles (path : String) (names : List String) : List (String × String × String) :=
  let last := ((path.splitOn "/").getLast!.splitOn "::").getLast!
  [("select", s!"{path}::\{{", ".intercalate names}}", ""), ("star", s!"{path}::*", ""), ("whole", path, s!"{last}::"), ("alias", s!"{path} as other", "other::")]

end CmVerify.Items.Cm.Call10Rules
