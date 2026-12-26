import Std.Sync.Mutex
import CmVerify.Backend.Process
import CmVerify.Report.Markdown

/-!
# 検証の進み具合の出力

段階、終わった項目、見つけた問題、時間切れを、起きたときに1行ずつ出力する。
しばらく何も出力しなければ、動いているものの名前と秒数を出力する（止まったときに、どこで止まったかが分かるようにする）。

- 記録の更新と出力は、1つのロックの中で行う（複数のスレッドの行が混ざらず、時刻の順に並ぶ）
- 1行は1回の書き込みで出し、すぐに `flush` する（標準出力が端末でないと、溜め込まれて最後にまとめて出るため）
- 出力できなくても、検証は続ける
-/

namespace CmVerify.Backend

open CmVerify.Report

/-! ## 行の形 -/

/-- 始めてからの時間の表記（`[分:秒]`） -/
def stamp (ms : Nat) : String :=
  let s := ms / 1000
  s!"[{Str.padLeft (toString (s / 60)) 2 '0'}:{Str.padLeft (toString (s % 60)) 2 '0'}]"

/-- かかった時間の表記 -/
def duration (ms : Nat) : String :=
  let s := ms / 1000
  if s < 60 then s!"{s}秒" else s!"{s / 60}分{s % 60}秒"

/-- 制御文字を空白に置き換えて、1行に収める -/
def oneLine (s : String) : String :=
  s.map fun c => if c.toNat < 0x20 || c.toNat == 0x7f then ' ' else c

/-- 判定ごとの件数 -/
structure Tally where
  ok : Nat := 0
  known : Nat := 0
  newFail : Nat := 0
  unexpected : Nat := 0
  notRun : Nat := 0
  deriving Repr, BEq, Inhabited

/-- 1件を足す -/
def Tally.add (t : Tally) : Status → Tally
  | .ok => { t with ok := t.ok + 1 }
  | .knownFail _ => { t with known := t.known + 1 }
  | .newFail => { t with newFail := t.newFail + 1 }
  | .unexpectedPass _ => { t with unexpected := t.unexpected + 1 }
  | .notRun => { t with notRun := t.notRun + 1 }

/-- 件数の表記（予期しない成功と未実施は、あるときだけ書く） -/
def Tally.text (t : Tally) : String :=
  let extra := fun (label : String) (n : Nat) => if n == 0 then "" else s!"、{label} {n}"
  s!"一致 {t.ok}、既知の失敗 {t.known}、新しい失敗 {t.newFail}{extra "予期しない成功" t.unexpected}{extra "未実施" t.notRun}"

/-- 終わりを数えている項目 -/
structure ItemCount where
  id : String
  /-- まだ終わっていない単位の数 -/
  rest : Nat
  tally : Tally := {}
  /-- 終わった行を出したかどうか -/
  closed : Bool := false
  deriving Repr, Inhabited

/-- 動いている段階 -/
structure Stage where
  name : String
  /-- 数える単位（`まとまり` など） -/
  unit : String
  total : Nat
  done : Nat := 0
  /-- 項目ごとに終わりを数える段階なら、その項目 -/
  items : Array ItemCount := #[]
  deriving Repr, Inhabited

/-- 単位がどこまで終わったか -/
def Stage.position (s : Stage) : String := s!"{s.unit} {s.done}/{s.total}"

/-- 項目が終わったときの行 -/
def Stage.itemLine (s : Stage) (it : ItemCount) : String :=
  let closed := (s.items.filter (·.closed)).size
  s!"{s.name}: {it.id} が終わった（{it.tally.text}）。項目 {closed}/{s.items.size}、{s.position}"

/-- 項目 `id` の `units` 個の単位が終わったことを記録する（項目の全てが終わったら、その行も返す） -/
def Stage.finish (s : Stage) (id : String) (statuses : List Status) (units : Nat) : Stage × Option String :=
  let s := { s with done := s.done + units }
  match s.items.findIdx? (·.id == id) with
  | none => (s, none)
  | some i =>
    let it := s.items[i]!
    let rest := it.rest - units
    let ends := rest == 0 && !it.closed
    let it := { it with rest, tally := statuses.foldl Tally.add it.tally, closed := rest == 0 }
    let s := { s with items := s.items.set! i it }
    (s, if ends then some (s.itemLine it) else none)

/-- 動いているもの -/
structure Active where
  key : Nat
  /-- 検証項目と最適化レベル -/
  subject : String
  /-- 今していること -/
  step : String
  /-- 今していることを始めた時刻（ミリ秒） -/
  since : Nat
  deriving Repr, Inhabited

/-- 動いているものの行（時間の長いものから `limit` 個を並べる） -/
def runningLine (stage : Option Stage) (active : List Active) (limit now : Nat) : String :=
  let sorted := (active.toArray.qsort fun a b => a.since < b.since || (a.since == b.since && a.key < b.key)).toList
  let shown := sorted.take limit |>.map fun a => s!"{a.subject} {a.step}（{duration (now - a.since)}）"
  let more := if sorted.length > limit then s!"、ほか {sorted.length - limit} 個" else ""
  let place := match stage with
    | some s => s!"{s.name} {s.position}。"
    | none => ""
  let what := if shown.isEmpty then "記録しているものは無い" else "、".intercalate shown ++ more
  s!"動いている: {place}{what}"

/-- 1件ずつ出力する問題の種類 -/
inductive Problem where
  | newFail
  | unexpectedPass
  | undetected
  | error
  deriving Repr, BEq, Inhabited

def Problem.label : Problem → String
  | .newFail => "新しい失敗"
  | .unexpectedPass => "予期しない成功"
  | .undetected => "検出できない変異"
  | .error => "手順の失敗"

/-- 1件ずつ出力する問題の数の上限（種類ごと。超えた後は、項目と最適化レベルの組ごとに、最初の1件だけを出力する） -/
def problemLimit : Nat := 30

/-- 問題の行に書く理由の文字数の上限 -/
def problemWidth : Nat := 200

/-- 問題の表記（理由は1行に収め、長ければ切る） -/
def problemText (kind : Problem) (place reason : String) : String :=
  s!"{kind.label}: {if place.isEmpty then "" else place ++ ": "}{clip (oneLine reason) problemWidth}"

/-- その種類の `n` 件目（`0` から数える）の問題の行（`first` は、項目と最適化レベルの組での最初の1件かどうか。上限を超えたことは、1回だけ書く） -/
def problemLines (kind : Problem) (n : Nat) (first : Bool) (place reason : String) : List String :=
  (if n == problemLimit then
    [s!"{kind.label}が {problemLimit} 件を超えたので、この後は、項目ごとに最初の1件だけを書く（全ては最後の報告に出る）"]
  else []) ++
  (if n < problemLimit || first then [problemText kind place reason] else [])

/-- 見つけた問題 -/
structure Found where
  kind : Problem
  /-- 検証項目と最適化レベル（どちらも無ければ空） -/
  subject : String
  /-- 検査か変異の名前 -/
  name : String
  reason : String
  deriving Repr, BEq, Inhabited

/-- 問題の場所の表記 -/
def Found.place (f : Found) : String := " ".intercalate ([f.subject, f.name].filter (!·.isEmpty))

/-- 結果の行が問題なら、その内容 -/
def problemOf (r : Row) (st : Status) : Option Found :=
  let found := fun (kind : Problem) (reason : String) =>
    some { kind, subject := s!"{r.item} {optLabel (some r.opt)}", name := r.case, reason }
  match st with
  | .newFail => found .newFail r.detail
  | .unexpectedPass issue => found .unexpectedPass s!"既知の失敗（#{issue}）に登録した{r.method.label}が成功した"
  | _ => none

/-- 段階の一覧の行 -/
def planLine (names : List String) : String :=
  if names.isEmpty then "段階: 動かすものが無い"
  else s!"段階: {"、".intercalate (names.zipIdx.map fun (n, i) => s!"{i + 1} {n}")}"

/-! ## 記録と出力 -/

/-- 進み具合の記録 -/
structure ProgressState where
  /-- 全ての段階の数 -/
  stages : Nat := 0
  /-- 始めた段階の数 -/
  index : Nat := 0
  stage : Option Stage := none
  active : List Active := []
  nextKey : Nat := 0
  /-- 見つけた問題の、種類と、検証項目と最適化レベル（新しいものが先） -/
  problems : List (Problem × String) := []
  /-- 最後に出力した時刻（ミリ秒） -/
  lastOutput : Nat
  /-- 検証の全体の時間の上限を過ぎたかどうか -/
  over : Bool := false
  /-- 上限を過ぎたかどうかを、もう調べないかどうか -/
  settled : Bool := false
  stop : Bool := false

/-- 進み具合を出力する仕組み -/
structure Progress where
  state : Std.Mutex ProgressState
  /-- 始めた時刻（ミリ秒） -/
  start : Nat
  /-- 動いているものの行に並べる数 -/
  jobs : Nat
  /-- 何も出力しないまま、この時間（ミリ秒）がたったら、動いているものを出力する -/
  quietMs : Nat := 30000
  /-- 検証の全体の時間の上限（分。無ければ、上限は無い） -/
  limit : Option Nat := none
  /-- 1行を出力する -/
  put : String → IO Unit

/-- 標準出力に1行を出す -/
def putStdout (line : String) : IO Unit := do
  let out ← IO.getStdout
  out.putStr (line ++ "\n")
  out.flush

namespace Progress

def new (jobs : Nat) (quietMs : Nat := 30000) (put : String → IO Unit := putStdout) (limit : Option Nat := none) : IO Progress := do
  let now ← IO.monoMsNow
  pure { state := ← Std.Mutex.new { lastOutput := now }, start := now, jobs, quietMs, limit, put }

/-- 記録を更新し、返した行を時刻を付けて出力する（`f` には今の時刻も渡す） -/
def update (p : Progress) (f : Nat → ProgressState → List String × ProgressState) : IO Unit :=
  p.state.atomically do
    let now ← IO.monoMsNow
    let (lines, s) := f now (← get)
    set (if lines.isEmpty then s else { s with lastOutput := now })
    for line in lines do
      let _ ← (p.put s!"{stamp (now - p.start)} {oneLine line}").toBaseIO

/-- 1行を出力する -/
def say (p : Progress) (line : String) : IO Unit := p.update fun _ s => ([line], s)

/-- 検証の全体の時間の上限を過ぎていれば、残りを動かさない理由を返す（初めて過ぎたときに、1回だけ出力する） -/
def skipReason (p : Progress) : IO (Option String) := do
  let some limit := p.limit | return none
  p.update fun now s =>
    if s.over || s.settled || now - p.start < limit * 60000 then ([], s)
    else ([s!"時間の上限（{limit}分）を過ぎたので、新しい仕事を始めず、動いているものが終わるのを待つ"], { s with over := true })
  pure (if (← p.state.atomically get).over then some s!"時間の上限（{limit}分）を過ぎたので動かしていない" else none)

/-- 上限を過ぎたかどうかを決める（この後に過ぎても、過ぎたことにはしない） -/
def settle (p : Progress) : IO Bool := do
  let _ ← p.skipReason
  p.state.atomically do modifyGet fun s => (s.over, { s with settled := true })

/-- 段階の一覧を出力する -/
def plan (p : Progress) (names : List String) : IO Unit := p.update fun _ s =>
  ([planLine names], { s with stages := names.length })

/-- 段階を動かす（`items` は、項目ごとに終わりを数える段階での、項目と単位の数） -/
def stage (p : Progress) (name unit info : String) (total : Nat) (act : IO α) (items : List (String × Nat) := []) : IO α := do
  let began ← IO.monoMsNow
  let head := fun (s : ProgressState) => s!"段階 {s.index}/{s.stages} {name}"
  p.update fun _ s =>
    let s := { s with
      index := s.index + 1
      stage := some { name, unit, total, items := (items.map fun (id, rest) => { id, rest }).toArray } }
    ([s!"{head s}: {info}"], s)
  let r ← act
  p.update fun now s => ([s!"{head s} が終わった（{duration (now - began)}）"], { s with stage := none })
  pure r

/-- 見つけた問題を足し、出力する行を返す -/
def addProblem (s : ProgressState) (f : Found) : List String × ProgressState :=
  let n := (s.problems.filter (·.1 == f.kind)).length
  let first := !s.problems.contains (f.kind, f.subject)
  (problemLines f.kind n first f.place f.reason, { s with problems := (f.kind, f.subject) :: s.problems })

/-- 見つけた問題を出力する -/
def problem (p : Progress) (kind : Problem) (subject name reason : String) : IO Unit :=
  p.update fun _ s => addProblem s { kind, subject, name, reason }

/-- 検出できない変異なら、出力する -/
def mutant (p : Progress) (m : MutantResult) : IO Unit := do
  if m.missed then p.problem .undetected s!"{m.mutant.item} {optLabel m.opt}" m.mutant.name m.detail

/-- 今の段階の `units` 個の単位が終わったことを、項目 `id` の結果と一緒に記録する -/
def finish (p : Progress) (id : String) (rows : List (Row × Status)) (units : Nat := 1) : IO Unit :=
  p.update fun _ s =>
    let (lines, s) := (rows.filterMap fun (r, st) => problemOf r st).foldl (init := (#[], s)) fun (lines, s) f =>
      let (more, s) := addProblem s f
      (lines ++ more.toArray, s)
    match s.stage with
    | none => (lines.toList, s)
    | some stage =>
      let (stage, line) := stage.finish id (rows.map (·.2)) units
      (lines.toList ++ line.toList, { s with stage := some stage })

/-- 動いているものを、`quietMs` の間なにも出力していなければ出力する（止めるように言われていたら `true`） -/
def beat (p : Progress) : IO Bool := do
  let _ ← p.skipReason
  p.update fun now s =>
    if !s.stop && now - s.lastOutput ≥ p.quietMs then ([runningLine s.stage s.active p.jobs now], s) else ([], s)
  pure (← p.state.atomically get).stop

/-- 動いているものを出力するスレッドと一緒に、`act` を動かす -/
def watching (p : Progress) (act : IO α) : IO α := do
  let watcher ← IO.asTask (prio := .dedicated) do
    while !(← p.beat) do IO.sleep 100
  try act
  finally
    p.update fun _ s => ([], { s with stop := true })
    let _ ← IO.wait watcher

end Progress

/-- 動いているものの1つ（`rest` は、コマンドを動かしていない間にしていること） -/
structure Track where
  progress : Progress
  key : Nat
  subject : String
  rest : String

/-- 検証の全体の時間の上限を過ぎていれば、残りを動かさない理由を返す -/
def skipReason (track : Option Track) : IO (Option String) :=
  match track with
  | some t => t.progress.skipReason
  | none => pure none

/-- 今していることを変える -/
def Track.set (t : Track) (step : String) : IO Unit := t.progress.update fun now s =>
  ([], { s with active := s.active.map fun a => if a.key == t.key then { a with step, since := now } else a })

/--
動いているものとして記録しながら `act` を動かす（例外で終わっても、記録を消す）。

例外で終わったら、その場で、していたことと例外の内容を出力する（`parMap` は、同時に動いているものが全て終わるまで、例外を返さないため）。
例外で検証が止まると報告は作られないので、この行は、問題の行の数の上限に含めずに必ず出す。
-/
def Progress.track (p : Progress) (subject rest : String) (act : Track → IO α) : IO α := do
  let key ← p.state.atomically do modifyGet fun s => (s.nextKey, { s with nextKey := s.nextKey + 1 })
  p.update fun now s => ([], { s with active := { key, subject, step := rest, since := now } :: s.active })
  try act { progress := p, key, subject, rest }
  catch e =>
    p.update fun _ s =>
      let step := ((s.active.find? (·.key == key)).map (·.step)).getD rest
      ([problemText .error s!"{subject} {step}" s!"例外が起きた: {e}"], s)
    throw e
  finally p.update fun _ s => ([], { s with active := s.active.filter (·.key != key) })

/--
コマンドを動かす（`track` があれば、動いている間は `step` をしていると記録し、普通に終わらなければ、起きたときにその行を出力する）。

例外で終わったら、していることの記録を `step` のまま残す（`Progress.track` が、どこで例外が起きたかを出力できるようにするため）。
-/
def runTracked (track : Option Track) (step cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutMs : Nat := 60000) (env : Array (String × Option String) := #[])
    (beforeKill : UInt32 → IO Unit := fun _ => pure ()) : IO ProcOut :=
  match track with
  | none => run cmd args cwd timeoutMs env (beforeKill := beforeKill)
  | some t => do
    t.set step
    let r ← run cmd args cwd timeoutMs env (beforeKill := beforeKill) (notice := fun label detail => do
      t.progress.say s!"{label}: {t.subject} {step}（{detail}）"
      t.set s!"{step}を止めた後の待ち")
    t.set t.rest
    pure r

end CmVerify.Backend
