import CmVerify.Meta
import Lean

/-!
# 文面の読み分けと、Leanの字句解析の突き合わせ

決まった種から作った文面を、Leanの字句解析で単語に分け、ビルドのときに、次の3つを確かめる。

- 文字列と文字のリテラルの中身と注釈を除いた文面が、読み分け（`scan`）の結果と同じである
- Leanが予約語や記号として読んだ単語を、`hasWord` が見つける
- Leanが文字列の埋め込みを読む文字列を、読み分けが隠さず、読まない文字列を、読み分けが隠す

文面には、`\r\n` と、単独の `\r` も入れる（Leanは、読む前に `\r\n` を `\n` に直す）。

読み分けが「決められない」とした文面は、違反になるので、比べない。
Leanの版を上げてここが失敗したら、字句の規則の変更を、`Meta.lean` の `scan` と `hasWord` に反映する。
-/

namespace CmVerify.Meta.Lexer.Test

open Lean Parser

/-- Leanの字句解析で読んだ結果 -/
structure Lexed where
  /-- 文字列と文字のリテラルの中身と注釈を除いた文面（空白は除く） -/
  kept : String
  /-- 予約語や記号として読んだ単語 -/
  atoms : List String
  /-- 終わりの `tail` バイトが、ふつうの文字列として読まれたときの、その直前の単語が、文字列の埋め込みを読む単語かどうか -/
  interp : Option Bool

/-- 文面を、Leanの字句解析で終わりまで読む（字句として読めない文面と、文書の注釈を含む文面は `none`） -/
def lex (env : Environment) (table : TokenTable) (src : String) (tail : Nat) : Option Lexed := Id.run do
  -- Leanは、読む前に `\r\n` を `\n` に直すので、位置は、直した後の文面で数える
  let ictx := mkInputContext src "<突き合わせ>"
  let src := ictx.inputString
  let pmctx := { env, options := {} }
  let mut s := (whitespace : ParserFn).run ictx pmctx table (mkParserState src)
  let mut out : Lexed := { kept := "", atoms := [], interp := none }
  let mut last : Option String := none
  for _ in [0:src.length + 5] do
    if s.errorMsg.isSome then return none
    if ictx.atEnd s.pos then break
    let before := s.pos
    s := (tokenFn []).run ictx pmctx table s
    if s.errorMsg.isSome || s.pos == before then return none
    let stx := s.stxStack.back
    let text := (Substring.Raw.mk src before ((stx.getTailPos?).getD s.pos)).toString
    match stx with
    | .atom _ v =>
      if v.startsWith "/-" then return none
      out := { out with kept := out.kept ++ v, atoms := v :: out.atoms, interp := none }
      last := some v
    | .node _ kind _ =>
      let plain := kind == strLitKind && String.Pos.Raw.get src before == '"'
      let marked := if plain && before.byteIdx + tail == src.utf8ByteSize then some ((last.map interpMarkers.contains).getD false) else none
      out := { out with kept := out.kept ++ (if kind == strLitKind then "\"\"" else if kind == charLitKind then "" else text), interp := marked }
      last := none
    | _ =>
      out := { out with kept := out.kept ++ text, interp := none }
      last := none
  return some { out with kept := String.ofList (out.kept.toList.filter (!·.isWhitespace)) }

/-- 文面のかけら（単語の境目が変わる並びを作る） -/
def pieces : Array String :=
  #["\"", "\"", "'", "'", "r", "#", "\\", "-", "/", "«", "»", " ", " ", "\n", "x", "1", ".", "..", "<", "]", "[", "α", "⟩", "(", ")", "sorry",
    "--", "/-", "-/", "r\"", "r#\"", "\"#", "'\"'", "\\\"", "x'", "''", "0x1", "1e5", "1.5", "e", "!", "?", "⊕", "×", "Σ", "then", "_", "2",
    "#check", "#eval", "s!", "f!", "`", "`(", "~", "m", "+1]", "₁", "@", "$", "%", ":=", "=", ",", "<-", "//", "\\/", "+", "*", "|", "|>.", "λ", "end", "h", "\r\n", "\r", "'\r\n'"]

/-- 文字列の埋め込みを読む単語の前後を作る、文面のかけら -/
def markerPieces : Array String :=
  #["s!", "s!", "f!", "m!", "throwError", "dbg_trace", "println!", " ", " ", "\n", "x", ".", "1", "!", "?", "#check", "#", "`", "~", "m",
    "«a»", "'", "'a'", "\"a\"", "-- c\n", "/- c -/", "(", ")", "@", "]", "+1]", "α", "_", "e", "0x", "..", "%", "$", "r", "×", "Σ", "⊕", "⟩", ",", ":=", "=", "+", "-", "<", "\r\n", "\r", "'\r\n'"]

/-- 種から、次の種と、かけらを `most` 個まで並べた文面を作る -/
def draw (from_ : Array String) (most seed : Nat) : Nat × String := Id.run do
  let next := fun (n : Nat) => (n * 6364136223846793005 + 1442695040888963407) % 18446744073709551616
  let mut state := next seed
  let mut src := ""
  for _ in [0:1 + (state / 65536) % most] do
    state := next state
    src := src ++ from_[(state / 4294967296) % from_.size]!
  return (state, src)

/-- 突き合わせの結果（合わない文面と、空回りしていないことを見るための数） -/
structure Tally where
  bad : List String := []
  lexable : Nat := 0
  words : Nat := 0
  interps : Nat := 0

/-- `count` 個の文面を2通りに作って、突き合わせる -/
def compare (env : Environment) (count seed : Nat) : Tally := Id.run do
  let table := getTokenTable env
  let probes := ["sorry", "then", "end", "#check", "#eval", "s!", "f!"]
  let mut tally : Tally := {}
  let mut state := seed
  for _ in [0:count] do
    -- 見える文面と、単語
    let (state1, src) := draw pieces 11 state
    state := state1
    if let some lexed := lex env table src 0 then
      let (code, odd) := scan src
      if odd.isEmpty then
        tally := { tally with lexable := tally.lexable + 1 }
        let got := String.ofList (code.toList.filter (!·.isWhitespace))
        unless got == lexed.kept do
          tally := { tally with bad := s!"{src.quote} の見える文面が、Leanでは {lexed.kept.quote}、読み分けでは {got.quote}" :: tally.bad }
        for w in probes do
          if lexed.atoms.contains w then
            tally := { tally with words := tally.words + 1 }
            unless hasWord code w do
              tally := { tally with bad := s!"{src.quote} の `{w}` を、`hasWord` が見つけない" :: tally.bad }
    -- 文字列の埋め込み
    let (state2, front) := draw markerPieces 6 state
    state := state2
    let tail := "\"{ sorry }\""
    if let some lexed := lex env table (front ++ tail) tail.utf8ByteSize then
      let (code, odd) := scan (front ++ tail)
      if let some reads := lexed.interp then
        if odd.isEmpty then
          if reads then tally := { tally with interps := tally.interps + 1 }
          unless Str.hasSub code "sorry" == reads do
            tally := { tally with bad := s!"{(front ++ tail).quote} の文字列の埋め込みを、Leanは{if reads then "読む" else "読まない"}" :: tally.bad }
  return tally

#eval show CoreM Unit from do
  let env ← getEnv
  let mut opened := env
  for ns in env.getNamespaces.toList do
    opened := parserExtension.activateScoped opened ns
  -- 名前空間を開かないときと、全て開いたときの、両方の字句の表で確かめる
  for (label, table, seed) in [("名前空間を開かない表", env, 20261229), ("全ての名前空間を開いた表", opened, 777)] do
    let count := 100000
    let tally := compare table count seed
    unless tally.bad.isEmpty do
      logError s!"文面の読み分けが、Leanの字句解析と合わない（{label}、{tally.bad.length} 個）: {tally.bad.take 5}"
    unless tally.lexable * 4 ≥ count && tally.words * 20 ≥ count && tally.interps * 40 ≥ count do
      logError s!"突き合わせが空回りしている（{label}: 読めた文面 {tally.lexable} 個、単語 {tally.words} 個、文字列の埋め込み {tally.interps} 個）"

end CmVerify.Meta.Lexer.Test
