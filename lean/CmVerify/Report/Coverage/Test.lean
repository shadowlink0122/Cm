import CmVerify.Report.Coverage

/-!
# 検証を失敗にする条件の確認

ビルドのときに、失敗するはずの結果で、検証が実際に失敗になる（`Summary.problems` が0でない）ことを確かめる。
-/

namespace CmVerify.Report.Coverage.Test

/-- 成功の行 -/
def pass (case : String) (opt : Nat := 0) : Row :=
  { item := "CM-OP-01", case, opt, method := .exec, outcome := .pass, detail := "1件を照合した" }

/-- 失敗の行 -/
def fail (case : String) (opt : Nat := 0) : Row :=
  { pass case opt with outcome := .fail, detail := "期待 1、実際 2" }

/-- 未実施の行 -/
def skip (case : String) (opt : Nat := 0) : Row :=
  { pass case opt with outcome := .notRun, detail := "動かしていない" }

/-- `div` の `-O0` の失敗を、#7 に登録する -/
def registry : List Known := [{ item := "CM-OP-01", case := "div", opt := [0], issue := 7 }]

/-- わざと壊した出力の結果 -/
def mutant (detected : Bool) : MutantResult :=
  { mutant := { item := "CM-OP-01", name := "swap", kind := .ir, case := "add", find := "add", replace := "sub", why := "足し算を引き算にする" }
    opt := some 0, detected, detail := "" }

/-- `-O0` の結果と登録から、全ての方法を最後まで動かしたときの集計を作る -/
def summary (rows : List Row) (known : List Known := []) (mutants : List MutantResult := [mutant true])
    (closed : List Known := []) : Summary :=
  let judged := rows.map fun r => (r, classify known r)
  { catalog := [], implemented := ["CM-OP-01"], selected := ["CM-OP-01"], known
    rows := judged, mutants, stale := staleKnown known [0] rows, closed, issuesChecked := true
    errors := shortfalls [("CM-OP-01", 1)] [0] judged ++ unguarded ["CM-OP-01"] mutants }

-- 全てが期待どおりなら、失敗にしない（登録したとおりの失敗は、失敗に数えない）
#guard (summary [pass "add", fail "div"] registry).problems == 0

-- わざと壊した出力を1件でも検出できなければ、失敗にする
#guard (summary [pass "add"] [] [mutant true, mutant false]).problems == 1
-- わざと壊した出力を1件も試していなければ、失敗にする
#guard (summary [pass "add"] [] []).problems == 1
#guard unguarded ["CM-OP-01", "CM-OP-02"] [mutant true] ==
  ["CM-OP-02: わざと壊した出力が1件も登録されていない（検証が誤りを見逃さないことを確かめられない）"]

-- 検証した組み合わせの数が下限を下回れば、失敗にする（1件も検証せずに成功になるのを防ぐ）
#guard (summary []).problems == 1
#guard (summary [skip "add"]).problems == 1
#guard shortfalls [("CM-OP-01", 2)] [0, 3] ([pass "add", pass "sub", pass "add" 3, skip "sub" 3].map fun r => (r, classify [] r)) ==
  ["CM-OP-01 -O3: 検証した組み合わせが 1 件で、下限の 2 件を下回る"]
-- 失敗した検査も、検証した数に入れる（失敗は、別に報告する）
#guard shortfalls [("CM-OP-01", 2)] [0] ([pass "add", fail "div"].map fun r => (r, classify [] r)) == []

-- 既知の失敗に登録の無い失敗は、失敗にする
#guard (summary [pass "add", fail "div"]).problems == 1
-- 登録が、別の最適化レベルのものなら、登録の無い失敗である
#guard classify registry (fail "div" 3) == .newFail

-- 登録した組み合わせが成功したら、失敗にする
#guard (summary [pass "add", pass "div"] registry).problems == 1
-- 登録したissueが閉じていたら、失敗にする
#guard (summary [pass "add", fail "div"] registry (closed := registry)).problems == 1
-- どの結果にも当たらない登録は、失敗にする
#guard (summary [pass "add"] registry).problems == 1
#guard (staleKnown registry [0] [pass "add", fail "div"]).map (·.issue) == []
#guard (staleKnown registry [0] [pass "add", fail "div" 3]).map (·.issue) == [7]
-- 今回動かしていない最適化レベルだけの登録は、当たらなくてよい
#guard (staleKnown registry [3] [pass "add" 3]).map (·.issue) == []

end CmVerify.Report.Coverage.Test
