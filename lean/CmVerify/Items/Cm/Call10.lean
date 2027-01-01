import CmVerify.Items.Cm.Call10.Errors
import CmVerify.Items.Cm.Call10.Nested
import CmVerify.Items.Cm.Call10.Places
import CmVerify.Items.Cm.Call10.Random
import CmVerify.Items.Cm.Call10.Same
import CmVerify.Items.Cm.Call10.Styles
import CmVerify.Items.Cm.Call10.Words

/-!
# CM-CALL-10: 利用者のモジュールの取り込み

プログラムを複数のファイルに分けて取り込んだときに、1つのファイルに書いた場合と同じ値になり、使えない名前がコンパイルエラーになることを確かめる。
意味論の定義は `CmVerify/Spec/Module.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-10.md` にある。

方法は、実行の照合だけである（確かめるのは名前の解決なので、証明の対象にしない）。
検査の種類は、`Styles.lean`、`Nested.lean`、`Same.lean`、`Places.lean`、`Words.lean`、`Errors.lean`、`Random.lean` の先頭に書いてある。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- モジュールのファイルが検査ごとに違うもの -/
def programs (level : Level) (seed : Nat) : List Program := sameCases ++ placeCases ++ stateCases ++ exportCases ++ nameCases ++ defaultCases ++ wordCases ++ layoutCases ++ errorCases ++ randomCases level seed

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch := useBatches ++ innerBatches ++ (programs level seed).map Program.batch

def item : Item := { id := "CM-CALL-10", minCases := 1471, exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c == c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#"
-- 拒否される検査には、同じモジュールを使う、受理される検査がある
#guard allCases.all fun c => !isReject c || allCases.any (·.name == c.name.replace "reject_" "accept_")
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard (batches .quick 1).all fun b => (b.modules.map (·.2) ++ b.cases.flatMap fun c => c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Call10
