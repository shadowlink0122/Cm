import Lean.Data.Json
import CmVerify.Report.Result

/-!
# 既知の失敗と、わざと壊した出力の一覧

`lean/known-failures/<backend>.json` と `lean/mutants/<backend>.json` を読む。

既知の失敗の規則は次のとおり。

- 1件が隠すのは、検証項目、組み合わせ、最適化レベルの組だけである
- 1件ごとに、まだ閉じていないissueを書く
- 登録した組み合わせが成功したら、予期しない成功として失敗にする（登録を消し忘れないため）
-/

namespace CmVerify.Report

open Lean

/-- 既知の失敗 -/
structure Known where
  item : String
  case : String
  opt : List Nat
  issue : Nat
  deriving Repr, Inhabited

/-- わざと壊した出力（IRの関数の中の文字列を置き換える） -/
structure Mutant where
  name : String
  /-- 壊す関数の名前 -/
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

/-- 既知の失敗を読む -/
def loadKnown (path : System.FilePath) : IO (List Known) := do
  if !(← path.pathExists) then return []
  let j ← readJson path
  let entries ← IO.ofExcept (j.getObjValAs? (Array Json) "entries")
  entries.toList.mapM fun e => IO.ofExcept do
    let item ← e.getObjValAs? String "item"
    let case ← e.getObjValAs? String "case"
    let opt ← e.getObjValAs? (List Nat) "opt"
    let issue ← e.getObjValAs? Nat "issue"
    pure { item, case, opt, issue }

/-- わざと壊した出力の一覧を読む -/
def loadMutants (path : System.FilePath) : IO (List Mutant) := do
  if !(← path.pathExists) then return []
  let j ← readJson path
  let ms ← IO.ofExcept (j.getObjValAs? (Array Json) "mutants")
  ms.toList.mapM fun m => IO.ofExcept do
    let name ← m.getObjValAs? String "name"
    let case ← m.getObjValAs? String "case"
    let find ← m.getObjValAs? String "find"
    let replace ← m.getObjValAs? String "replace"
    let why ← m.getObjValAs? String "why"
    pure { name, case, find, replace, why }

/-- 行に当たる既知の失敗 -/
def Known.matches (k : Known) (r : Row) : Bool :=
  k.item == r.item && k.case == r.case && k.opt.contains r.opt

end CmVerify.Report
