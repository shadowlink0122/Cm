import CmVerify.Report.Markdown

/-!
# 報告の概要の確認

ビルドのときに、小さな結果で、概要（`Summary.digest`）が件数にまとめられ、報告（`Summary.markdown`）が全ての組み合わせを並べることを確かめる。
-/

namespace CmVerify.Report.Markdown.Test

open CmVerify.Str

/-- 確認に使う検証項目 -/
def catalog : List Catalog.Entry :=
  [{ id := "CM-OP-01", title := "足し算", methods := "証明、実行", issues := [] },
   { id := "CM-OP-02", title := "割り算", methods := "実行", issues := [7] }]

/-- 成功の行 -/
def okRow (case : String) (opt : Nat) : Row × Status :=
  ({ item := "CM-OP-01", case, opt, method := .proof, outcome := .pass, detail := "定理の名前" }, .ok)

/-- 既知の失敗の行 -/
def knownRow (opt : Nat) (i : Nat) : Row × Status :=
  ({ item := "CM-OP-02", case := s!"known{i}", opt, method := .exec, outcome := .fail, detail := "期待 1、実際 2" }, .knownFail 7)

/-- 内容の長い、新しい失敗の行 -/
def failRow (i : Nat) : Row × Status :=
  ({ item := "CM-OP-02", case := s!"new{i}", opt := 0, method := .exec, outcome := .fail,
     detail := String.ofList (List.replicate 1000 'x') }, .newFail)

/-- わざと壊した出力の結果 -/
def mutant (name : String) (detected : Bool) : MutantResult :=
  { mutant := { item := "CM-OP-01", name, kind := .ir, case := "add", find := "add", replace := "sub", why := "足し算を引き算にする" }
    opt := some 0, detected, detail := "反例がある" }

/-- 確認に使う結果（成功2件、既知の失敗8件、新しい失敗60件、わざと壊した出力2件） -/
def sample : Summary := {
  catalog
  implemented := ["CM-OP-01", "CM-OP-02"]
  selected := ["CM-OP-01", "CM-OP-02"]
  known := []
  rows := [okRow "add" 0, okRow "add" 3] ++ (List.range 5).map (knownRow 0) ++ (List.range 3).map (knownRow 3) ++
    (List.range 60).map failRow
  mutants := [mutant "swap" true, mutant "keep" false]
  stale := []
  closed := []
  issuesChecked := true
  errors := [] }

def digest : String := sample.digest "native" "- 設定"

def full : String := sample.markdown "native" "- 設定"

/-- `n` 個の `x` が続く文字列 -/
def xs (n : Nat) : String := String.ofList (List.replicate n 'x')

-- 概要は、既知の失敗を、検証項目、issue、最適化レベル、方法ごとの件数にまとめる
#guard hasSub digest "## 既知の失敗（8件）"
#guard hasSub digest "| CM-OP-02 | #7 | -O0 | 実行 | 5 |"
#guard hasSub digest "| CM-OP-02 | #7 | -O3 | 実行 | 3 |"
#guard !hasSub digest "`known0`"

-- 概要は、新しい失敗を先頭の50件だけ出し、内容を400文字で切り、残りの件数を書く
#guard hasSub digest "## 新しい失敗（60件）"
#guard hasSub digest "`new49`"
#guard !hasSub digest "`new50`"
#guard hasSub digest "残りの 10 件は、報告（`report.md`）にある。"
#guard hasSub digest (xs 400 ++ "…")
#guard !hasSub digest (xs 401)

-- 概要は、成功した組み合わせを件数だけにする
#guard hasSub digest "## 成功した組み合わせ（2件）"
#guard !hasSub digest "定理の名前"

-- 概要は、わざと壊した出力を検証項目ごとの件数にまとめ、検出できなかったものを1件ずつ出す
#guard hasSub digest "| CM-OP-01 | 2 | 1 |"
#guard hasSub digest "### 検出できなかった出力（1件）"
#guard hasSub digest "| CM-OP-01 | keep | IR | -O0 | `add` | 足し算を引き算にする | 反例がある |"
#guard !hasSub digest "| CM-OP-01 | swap |"

-- 概要にも、検証項目ごとの表と、検出するはずの不具合の表がある
#guard hasSub digest "| CM-OP-01 | 足し算 | 証明、実行 | 検証した | 2 | 2 | 0 | 0 | 0 | 0 | 0 |"
#guard hasSub digest "| CM-OP-02 | 割り算 | 実行 | 検証した | 68 | 0 | 0 | 0 | 8 | 60 | 0 |"
#guard hasSub digest "| CM-OP-02 | #7 | 無い（issueが閉じているか、この検証では検出していない） |"

-- 報告は、全ての組み合わせを1件ずつ出し、内容を切らない
#guard hasSub full "| CM-OP-02 | `known0` | -O0 | 実行 | #7: 期待 1、実際 2 |"
#guard hasSub full "`new59`"
#guard hasSub full (xs 1000)
#guard hasSub full "| CM-OP-01 | `add` | -O3 | 証明 | 定理の名前 |"
#guard hasSub full "| CM-OP-01 | swap | IR | -O0 | `add` | 足し算を引き算にする | 検出した: 反例がある |"
#guard !hasSub full "残りの"

/-- 既知の失敗に登録した検査の、失敗の行 -/
def registered : Row := (knownRow 0 1).1

def registry : List Known := [{ item := "CM-OP-02", case := "known1", opt := [0], issue := 7 }]

#guard classify registry registered == .knownFail 7
-- 動かさないまま失敗にした検査は、登録したとおりに失敗するかどうかが分からないので、既知の失敗にしない
#guard classify registry { registered with untried := true } == .newFail
#guard (mergeRows [registered, { registered with untried := true }]).map (classify registry) == [.newFail]

-- 件数の下限と比べる数には、失敗した検査も入れる
#guard [Status.ok, .knownFail 1, .newFail, .unexpectedPass 1, .notRun].map (·.counted) == [true, true, true, true, false]

/-- 試していない壊した出力がある結果 -/
def untried : Summary :=
  { sample with rows := [], mutants := [mutant "swap" true, { mutant "late" false with notRun := true, detail := "動かしていない" }] }

-- 試していない壊した出力は、検出できないものとは数えず、件数と理由を書く
#guard untried.problems == 0
#guard hasSub (untried.digest "native" "") "| CM-OP-01 | 2 | 1 |"
#guard hasSub (untried.digest "native" "") "このうち 1 件は未実施である"
#guard !hasSub (untried.digest "native" "") "検出できなかった出力"
#guard hasSub (untried.markdown "native" "") "| 未実施: 動かしていない |"
#guard hasSub untried.console "わざと壊した出力: 1/2 件を検出（未実施 1 件）"
#guard !hasSub untried.console "検出できない変異"

end CmVerify.Report.Markdown.Test
