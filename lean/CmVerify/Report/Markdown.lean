import CmVerify.Report.Known
import CmVerify.Report.Catalog
import CmVerify.Str

/-!
# 検証の報告

検証項目ごとに、方法、組み合わせの数、証明できた数、実行で一致した数、検査で確かめた数、既知の失敗、新しい失敗、未実施の数を表にする。
成功したものも根拠（定理の名前、照合した件数）と一緒に一覧に出し、検証の漏れや誤りに気づけるようにする。
実装していない検証項目も表に出し、検証していないことが分かるようにする。
-/

namespace CmVerify.Report

/-- 行の判定 -/
inductive Status where
  | ok
  | knownFail (issue : Nat)
  | newFail
  /-- 既知の失敗に登録したのに成功した -/
  | unexpectedPass (issue : Nat)
  | notRun
  deriving Repr, BEq, Inhabited

/-- 件数の下限と比べる数に入れるかどうか（失敗した検査は、その失敗を報告するので、検査が足りないとは数えない） -/
def Status.counted (st : Status) : Bool := st != .notRun

/-- わざと壊した出力の検出の結果 -/
structure MutantResult where
  mutant : Mutant
  /-- 最適化レベル（道具を使う検査の入力を壊した場合は無い） -/
  opt : Option Nat
  detected : Bool
  detail : String
  /-- 試さなかったかどうか（理由を `detail` に入れる） -/
  notRun : Bool := false
  deriving Inhabited

/-- 試したのに、検出できなかったかどうか -/
def MutantResult.missed (m : MutantResult) : Bool := !m.detected && !m.notRun

/-- 最適化レベルの表記 -/
def optLabel (o : Option Nat) : String :=
  match o with
  | some n => s!"-O{n}"
  | none => "-"

/-- 報告のための集計 -/
structure Summary where
  /-- バックエンドが対象にする全ての検証項目（文書の順） -/
  catalog : List Catalog.Entry
  /-- 実装した検証項目 -/
  implemented : List String
  /-- 今回検証した検証項目 -/
  selected : List String
  /-- 読み込んだ既知の失敗（他の機械だけで使う登録も含む） -/
  known : List Known
  rows : List (Row × Status)
  mutants : List MutantResult
  /-- 既知の失敗のうち、どの行にも当たらなかったもの -/
  stale : List Known
  /-- 閉じたissueを指す既知の失敗 -/
  closed : List Known
  /-- issueの状態を確かめたかどうか -/
  issuesChecked : Bool
  /-- 手順の全体の失敗（IRを出せないなど） -/
  errors : List String

/-- 行を既知の失敗と照らし合わせる -/
def classify (known : List Known) (r : Row) : Status :=
  match known.find? (·.matches r), r.outcome with
  | some k, .fail => if r.untried then .newFail else .knownFail k.issue
  | some k, .pass => .unexpectedPass k.issue
  | _, .notRun => .notRun
  | none, .fail => .newFail
  | none, .pass => .ok

/-- 検証を失敗にする件数 -/
def Summary.problems (s : Summary) : Nat :=
  (s.rows.filter fun (_, st) => match st with
    | .newFail | .unexpectedPass _ => true
    | _ => false).length
  + (s.mutants.filter (·.missed)).length + s.stale.length + s.closed.length + s.errors.length

/-- 表の1行 -/
def tableRow (cells : List String) : String := "| " ++ " | ".intercalate cells ++ " |"

/-- 表のセルに入れるために `|` と改行を逃がす -/
def cell (s : String) : String :=
  String.ofList (s.toList.flatMap fun c => if c == '|' then ['\\', '|'] else if c == '\n' then [' '] else [c])

/-- 概要の1つの節に、1件ずつ出す行の上限 -/
def digestLimit : Nat := 50

/-- 概要の1つのセルに出す文字数の上限 -/
def digestWidth : Nat := 400

/-- 長い文字列を、先頭の `n` 文字で切る -/
def clip (s : String) (n : Nat) : String :=
  if s.length ≤ n then s else String.ofList (s.toList.take n) ++ "…"

/-- 同じ鍵の数を数える（初めて現れた順に並べる） -/
def countBy (keys : List (List String)) : List (List String × Nat) :=
  keys.foldl (init := []) fun acc k =>
    match acc.findIdx? (·.1 == k) with
    | some i => acc.set i (k, acc[i]!.2 + 1)
    | none => acc ++ [(k, 1)]

/--
組み合わせを1件ずつ並べる節。

`limit` を渡すと、先頭の `limit` 件だけを出して内容を `digestWidth` 文字で切り、残りの件数を書く。
-/
def rowsSection (out : Array String) (title : String) (rows : List (Row × Status)) (extra : Row × Status → String)
    (limit : Option Nat := none) : Array String :=
  if rows.isEmpty then out
  else
    let shown := match limit with
      | some n => rows.take n
      | none => rows
    let text := fun (t : String) => match limit with
      | some _ => clip t digestWidth
      | none => t
    let out := out.push s!"## {title}（{rows.length}件）" |>.push ""
      |>.push (tableRow ["検証項目", "組み合わせ", "最適化", "方法", "内容"])
      |>.push (tableRow ["---", "---", "---", "---", "---"])
    let out := shown.foldl (init := out) fun out (r, st) =>
      out.push (tableRow [r.item, s!"`{r.case}`", s!"-O{r.opt}", r.method.label, cell (text (extra (r, st) ++ r.detail))])
    let out := out.push ""
    if shown.length < rows.length then
      out.push s!"残りの {rows.length - shown.length} 件は、報告（`report.md`）にある。" |>.push ""
    else out

/-- 1行ずつの箇条書きの節（`limit` を渡すと、先頭の `limit` 件だけを出して、残りの件数を書く） -/
def linesSection (out : Array String) (title : String) (lines : List String) (limit : Option Nat := none) : Array String :=
  if lines.isEmpty then out
  else
    let shown := match limit with
      | some n => lines.take n
      | none => lines
    let out := out.push s!"## {title}（{lines.length}件）" |>.push ""
    let out := shown.foldl (init := out) fun out l => out.push s!"- {l}"
    let out := out.push ""
    if shown.length < lines.length then
      out.push s!"残りの {lines.length - shown.length} 件は、報告（`report.md`）にある。" |>.push ""
    else out

/-- 予期しない成功の行に添える説明 -/
def unexpectedNote : Row × Status → String
  | (_, .unexpectedPass i) => s!"#{i} に登録したが成功した。登録を消す。"
  | _ => ""

/-- 報告の冒頭（題、設定、検証項目ごとの表、検出するはずの不具合） -/
def Summary.head (s : Summary) (title : String) (settings : String) (lead : List String := []) : Array String := Id.run do
  let mut out : Array String := #[]
  out := out.push s!"# {title}"
  out := out.push ""
  out := out.push settings
  out := out.push ""
  for l in lead do
    out := out.push l
  if !lead.isEmpty then
    out := out.push ""
  out := out.push "## 検証項目ごとの結果"
  out := out.push ""
  out := out.push (tableRow ["検証項目", "確かめること", "方法", "状態", "組み合わせ", "証明", "実行で一致", "検査で確認", "既知の失敗", "新しい失敗", "未実施"])
  out := out.push (tableRow ["---", "---", "---", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:"])
  for e in s.catalog do
    if s.selected.contains e.id then
      let mine := s.rows.filter (·.1.item == e.id)
      let cnt := fun (p : Row × Status → Bool) => toString (mine.filter p).length
      out := out.push (tableRow [e.id, cell e.title, e.methods, "検証した", toString mine.length,
        cnt fun (r, st) => r.method == .proof && st == .ok,
        cnt fun (r, st) => r.method == .exec && st == .ok,
        cnt fun (r, st) => r.method == .tool && st == .ok,
        cnt fun (_, st) => match st with | .knownFail _ => true | _ => false,
        cnt fun (_, st) => match st with | .newFail | .unexpectedPass _ => true | _ => false,
        cnt fun (_, st) => st == .notRun])
    else
      let state := if s.implemented.contains e.id then "今回は対象外" else "未実装"
      out := out.push (tableRow [e.id, cell e.title, e.methods, state, "-", "-", "-", "-", "-", "-", "-"])
  out := out.push ""
  let missing := s.catalog.filter fun e => !s.implemented.contains e.id
  out := out.push s!"- 検証項目は全部で {s.catalog.length} 件で、今回は {s.selected.length} 件を検証した"
  out := out.push s!"- 「未実装」の {missing.length} 件は、検証をまだ実装していないので実施していない"
  out := out.push "- 「組み合わせ」は、検査の名前、最適化レベル、方法の組の数である"
  out := out.push ""
  let expected := s.catalog.filter fun e => s.selected.contains e.id && !e.issues.isEmpty
  if !expected.isEmpty then
    out := out.push "## 検出するはずの不具合"
    out := out.push ""
    out := out.push (tableRow ["検証項目", "issue", "既知の失敗の登録"])
    out := out.push (tableRow ["---", "---", "---"])
    for e in expected do
      for i in e.issues do
        let n := (s.known.filter fun k => k.item == e.id && k.issue == i).length
        out := out.push (tableRow [e.id, s!"#{i}", if n == 0 then "無い（issueが閉じているか、この検証では検出していない）" else s!"{n} 件"])
    out := out.push ""
  out

/-- 予期しない成功の行 -/
def Summary.unexpected (s : Summary) : List (Row × Status) :=
  s.rows.filter fun (_, st) => match st with
    | .unexpectedPass _ => true
    | _ => false

/-- 既知の失敗の行 -/
def Summary.knownRows (s : Summary) : List (Row × Status) :=
  s.rows.filter fun (_, st) => match st with
    | .knownFail _ => true
    | _ => false

/-- どの組み合わせにも当たらない既知の失敗の行 -/
def Summary.staleLines (s : Summary) : List String :=
  s.stale.map fun k => s!"{k.item} `{k.case}` -O{k.opt}（#{k.issue}）"

/-- 閉じたissueを指す既知の失敗の行 -/
def Summary.closedLines (s : Summary) : List String :=
  s.closed.map fun k => s!"{k.item} `{k.case}`（#{k.issue}）"

/-- 報告の本文 -/
def Summary.markdown (s : Summary) (backend : String) (settings : String) : String := Id.run do
  let mut out := s.head s!"Leanによる検証の報告（{backend}）" settings
  out := rowsSection out "新しい失敗" (s.rows.filter (·.2 == .newFail)) fun _ => ""
  out := rowsSection out "予期しない成功" s.unexpected unexpectedNote
  out := rowsSection out "既知の失敗" s.knownRows
    fun (_, st) => match st with
      | .knownFail i => s!"#{i}: "
      | _ => ""
  out := rowsSection out "未実施" (s.rows.filter (·.2 == .notRun)) fun _ => ""
  out := linesSection out "どの組み合わせにも当たらない既知の失敗" s.staleLines
  out := linesSection out "閉じたissueを指す既知の失敗" s.closedLines
  out := linesSection out "手順の失敗" (s.errors.map cell)
  out := out.push s!"## わざと壊した出力の検出（{s.mutants.length}件）"
  out := out.push ""
  out := out.push (tableRow ["検証項目", "名前", "対象", "最適化", "壊した組み合わせ", "壊した内容", "結果"])
  out := out.push (tableRow ["---", "---", "---", "---", "---", "---", "---"])
  for m in s.mutants do
    out := out.push (tableRow [m.mutant.item, m.mutant.name, m.mutant.kind.label, optLabel m.opt, s!"`{m.mutant.case}`", cell m.mutant.why,
      cell ((if m.detected then "検出した: " else if m.notRun then "未実施: " else "検出できない: ") ++ m.detail)])
  out := out.push ""
  out := out.push s!"## 成功した組み合わせと根拠（{(s.rows.filter (·.2 == .ok)).length}件）"
  out := out.push ""
  out := out.push (tableRow ["検証項目", "組み合わせ", "最適化", "方法", "根拠"])
  out := out.push (tableRow ["---", "---", "---", "---", "---"])
  for (r, st) in s.rows do
    if st == .ok then
      out := out.push (tableRow [r.item, s!"`{r.case}`", s!"-O{r.opt}", r.method.label, cell r.detail])
  out := out.push ""
  if !s.issuesChecked then
    out := out.push "既知の失敗のissueが閉じていないかは確かめていない（`--check-issues` で確かめる）。"
  "\n".intercalate out.toList

/--
CIのジョブの概要に出す、件数にまとめた報告。

ジョブの概要は、1つのステップで1MiBまでしか出せない。
組み合わせを1件ずつ並べる報告は、検証項目が増えるとこの大きさを超えるので、次のようにして大きさを抑える。

- 失敗と未実施は、節ごとに先頭の `digestLimit` 件だけを1件ずつ出す
- 既知の失敗は、検証項目、issue、最適化レベル、方法ごとの件数にまとめる
- わざと壊した出力は、検証項目ごとの件数にまとめ、検出できなかったものだけを1件ずつ出す
- 成功した組み合わせは、件数だけを出す（検証項目ごとの件数は、冒頭の表にある）
-/
def Summary.digest (s : Summary) (backend : String) (settings : String) : String := Id.run do
  let mut out := s.head s!"Leanによる検証の概要（{backend}）" settings
    ["この概要は、件数をまとめたものである。", "組み合わせごとの一覧と根拠は、報告（`report.md`。CIではアーティファクトに入る）にある。"]
  out := rowsSection out "新しい失敗" (s.rows.filter (·.2 == .newFail)) (fun _ => "") (limit := some digestLimit)
  out := rowsSection out "予期しない成功" s.unexpected unexpectedNote (limit := some digestLimit)
  let known := s.knownRows
  if !known.isEmpty then
    out := out.push s!"## 既知の失敗（{known.length}件）" |>.push ""
    out := out.push (tableRow ["検証項目", "issue", "最適化", "方法", "件数"])
    out := out.push (tableRow ["---", "---", "---", "---", "---:"])
    let keys := known.map fun (r, st) =>
      [r.item, (match st with | .knownFail i => s!"#{i}" | _ => "-"), s!"-O{r.opt}", r.method.label]
    for (k, n) in countBy keys do
      out := out.push (tableRow (k ++ [toString n]))
    out := out.push ""
  out := rowsSection out "未実施" (s.rows.filter (·.2 == .notRun)) (fun _ => "") (limit := some digestLimit)
  out := linesSection out "どの組み合わせにも当たらない既知の失敗" s.staleLines (limit := some digestLimit)
  out := linesSection out "閉じたissueを指す既知の失敗" s.closedLines (limit := some digestLimit)
  out := linesSection out "手順の失敗" (s.errors.map fun e => cell (clip e digestWidth)) (limit := some digestLimit)
  out := out.push s!"## わざと壊した出力の検出（{s.mutants.length}件）"
  out := out.push ""
  out := out.push (tableRow ["検証項目", "壊した出力", "検出した数"])
  out := out.push (tableRow ["---", "---:", "---:"])
  for e in s.catalog do
    let mine := s.mutants.filter (·.mutant.item == e.id)
    if !mine.isEmpty then
      out := out.push (tableRow [e.id, toString mine.length, toString (mine.filter (·.detected)).length])
  out := out.push ""
  let skipped := (s.mutants.filter (·.notRun)).length
  if skipped > 0 then
    out := out.push s!"このうち {skipped} 件は未実施である（理由は、報告（`report.md`）にある）。" |>.push ""
  let missed := s.mutants.filter (·.missed)
  if !missed.isEmpty then
    out := out.push s!"### 検出できなかった出力（{missed.length}件）" |>.push ""
    out := out.push (tableRow ["検証項目", "名前", "対象", "最適化", "壊した組み合わせ", "壊した内容", "結果"])
    out := out.push (tableRow ["---", "---", "---", "---", "---", "---", "---"])
    for m in missed.take digestLimit do
      out := out.push (tableRow [m.mutant.item, m.mutant.name, m.mutant.kind.label, optLabel m.opt, s!"`{m.mutant.case}`",
        cell (clip m.mutant.why digestWidth), cell (clip m.detail digestWidth)])
    out := out.push ""
    if missed.length > digestLimit then
      out := out.push s!"残りの {missed.length - digestLimit} 件は、報告（`report.md`）にある。" |>.push ""
  out := out.push s!"## 成功した組み合わせ（{(s.rows.filter (·.2 == .ok)).length}件）"
  out := out.push ""
  out := out.push "検証項目ごとの件数は、冒頭の表にある。"
  out := out.push ""
  if !s.issuesChecked then
    out := out.push "既知の失敗のissueが閉じていないかは確かめていない（`--check-issues` で確かめる）。"
  "\n".intercalate out.toList

/-- 端末に出す要約 -/
def Summary.console (s : Summary) : String := Id.run do
  let mut out : Array String := #[]
  let widths := [10, 4, 10, 10, 4, 10, 6]
  let line := fun (id : String) (cols : List String) =>
    s!"{Str.padRight id 14} " ++ "  ".intercalate ((cols.zip widths).map fun (c, w) => Str.padLeft c w)
  out := out.push s!"{Str.padRight "検証項目" 14} 組み合わせ  証明  実行で一致  検査で確認  既知  新しい失敗  未実施"
  for e in s.catalog do
    if s.selected.contains e.id then
      let mine := s.rows.filter (·.1.item == e.id)
      let n := fun (p : Row × Status → Bool) => toString (mine.filter p).length
      out := out.push (line e.id [toString mine.length,
        n fun (r, st) => r.method == .proof && st == .ok,
        n fun (r, st) => r.method == .exec && st == .ok,
        n fun (r, st) => r.method == .tool && st == .ok,
        n fun (_, st) => match st with | .knownFail _ => true | _ => false,
        n fun (_, st) => match st with | .newFail | .unexpectedPass _ => true | _ => false,
        n fun (_, st) => st == .notRun])
  out := out.push s!"検証項目: 全部で {s.catalog.length} 件、今回検証した {s.selected.length} 件、未実装 {(s.catalog.filter fun e => !s.implemented.contains e.id).length} 件"
  let detected := (s.mutants.filter (·.detected)).length
  let skipped := (s.mutants.filter (·.notRun)).length
  out := out.push s!"わざと壊した出力: {detected}/{s.mutants.length} 件を検出{if skipped == 0 then "" else s!"（未実施 {skipped} 件）"}"
  for (r, st) in s.rows do
    match st with
    | .newFail => out := out.push s!"新しい失敗: {r.item} {r.case} -O{r.opt} {r.method.label}: {r.detail}"
    | .unexpectedPass i => out := out.push s!"予期しない成功: {r.item} {r.case} -O{r.opt}（#{i} の登録を消す）"
    | _ => pure ()
  for m in s.mutants do
    if m.missed then out := out.push s!"検出できない変異: {m.mutant.item} {m.mutant.name} {optLabel m.opt}: {m.detail}"
  for k in s.stale do
    out := out.push s!"どの組み合わせにも当たらない既知の失敗: {k.item} {k.case}（#{k.issue}）"
  for k in s.closed do
    out := out.push s!"閉じたissueを指す既知の失敗: {k.item} {k.case}（#{k.issue}）"
  for e in s.errors do
    out := out.push s!"手順の失敗: {e}"
  "\n".intercalate out.toList

end CmVerify.Report
