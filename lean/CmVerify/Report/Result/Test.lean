import CmVerify.Report.Result

/-!
# 結果をまとめる処理の確認
-/

namespace CmVerify.Report.Result.Test

/-- 結果の行の例 -/
def row (case : String) (opt : Nat) (outcome : Outcome) (detail : String) (method : Method := .exec) : Row :=
  { item := "A", case, opt, method, outcome, detail, count := 1 }

/-- まとめた結果を、名前、最適化レベル、方法、結果、理由、件数の組にする -/
def summary (rows : List Row) : List (String × Nat × Method × Outcome × String × Nat) :=
  (mergeRows rows).map fun r => (r.case, r.opt, r.method, r.outcome, r.detail, r.count)

-- 組み合わせが初めて出た順に並べ、同じ組み合わせは、失敗、未実施、成功の順に優先してまとめる
#guard summary [row "b" 0 .pass "1", row "a" 0 .pass "2", row "b" 0 .fail "3", row "a" 0 .notRun "4", row "b" 0 .pass "5"] ==
  [("b", 0, .exec, .fail, "3", 3), ("a", 0, .exec, .notRun, "4", 2)]
-- 最適化レベルか方法が違えば、別の組み合わせである
#guard summary [row "a" 0 .pass "1", row "a" 3 .pass "2", row "a" 0 .pass "3" .proof, row "a" 0 .pass "4"] ==
  [("a", 0, .exec, .pass, "1; 4", 2), ("a", 3, .exec, .pass, "2", 1), ("a", 0, .proof, .pass, "3", 1)]

end CmVerify.Report.Result.Test
