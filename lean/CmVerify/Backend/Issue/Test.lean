import CmVerify.Backend.Issue

/-!
# issueの状態の問い合わせの確認

ビルドのときに、`gh issue list` の出力の読み方を確かめる。
-/

namespace CmVerify.Backend.Issue.Test

open CmVerify.Backend.Issue

/-- 出力の例から、番号 `1`、`2`、`3` の状態を引く（読めなければ理由を返す） -/
def look (text : String) (limit : Nat := 10) : Except String (List (Option Bool)) :=
  (parseStates text limit).map fun states => [1, 2, 3].map (states[·]?)

/-- 開いているissueと、閉じているissueが1件ずつある出力 -/
def sample : String := "[{\"number\":2,\"state\":\"CLOSED\"},{\"number\":1,\"state\":\"OPEN\"}]"

#guard look sample matches .ok [some false, some true, none]
#guard look "[]" matches .ok [none, none, none]
-- 上限より1件でも少なければ、取り切れている
#guard look sample (limit := 3) matches .ok _
#guard look sample (limit := 2) matches .error _
#guard look "" matches .error _
#guard look "{\"message\":\"error\"}" matches .error _
#guard look "[{\"number\":1}]" matches .error _

end CmVerify.Backend.Issue.Test
