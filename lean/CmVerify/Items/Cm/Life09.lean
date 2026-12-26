import CmVerify.Items.Cm.Life09.Keep
import CmVerify.Spec.Memory.Test

/-!
# CM-LIFE-09: 文字列とスライスのメモリの解放（増え続けない）

文字列とスライスを作っては捨てる処理を繰り返しても、使用中のヒープの量が、反復の回数に比例して増え続けないことを確かめる。
意味論の定義は `CmVerify/Spec/Memory.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-life-09.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 文の一時の値（`text_`、`use_`、`slice_`、`arm_`）
- 再代入（`reassign_`）、文を置く場所（`place_`）、デストラクタを持つ型（`owned_`）、領域を確保しない操作（`reuse_`）
- 増え続けるのが正しい対照（`control_`）
- 解放が早すぎないこと（`keep_`）
- 今の `cm` で増え続ける形
  - 名前を付けた変数、補間、`print` と `eprint` と `eprintln`、`to_string()`、`for` の更新式、`?`（`named_`、`mixed_`、`interp_`、`print_`、`eprint_`、`eprintln_`、`builder_`、`update_`、`question_`。検査ごとに別のまとまりにする）
  - スライスの一時の値の `first()` と `last()`、`==` と `!=`（`edge_`、`equal_`）
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/-- 使用中のヒープの量を返すCのソース -/
def meterSource : List (String × String) := [("heap.c", heapSource)]

def formBatch (name : String) (forms : List Form) : Batch :=
  { name, cases := forms.map Form.case, cSources := meterSource }

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  [ formBatch "text" (texts.flatMap fun x => Stmt.all.map (textForm x)),
    formBatch "use" (useForms ++ armForms),
    formBatch "slice" sliceForms,
    formBatch "place" (reassignForms ++ placeForms),
    formBatch "owned" (ownedForms ++ reuseForms ++ controlForms),
    { name := "keep", cases := keepCases },
    formBatch "edge" edgeGrowing,
    formBatch "equal" equalForms ] ++
  growingForms.map fun f => formBatch (f.name.replace "_" "-") [f]

def allForms : List Form := tempForms ++ reassignForms ++ placeForms ++ ownedForms ++ reuseForms ++ controlForms ++ growingForms ++ edgeGrowing ++ equalForms

def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item :=
  { id := "CM-LIFE-09"
    minCases := 261
    exec := batches }

-- 組み合わせの数は、`minCases` と同じである
#guard item.minCases == allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 使用量を測る形は、全てどれかのまとまりに入っている
#guard allForms.length + keepCases.length == allCases.length
-- 文書が定めていない扱いを含む形は、検査にしていない
#guard allForms.all fun f => f.verdict.isSome
-- 増え続けるのが正しいのは、対照の形だけである
#guard allForms.all fun f => (f.verdict == some "grow") == f.name.startsWith "control_"
-- 検査のソースは、Cの宣言の相手のほかに `__` を含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 検査の出力に、`#` で始まる行は無い
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"

end CmVerify.Items.Cm.Life09
