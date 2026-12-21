import CmVerify.Report.Known
import CmVerify.Str

/-!
# 検証の報告

検証項目ごとに、方法、組み合わせの数、証明できた数、実行で一致した数、既知の失敗、新しい失敗、未実施の数を表にする。
成功したものも根拠（定理の名前、照合した件数）と一緒に一覧に出し、検証の漏れや誤りに気づけるようにする。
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

/-- わざと壊した出力の検出の結果 -/
structure MutantResult where
  mutant : Mutant
  opt : Nat
  detected : Bool
  detail : String
  deriving Inhabited

/-- 報告のための集計 -/
structure Summary where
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
  | some k, .fail => .knownFail k.issue
  | some k, .pass => .unexpectedPass k.issue
  | _, .notRun => .notRun
  | none, .fail => .newFail
  | none, .pass => .ok

/-- 検証を失敗にする件数 -/
def Summary.problems (s : Summary) : Nat :=
  (s.rows.filter fun (_, st) => match st with
    | .newFail | .unexpectedPass _ => true
    | _ => false).length
  + (s.mutants.filter (!·.detected)).length + s.stale.length + s.closed.length + s.errors.length

/-- 表の1行 -/
def tableRow (cells : List String) : String := "| " ++ " | ".intercalate cells ++ " |"

/-- 表のセルに入れるために `|` と改行を逃がす -/
def cell (s : String) : String :=
  String.ofList (s.toList.flatMap fun c => if c == '|' then ['\\', '|'] else if c == '\n' then [' '] else [c])

/-- 報告の本文 -/
def Summary.markdown (s : Summary) (backend : String) (settings : String) : String := Id.run do
  let mut out : Array String := #[]
  out := out.push s!"# Leanによる検証の報告（{backend}）"
  out := out.push ""
  out := out.push settings
  out := out.push ""
  out := out.push "## 検証項目ごとの結果"
  out := out.push ""
  out := out.push (tableRow ["検証項目", "方法", "組み合わせ", "証明", "実行で一致", "既知の失敗", "新しい失敗", "未実施"])
  out := out.push (tableRow ["---", "---", "---:", "---:", "---:", "---:", "---:", "---:"])
  let items := s.rows.foldl (fun acc (r, _) => if acc.contains r.item then acc else acc ++ [r.item]) []
  for item in items do
    let mine := s.rows.filter (·.1.item == item)
    let methods := (if mine.any (·.1.method == .proof) then ["証明"] else []) ++ (if mine.any (·.1.method == .exec) then ["実行"] else [])
    let cnt := fun (p : Row × Status → Bool) => toString (mine.filter p).length
    out := out.push (tableRow [item, "、".intercalate methods, toString mine.length,
      cnt fun (r, st) => r.method == .proof && st == .ok,
      cnt fun (r, st) => r.method == .exec && st == .ok,
      cnt fun (_, st) => match st with | .knownFail _ => true | _ => false,
      cnt fun (_, st) => match st with | .newFail | .unexpectedPass _ => true | _ => false,
      cnt fun (_, st) => st == .notRun])
  out := out.push ""
  let addSection := fun (out : Array String) (title : String) (rows : List (Row × Status)) (extra : Row × Status → String) =>
    if rows.isEmpty then out
    else
      let out := out.push s!"## {title}（{rows.length}件）" |>.push ""
        |>.push (tableRow ["検証項目", "組み合わせ", "最適化", "方法", "内容"])
        |>.push (tableRow ["---", "---", "---", "---", "---"])
      let out := rows.foldl (init := out) fun out (r, st) =>
        out.push (tableRow [r.item, s!"`{r.case}`", s!"-O{r.opt}", r.method.label, cell (extra (r, st) ++ r.detail)])
      out.push ""
  out := addSection out "新しい失敗" (s.rows.filter (·.2 == .newFail)) fun _ => ""
  out := addSection out "予期しない成功" (s.rows.filter fun (_, st) => match st with | .unexpectedPass _ => true | _ => false)
    fun (_, st) => match st with
      | .unexpectedPass i => s!"#{i} に登録したが成功した。登録を消す。"
      | _ => ""
  out := addSection out "既知の失敗" (s.rows.filter fun (_, st) => match st with | .knownFail _ => true | _ => false)
    fun (_, st) => match st with
      | .knownFail i => s!"#{i}: "
      | _ => ""
  out := addSection out "未実施" (s.rows.filter (·.2 == .notRun)) fun _ => ""
  if !s.stale.isEmpty then
    out := out.push s!"## どの組み合わせにも当たらない既知の失敗（{s.stale.length}件）" |>.push ""
    for k in s.stale do
      out := out.push s!"- {k.item} `{k.case}` -O{k.opt}（#{k.issue}）"
    out := out.push ""
  if !s.closed.isEmpty then
    out := out.push s!"## 閉じたissueを指す既知の失敗（{s.closed.length}件）" |>.push ""
    for k in s.closed do
      out := out.push s!"- {k.item} `{k.case}`（#{k.issue}）"
    out := out.push ""
  if !s.errors.isEmpty then
    out := out.push s!"## 手順の失敗（{s.errors.length}件）" |>.push ""
    for e in s.errors do
      out := out.push s!"- {cell e}"
    out := out.push ""
  out := out.push s!"## わざと壊した出力の検出（{s.mutants.length}件）"
  out := out.push ""
  out := out.push (tableRow ["名前", "最適化", "壊した関数", "壊した内容", "結果"])
  out := out.push (tableRow ["---", "---", "---", "---", "---"])
  for m in s.mutants do
    out := out.push (tableRow [m.mutant.name, s!"-O{m.opt}", s!"`{m.mutant.case}`", cell m.mutant.why,
      cell ((if m.detected then "検出した: " else "検出できない: ") ++ m.detail)])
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

/-- 端末に出す要約 -/
def Summary.console (s : Summary) : String := Id.run do
  let mut out : Array String := #[]
  let items := s.rows.foldl (fun acc (r, _) => if acc.contains r.item then acc else acc ++ [r.item]) []
  out := out.push s!"{Str.padRight "検証項目" 12} 組み合わせ  証明  実行で一致  既知  新しい失敗  未実施"
  for item in items do
    let mine := s.rows.filter (·.1.item == item)
    let n := fun (p : Row × Status → Bool) => Str.padLeft (toString (mine.filter p).length) 4
    out := out.push s!"{Str.padRight item 12} {Str.padLeft (toString mine.length) 10}  {n fun (r, st) => r.method == .proof && st == .ok}  {Str.padLeft (toString (mine.filter fun (r, st) => r.method == .exec && st == .ok).length) 10}  {n fun (_, st) => match st with | .knownFail _ => true | _ => false}  {Str.padLeft (toString (mine.filter fun (_, st) => match st with | .newFail | .unexpectedPass _ => true | _ => false).length) 10}  {Str.padLeft (toString (mine.filter (·.2 == .notRun)).length) 6}"
  let detected := (s.mutants.filter (·.detected)).length
  out := out.push s!"わざと壊した出力: {detected}/{s.mutants.length} 件を検出"
  for (r, st) in s.rows do
    match st with
    | .newFail => out := out.push s!"新しい失敗: {r.item} {r.case} -O{r.opt} {r.method.label}: {r.detail}"
    | .unexpectedPass i => out := out.push s!"予期しない成功: {r.item} {r.case} -O{r.opt}（#{i} の登録を消す）"
    | _ => pure ()
  for m in s.mutants do
    if !m.detected then out := out.push s!"検出できない変異: {m.mutant.name} -O{m.opt}: {m.detail}"
  for k in s.stale do
    out := out.push s!"どの組み合わせにも当たらない既知の失敗: {k.item} {k.case}（#{k.issue}）"
  for k in s.closed do
    out := out.push s!"閉じたissueを指す既知の失敗: {k.item} {k.case}（#{k.issue}）"
  for e in s.errors do
    out := out.push s!"手順の失敗: {e}"
  "\n".intercalate out.toList

end CmVerify.Report
