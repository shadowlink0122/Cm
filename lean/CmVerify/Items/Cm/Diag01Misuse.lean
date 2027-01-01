import CmVerify.Gen.Batches
import CmVerify.Items.Cm.Diag01Misuse.Calls
import CmVerify.Items.Cm.Diag01Misuse.Decls
import CmVerify.Items.Cm.Diag01Misuse.Forms
import CmVerify.Items.Cm.Diag01Misuse.Programs

/-!
# CM-DIAG-01 のうち、誤った使い方を、誤りのある行を指す診断で拒否することの検査

正しい書き方と、1か所だけを誤った書き方を対にする。

- `accept_method_*`、`reject_method_*`: 組み込みメソッドの実引数と名前（`Methods.lean`）
- `accept_call_*`、`reject_call_*`: 利用者が書いた関数の実引数（`Calls.lean`）
- `accept_form_*`、`reject_form_*`、`undecided_form_*`: 文と式（`Forms.lean`）
- `accept_decl_*`、`reject_decl_*`、`undecided_decl_*`: 宣言（`Decls.lean`）
- `accept_import_*`、`reject_import_*`、`reject_main_*`: `import` と `main`（`Programs.lean`）

根拠は `docs/design/error_handling_policy.md` の「エラーの分類と扱い」（利用者の入力が原因のエラーには、必ず位置を付ける）と、それぞれのファイルに書いた文書である。
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen CmVerify.Gen.Lines

/-- 正しい書き方（1つのプログラムに並べて動かす） -/
def acceptedBatches : List Batch :=
  batched "misuse-method" 45 methodAccepted ++ batched "misuse-call" 40 callAccepted ++ batched "misuse-form" 50 formAccepted ++ batched "misuse-decl" 40 (declAccepted decls) ++
  [{ name := "misuse-import", cases := importAccepted }, { name := "misuse-test", cases := declAccepted testDecls, flags := ["--test"] }]

/-- 誤った書き方（1件ずつ、別のプログラムにする） -/
def refusedBatches : List Batch := [
  { name := "misuse-method-refused", cases := methodRefused ++ unknownRefused ++ elementRefused },
  { name := "misuse-call-refused", cases := callRefused },
  { name := "misuse-form-refused", cases := formRefused },
  { name := "misuse-decl-refused", cases := declRefused decls },
  { name := "misuse-program-refused", cases := importRefused ++ mainRefused },
  { name := "misuse-test-refused", cases := declRefused testDecls, flags := ["--test"] }]

/-- 受理するかどうかを文書が決めていない書き方（拒否するか、決めた値になる） -/
def undecidedBatch : Batch := { name := "misuse-undecided", cases := formUndecided ++ declUndecided }

def batches (_ : Level) (_ : Nat) : List Batch := acceptedBatches ++ refusedBatches ++ [undecidedBatch]

def item : Item :=
  { id := "CM-DIAG-01"
    minCases := 1811
    exec := batches }

#guard batchesOk acceptedBatches 345
-- 最低の組み合わせの数は、検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).sum == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- どの検査でも、指すはずの行がプログラムの中にある
#guard refusedBatches.all (·.cases.all fun c => match c.ending with
  | .reject diags => !(diags.any fun d => contains d ".cm:0:")
  | _ => false)

end CmVerify.Items.Cm.Diag01Misuse
