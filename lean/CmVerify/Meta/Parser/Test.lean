import CmVerify.Meta
import Lean

/-!
# 文面の読み分けと、Leanの構文解析の突き合わせ

字句解析との突き合わせ（`Lexer/Test.lean`）では、構文解析が、場所によって字句の表と違う読み方をする所が見えない（作戦の中の `dbg_trace` の直後の文字列、`.` の直後の名前）。
ここでは、命令の文面を、Leanの構文解析で読み、ビルドのときに、次の2つを確かめる。

- Leanが読んだ文字列の、始まりの位置と種類（普通の文字列か、埋め込みのある文字列か）が、読み分け（`scan`）と同じである
- Leanがコードとして読んだ単語を、読み分けが、文字列や注釈の中身として隠していない

読み方が食い違う文面は、読み分けが「決められない」とするか、読み方がずれる構文として禁止した単語（`unreadable`）の違反になっていなければならない。
文面は、文字列の埋め込みを読む単語の置き場所の表（`places`、`rawPlaces`）と、決まった種から作ったかけらの並び（`pieces`）で作る。
Leanが命令として読めない文面は、比べない（ビルドが失敗するので、検査をすり抜けない）。

Leanの版を上げてここが失敗したら、構文の変更を、`Meta.lean` の `scan` か、禁止する単語に反映する。
-/

namespace CmVerify.Meta.Parser.Test

open Lean Lean.Parser

/-- Leanの構文木から、文字列の始まりの位置（バイト）と、埋め込みを読んだかどうかを集める -/
partial def leanStrings : Syntax → List (Nat × Bool)
  | stx@(.node _ kind args) =>
    let here := match stx.getPos? with
      | some p => if kind == strLitKind then [(p.byteIdx, false)] else if kind == interpolatedStrKind then [(p.byteIdx, true)] else []
      | none => []
    if kind == strLitKind then here else here ++ args.toList.flatMap leanStrings
  | _ => []

/-- Leanの構文木から、コードとして読んだ単語（文字列、文字のリテラル、文書の注釈の中身を除く）の位置と文面を集める -/
partial def leanAtoms : Syntax → List (Nat × String)
  | .node _ kind args =>
    if kind == strLitKind || kind == interpolatedStrLitKind || kind == charLitKind || kind == `Lean.Parser.Command.docComment
        || kind == `Lean.Parser.Command.moduleDoc then []
    else args.toList.flatMap leanAtoms
  | .atom (.original _ p _ _) text => [(p.byteIdx, text)]
  | .ident (.original _ p _ _) raw _ _ => [(p.byteIdx, raw.toString)]
  | _ => []

/-- 読み分けが読んだ、文字列の始まりの位置（バイト）と、埋め込みを読むかどうか、それに、コードとして残した文面と、決められない書き方 -/
def scanStrings (text : String) : List (Nat × Bool) × String × List String := Id.run do
  let mut st : Scan := {}
  let mut cs := text.toList
  let mut pos := 0
  let mut found : List (Nat × Bool) := []
  for _ in [0:cs.length + 1] do
    match cs with
    | [] => break
    | c :: rest =>
      let wasCode := st.mode matches .code
      let (st', rest') := step st c rest
      if wasCode then
        match c, st'.mode with
        | '"', .str interp => found := (pos, interp) :: found
        | 'r', .raw _ => found := (pos, false) :: found
        | _, _ => pure ()
      let consumed := (c :: rest).take ((c :: rest).length - rest'.length)
      pos := pos + consumed.foldl (fun n ch => n + ch.utf8Size) 0
      st := st'
      cs := rest'
  return (found.reverse, String.ofList st.out.reverse, st.odd.reverse)

/-- 文面の `pos` バイト目が、何文字目か -/
def charIndex (text : String) (pos : Nat) : Nat := Id.run do
  let mut bytes := 0
  let mut index := 0
  for c in text.toList do
    if bytes ≥ pos then break
    bytes := bytes + c.utf8Size
    index := index + 1
  return index

/-- 読み方がLeanとずれる構文として禁止した単語（`forbiddenEverywhere`）と、文字の並びの名前（`forbiddenParts`） -/
def unreadable : List String :=
  ["html%", "throwErrorAt", "throwNamedError", "throwNamedErrorAt", "logNamedError", "logNamedErrorAt", "logNamedWarning",
   "logNamedWarningAt", "reportIssue!", "reportDbgIssue!", "reportEMatchIssue!", "dbg_trace", "trace[…]", "trace_goal[…]"]

#guard unreadable.all fun name => forbiddenEverywhere.contains name || forbiddenParts.any (·.2 == name)

/-- 読み方がずれる構文として禁止した単語の、違反の文面の終わり -/
def readingRules : List String := unreadable.map (s!"`{·}` を書いてはいけない")

/-- 1つの命令の文面を、Leanと読み分けで読んで比べた結果 -/
inductive Outcome where
  /-- Leanが、命令として読めない -/
  | unread
  /-- 読み方が合う -/
  | same
  /-- 読み方が食い違い、違反になる -/
  | caught
  /-- 読み方が食い違うのに、違反にならない -/
  | missed (what : String)

/-- 1つの命令の文面を、Leanの構文解析と読み分けで読んで比べる -/
def compare (env : Environment) (text : String) : Outcome :=
  match runParserCategory env `command text with
  | .error _ => .unread
  | .ok stx =>
    let lean := leanStrings stx
    let (mine, code, odd) := scanStrings text
    let strings := ((lean.map (·.1) ++ mine.map (·.1)).eraseDups.filter fun p => lean.lookup p != mine.lookup p).map (s!"{·} バイト目の文字列")
    let shown := text.toList
    let kept := code.toList
    let hidden := (leanAtoms stx).filterMap fun (p, word) =>
      let i := charIndex text p
      if (shown.drop i).take word.length == (kept.drop i).take word.length then none else some s!"{p} バイト目の `{word}`"
    if strings.isEmpty && hidden.isEmpty then .same
    -- 検査の命令を定義するファイルとして読む（書ける単語が、いちばん多い）
    else if !odd.isEmpty || (violations "CmVerify/Witness.lean" text).any (fun v => readingRules.any fun rule => v.endsWith rule) then .caught
    else .missed s!"{text.quote}: {strings ++ hidden.take 4}"

/-- 文字列の埋め込みを読む単語を置く、置き場所の表（`m` が単語） -/
def places : List (String → String) :=
  let S := "\"{ 1 }\""
  [
   fun m => s!"example := {m} {S}",
   fun m => s!"example := {m} {S}; 2",
   fun m => s!"example := {m} {S}\n  2",
   fun m => s!"example := (x).{m} {S}",
   fun m => s!"example := x |>.{m} {S}",
   fun m => s!"example : T := .{m} {S}",
   fun m => s!"example := x.{m} {S}",
   fun m => s!"example := x.1.{m} {S}",
   fun m => s!"example := x.y.{m} {S}",
   fun m => s!"example := (x).y.{m} {S}",
   fun m => s!"example := (x).{m}.y {S}",
   fun m => s!"example := «x».{m} {S}",
   fun m => s!"example := x.«y».{m} {S}",
   fun m => s!"example := 1.{m} {S}",
   fun m => s!"example := \"a\".{m} {S}",
   fun m => s!"example := 'a'.{m} {S}",
   fun m => s!"example := x[0].{m} {S}",
   fun m => s!"example := x[0]!.{m} {S}",
   fun m => s!"example := (·.{m} {S})",
   fun m => s!"example := (· |>.{m} {S})",
   fun m => s!"example := x |> .{m} {S}",
   fun m => s!"example := f x |>.{m} {S} |>.g",
   fun m => s!"example := ⟨1, 2⟩.{m} {S}",
   fun m => s!"example := f (.{m} {S})",
   fun m => s!"example := [.{m} {S}]",
   fun m => s!"example := @(x).{m} _ {S}",
   fun m => s!"example := (x).{m}\n  {S}",
   fun m => s!"example := (x).{m} /- c -/ {S}",
   fun m => s!"example := (x).{m} -- c\n  {S}",
   fun m => s!"example := (x).{m}{S}",
   fun m => s!"example := f ({m} {S})",
   fun m => s!"example := f <| {m} {S}",
   fun m => s!"example := ({m} {S} : T)",
   fun m => s!"example := show T from {m} {S}",
   fun m => s!"example := show {m} {S} from x",
   fun m => s!"example : {m} {S} := x",
   fun m => s!"example := fun x => {m} {S}",
   fun m => s!"example := match x with | {m} {S} => 1",
   fun m => s!"example := match x with | .{m} {S} => 1",
   fun m => s!"example := match x with\n  | .{m} {S} => 1\n  | _ => 2",
   fun m => s!"example := match {m} {S} with | _ => 1",
   fun m => s!"example := \{ x := {m} {S} }",
   fun m => s!"example := \{ x with y := {m} {S} }",
   fun m => s!"example := \{ {m} := {S} }",
   fun m => s!"example := [{m} {S}]",
   fun m => s!"example := #[{m} {S}]",
   fun m => s!"example := ({m} {S}, 1)",
   fun m => s!"example := ⟨{m} {S}⟩",
   fun m => s!"example := if {m} {S} then 1 else 2",
   fun m => s!"example := let y := {m} {S}; y",
   fun m => s!"example := have : T := {m} {S}; y",
   fun m => s!"example := x[{m} {S}]",
   fun m => s!"example := x ++ {m} {S}",
   fun m => s!"example := f (y := {m} {S})",
   fun m => s!"example := f ({m} := {S})",
   fun m => s!"example := calc a = b := {m} {S}",
   fun m => s!"example := calc {m} {S} = b := rfl",
   fun m => s!"example := x\nwhere y := {m} {S}",
   fun m => s!"def f := 1\ntermination_by {m} {S}",
   fun m => s!"def f := 1\ndecreasing_by {m} {S}",
   fun m => s!"example (x : T := {m} {S}) := x",
   fun m => s!"example (x : T := by {m} {S}) := x",
   fun m => s!"example [{m} {S}] := 1",
   fun m => s!"example \{x : {m} {S}} := 1",
   fun m => s!"example := by exact {m} {S}",
   fun m => s!"example := by {m} {S}",
   fun m => s!"example := by\n  {m} {S}\n  trivial",
   fun m => s!"example := by conv => {m} {S}",
   fun m => s!"example := by conv => rw [{m} {S}]",
   fun m => s!"example := by conv =>\n  {m} {S}\n  rfl",
   fun m => s!"example := by first | {m} {S} | skip",
   fun m => s!"example := by ({m} {S})",
   fun m => s!"example := by · {m} {S}",
   fun m => s!"example := by case a => {m} {S}",
   fun m => s!"example := by all_goals {m} {S}",
   fun m => s!"example := by skip <;> {m} {S}",
   fun m => s!"example := by simp [{m} {S}]",
   fun m => s!"example := by rw [{m} {S}] at h",
   fun m => s!"example := by grind [{m} {S}]",
   fun m => s!"example := by grind => {m} {S}",
   fun m => s!"example := by grind =>\n  {m} {S}\n  done",
   fun m => s!"example := by apply {m} {S}",
   fun m => s!"example := by refine ⟨{m} {S}, ?_⟩",
   fun m => s!"example := by have := {m} {S}",
   fun m => s!"example := by trace {m} {S}",
   fun m => s!"example := by fail {m} {S}",
   fun m => s!"example := by fail_if_success {m} {S}",
   fun m => s!"example := by sleep {m} {S}",
   fun m => s!"example := by exact (x).{m} {S}",
   fun m => s!"example := by rcases h with ⟨{m} {S}⟩",
   fun m => s!"example := by intro ({m} {S})",
   fun m => s!"example := by next => {m} {S}",
   fun m => s!"example := by induction x with | {m} {S} => skip",
   fun m => s!"example := by cases x with | {m} {S} => skip",
   fun m => s!"example := by rename_i {m} {S}",
   fun m => s!"example := by set_option x {S} in {m} {S}",
   fun m => s!"example := by set_option {m} {S} in skip",
   fun m => s!"example := by open {m} {S} in skip",
   fun m => s!"example := by show {m} {S}",
   fun m => s!"example := by calc a = b := {m} {S}",
   fun m => s!"example := by\n  skip\n  {m} {S}",
   fun m => s!"example := by skip; {m} {S}",
   fun m => s!"example := by\n  try {m} {S}\n  skip",
   fun m => s!"example := by repeat {m} {S}",
   fun m => s!"example := by any_goals {m} {S}",
   fun m => s!"example := by with_reducible {m} {S}",
   fun m => s!"example := by focus {m} {S}",
   fun m => s!"example := by on_goal 1 => {m} {S}",
   fun m => s!"example := by rw [x] <;> first | skip | {m} {S}",
   fun m => s!"example : IO Unit := do\n  {m} {S}\n  pure ()",
   fun m => s!"example : IO Unit := do {m} {S}",
   fun m => s!"example : IO Unit := do let x ← {m} {S}",
   fun m => s!"example : IO Unit := do\n  let x := {m} {S}\n  pure x",
   fun m => s!"example : IO Unit := do return {m} {S}",
   fun m => s!"example : IO Unit := do if c then {m} {S}",
   fun m => s!"example : IO Unit := do unless c do {m} {S}",
   fun m => s!"example : IO Unit := do for x in xs do {m} {S}",
   fun m => s!"example : IO Unit := do try {m} {S} catch _ => {m} {S}",
   fun m => s!"example : IO Unit := do\n  x ← {m} {S}\n  pure ()",
   fun m => s!"example : IO Unit := do ({m} {S})",
   fun m => s!"example : IO Unit := do\n  let some x := {m} {S} | {m} {S}\n  pure ()",
   fun m => s!"example : IO Unit := do match x with | _ => {m} {S}",
   fun m => s!"example : IO Unit := do throw {m} {S}",
   fun m => s!"example : IO Unit := do\n  (x).{m} {S}\n  pure ()",
   fun m => s!"example : IO Unit := do\n  x |>.{m} {S}\n  pure ()",
   fun m => s!"@[{m} {S}] example := 1",
   fun m => s!"@[simp {m} {S}] example := 1",
   fun m => s!"@[deprecated {m} {S}] def f := 1",
   fun m => s!"attribute [{m} {S}] f",
   fun m => s!"set_option {m} {S}",
   fun m => s!"set_option x.{m} {S}",
   fun m => s!"#print {m} {S}",
   fun m => s!"open {m} {S}",
   fun m => s!"#check {m} {S}",
   fun m => s!"#eval {m} {S}",
   fun m => s!"#guard_msgs in {m} {S}",
   fun m => s!"variable (x : {m} {S})",
   fun m => s!"instance : T := {m} {S}",
   fun m => s!"deriving instance {m} {S} for T",
   fun m => s!"#reduce {m} {S}",
   fun m => s!"inductive T where\n  | {m} {S}",
   fun m => s!"inductive T where\n  | {m} (x : String := {S})",
   fun m => s!"structure T where\n  x : String := {m} {S}",
   fun m => s!"structure T where\n  {m} : String := {S}",
   fun m => s!"theorem t : {m} {S} := x",
   fun m => s!"def {m} := {S}",
   fun m => s!"def T.{m} := {S}",
   fun m => s!"def f ({m} : String := {S}) := 1",
   fun m => s!"example := fun {m} => {S}",
   fun m => s!"example := `{m} {S}",
   fun m => s!"example := ``{m} {S}",
   fun m => s!"example := @{m} {S}",
   fun m => s!"example := ?{m} {S}"]

/--
`.` の直後の `r` に、文字列を続けた文面。
Leanは、`r` を名前として読み、その後ろを、普通の文字列として読む（`do` の中では、間に空白が無くても、次の項として読める）。
-/
def rawPlaces : List String :=
  ["example : IO Unit := do\n  (x).r\"\\\"\"\n  pure ()", "example : IO Unit := do\n  .r\"a\"", "example : IO Unit := do\n  x |>.r\"a\"",
   "example : IO Unit := do\n  x[0].r\"a\"", "example : IO Unit := do\n  'a'.r\"a\"", "example := g (do (x).r\"a\")"]

/-- 命令の文面を作る、かけら -/
def pieces : Array String :=
  #["x", "(x)", ".", ".", "s!", "f!", "println!", "r", "\"a\"", "\"{ 1 }\"", "\"{\"", "\"}\"", "'a'", "'\"'", " ", " ", " ", "\n  ",
    "|>.", "[0]", "!", "?", "1", "x.y", "«a»", "·", "(", ")", "[", "]", ",", "+", "-", "-- c\n  ", "/- c -/", "`", "@",
    "r#\"a\"#", "r\"a\"", ";", "fun y =>", "⟨", "⟩", "<|", "|>", "$", "%", "#", "~", "..", "...", "h", "0x1", "1.5", "'", "\"",
    "\\", "{", "}", ":=", ":", "by", "exact", "do", "let y :=", "←", "if x then", "else", "match x with", "|", "show", "from",
    "at", "rw", "simp", "trace", "fail", "conv =>", "skip", "first", "case a =>", "<;>", "=>", "x.1", "T.s!", "y", "pure",
    "have", "this", "sorry", "m!", "throwError", "f", "g", "_", "?_", "rfl", "trivial", "return", "/-- d -/", "unless x do",
    "try", "catch _ =>", "for z in x do", "where", "with", "then", "fun", "∀ z,", "∃ z,", "→", "↦", "×", "∘", "==", "&&", "++",
    "|>.s!", ".s!", ".f!", ".r", "'\\n'", "\"\\\"\"", "s!\"{x}\"", "s!\"{", "}\"", "x[0]", "#[", "@[simp]", "termination_by",
    "decreasing_by", "deriving", "open T in", "set_option x true in", "attribute [simp] x in", "nomatch", "nofun", "‹_›", "⁻¹"]

/-- かけらの並びを置く枠（項、`do`、作戦、型、命令） -/
def frames : List (String → String) :=
  [fun t => s!"example := {t}", fun t => s!"example : IO Unit := do\n  {t}", fun t => s!"example : True := by\n  {t}",
   fun t => s!"example : {t} := x", fun t => t]

/-- 種から、次の種と、かけらを `most` 個まで並べた文面を作る -/
def draw (most seed : Nat) : Nat × String := Id.run do
  let next := fun (n : Nat) => (n * 6364136223846793005 + 1442695040888963407) % 18446744073709551616
  let mut state := next seed
  let mut text := ""
  for _ in [0:1 + (state / 65536) % most] do
    state := next state
    text := text ++ pieces[(state / 4294967296) % pieces.size]!
  return (state, text)

/-- 決まった種から作った、`count` 個のかけらの並びを、全ての枠に置いた文面 -/
def drawn (count seed : Nat) : List String := Id.run do
  let mut state := seed
  let mut texts : List String := []
  for _ in [0:count] do
    let (next, text) := draw 8 state
    state := next
    texts := frames.map (· text) ++ texts
  return texts

/-- 文面を比べて、Leanが読めた数、食い違って違反になった数、食い違うのに違反にならない文面を返す -/
def tally (env : Environment) (texts : List String) : Nat × Nat × List String := Id.run do
  let mut parsed := 0
  let mut caught := 0
  let mut missed : List String := []
  for text in texts do
    match compare env text with
    | .unread => pure ()
    | .same => parsed := parsed + 1
    | .caught => parsed := parsed + 1; caught := caught + 1
    | .missed what => parsed := parsed + 1; missed := what :: missed
  return (parsed, caught, missed.reverse)

#eval show CoreM Unit from do
  let env ← getEnv
  let mut opened := env
  for ns in env.getNamespaces.toList do
    opened := parserExtension.activateScoped opened ns
  let table := (places.flatMap fun place => interpMarkers.map place) ++ rawPlaces
  -- 名前空間を開かないときと、全て開いたときの、両方の構文で確かめる
  for (label, syntaxEnv, count, seed) in [("名前空間を開かない構文", env, 40000, 987654321), ("全ての名前空間を開いた構文", opened, 20000, 4242)] do
    let (parsed1, caught1, missed1) := tally syntaxEnv table
    let (parsed2, caught2, missed2) := tally syntaxEnv (drawn count seed)
    unless missed1.isEmpty && missed2.isEmpty do
      logError s!"文面の読み分けが、Leanの構文解析と合わないのに、違反にならない（{label}、{(missed1 ++ missed2).length} 個）: {(missed1 ++ missed2).take 5}"
    unless parsed1 * 2 ≥ table.length && caught1 ≥ 20 && parsed2 * 4 ≥ count && caught2 ≥ 5 do
      logError s!"突き合わせが空回りしている（{label}: 置き場所の表 {parsed1} 個と {caught1} 個、かけらの並び {parsed2} 個と {caught2} 個）"
    let stale := rawPlaces.filter fun text => !(compare syntaxEnv text matches .caught)
    unless stale.isEmpty do
      logError s!"`.` の直後の `r` の文面を、Leanが読めないか、読み方が食い違わなくなった（{label}）: {stale.map String.quote}"

end CmVerify.Meta.Parser.Test
