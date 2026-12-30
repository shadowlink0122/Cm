import CmVerify.Str

/-!
# 実装の診断

`@reject` に書いた診断を、実装（`cm`）の出力の中から探す。
診断は、メッセージの識別子か、エラーコードで書く。

- メッセージの識別子は、実装のメッセージの一覧（`src/internal/base/messages/ids.hpp` の `MsgId`）の名前である
  - 本文は、同じ順に並んだ表（`messages.cpp` の `kMessages`）の、英語の列から取る（`cm` には `--lang=en` を渡す）
  - 本文の初めの行を、`{0}` などの埋め込みの所で分け、分けたものが、出力のエラーの行に、この順に現れれば、その診断が出たとする
- エラーコード（`SV004` など）は、出力の `error[SV004]` で始まる行で見分ける
- エラーの行は、`error:` か `error[` で始まる行である（警告の行、ヒントの行、字下げした続きの行に本文が現れても、拒否した理由にはならないので、数えない）

一覧と表は、読み方に合わない書き方があれば、読まずに失敗にする（別の本文と照合して、合ったことにしないため）。
-/

namespace CmVerify.Bnf.Diagnostic

/-- 識別子の一覧のあるファイル（`src/` から） -/
def idsPath : System.FilePath := "internal/base/messages/ids.hpp"

/-- 本文の表のあるファイル（`src/` から） -/
def textsPath : System.FilePath := "internal/base/messages/messages.cpp"

/-- 一覧の始まり（この後ろの `{` から `}` までに、識別子が並ぶ） -/
def idsMark : String := "enum class MsgId"

/-- 表の始まり（この後ろから、行の初めの `};` までに、本文が並ぶ） -/
def textsMark : String := "kMessages[kMessageCount][kLangCount] = {"

/-- 一覧の最後に置いてある、数を表す名前（メッセージではない） -/
def countName : String := "Count"

/-- C++のソースの字句（一覧と表を読むのに要るものだけ） -/
inductive Piece where
  /-- 文字列のリテラル（エスケープを戻した中身） -/
  | text (value : String)
  /-- 名前 -/
  | word (name : String)
  /-- 記号（`{`、`}`、`,`） -/
  | mark (c : Char)
  /-- `//` の注釈の中身 -/
  | note (value : String)
  deriving Repr, BEq, Inhabited

/-- 字句に分ける途中の、読んでいる場所 -/
inductive Mode where
  /-- 字句の外 -/
  | code
  /-- `/` を1つ読んだ -/
  | slash
  /-- `//` の注釈の中 -/
  | note
  /-- 文字列のリテラルの中 -/
  | text
  /-- 文字列のリテラルの中で、`\` を読んだ -/
  | escape
  /-- 名前の中 -/
  | word
  deriving Repr, BEq, Inhabited

/-- 字句に分ける途中の状態 -/
structure Scan where
  pieces : Array Piece := #[]
  mode : Mode := .code
  /-- 読んでいる途中の字句の文字（逆の順） -/
  pending : List Char := []
  /-- 読んでいる行 -/
  line : Nat := 1
  error : Option String := none
  deriving Inhabited

namespace Scan

/-- 読めない所を、行と一緒に覚える -/
def fail (s : Scan) (why : String) : Scan := { s with error := some s!"{s.line} 行: {why}" }

/-- 読んでいる途中の字句の文字列 -/
def word (s : Scan) : String := String.ofList s.pending.reverse

/-- 字句の外で、文字を1つ読む -/
def code (s : Scan) (c : Char) : Scan :=
  if c.isWhitespace then { s with mode := .code }
  else if c == '/' then { s with mode := .slash }
  else if c == '"' then { s with mode := .text, pending := [] }
  else if c == '{' || c == '}' || c == ',' then { s with mode := .code, pieces := s.pieces.push (.mark c) }
  else if c.isAlpha || c == '_' then { s with mode := .word, pending := [c] }
  else s.fail s!"読めない文字 `{c}`"

/-- 文字列のリテラルの中の、`\` の次の文字が表す文字 -/
def unescape : Char → Option Char
  | 'n' => some '\n'
  | 't' => some '\t'
  | '"' => some '"'
  | '\'' => some '\''
  | '\\' => some '\\'
  | _ => none

/-- 文字を1つ読む -/
def step (s : Scan) (c : Char) : Scan :=
  if s.error.isSome then s
  else
    let next := match s.mode with
      | .code => s.code c
      | .slash => if c == '/' then { s with mode := .note, pending := [] } else s.fail "`/` の次が `/` でない"
      | .note =>
        if c == '\n' then { s with mode := .code, pieces := s.pieces.push (.note s.word), pending := [] }
        else { s with pending := c :: s.pending }
      | .text =>
        if c == '"' then { s with mode := .code, pieces := s.pieces.push (.text s.word), pending := [] }
        else if c == '\\' then { s with mode := .escape }
        else if c == '\n' then s.fail "文字列のリテラルが、行の中で閉じていない"
        else { s with pending := c :: s.pending }
      | .escape =>
        match unescape c with
        | some x => { s with mode := .text, pending := x :: s.pending }
        | none => s.fail s!"文字列のリテラルの中の `\\{c}` を、読めない"
      | .word =>
        if c.isAlphanum || c == '_' then { s with pending := c :: s.pending }
        else ({ s with mode := .code, pieces := s.pieces.push (.word s.word), pending := [] } : Scan).code c
    if c == '\n' && next.error.isNone then { next with line := next.line + 1 } else next

end Scan

/-- ソースの一部を、字句に分ける（`line` は、渡した部分が始まる行） -/
def scan (text : String) (line : Nat := 1) : Except String (Array Piece) :=
  let s := text.toList.foldl Scan.step { line }
  match s.error, s.mode with
  | some why, _ => .error why
  | none, .code => .ok s.pieces
  | none, .word => .ok (s.pieces.push (.word s.word))
  | none, .note => .ok (s.pieces.push (.note s.word))
  | none, _ => .error s!"{s.line} 行: 字句の途中で終わっている"

/-- `mark` の後ろの部分と、`mark` のある行（`mark` が、ちょうど1回だけ現れるとき） -/
def after (text mark : String) : Option (String × Nat) :=
  match text.splitOn mark with
  | [before, rest] => some (rest, (before.splitOn "\n").length)
  | _ => none

/-- 名前（英数字と `_` だけの、空でない文字列）かどうか -/
def isName (s : String) : Bool := !s.isEmpty && s.toList.all fun c => c.isAlphanum || c == '_'

/-- 識別子の一覧を読む（`ids.hpp` の中身から。最後の `Count` は除く） -/
def parseIds (source : String) : Except String (List String) := do
  let some (rest, line) := after source idsMark
    | throw s!"識別子の一覧の始まり（`{idsMark}`）が、ちょうど1回は現れない"
  let body ← match ((rest.splitOn "}").headD "").splitOn "{" with
    | [_, inner] => pure inner
    | _ => throw s!"{line} 行: 識別子の一覧の `\{` を、読めない"
  let pieces ← scan body line
  let stray := pieces.any fun p => match p with
    | .word _ | .note _ => false
    | .mark c => c != ','
    | .text _ => true
  if stray then throw s!"{line} 行: 識別子の一覧に、名前と `,` と注釈でないものがある"
  let names := pieces.toList.filterMap fun p => match p with
    | .word n => some n
    | _ => none
  match names.reverse with
  | last :: others =>
    if last == countName then pure others.reverse
    else throw s!"識別子の一覧の最後が、`{countName}` でない: {last}"
  | [] => throw "識別子の一覧が、空である"

/-- 本文の表の1行 -/
structure Row where
  /-- 直前の注釈に書いてある名前 -/
  label : Option String
  /-- 英語の本文 -/
  english : String
  deriving Repr, BEq, Inhabited

/-- 本文の表の行を組み立てる途中の状態 -/
structure Build where
  rows : Array Row := #[]
  /-- 直前の注釈に書いてある名前 -/
  label : Option String := none
  /-- 行の中の場所（0 は行の外、1 は英語の列、2 は後ろの列） -/
  column : Nat := 0
  english : String := ""
  /-- 英語の列に、文字列があったかどうか -/
  filled : Bool := false
  error : Option String := none
  deriving Inhabited

namespace Build

/-- 行を1つ足して、行の外に戻る -/
def close (b : Build) : Build :=
  if b.filled then { b with rows := b.rows.push { label := b.label, english := b.english }, label := none, column := 0 }
  else { b with error := some s!"本文の表の {b.rows.size + 1} 番目の行に、英語の本文が無い" }

/-- 字句を1つ読む -/
def step (b : Build) (p : Piece) : Build :=
  if b.error.isSome then b
  else
    let bad := fun (what : String) => { b with error := some s!"本文の表の {b.rows.size + 1} 番目の行の{what}" }
    match b.column, p with
    | 0, .note t => if isName (Str.trim t) then { b with label := some (Str.trim t) } else b
    | 0, .mark '{' => { b with column := 1, english := "", filled := false }
    | 0, .mark ',' => b
    | 0, _ => bad "前に、`{` でも注釈でもないものがある"
    | 1, .text t => { b with english := b.english ++ t, filled := true }
    | 1, .mark ',' => if b.filled then { b with column := 2 } else bad "英語の列が、文字列で始まらない"
    | 1, .mark '}' => b.close
    | 1, .note _ => b
    | 1, _ => bad "英語の列に、文字列でないものがある"
    | _, .mark '}' => b.close
    | _, .mark '{' => bad "中に、`{` がある"
    -- 後ろの列（ほかの言語の本文か、`nullptr`）は、読まない
    | _, _ => b

end Build

/-- 本文の表を読む（`messages.cpp` の中身から） -/
def parseRows (source : String) : Except String (List Row) := do
  let some (rest, line) := after source textsMark
    | throw s!"本文の表の始まり（`{textsMark}`）が、ちょうど1回は現れない"
  let body ← match rest.splitOn "\n};" with
    | inner :: _ :: _ => pure inner
    | _ => throw s!"{line} 行: 本文の表の終わり（行の初めの `};`）が無い"
  let b := (← scan body line).foldl Build.step {}
  match b.error with
  | some why => throw why
  | none => if b.column == 0 then pure b.rows.toList else throw "本文の表が、行の途中で終わっている"

/-- メッセージの識別子と、英語の本文 -/
structure Catalog where
  entries : List (String × String) := []
  deriving Repr, Inhabited

/-- 一覧と表の中身から、識別子ごとの本文を作る（数か、注釈の名前が合わなければ、理由を返す） -/
def Catalog.make (ids texts : String) : Except String Catalog := do
  let names ← parseIds ids
  let rows ← parseRows texts
  if names.length != rows.length then
    throw s!"識別子が {names.length} 個で、本文の表の行が {rows.length} 個である（同じ数のはず）"
  let mismatch := (names.zip rows).find? fun (n, r) => r.label.any (· != n)
  match mismatch with
  | some (n, r) => throw s!"本文の表の、識別子 {n} の場所の行の注釈が、{r.label.getD ""} である（一覧と表の順が合っていない）"
  | none => pure { entries := names.zip (rows.map (·.english)) }

/-- 識別子の本文 -/
def Catalog.find (c : Catalog) (id : String) : Option String := c.entries.lookup id

/-- 本文を、`{0}` などの埋め込みの所で分ける（数の無い `{}` などは、本文の文字として残す） -/
def split (template : String) : List String :=
  let (out, cur, hole) := template.toList.foldl
    (init := (([] : List String), ([] : List Char), (none : Option (List Char)))) fun (out, cur, hole) c =>
      match hole with
      | none => if c == '{' then (out, cur, some []) else (out, c :: cur, none)
      | some digits =>
        if c.isDigit then (out, cur, some (c :: digits))
        else if c == '}' && !digits.isEmpty then (out ++ [String.ofList cur.reverse], [], none)
        else
          let cur := digits ++ ('{' :: cur)
          if c == '{' then (out, cur, some []) else (out, c :: cur, none)
  let cur := match hole with
    | some digits => digits ++ ('{' :: cur)
    | none => cur
  out ++ [String.ofList cur.reverse]

/-- 本文の、空でない初めの行 -/
def firstLine (template : String) : String :=
  ((template.splitOn "\n").find? fun l => !(Str.trim l).isEmpty).getD ""

/-- `parts` が、この順に、重ならずに `line` に現れるかどうか -/
def inOrder : List String → String → Bool
  | [], _ => true
  | p :: rest, line =>
    if p.isEmpty then inOrder rest line
    else match line.splitOn p with
      | _ :: tail@(_ :: _) => inOrder rest (p.intercalate tail)
      | _ => false

/-- エラーコードの形（英大文字で始まり、英大文字と数字だけ）かどうか -/
def isCode (s : String) : Bool :=
  (s.toList.head?.map Char.isUpper).getD false && s.toList.all fun c => c.isUpper || c.isDigit

/-- エラーコードの系列（先頭の英字。`SV004` なら `SV`） -/
def family (code : String) : String := String.ofList (code.toList.takeWhile Char.isAlpha)

/-- 行に、系列 `name` のエラーコードの診断があるかどうか -/
def hasFamily (line name : String) : Bool :=
  ((line.splitOn s!"error[{name}").drop 1).any fun rest =>
    match rest.toList.head? with
    | some c => c.isDigit || c == ']'
    | none => false

/-- エラーの行（実装が、コンパイルを止める診断を出す行。行の初めが `error:` か `error[`）かどうか -/
def isError (line : String) : Bool := line.startsWith "error:" || line.startsWith "error["

/-- 出力の中から診断を探すときの形 -/
inductive Pattern where
  /-- メッセージの識別子（`parts` は、英語の本文の初めの行を、埋め込みの所で分けたもの） -/
  | message (id : String) (parts : List String)
  /-- エラーコード -/
  | code (code : String)
  deriving Repr, BEq, Inhabited

/-- 見分けるのに要る、本文の文字の数（空白と埋め込みは数えない。これより短い本文は、ほかの出力と見分けられない） -/
def minLength : Nat := 12

/-- `@reject` に書いた診断から、探すときの形を作る（実装に無い診断なら、理由を返す） -/
def Pattern.of (c : Catalog) (diag : String) : Except String Pattern :=
  match c.find diag with
  | some template =>
    let line := firstLine template
    let parts := split line
    let size := (parts.map fun p => (p.toList.filter (!·.isWhitespace)).length).sum
    if size < minLength then
      .error s!"診断 {diag} の本文 `{Str.trim line}` は、埋め込みを除くと {size} 文字で、出力の中で見分けられない"
    else .ok (.message diag parts)
  | none =>
    if isCode diag then .ok (.code diag)
    else .error s!"診断 {diag} が、実装のメッセージの識別子の一覧に無く、エラーコードの形（英大文字と数字）でもない"

namespace Pattern

/-- `@reject` に書いた名前 -/
def name : Pattern → String
  | .message id _ => id
  | .code value => value

/-- 行に、この診断があるかどうか（エラーの行だけを見る） -/
def fits : Pattern → String → Bool
  | .message _ parts, line => isError line && inOrder parts line
  | .code value, line => line.startsWith s!"error[{value}]"

/-- 行に、この診断と同じ種類の診断があるかどうか（メッセージは同じ本文、エラーコードは同じ系列のコード） -/
def alike : Pattern → String → Bool
  | .message _ parts, line => inOrder parts line
  | .code value, line => hasFamily line (family value)

end Pattern

/-- 出力の中の、`test` に合う初めの行（前後の空白を除いたもの） -/
def firstHit (test : String → Bool) (output : String) : Option String :=
  ((output.splitOn "\n").find? test).map Str.trim

end CmVerify.Bnf.Diagnostic
