import CmVerify.Items.Cm.Call10
import CmVerify.Items.Cm.Call10Rules.Again
import CmVerify.Items.Cm.Call10Rules.Attr
import CmVerify.Items.Cm.Call10Rules.Find
import CmVerify.Items.Cm.Call10Rules.Inner
import CmVerify.Items.Cm.Call10Rules.Macro
import CmVerify.Items.Cm.Call10Rules.Names
import CmVerify.Items.Cm.Call10Rules.Shared
import CmVerify.Items.Cm.Call10Rules.Where

/-!
# CM-CALL-10: モジュールの規則

ファイルの探し方、公開していない型、名前の別名、再エクスポート、2か所からの取り込み、属性、条件付きコンパイル、マクロ、診断の位置を、複数のファイルに分けたプログラムで確かめる。
検査の説明は `docs/design/v0.18.0/lean-items/module-rules.md` にある。

方法は、実行の照合だけである（確かめるのは名前の解決なので、証明の対象にしない）。
検査の種類は、`Call10Rules/` の `Base.lean` を除くファイルの先頭に書いてある。
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

def probes : List Probe := findCases ++ nameCases ++ twinCases ++ keptCases ++ innerCases ++ againCases ++ shareCases ++ attrCases ++ macroCases ++ whereCases

def batches (_ : Level) (_ : Nat) : List Batch := probes.map Probe.batch

def item : Item := { id := "CM-CALL-10", minCases := 1093, exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

#guard allCases.length == item.minCases
-- 検査の名前は重ならず、`CM-CALL-10` のほかの検査とも重ならない
#guard (dedup (allCases.map (·.name) ++ Call10.allCases.map (·.name))).length == allCases.length + Call10.allCases.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c == c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#"
-- 拒否される取り込みには、同じファイルを正しく取り込む検査がある
#guard allCases.all fun c => !c.name.startsWith "reject_find_" || c.name == "reject_find_near_module" || allCases.any (·.name == c.name.replace "reject_" "accept_")

end CmVerify.Items.Cm.Call10Rules
