import Lean.Data.Json
import CmVerify.Report.Result
import CmVerify.Str

/-!
# 既知の失敗と、わざと壊した出力の一覧

`lean/known-failures/<backend>/<検証項目>.json` と `lean/mutants/<backend>/<検証項目>.json` を読む。
検証項目ごとにファイルを分けるのは、項目を足すPRどうしが同じファイルを変えずに済むようにするためである。
同じ理由で、1つの検証項目のファイルを `<検証項目>.<名前>.json` の形で幾つにも分けられる。

既知の失敗の規則は次のとおり。

- 1件が隠すのは、検証項目、組み合わせ、最適化レベルの組だけである
- 1件ごとに、まだ閉じていないissueを書く
- 登録した組み合わせが成功したら、予期しない成功として失敗にする（登録を消し忘れないため）
- 方法（`method`）を書くと、その方法の結果だけを隠す（証明は通るが実行だけが違う場合など）
- 機械の種類（`platform`）を書くと、その機械で動かしたときだけ使う（片方のOSだけで起きる不具合のため）
-/

namespace CmVerify.Report

open Lean

/-- 既知の失敗 -/
structure Known where
  item : String
  case : String
  opt : List Nat
  issue : Nat
  /-- 隠す方法（無ければ、全ての方法） -/
  method : Option Method := none
  /-- 使う機械の種類（空なら、全ての機械） -/
  platform : List String := []
  deriving Repr, Inhabited

/-- 既知の失敗に書ける機械の種類 -/
def platforms : List String := ["macos-arm64", "macos-x86_64", "linux-x86_64", "linux-arm64"]

/-- この機械で使う登録かどうか -/
def Known.appliesTo (k : Known) (platform : String) : Bool :=
  k.platform.isEmpty || k.platform.contains platform

/-- わざと壊す対象 -/
inductive MutantKind where
  /-- `cm` が出したIRの関数の中の文字列を置き換え、証明が通らなくなることを確かめる -/
  | ir
  /-- 生成したCmのプログラムの中の文字列を置き換え、実行の照合が不一致になることを確かめる -/
  | source
  /-- 道具を使う検査に壊した出力を渡し、誤りとして検出することを確かめる（検証項目の定義の中に書く） -/
  | tool
  deriving Repr, BEq, Inhabited

def MutantKind.label : MutantKind → String
  | .ir => "IR"
  | .source => "ソース"
  | .tool => "検査"

/-- わざと壊した出力 -/
structure Mutant where
  item : String
  name : String
  kind : MutantKind
  /-- 壊す組み合わせ（IRなら関数の名前、ソースなら検査の名前） -/
  case : String
  find : String
  replace : String
  /-- 何を壊したか -/
  why : String
  deriving Repr, Inhabited

/-- JSONのファイルを読む -/
def readJson (path : System.FilePath) : IO Json := do
  let text ← IO.FS.readFile path
  match Json.parse text with
  | .ok j => pure j
  | .error e => throw (IO.userError s!"{path} を読めない: {e}")

/-- ディレクトリの直下の `.json` を、名前の順に並べる -/
def jsonFiles (dir : System.FilePath) : IO (List System.FilePath) := do
  if !(← dir.pathExists) then return []
  let entries ← dir.readDir
  let names := (entries.map (·.fileName)).filter (·.endsWith ".json")
  pure ((names.qsort (· < ·)).toList.map fun (n : String) => dir / n)

/-- ファイルの `item` を読み、ファイル名（`<検証項目>.json` か `<検証項目>.<名前>.json`）と一致することを確かめる -/
def itemOf (path : System.FilePath) (j : Json) : IO String := do
  let item ← IO.ofExcept (j.getObjValAs? String "item")
  let stem := path.fileStem.getD ""
  if stem != item && !stem.startsWith (item ++ ".") then
    throw (IO.userError s!"{path}: ファイル名と `item`（{item}）が一致しない")
  pure item

/-- 既知の失敗を読む -/
def loadKnown (dir : System.FilePath) : IO (List Known) := do
  let mut out := []
  for path in ← jsonFiles dir do
    let j ← readJson path
    let item ← itemOf path j
    let entries ← IO.ofExcept (j.getObjValAs? (Array Json) "entries")
    for e in entries do
      let k ← IO.ofExcept do
        let case ← e.getObjValAs? String "case"
        let opt ← e.getObjValAs? (List Nat) "opt"
        let issue ← e.getObjValAs? Nat "issue"
        let method ← match (e.getObjValAs? String "method").toOption with
          | none => pure none
          | some "proof" => pure (some Method.proof)
          | some "exec" => pure (some Method.exec)
          | some "tool" => pure (some Method.tool)
          | some m => throw s!"{path}: `method` は proof、exec、tool のどれかにする: {m}"
        let platform := ((e.getObjValAs? (List String) "platform").toOption).getD []
        match platform.find? (!platforms.contains ·) with
        | some x => throw s!"{path}: `platform` は {", ".intercalate platforms} のどれかにする: {x}"
        | none => pure ({ item, case, opt, issue, method, platform } : Known)
      out := out ++ [k]
  pure out

/-- わざと壊した出力の一覧を読む -/
def loadMutants (dir : System.FilePath) : IO (List Mutant) := do
  let mut out := []
  for path in ← jsonFiles dir do
    let j ← readJson path
    let item ← itemOf path j
    let ms ← IO.ofExcept (j.getObjValAs? (Array Json) "mutants")
    for m in ms do
      let x ← IO.ofExcept do
        let name ← m.getObjValAs? String "name"
        let kind ← match (m.getObjValAs? String "kind").toOption with
          | none | some "ir" => pure MutantKind.ir
          | some "source" => pure MutantKind.source
          | some k => throw s!"{path}: `kind` は ir か source にする: {k}"
        let case ← m.getObjValAs? String "case"
        let find ← m.getObjValAs? String "find"
        let replace ← m.getObjValAs? String "replace"
        let why ← m.getObjValAs? String "why"
        pure ({ item, name, kind, case, find, replace, why } : Mutant)
      out := out ++ [x]
  pure out

/-- 行に当たる既知の失敗 -/
def Known.matches (k : Known) (r : Row) : Bool :=
  k.item == r.item && k.case == r.case && k.opt.contains r.opt && (k.method.isNone || k.method == some r.method)

end CmVerify.Report
