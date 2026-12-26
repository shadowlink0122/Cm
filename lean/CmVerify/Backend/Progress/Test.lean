import CmVerify.Backend.Progress

/-!
# 進み具合の出力の確認

ビルドのときに、行の形、項目の終わりの数え方、同時に呼んだときの出力、例外の扱い、全体の時間の上限を確かめる。
-/

namespace CmVerify.Backend.Progress.Test

open CmVerify.Backend CmVerify.Report

/-! ## 行の形 -/

#guard stamp 0 == "[00:00]"
#guard stamp 754999 == "[12:34]"
-- 100分を超えても、時間の単位にはしない
#guard stamp 6005000 == "[100:05]"

#guard duration 999 == "0秒"
#guard duration 59999 == "59秒"
#guard duration 479000 == "7分59秒"

#guard oneLine "a\nb\r\x1b[31mc\t" == "a b  [31mc "
#guard oneLine "日本語" == "日本語"

#guard ({ ok := 1786, known := 220 } : Tally).text == "一致 1786、既知の失敗 220、新しい失敗 0"
#guard ([Status.ok, .newFail, .unexpectedPass 1, .notRun, .knownFail 2, .ok].foldl Tally.add {}).text ==
  "一致 2、既知の失敗 1、新しい失敗 1、予期しない成功 1、未実施 1"

/-- 2つの項目（まとまりが2個と1個）の段階 -/
def sample : Stage :=
  { name := "実行 -O0", unit := "まとまり", total := 3, items := #[{ id := "A", rest := 2 }, { id := "B", rest := 1 }] }

/-- 単位の終わりを順に記録して、出た行を集める -/
def lines (s : Stage) (ends : List (String × List Status × Nat)) : List String :=
  (ends.foldl (init := (s, [])) fun (s, out) (id, statuses, units) =>
    let (s, line) := s.finish id statuses units
    (s, out ++ line.toList)).2

-- 項目の全ての単位が終わったときだけ、行を出す
#guard lines sample [("A", [.ok], 1), ("B", [.newFail], 1), ("A", [.ok, .knownFail 1], 1)] ==
  ["実行 -O0: B が終わった（一致 0、既知の失敗 0、新しい失敗 1）。項目 1/2、まとまり 2/3",
   "実行 -O0: A が終わった（一致 2、既知の失敗 1、新しい失敗 0）。項目 2/2、まとまり 3/3"]
-- 単位の無い結果だけを足しても、残りがあれば終わらない
#guard lines sample [("A", [.notRun], 0)] == []
-- 単位が1つも無い項目は、結果を足したときに1回だけ終わる
#guard lines { sample with items := #[{ id := "A", rest := 0 }] } [("A", [.notRun], 0), ("A", [], 0)] ==
  ["実行 -O0: A が終わった（一致 0、既知の失敗 0、新しい失敗 0、未実施 1）。項目 1/1、まとまり 0/3"]
-- 項目ごとに数えない段階では、数だけを進める
#guard ({ sample with items := #[] }.finish "A" [] 1).1.position == "まとまり 1/3"

#guard planLine ["証明", "実行 -O0"] == "段階: 1 証明、2 実行 -O0"
#guard planLine [] == "段階: 動かすものが無い"

/-- 動いているものの例 -/
def actives : List Active :=
  [ { key := 2, subject := "CM-OP-09 -O0", step := "div-4 の実行", since := 97000 },
    { key := 1, subject := "CM-OP-09 -O0", step := "div-3 のコンパイル", since := 59000 },
    { key := 0, subject := "CM-OP-10 -O0", step := "mod-1 の実行", since := 99000 } ]

-- 時間の長いものから並べ、上限を超えたものは数だけを書く
#guard runningLine (some { sample with done := 1 }) actives 2 100000 ==
  "動いている: 実行 -O0 まとまり 1/3。CM-OP-09 -O0 div-3 のコンパイル（41秒）、CM-OP-09 -O0 div-4 の実行（3秒）、ほか 1 個"
#guard runningLine none (actives.drop 2) 2 100000 == "動いている: CM-OP-10 -O0 mod-1 の実行（1秒）"
#guard runningLine none [] 2 100000 == "動いている: 記録しているものは無い"

#guard problemLines .newFail 0 false "CM-OP-07 -O0 add" "期待 1\n実際 2" == ["新しい失敗: CM-OP-07 -O0 add: 期待 1 実際 2"]
#guard problemLines .error 0 false "" "読めない" == ["手順の失敗: 読めない"]
-- 長い理由は切る
#guard (problemLines .newFail 0 false "x" (String.ofList (List.replicate 500 'a'))).map (·.length) == ["新しい失敗: x: ".length + problemWidth + 1]
-- 上限を超えたことは1回だけ書き、その後は、項目と最適化レベルの組での最初の1件だけを書く
#guard problemLines .newFail (problemLimit - 1) false "x" "y" == ["新しい失敗: x: y"]
#guard (problemLines .newFail problemLimit false "x" "y").map (Str.hasSub · "新しい失敗が 30 件を超えた") == [true]
#guard (problemLines .newFail problemLimit true "x" "y").drop 1 == ["新しい失敗: x: y"]
#guard problemLines .newFail (problemLimit + 1) false "x" "y" == []
#guard problemLines .newFail (problemLimit + 1) true "x" "y" == ["新しい失敗: x: y"]

/-- 結果の行の例 -/
def row (outcome : Outcome) : Row := { item := "A", case := "c", opt := 3, method := .exec, outcome, detail := "理由" }

#guard problemOf (row .fail) .newFail == some { kind := .newFail, subject := "A -O3", name := "c", reason := "理由" }
#guard (problemOf (row .fail) .newFail).map (·.place) == some "A -O3 c"
#guard (problemOf (row .pass) (.unexpectedPass 5)).map (·.reason) == some "既知の失敗（#5）に登録した実行が成功した"
#guard problemOf (row .fail) (.knownFail 5) == none
#guard problemOf (row .notRun) .notRun == none

/-! ## 記録と出力 -/

/-- 出力を集めながら動かす（始めてからの時刻と、段階にかかった時間は除く） -/
def capture (quietMs : Nat) (act : Progress → IO Unit) (limit : Option Nat := none) : IO (List String) := do
  let out ← IO.mkRef #[]
  let p ← Progress.new 2 quietMs (fun l => out.modify (·.push l)) limit
  try p.watching (act p) catch e => out.modify (·.push s!"[00:00] 例外: {e}")
  pure <| (← out.get).toList.map fun l =>
    let l := " ".intercalate ((l.splitOn " ").drop 1)
    if l.startsWith "段階 " then (l.splitOn "（").headD "" else l

/--
info: 段階: 1 実行、2 確認
段階 1/2 実行: 3 個
新しい失敗: A -O3 c: 理由
実行: A が終わった（一致 0、既知の失敗 0、新しい失敗 1）。項目 1/1、まとまり 1/1
段階 1/2 実行 が終わった
段階 2/2 確認: 0 個
段階 2/2 確認 が終わった
-/
#guard_msgs in #eval do
  let out ← capture 60000 fun p => do
    p.plan ["実行", "確認"]
    p.stage "実行" "まとまり" "3 個" 1 (items := [("A", 1)]) (p.finish "A" [(row .fail, .newFail)])
    p.stage "確認" "個" "0 個" 0 (pure ())
  out.forM fun l => IO.println l

/-- `items` 個の項目の問題を、同時に `n` 件記録して、問題の行の数、上限を超えた行の数、最後の数を確かめる -/
def together (items n : Nat) : IO (Nat × Nat × Bool) := do
  let out ← capture 60000 fun p => p.stage "実行" "まとまり" "" n do
    let _ ← parMap 8 (List.range n) fun k => p.track "A" "準備" fun _ =>
      p.finish s!"{k}" [({ row .fail with item := s!"項目{k % items}" }, .newFail)]
    p.say s!"残り {(← p.state.atomically get).active.length}、{((← p.state.atomically get).stage.map (·.position)).getD ""}"
  pure ((out.filter (·.startsWith "新しい失敗: ")).length, (out.filter (Str.hasSub · "を超えた")).length, out.contains s!"残り 0、まとまり {n}/{n}")

-- 1つの項目なら上限まで、上限より多くの項目なら、どの項目も1件は出る
/-- info: (30, 1, true) -/
#guard_msgs in #eval together 1 200
/-- info: true -/
#guard_msgs in #eval do
  let (lines, over, last) ← together 100 200
  pure (100 ≤ lines && lines ≤ 129 && over == 1 && last)

-- 何も出力しない間は、動いているものを出力し、時間切れで止めたら、止めたことを出力する
#guard_msgs in #eval do
  let out ← capture 50 fun p => p.track "A -O0" "準備" fun t => do
    let _ ← runTracked (some t) "x の実行" "sleep" #["30"] (timeoutMs := 1000)
    IO.sleep 1000
  let need := ["動いている: A -O0 x の実行（", "時間切れ: A -O0 x の実行（1秒）", "動いている: A -O0 準備（"]
  unless need.all fun l => out.any (·.startsWith l) do throw (IO.userError s!"行が足りない: {out}")

-- 例外で終わっても、動いているものの記録を消し、出力するスレッドを止める
/-- info: ["手順の失敗: A 準備: 例外が起きた: 止める", "残り 0", "例外: 止める"] -/
#guard_msgs in #eval capture 60000 fun p => do
  try p.track "A" "準備" fun _ => throw (IO.userError "止める")
  catch e =>
    p.say s!"残り {(← p.state.atomically get).active.length}"
    throw e

/-- 1つを例外で終わらせ、もう1つは、例外の行が出るまで待たせる（例外の行を待てたかどうかと、最後に返った例外を返す） -/
def failFast : IO (Bool × String) := do
  let out ← IO.mkRef #[]
  let p ← Progress.new 2 (put := fun l => out.modify (·.push l))
  let seen ← IO.mkRef false
  let started ← IO.mkRef false
  try
    let _ ← parMap 2 [0, 1] fun k => p.track s!"{k}" "準備" fun _ => do
      if k == 0 then
        -- 先に例外で終わると、もう1つは始まらない
        while !(← started.get) do IO.sleep 1
        throw (IO.userError "止める")
      started.set true
      for _ in [0:2000] do
        if (← out.get).any (Str.hasSub · "手順の失敗: 0 準備: 例外が起きた: 止める") then
          seen.set true
          break
        IO.sleep 5
    pure (← seen.get, "例外が無い")
  catch e => pure (← seen.get, toString e)

-- 例外の行は、同時に動いている他のものが終わるのを待たずに出る
/-- info: (true, "止める") -/
#guard_msgs in #eval failFast

-- コマンドを動かせなければ、そのコマンドの名前を書く（問題の行の数の上限を超えていても出す）
/-- info: true -/
#guard_msgs in #eval do
  let out ← capture 60000 fun p => do
    for _ in [0:problemLimit + 1] do p.problem .error "" "" "x"
    p.track "A -O0" "準備" fun t => do
      let _ ← runTracked (some t) "x の実行" "/dev/null/x" #[]
  pure (out.any (·.startsWith "手順の失敗: A -O0 x の実行: 例外が起きた: "))

-- 出力できなくても、処理は続ける
/-- info: 3 -/
#guard_msgs in #eval do
  let p ← Progress.new 1 (put := fun _ => throw (IO.userError "出力できない"))
  p.watching do
    p.say "x"
    pure 3

-- 時間の上限を過ぎたことは、何度調べても1回だけ出力する
/--
info: 時間の上限（0分）を過ぎたので、新しい仕事を始めず、動いているものが終わるのを待つ
some "時間の上限（0分）を過ぎたので動かしていない"
true
-/
#guard_msgs in #eval do
  let out ← capture 60000 (limit := some 0) fun p => do
    let _ ← parMap 4 (List.range 20) fun _ => p.skipReason
    p.say s!"{repr (← p.skipReason)}"
    p.say s!"{← p.settle}"
  out.forM fun l => IO.println l

-- 上限が無いか、まだ過ぎていなければ、何も出力しない
/-- info: (["none false"], ["none false"]) -/
#guard_msgs in #eval do
  let ask := fun (p : Progress) => do p.say s!"{repr (← p.skipReason)} {← p.settle}"
  pure (← capture 60000 ask, ← capture 60000 ask (some 60))

end CmVerify.Backend.Progress.Test
