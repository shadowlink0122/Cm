import CmVerify.Str

/-!
# 検証の仕組み自体の規則の検査

`lean/` のLeanのソースに、証明を素通りさせる書き方が無いことを確かめる。
注釈と文字列の中身は除いてから調べる。

- どこにも書いてはいけないもの: `sorry`、`admit`、`axiom`、`native_decide`、`unsafe`、`implemented_by`、`extern` の属性、`decide +native`、カーネルの検査を止める設定（`debug.skipKernelTC`）、書ける一覧（`allowedAttrs`）に無い属性
  - 命令、項、作戦の処理を足す属性と、取り込んだときに処理を動かす属性（`init`、`tactic`、`builtin_…` など）が多くあるので、書いてよい属性のほうを並べる
- `Spec/` と `Target/` に書いてはいけないもの: `partial`（停止しない定義は意味論にしない）
- 検査の命令を定義するファイルの外に書いてはいけないもの: 命令や項の処理を足す書き方（`elab`、`macro` など。検査の命令を差し替えられるため）と、項や作戦の中で処理を動かす書き方（`by_elab`、`run_tac`）
- 証明の道具を定義するファイル（`toolFiles`）の外に書いてはいけないもの: `simp` の中で動く処理を足す書き方（`simproc_decl` など）
- `#eval` は、`Test.lean` という名前のファイルにだけ書ける（宣言に残らない処理を、その場で動かせるため）
- `Challenge/`（人が確かめる命題）には、取り込み、名前空間、変数の宣言と、`theorem 名前.stmt … := sorry` の形の命題だけを書く（命題を文面に書かずに作る書き方と、ほかの宣言を書けないようにする）
  - 命題の中には、作戦（`by`）と、名前の直後に `%` を付けた書き方（`type_of%` など）を書けない
- `Challenge/` の外から `Challenge` を取り込んではいけない（証明の無い命題を、証明に使えないようにする）
- `CmVerify/` のファイルは、全て `CmVerify.lean` から取り込みをたどって届くこと（届かないファイルは、ビルドも検査もされない）
-/

namespace CmVerify.Meta

/-- 識別子の一部として続く文字 -/
def isIdentChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '.' || c == '\''

/-- 注釈と文字列を読み分けるときの状態 -/
inductive Mode where
  /-- コード（文字列の埋め込みの中も含む） -/
  | code
  /-- 行の注釈（`--` から行末まで） -/
  | line
  /-- ブロックの注釈（`depth` は、入れ子の深さ） -/
  | block (depth : Nat)
  /-- 文字列（`interp` は、埋め込み `{…}` を読む文字列かどうか） -/
  | str (interp : Bool)
  /-- 生の文字列（`hashes` は、閉じる `"` の後ろに要る `#` の数） -/
  | raw (hashes : Nat)
  /-- `«…»` で囲んだ名前の中 -/
  | quoted

/-- 読み分けの途中の状態 -/
structure Scan where
  /-- 今の状態 -/
  mode : Mode := .code
  /-- 外側の文字列の埋め込みごとの、開いたままの `{` の数（内側が先） -/
  holes : List Nat := []
  /-- 今の行（1から） -/
  line : Nat := 1
  /-- 読み分けを決められない書き方の説明（新しいものが先） -/
  odd : List String := []
  /-- 直前の単語が、文字のリテラルかどうか（出力では空白になるので、ここに残す） -/
  lit : Bool := false
  /-- 出力（新しい文字が先） -/
  out : List Char := []

/-- 改行はそのままにし、ほかの文字は空白にする（行の数を変えない） -/
def blank (c : Char) : Char := if c == '\n' then '\n' else ' '

namespace Scan

/-- 文字をそのまま出す -/
def put (st : Scan) (c : Char) : Scan :=
  { st with out := c :: st.out, line := if c == '\n' then st.line + 1 else st.line, lit := st.lit && c.isWhitespace }

/-- 文字を空白にして出す -/
def hide (st : Scan) (c : Char) : Scan :=
  { st with out := blank c :: st.out, line := if c == '\n' then st.line + 1 else st.line }

/-- 文字の並びを空白にして出す -/
def hideAll (st : Scan) (cs : List Char) : Scan := cs.foldl hide st

/-- 読み分けを決められない書き方を記録する -/
def flag (st : Scan) (what : String) : Scan := { st with odd := s!"{st.line} 行: {what}" :: st.odd }

end Scan

/-- 生の文字列の始まり（`r` の後ろの `#` の並びと `"`）なら、`#` の数と、`"` の後ろを返す（`cs` は `r` の次から） -/
def rawOpen (cs : List Char) : Option (Nat × List Char) :=
  let hashes := (cs.takeWhile (· == '#')).length
  match cs.drop hashes with
  | '"' :: rest => some (hashes, rest)
  | _ => none

/--
直後の文字列が埋め込み `{…}` を読む単語。
Leanの構文のうち、単語の直後に文字列の埋め込みを読むものを並べる（引数を挟むものと、`[…]` を挟むものは、`forbiddenEverywhere` と `forbiddenParts` で禁止する）。
`m!` と `throwError` は、Leanのモジュールを取り込んだときだけ単語になるので、検査の命令を定義するファイルの外では禁止する。
`dbg_trace` は、作戦の中では普通の文字列を読むので、どこにも書けないようにしている（`forbiddenEverywhere`）。
`.` の直後の名前は、Leanが予約語として読まないので（`(x).s!`、`.s!`、`x |>.s!`）、その後ろに文字列があれば、読み分けられない書き方として扱う。
-/
def interpMarkers : List String := ["s!", "f!", "println!", "dbg_trace", "m!", "throwError"]

/--
`'` の直前にあると、`'` が前の単語の一部になる文字。
Leanの字句の表には `#'`、`]'`、`×'`、`Σ'`、`⊕'` があり、この後ろの `'` は、文字のリテラルを始めない。
-/
def primeGlue : List Char := ['#', ']', '×', 'Σ', '⊕']

/--
`primeGlue` の文字のうち、後ろの `'` が前の単語の一部になるかどうかを、文面から決められない場合。

- `#'` は、名前空間を開いたときだけ単語になる（開いていなければ、`#` と文字のリテラルに分かれる）
- `+1]` は、名前空間を開くと1つの単語になり、その後ろの `'` は、文字のリテラルを始める
-/
def primeUnsure (out : List Char) : Bool :=
  match out with
  | '#' :: _ => true
  | ']' :: '1' :: '+' :: _ => true
  | _ => false

/-- `--` の直前にあると、`--` の初めの `-` が前の単語の一部になる文字（Leanの字句の表の `<-`） -/
def dashGlue : List Char := ['<']

/-- ブロックの注釈を始める印の直前にあると、印の初めの `/` が前の単語の一部になる文字（Leanの字句の表の `//` と `\/`） -/
def slashGlue : List Char := ['/', '\\']

/-- 識別子の文字か `.`（空白も記号も挟まずに続く並びを、Leanの字句の規則で単語に分けて読む） -/
def wordChar (c : Char) : Bool := Lean.isIdRest c || c == '.'

/--
識別子の文字の直前にあると、その文字が前の単語の一部になりうる記号。
Leanの字句の表には `#check` や `~m` があり、`#checkr"…"` は、`#check` と生の文字列に分かれる。
構文の引用の始まり（`` `(tactic| `` など）の `(` も同じである。
-/
def wordGlue : List Char := ['#', '~']

/-- 識別子の文字と `.` の並びを読む途中の状態 -/
inductive WordState where
  /-- 単語の始まり（記号の後ろ） -/
  | start
  /-- 名前のリテラルを始める `` ` `` の直後 -/
  | tick
  /-- `«…»` の直後 -/
  | closed
  /-- 識別子の途中（`fixed` は、名前のリテラルや `«…»` の続きで、予約語にならない識別子） -/
  | ident (acc : List Char) (fixed : Bool)
  /-- 識別子の直後の `.` を読んだところ -/
  | dot (acc : List Char) (fixed : Bool)
  /-- 文面から決められない（数のリテラルなど） -/
  | unsure

/--
1文字を読む（`c` は、識別子の文字か `.`）。

- 識別子は、`.` の直後に識別子の始まりの文字が続く限り、1つの単語として続く
- `.` の並びと、単語の始まりの `!` と `?` は、記号である（字句の表にある、識別子の形でない単語は、この5つだけ）
- 単語の始まりの数字や `'` などは、決められないものとして扱う
-/
def wordStep : WordState → Char → WordState
  | .unsure, _ => .unsure
  | .ident acc fixed, c => if c == '.' then .dot acc fixed else .ident (c :: acc) fixed
  | .dot acc fixed, c =>
    if c == '.' then .start
    else if Lean.isIdFirst c then .ident (c :: '.' :: acc) fixed
    else if c == '!' || c == '?' then .start
    else .unsure
  | .closed, c =>
    if c == '.' then .dot [] true
    else if Lean.isIdFirst c then .ident [c] false
    else if c == '!' || c == '?' then .start
    else .unsure
  | .tick, c =>
    if Lean.isIdFirst c then .ident [c] true
    else if c == '.' || c == '!' || c == '?' then .start
    else .unsure
  | .start, c =>
    if Lean.isIdFirst c then .ident [c] false
    else if c == '.' || c == '!' || c == '?' then .start
    else .unsure

/--
出力の終わりにある、識別子の文字と `.` の並びを、Leanの字句の規則で読んだ後の状態（`out` は、新しい文字が先）。
並びの前が、単語の区切りだと決められないとき（`#check` の `#` の直後など）は、決められないものとして返す。
-/
def wordState (out : List Char) : WordState :=
  let run := out.takeWhile wordChar
  let before := out.drop run.length
  let word := run.reverse
  -- `]'` などの単語の一部の `'` は、前の単語に入れる
  let primed := word.head? == some '\'' && (before.head?.map primeGlue.contains).getD false
  if primed && primeUnsure before then .unsure
  else
    let word := if primed then word.drop 1 else word
    let glued := !primed && match before with
      | c :: rest => wordGlue.contains c || (c == '(' && rest.head? == some '`')
      | [] => false
    if word.isEmpty then .start
    else if glued then .unsure
    else
      let first : WordState := if primed then .start else match before with
        | '»' :: _ => .closed
        | '`' :: _ => .tick
        | _ => .start
      word.foldl wordStep first

/-- 識別子の文字と `.` の並びの、終わりの読み方 -/
inductive WordEnd where
  /-- 識別子で終わる（字句の表にあれば、予約語になる） -/
  | ident (text : String)
  /-- 名前のリテラルか、`«…»` に続く識別子で終わる（予約語にならない） -/
  | name
  /-- 並びが無いか、記号で終わる（次の文字から、新しい単語が始まる） -/
  | symbol
  /-- 文面から決められない -/
  | unsure

/--
出力の終わりにある、識別子の文字と `.` の並びの、終わりの読み方（`out` は、新しい文字が先）。
Leanは、単語の始まりでだけ、文字のリテラル、生の文字列、予約語を読むので、`'`、`r"`、`s!"` の読み方は、ここで決まる。
`.` の直後だけは、Leanの構文解析が、字句の表を使わずに名前を読む（`(x).s!`、`(x).r`）ので、`codeStep` が別に扱う。
-/
def wordEnd (out : List Char) : WordEnd :=
  match wordState out with
  | .ident acc false => .ident (String.ofList acc.reverse)
  | .ident _ true => .name
  | .unsure => .unsure
  | _ => .symbol

/-- 文字のリテラルの形（`rest` は、始まりの `'` の次から）なら、終わりの `'` までの文字の数（始まりの `'` を含む） -/
def charLitSize (rest : List Char) : Option Nat :=
  match rest with
  | '\'' :: _ => none
  | '\\' :: 'x' :: _ :: _ :: '\'' :: _ => some 6
  | '\\' :: 'u' :: _ :: _ :: _ :: _ :: '\'' :: _ => some 8
  | '\\' :: _ :: '\'' :: _ => some 4
  | _ :: '\'' :: _ => some 3
  | _ => none

/--
コードの中の `'` を読む（`rest` は `'` の次から）。
Leanは、単語の始まりの `'` で、次が `'` でないときだけ、文字のリテラルを読む。
識別子の続きの `'` と、`]'` などの単語の一部の `'` は、文字のリテラルを始めない。
-/
def primeStep (st : Scan) (rest : List Char) : Scan × List Char :=
  let literal : Scan × List Char :=
    match charLitSize rest with
    | some size => ({ st.hideAll ('\'' :: rest.take (size - 1)) with lit := true }, rest.drop (size - 1))
    | none => (st.put '\'', rest)
  let joined : Scan × List Char := (st.put '\'', rest)
  -- 決められないときは、違反にしたうえで、文字のリテラルとして読み進める（数の直後の `'` を、Leanはそう読む）
  let unsure (why : String) : Scan × List Char := ({ literal.1 with odd := (st.flag why).odd }, literal.2)
  match st.out with
  | prev :: _ =>
    if wordChar prev then
      match wordEnd st.out with
      | .ident _ | .name => joined
      | .symbol => literal
      | .unsure => unsure "数や記号の直後に `'` があり、文字のリテラルの始まりかどうかを決められない"
    else if primeGlue.contains prev then
      if primeUnsure st.out then unsure "`#` や `+1]` の直後の `'` が、文字のリテラルの始まりかどうかを決められない"
      else joined
    else literal
  | [] => literal

/-- コードの中の1文字を読む（返すのは、新しい状態と、残りの文字） -/
def codeStep (st : Scan) (c : Char) (rest : List Char) : Scan × List Char :=
  let prev := st.out.head?
  match c, rest with
  | '«', _ => ({ st.put c with mode := .quoted }, rest)
  -- Leanは、空白の位置の `\r` を、字句の誤りにする（`\r\n` は、読む前に `\n` に直してある）
  | '\r', _ => ((st.flag "改行の一部でない `\\r` がある（Leanは、字句の誤りにする）").put c, rest)
  | '-', '-' :: r =>
    let st := if (prev.map dashGlue.contains).getD false then
      st.flag "`<` の直後に `--` がある（Leanは `<-` と `-` に分けて読み、注釈にしない）" else st
    ({ st.hideAll [c, '-'] with mode := .line }, r)
  | '/', '-' :: r =>
    let st := if (prev.map slashGlue.contains).getD false then
      st.flag "`/` や `\\` の直後に `/-` がある（Leanは `//` や `\\/` と `-` に分けて読み、注釈にしない）" else st
    -- Leanは、注釈を始める印の次の1文字を、注釈の終わりや入れ子の始まりの一部として読まない（`/-/-/` は、閉じた注釈である）
    match r with
    | third :: r => ({ st.hideAll [c, '-', third] with mode := .block 1 }, r)
    | [] => ({ st.hideAll [c, '-'] with mode := .block 1 }, r)
  | '\'', _ => primeStep st rest
  | '"', _ =>
    -- 直前の単語（空白と注釈は挟める）が `s!` などなら、埋め込みを読む
    let before := st.out.dropWhile Char.isWhitespace
    let word := String.ofList (before.takeWhile wordChar).reverse
    let (st, interp) :=
      -- 文字のリテラルを挟んでいれば、直前の単語は `s!` などではない
      if !st.lit && interpMarkers.any (word.endsWith ·) then
        match wordEnd before with
        | .ident text =>
          if !interpMarkers.contains text then (st, false)
          -- `.` の直後の名前を、Leanは予約語として読まない（`(x).s!`、`.s!`、`x |>.s!` の後ろの文字列は、普通の文字列である）
          else if (before.drop text.length).head? == some '.' then (st.flag "`.` の直後に `s!` などがあり、その後ろに文字列がある", false)
          else (st, true)
        | .unsure => (st.flag "数や記号の直後に `s!` などがあり、その後ろに文字列がある", true)
        | _ => (st, false)
      else (st, false)
    ({ st.put c with mode := .str interp }, rest)
  | 'r', _ =>
    match rawOpen rest with
    | some (hashes, body) =>
      let raw : Scan := { (st.hideAll (c :: List.replicate hashes '#')).put '"' with mode := .raw hashes }
      -- 単語の始まりの `r` だけが、生の文字列を始める（識別子の続きの `r` の後ろは、普通の文字列である）
      match wordEnd (c :: st.out) with
      | .ident "r" =>
        -- `.` の直後の名前を、Leanは識別子として読む（`(x).r` の後ろの文字列は、生の文字列ではない）
        if st.out.head? == some '.' then
          ({ raw with odd := (st.flag "`.` の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない").odd }, body)
        else (raw, body)
      | .ident _ | .name => (st.put c, rest)
      | _ =>
        let digit := ((st.out.takeWhile Lean.isIdRest).getLast?.map Char.isDigit).getD false
        let why := if digit then "数の直後に生の文字列がある" else "記号の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない"
        ({ raw with odd := (st.flag why).odd }, body)
    | none => (st.put c, rest)
  | '{', _ =>
    match st.holes with
    | depth :: outer => ({ st.put c with holes := (depth + 1) :: outer }, rest)
    | [] => (st.put c, rest)
  | '}', _ =>
    match st.holes with
    | 0 :: outer => ({ st.hide c with holes := outer, mode := .str true }, rest)
    | (depth + 1) :: outer => ({ st.put c with holes := depth :: outer }, rest)
    | [] => (st.put c, rest)
  | _, _ => (st.put c, rest)

/-- 1文字を読む（返すのは、新しい状態と、残りの文字） -/
def step (st : Scan) (c : Char) (rest : List Char) : Scan × List Char :=
  match st.mode with
  | .code => codeStep st c rest
  | .line => ({ st.hide c with mode := if c == '\n' then .code else .line }, rest)
  | .block depth =>
    match c, rest with
    | '-', '/' :: r => ({ st.hideAll [c, '/'] with mode := if depth ≤ 1 then .code else .block (depth - 1) }, r)
    | '/', '-' :: r => ({ st.hideAll [c, '-'] with mode := .block (depth + 1) }, r)
    | _, _ => (st.hide c, rest)
  | .str interp =>
    match c, rest with
    | '\\', e :: r => (st.hideAll [c, e], r)
    | '"', _ => ({ st.put c with mode := .code }, rest)
    | '{', _ => if interp then ({ st.hide c with mode := .code, holes := 0 :: st.holes }, rest) else (st.hide c, rest)
    | _, _ => (st.hide c, rest)
  | .raw hashes =>
    if c == '"' && rest.take hashes == List.replicate hashes '#' then
      ({ (st.put c).hideAll (List.replicate hashes '#') with mode := .code }, rest.drop hashes)
    else (st.hide c, rest)
  | .quoted => ({ st.put c with mode := if c == '»' then .code else .quoted }, rest)

/--
ファイルの初めの `#lang` の行を除く。
Leanは、ファイルの中身が `#lang` で始まるときに、初めの改行の手前までを取り除いてから読む（`Lean/Shell.lean`。言語の名前が `lean4` でなければ、読まずに失敗する）。
-/
def dropLang (s : String) : String :=
  if s.startsWith "#lang" then String.ofList (s.toList.dropWhile (· != '\n')) else s

/--
ファイルの中身を、Leanが読むときの文面に直す。
Leanは、ソースを読む前に、初めの `#lang` の行を取り除き（`dropLang`）、`\r\n` を `\n` に置き換える（`Lean.Parser.mkInputContext`）。
置き換えは前から1回だけ行われ、`\r\r\n` は `\r\n` になる。
-/
def normalize (s : String) : String := (dropLang s).crlfToLf

/--
注釈と文字列の中身を空白に置き換えたものと、読み分けを決められない書き方の説明を返す（`s` は、`normalize` で直した後の文面）。
Leanの字句の規則（`Lean.Parser.tokenFn` と `whitespace`）に合わせて、次のように読む。

- 生の文字列（`r"…"`、`r#"…"#`）の中では、`\` を特別に扱わない
- `s!` などの直後の文字列は、埋め込み `{…}` の中をコードとして読む（中に文字列があっても、外側の文字列は終わらない）
- `«…»` で囲んだ名前の中は、`"` や `--` があっても、名前として読む
- `'` は、識別子や `]` の直後では、文字のリテラルを始めない
- `<-`、`//`、`\/` の直後の `-` は、注釈を始めない（文面では注釈に見えるので、決められない書き方として知らせる）
- コードの中に残った `\r`（`\r\n` でないもの）は、Leanが字句の誤りにするので、決められない書き方として知らせる

この読み方が合うのは、Leanの字句の表が、`Meta/Test.lean` で確かめた形のときである（単語を足す命令は、検査の命令を定義するファイルの外では禁止する）。
-/
def scanText (s : String) : String × List String :=
  let rec go : Nat → List Char → Scan → Scan
    | 0, _, st => st
    | _, [], st => st
    | n + 1, c :: rest, st =>
      let (st, rest) := step st c rest
      go n rest st
  let cs := s.toList
  let st := go (cs.length + 1) cs {}
  (String.ofList st.out.reverse, st.odd.reverse)

/-- ファイルの中身を、Leanが読むときの文面に直してから、読み分ける -/
def scan (s : String) : String × List String := scanText (normalize s)

/-- 注釈と文字列の中身を空白に置き換える -/
def stripCommentsAndStrings (s : String) : String := (scan s).1

/--
単語の前が、単語の区切りかどうか（`before` は、単語の前の文字を、近い順に並べたもの）。
前の文字の並びを、Leanの字句の規則で単語に分けて決める（`1macro` は `1` と `macro`、`!by` は `!` と `by`、`1...sorry` は `1` と `...` と `sorry` に分かれる）。
識別子の途中（`x.sorry` の `x.` の後ろなど）だけを、区切りでないとし、決められないときは、区切りとして扱う。
-/
def boundaryBefore (before : List Char) : Bool :=
  match wordState before with
  | .ident .. | .dot .. => false
  | _ => true

/--
単語として現れるかどうか。

- `#eval` のように記号で始まる語と、`html%` のように記号で終わる語は、前後の文字が何であっても、単語になる（Leanは、`#evalx` を `#eval` と `x` に分けて読む）
- 識別子の形の語は、後ろに識別子が続かないときだけ、単語になる（`sorry.1` は `sorry` と `.1` に分かれ、`sorry.x` と `sorry!` は1つの識別子である）
-/
def hasWord (s word : String) : Bool :=
  let opens := !(word.toList.head?.map wordChar |>.getD false)
  let closes := !(word.toList.getLast?.map wordChar |>.getD false)
  let parts := s.splitOn word
  let rec check : List String → Bool
    | a :: b :: rest =>
      let before := opens || boundaryBefore a.toList.reverse
      let after := opens || closes || match b.toList with
        | '.' :: c :: _ => !(Lean.isIdFirst c || c == '«')
        | c :: _ => !Lean.isIdRest c
        | [] => true
      (before && after) || check (b :: rest)
    | _ => false
  check parts

/-- 空白と改行で区切った語 -/
def tokens (code : String) : List String :=
  let (done, last) := code.toList.foldl (init := (([] : List String), ([] : List Char))) fun (done, word) c =>
    if c.isWhitespace then (if word.isEmpty then done else String.ofList word.reverse :: done, [])
    else (done, c :: word)
  (if last.isEmpty then done else String.ofList last.reverse :: done).reverse

/--
どこにも書いてはいけない単語。

- `include_str` は、ファイルの中身を項に取り込むので、命題や定義が文面に現れない
- 2行目からは、文面の読み分けがLeanとずれる構文である（生の文面を読む `html%` と、引数を挟んで文字列の埋め込みを読むもの）
- `dbg_trace` は、項と `do` の中では直後の文字列の埋め込みを読み、作戦（`by`）の中では普通の文字列を読むので、文面からは読み方を決められない
-/
def forbiddenEverywhere : List String :=
  ["sorry", "admit", "axiom", "native_decide", "unsafe", "implemented_by", "extern", "include_str",
   "html%", "throwErrorAt", "throwNamedError", "throwNamedErrorAt", "logNamedError", "logNamedErrorAt",
   "logNamedWarning", "logNamedWarningAt", "reportIssue!", "reportDbgIssue!", "reportEMatchIssue!",
   "dbg_trace"]

/-- どこにも書いてはいけない文字の並びと、違反に出す名前（単語の一部でも、`«»` で囲んでも見つける） -/
def forbiddenParts : List (String × String) :=
  [("+native", "decide +native"), ("skipKernelTC", "debug.skipKernelTC"),
   -- docコメントの中のコードを動かす設定と命令（`doc.verso`、`doc.verso.module`、`docs_to_verso`。注釈の中は、検査が読まない）
   ("verso", "doc.verso"),
   -- `[…]` を挟んで文字列の埋め込みを読む構文（`trace[…]`、`Macro.trace[…]`、`trace_goal[…]`）
   ("trace[", "trace[…]"), ("trace_goal[", "trace_goal[…]")]

/--
検査の命令を定義するファイルの外には書いてはいけない文字の並びと、違反に出す名前。
構文の引用（`` `(…) ``）は、構文解析器の名前を付けると、生の文面を読める（`` `(名前| …) ``）。
-/
def forbiddenPartsOutsideGate : List (String × String) := [("`(", "`(…)")]

/--
命令や項の処理を足す単語と、項や作戦の中で処理を動かす単語（検査の命令を定義するファイルにだけ書ける）。
検査の命令を差し替えたり、文面に現れない宣言や命題を作ったりできる。
-/
def forbiddenOutsideGate : List String :=
  ["elab", "elab_rules", "macro", "macro_rules", "command_elab", "term_elab", "initialize", "builtin_initialize",
   "run_cmd", "run_meta", "run_elab", "by_elab", "run_tac",
   -- 字句の表に単語を足す命令（文面の読み分けは、Leanの字句の表が決まっていることに頼る）
   "notation", "infix", "infixl", "infixr", "prefix", "postfix", "syntax", "declare_syntax_cat", "binder_predicate",
   "declare_simp_like_tactic",
   -- Leanのモジュールを取り込んだときだけ、文字列の埋め込みを読む単語になるもの（`interpMarkers`）
   "m!", "throwError"]

/-- 取り込めるモジュールの、名前の初めの部分（Leanの基本のライブラリと、このライブラリ） -/
def allowedImportRoots : List String := ["Init", "Std", "Lean", "CmVerify", "Challenge", "Solution"]

/-- 検査の命令を定義するファイル（`lean/` から見たパス） -/
def gateFiles : List String :=
  ["CmVerify/Axioms.lean", "CmVerify/Axioms/Test.lean", "CmVerify/Witness.lean", "CmVerify/Witness/Test.lean",
   "Solution/Restate.lean", "Solution/Test.lean"]

/--
命題のファイルに書いてはいけない単語。

- 作戦（`by`）は、命題を文面に書かずに作れる
- 文字列の埋め込みを読む単語は、命題の変更の警告（`scripts/lean/gate/changed.sh`）が、埋め込みの中の文字列を読み分けないので、書けないようにする
-/
def forbiddenInChallenge : List String := ["by", "s!", "f!", "println!"]

/-- 証明の道具（`simp` の中で動く書き換えの処理）を定義するファイル（`lean/` から見たパス） -/
def toolFiles : List String := ["CmVerify/Proof/Norm.lean"]

/--
書ける属性（宣言に印を付けるだけで、処理を足さないもの）。
ここに無い属性は、どのファイルにも書けない。
`init` は取り込んだときに処理を動かし、`tactic`、`command_elab`、`builtin_…` などは命令、項、作戦の処理を足すので、禁止するものを並べると漏れる。
-/
def allowedAttrs : List String :=
  ["simp", "cm_spec", "llvm_sem", "cm_spec_proc", "inline", "noinline", "always_inline", "specialize", "reducible",
   "irreducible", "ext", "grind", "instance", "match_pattern", "inherit_doc", "deprecated"]

/-- 開いた `[` に対応する `]` までの文字（`cs` は、`[` の次から） -/
def bracketBody (cs : List Char) : List Char :=
  let rec go : List Char → Nat → List Char → List Char
    | [], _, acc => acc.reverse
    | c :: rest, depth, acc =>
      if c == '[' then go rest (depth + 1) (c :: acc)
      else if c != ']' then go rest depth (c :: acc)
      else if depth == 0 then acc.reverse
      else go rest (depth - 1) (c :: acc)
  go cs 0 []

/--
属性の並び（`@[…]` と `attribute […]`）の中身。
`@[` は、前の文字が何であっても属性の始まりとして読む（Leanも、前に空白が無くても属性として読む）。
`attribute` は、単語として現れたものだけを読む（`emit_attribute [ToString α]` のような、名前の一部は読まない）。
-/
def attrLists (code : String) : List String :=
  let direct := (code.splitOn "@[").drop 1
  let parts := code.splitOn "attribute"
  let later := (parts.zip (parts.drop 1)).filterMap fun (before, rest) =>
    match rest.toList.dropWhile Char.isWhitespace with
    | '[' :: body => if boundaryBefore before.toList.reverse then some (String.ofList body) else none
    | _ => none
  (direct ++ later).map fun body => String.ofList (bracketBody body.toList)

/-- 属性の並びを、括弧の外の `,` で分ける -/
def attrEntries (body : String) : List String :=
  let (done, last, _) := body.toList.foldl (init := (([] : List String), ([] : List Char), 0)) fun (done, cur, depth) c =>
    if c == ',' && depth == 0 then (String.ofList cur.reverse :: done, [], depth)
    else if c == '(' || c == '[' then (done, c :: cur, depth + 1)
    else if c == ')' || c == ']' then (done, c :: cur, depth - 1)
    else (done, c :: cur, depth)
  (String.ofList last.reverse :: done).reverse

/--
属性の名前（`local`、`scoped` と、属性を外すときの `-` は除く）。
英数字と `_` で始まらない語（`«init»` など）は、その語をそのまま返す（書ける属性の名前とは一致しない）。
-/
def attrName (entry : String) : String :=
  let words := match tokens entry with
    | kind :: next :: rest => if kind == "local" || kind == "scoped" then next :: rest else kind :: next :: rest
    | ts => ts
  match words with
  | [] => ""
  | word :: _ =>
    let cs := word.toList.dropWhile (· == '-')
    let name := cs.takeWhile fun c => c.isAlphanum || c == '_'
    String.ofList (if name.isEmpty then cs else name)

/-- ソースに書いてある属性の名前（同じ名前は1つにまとめる） -/
def attrNames (code : String) : List String :=
  ((((attrLists code).flatMap attrEntries).map attrName).filter (!·.isEmpty)).eraseDups

/--
名前の直後に `%` を付けた書き方（`type_of%`、`value_of%` など）があるかどうか。
項を、書いた文面と別のものに置き換えられる（剰余の `%` は、前に空白を入れて書く）。
-/
def hasElabMark (code : String) : Bool :=
  let cs := code.toList
  (cs.zip (cs.drop 1)).any fun (a, b) => b == '%' && (a.isAlphanum || a == '_')

/-- 人が確かめる命題のファイル（`Challenge/` の下と、その一覧の `Challenge.lean`）かどうか（`path` は `lean/` から見たパス） -/
def isChallenge (path : String) : Bool :=
  path == "Challenge.lean" || path.startsWith "Challenge/"

/--
取り込むモジュールの名前（ファイルの初めの `import` の並びから集める。モジュールの名前の `«»` は外す）。
Leanは、宣言が始まった後の `import` を取り込みとして読まないので、初めの並びの後ろは見ない（`«import»` という名前の関数の呼び出しを、取り込みと数えない）。
-/
def imports (code : String) : List String :=
  let unquote (name : String) : String := (name.replace "«" "").replace "»" ""
  let rec go : Nat → List String → List String → List String
    | 0, _, acc => acc.reverse
    | n + 1, ts, acc =>
      match ts with
      | "import" :: "all" :: name :: rest => go n rest (unquote name :: acc)
      | "import" :: name :: rest => go n rest (unquote name :: acc)
      | t :: rest => if ["module", "prelude", "public", "private", "meta"].contains t then go n rest acc else acc.reverse
      | [] => acc.reverse
  let ts := tokens code
  go (ts.length + 1) ts []

/--
ファイルの初めに `prelude` があるかどうか。
`prelude` を書くと、Leanの基本のライブラリを取り込まないので、`s!` などが単語でなくなり、文面の読み分けがLeanとずれる。
-/
def hasPrelude (code : String) : Bool :=
  match tokens code with
  | "module" :: "prelude" :: _ => true
  | "prelude" :: _ => true
  | _ => false

/-- `Challenge` を取り込んでいるかどうか（`import` の後で改行する書き方、1行に2つ書く書き方、`«»` で囲んだ名前も調べる） -/
def importsChallenge (code : String) : Bool :=
  (imports code).any fun m => m == "Challenge" || m.startsWith "Challenge."

/-- 行の終わりの `:= sorry`（命題の証明）を除く -/
def dropProofs (code : String) : String :=
  let tail := ":= sorry".toList.reverse
  "\n".intercalate <| (code.splitOn "\n").map fun line =>
    let cs := line.toList.reverse.dropWhile Char.isWhitespace
    if cs.take tail.length == tail then String.ofList (cs.drop tail.length).reverse else line

/--
命令を始める単語（Leanの構文の表で、命令の初めに置ける単語の全てと、検査の命令）。

- 文書の注釈や修飾の後ろにしか書けない命令の名前（`add_decl_doc`、`aux_def`）も並べる（初めに置ける単語ではない）
- 名前の直後に `%` を付ける単語（`gen_injective_theorems%` など）は、`%` を除いて並べる
- `scripts/lean/gate/changed.sh` も、この一覧を読む（定義は、1つの `[` から `]` までに、単語を引用符で囲んで並べる）
- Leanの版を上げて単語が増えたら、`Meta/Test.lean` の確認が失敗するので、ここに足す
-/
def commandWords : List String :=
  ["#check", "#check_assertions", "#check_failure", "#check_simp", "#check_tactic", "#check_tactic_failure",
   "#discr_tree_key", "#discr_tree_simp_key", "#dump_async_env_state", "#eval", "#eval!", "#exit", "#grind_lint",
   "#guard", "#guard_expr", "#guard_msgs", "#guard_panic", "#html", "#import_path", "#info_trees",
   "#postprocess_traces", "#print", "#reduce", "#show_deprecated_modules", "#synth", "#time", "#version", "#where",
   "#widget", "#with_exporting", "abbrev", "assert_not_exists", "assert_not_imported", "attribute", "axiom",
   "binder_predicate", "builtin_cbv_simproc", "builtin_cbv_simproc_decl", "builtin_dsimproc",
   "builtin_dsimproc_decl", "builtin_grind_propagator", "builtin_initialize", "builtin_simproc",
   "builtin_simproc_decl", "cbv_simproc", "cbv_simproc_decl", "class", "coinductive", "declare_bitwise_int_theorems",
   "declare_bitwise_uint_theorems", "declare_command_config_elab", "declare_command_config_elab_legacy",
   "declare_config_elab", "declare_config_elab_legacy", "declare_core_config_elab",
   "declare_decidable_int_quantifiers", "declare_decidable_uint_quantifiers", "declare_eval_bin",
   "declare_eval_bin_bitwise", "declare_eval_bin_bool_pred", "declare_int_theorems", "declare_simp_like_tactic",
   "declare_sint_simprocs", "declare_syntax_cat", "declare_term_config_elab", "declare_uint_simprocs",
   "declare_uint_theorems", "def", "def_eval_config_item", "deprecated_module", "deprecated_syntax",
   "derive_eval_expr_instance_using_meta_eval", "deriving", "docs_to_verso", "dsimproc", "dsimproc_decl", "elab",
   "elab_rules", "elab_stx_quot", "end", "end_local_scope", "ensure_eval_expr_instance",
   "ensure_eval_term_expr_instances", "ensure_eval_term_instance", "example", "export", "grind_annotated",
   "grind_pattern", "grind_propagator", "import", "include", "inductive", "infix", "infixl", "infixr",
   "init_grind_norm", "init_quot", "initialize", "instance", "local", "macro", "macro_rules", "meta", "mutual",
   "namespace", "noncomputable", "nonrec", "norm_cast_add_elim", "notation", "omit", "opaque", "open", "partial",
   "postfix", "postprocess_traces", "prefix", "private", "protected", "public", "recall", "recall?",
   "recommended_spelling", "register_builtin_option", "register_error_explanation", "register_grind_attr",
   "register_label_attr", "register_linter_set", "register_option", "register_simp_attr", "register_sym_dsimp",
   "register_sym_simp", "register_sym_simp_attr", "register_tactic_tag", "register_try?_tactic", "reprove",
   "run_cmd", "run_elab", "run_meta", "scoped", "seal", "section", "set_library_suggestions", "set_option",
   "show_panel_widgets", "simproc", "simproc_decl", "store_traces_as", "structure", "syntax", "tactic_extension",
   "test_extern", "theorem", "unif_hint", "universe", "unlock_limits", "unsafe", "unseal", "variable",
   "wait_for_cancel_once_command", "with_weak_namespace", "without_check_deprecated", "builtin_cbv_simproc_pattern",
   "builtin_simproc_pattern", "cbv_simproc_pattern", "gen_injective_theorems", "reset_grind_attrs",
   "simproc_pattern", "add_decl_doc", "aux_def", "witness", "restate_all", "#axiom_check", "#witness_check",
   "#stmt_check", "#expect_axiom_problems", "#expect_witness_problems", "#expect_witness_error", "#expect_strays",
   "#expect_stmt_problems"]

/--
命題の中に書いてはいけない単語（別の命令を始める単語と、補助の宣言を続ける `where`）。
命題の途中から、記法や変数の宣言、ほかの定理を始められないようにする。
-/
def forbiddenInStatement : List String := commandWords ++ ["where"]

/--
検査の命令を定義するファイルの外に書ける命令（宣言、名前空間、取り込みなど）。
命令を始める単語（`commandWords`）のうち、ここに無いものは、書けない。
`#html` と `postprocess_traces` は、`#eval` と同じに、書いた項を処理として動かし、`set_library_suggestions` は、作戦が呼ぶ処理を登録するので、禁止するほうを並べると漏れる。

- `#eval` は、`Test.lean` という名前のファイルにだけ書ける（`violations` で調べる）
- `simproc` を含む命令は、証明の道具を定義するファイルにだけ書ける（同じ）
- `register_simp_attr` は、属性を足す（足した属性も、`allowedAttrs` に無ければ書けない）
- `witness` と `restate_all` は、検査の命令である
-/
def allowedCommands : List String :=
  ["import", "namespace", "end", "section", "open", "export", "universe", "variable", "include", "omit", "def", "theorem",
   "abbrev", "example", "instance", "structure", "class", "inductive", "opaque", "mutual", "deriving", "attribute",
   "set_option", "private", "protected", "public", "meta", "noncomputable", "nonrec", "partial", "local", "scoped",
   "#check", "#print", "#guard", "#guard_msgs", "register_simp_attr", "witness", "restate_all"]

/-- 名前として読める語かどうか（英数字、`_`、`.`、`'` だけでできている） -/
def isPlainName (t : String) : Bool := !t.isEmpty && t.toList.all isIdentChar

/-- `open` の後ろに書ける形（名前と、括弧で囲んだ名前の並び）かどうか。`in` と、別の命令を始める単語は続けられない -/
def openItems (rest : List String) : Bool :=
  !rest.isEmpty && rest.all fun t =>
    let name := String.ofList ((t.toList.dropWhile (· == '(')).reverse.dropWhile (· == ')')).reverse
    isPlainName name && name != "in" && !forbiddenInStatement.contains name

/-- 開く括弧に対応する、閉じる括弧 -/
def closerOf (c : Char) : Option Char :=
  if c == '(' then some ')' else if c == '{' then some '}' else if c == '[' then some ']'
  else if c == '⦃' then some '⦄' else if c == '⟨' then some '⟩' else none

/-- 括弧で囲んだ並びだけでできているかどうか（`variable` の後ろに書ける形。括弧の外には、空白しか書けない） -/
def bracketGroups (text : String) : Bool :=
  let rec go : List Char → List Char → Bool → Bool
    | [], stack, seen => stack.isEmpty && seen
    | c :: rest, stack, seen =>
      match closerOf c with
      | some close => go rest (close :: stack) true
      | none =>
        match stack with
        | top :: more => if c == top then go rest more seen else go rest stack seen
        | [] => c.isWhitespace && go rest [] seen
  go text.toList [] false

/-- 括弧の外にある `:=` の数 -/
def topLevelAssigns (text : String) : Nat :=
  let rec go : List Char → Nat → Nat → Nat
    | [], _, count => count
    | ':' :: '=' :: rest, depth, count => go rest depth (if depth == 0 then count + 1 else count)
    | c :: rest, depth, count =>
      if (closerOf c).isSome then go rest (depth + 1) count
      else if ")}]⦄⟩".toList.contains c then go rest (depth - 1) count
      else go rest depth count
  go text.toList 0 0

/--
1つの命題（`theorem` の行から、`:= sorry` で終わる行まで）の違反（`pos` は、命題の始まる行）。

- 括弧の外の `:=` は、最後の `:= sorry` だけにする（証明を書いて命題を終え、同じ行や続きの行から、別の宣言を始められないようにする）
- 別の命令を始める単語を書かない
-/
def statementProblems (pos : String) (lines : List String) : List String :=
  let text := "\n".intercalate lines
  -- 行の初めの `theorem` は除いて調べる
  let body := String.ofList ((text.toList.dropWhile Char.isWhitespace).drop "theorem".length)
  let assigns := if topLevelAssigns text == 1 then [] else
    [s!"{pos}: 命題の中の、括弧の外の `:=` は、最後の `:= sorry` だけにする"]
  let attrs := if (body.splitOn "@[").length > 1 then ["@["] else []
  assigns ++ ((forbiddenInStatement.filter (hasWord body ·)) ++ attrs).map fun w =>
    s!"{pos}: 命題の中に `{w}` を書いてはいけない（別の命令が始まる）"

/-- 命題でない行（字下げしていない行）の違反（`head` は初めの語、`rest` は残りの語） -/
def lineProblems (pos head : String) (rest : List String) : List String :=
  let shape (ok : Bool) (how : String) : List String := if ok then [] else [s!"{pos}: `{head}` の行は、{how}"]
  if head == "import" then shape (rest.length == 1 && rest.all isPlainName) "`import モジュール` の形で、1行に1つ書く"
  else if head == "namespace" then shape (rest.length == 1 && rest.all isPlainName) "`namespace 名前` の形で書く"
  else if head == "section" || head == "end" then
    shape (rest.length ≤ 1 && rest.all isPlainName) s!"`{head}` か `{head} 名前` の形で書く"
  else if head == "open" then shape (openItems rest) "`open 名前…` の形で書く（`in` と、別の命令は続けられない）"
  else if head == "variable" then
    shape (bracketGroups (" ".intercalate rest)) "括弧で囲んだ変数の宣言だけを、1行で書く"
  else [s!"{pos}: 命題のファイルに書けない行（`{head}`）"]

/--
命題のファイルの形の違反を返す（`raw` は元の文面、`code` は、注釈と文字列の中身を除いたもの）。

- 字下げしていない行は、`import`、`namespace`、`end`、`open`、`section`、`variable`、`theorem` のどれかで始める（字下げは、注釈を除く前の文面で見る）
- 命題でない行は、単語ごとに決めた形で書く（後ろに別の命令を続けられないようにする）
- 命題は、行の初めの `theorem 名前.stmt` で始め、`:= sorry` で終わる行で閉じる
- 字下げした行は、命題の中にだけ書ける（命題を閉じた後の字下げした行から、別の宣言を始められないようにする）
-/
def challengeShape (raw code : String) : List String :=
  let rows := ((raw.splitOn "\n").zip (code.splitOn "\n")).zipIdx
  let init : Option (String × List String) × List String := (none, [])
  let (last, found) := rows.foldl (init := init) fun (cur, found) ((rawLine, line), i) =>
    match tokens line with
    | [] => (cur, found)
    | head :: rest =>
      let pos := s!"{i + 1} 行"
      let closes := (head :: rest).reverse.take 2 == ["sorry", ":="]
      if rawLine.startsWith " " || rawLine.startsWith "\t" then
        match cur with
        | some (start, lines) =>
          if closes then (none, found ++ statementProblems start (lines ++ [line])) else (some (start, lines ++ [line]), found)
        | none => (none, found ++ [s!"{pos}: 字下げした行は、命題の中にだけ書ける"])
      else
        let unclosed := if cur.isSome then [s!"{pos}: 前の命題が `:= sorry` で終わっていない"] else []
        if head == "theorem" then
          let named := match rest with
            | name :: _ => if name.endsWith ".stmt" then [] else [s!"{pos}: 命題の名前（{name}）は、`.stmt` で終える"]
            | [] => [s!"{pos}: 命題の名前が無い"]
          if closes then (none, found ++ unclosed ++ named ++ statementProblems pos [line])
          else (some (pos, [line]), found ++ unclosed ++ named)
        else (none, found ++ unclosed ++ lineProblems pos head rest)
  if last.isSome then found ++ ["最後の命題が `:= sorry` で終わっていない"] else found

/-- 1つのファイルの違反（`path` は `lean/` から見たパス） -/
def violations (path : String) (raw : String) : List String :=
  -- 直すのは1回だけにする（2回直すと、`\r\r\n` が `\n` になり、Leanの読む文面と変わる）
  let text := normalize raw
  let (code, odd) := scanText text
  let challenge := isChallenge path
  let gate := gateFiles.contains path
  let semantic := !challenge && (Str.hasSub path "/Spec/" || Str.hasSub path "/Target/")
  -- 書ける命令の一覧に無い命令（`#eval` と、`simproc` を含む命令は、下で別に調べる。命題のファイルは、行の形で調べる）
  let commands := if gate || challenge then [] else
    commandWords.filter fun w => !(allowedCommands.contains w || w == "#eval" || Str.hasSub w "simproc")
  let words := (forbiddenEverywhere ++ (if semantic then ["partial"] else [])
    ++ (if gate then [] else forbiddenOutsideGate)
    ++ (if challenge then forbiddenInChallenge else []) ++ commands).eraseDups
  -- 命題のファイルでは、命題の証明としての、行の終わりの `:= sorry` を除いてから調べる
  let scanned := if challenge then dropProofs code else code
  let found := words.filter (hasWord scanned ·)
  let parts := (forbiddenParts ++ (if gate then [] else forbiddenPartsOutsideGate)).filterMap fun (part, shown) =>
    if Str.hasSub code part then some shown else none
  -- 証明した定理の型をそのまま取り込む書き方など（命題が、文面に現れなくなる）
  let marks := if challenge && hasElabMark code then
      [s!"{path}: 名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"] else []
  -- 検査の命令を定義するファイルには、命令や項の処理を足す属性も書ける（単語として違反にした名前は、重ねて出さない）
  let attrsOk := allowedAttrs ++ (if gate then forbiddenOutsideGate else [])
  let attrs := ((attrNames code).filter fun a => !attrsOk.contains a && !found.contains a).map fun a =>
    s!"{path}: `@[{a}]` を書いてはいけない（書ける属性は、`lean/README.md` の規則にある）"
  let procs := if !gate && !toolFiles.contains path && Str.hasSub code "simproc" then
      [s!"{path}: `simproc` を含む書き方（`simproc_decl` など）を書いてはいけない（証明の道具を定義するファイルにだけ書ける）"] else []
  let evals := if hasWord code "#eval" && !path.endsWith "/Test.lean" then
      [s!"{path}: `#eval` を書いてはいけない（`Test.lean` という名前のファイルにだけ書ける）"] else []
  let imported := if !challenge && importsChallenge code then [s!"{path}: `Challenge` を取り込んではいけない"] else []
  -- ほかのライブラリ（`Lake` など）は、字句の表に単語を足し、生の文面を読む構文を持ち込む
  let foreign := ((imports code).filter fun m => !allowedImportRoots.contains ((m.splitOn ".").headD "")).map fun m =>
    s!"{path}: `{m}` を取り込んではいけない（取り込めるのは、`Init`、`Std`、`Lean` と、このライブラリのモジュールだけ）"
  let foreign := foreign ++ (if hasPrelude code then [s!"{path}: ファイルの初めに `prelude` を書いてはいけない"] else [])
  -- `#lang` の行は、Leanが読む前に取り除くので、次の行の `prelude` と取り込みが、ファイルの初めに書いたものとして効く
  let lang := if raw.startsWith "#lang" then [s!"{path}: ファイルの初めに `#lang` を書いてはいけない"] else []
  -- NULは、道具によって行の読み方が変わる（macOSのawkは、行をNULで打ち切る）
  let nul := if raw.any (· == '\x00') then [s!"{path}: NUL（U+0000）を書いてはいけない"] else []
  let shape := if challenge then (challengeShape text code).map (s!"{path}: " ++ ·) else []
  let glued := odd.map fun o => s!"{path}: {o}（文字列や注釈の範囲を、文面から決められない）"
  (found ++ parts).map (fun w => s!"{path}: `{w}` を書いてはいけない") ++ attrs ++ procs ++ evals ++ marks ++ imported ++ foreign ++ lang ++ nul
    ++ shape ++ glued

/-- `root` の下のディレクトリ `dir` にある `.lean` を集める（返すのは `root` から見たパス） -/
partial def leanFiles (root : System.FilePath) (dir : String) : IO (List String) := do
  let mut out := []
  for e in ← (root / dir).readDir do
    let path := s!"{dir}/{e.fileName}"
    if ← e.path.isDir then
      out := out ++ (← leanFiles root path)
    else if e.path.extension == some "lean" then
      out := out ++ [path]
  pure out

/-- `root` の下（`.lake` など、名前が `.` で始まるものを除く）の全ての `.lean`（返すのは `root` から見たパス） -/
def allLeanFiles (root : System.FilePath) : IO (List String) := do
  let mut out := []
  for e in ← root.readDir do
    if e.fileName.startsWith "." then continue
    if ← e.path.isDir then
      out := out ++ (← leanFiles root e.fileName)
    else if e.path.extension == some "lean" then
      out := out ++ [e.fileName]
  pure out

/-- `lakefile.toml` の値として書ける、引用符で囲んだ名前（英数字、`.`、`_`、`-` だけでできている）かどうか -/
def lakefileName (value : String) : Bool :=
  match value.toList with
  | '"' :: rest =>
    match rest.reverse with
    | '"' :: inner => !inner.isEmpty && inner.all fun c => c.isAlphanum || c == '.' || c == '_' || c == '-'
    | _ => false
  | _ => false

/--
`lakefile.toml` の1行に書ける形かどうか（`line` は、前後の空白を除いたもの。空行と注釈は、呼ぶ側で除く）。
書けるのは、`name`、`version`、`root`、`defaultTargets` と、`[[lean_lib]]`、`[[lean_exe]]` だけである。
Leanへ渡す設定（`leanOptions` など）、ソースの場所（`srcDir`）、ほかのパッケージ（`require`）を書けないようにする（エスケープで書いた設定の名前も、ここで止まる）。
-/
def lakefileLineOk (line : String) : Bool :=
  if line == "[[lean_lib]]" || line == "[[lean_exe]]" then true
  else match line.splitOn " = " with
    | [key, value] =>
      if ["name", "version", "root"].contains key then lakefileName value
      else if key == "defaultTargets" then
        match value.toList with
        | '[' :: rest =>
          match rest.reverse with
          | ']' :: inner => ((String.ofList inner.reverse).splitOn ",").all fun v => lakefileName (Str.trim v)
          | _ => false
        | _ => false
      else false
    | _ => false

/-- `lakefile.toml` に書けない行の説明 -/
def lakefileProblems (text : String) : List String :=
  (text.splitOn "\n").zipIdx.filterMap fun (line, i) =>
    let t := Str.trim line
    if t.isEmpty || t.startsWith "#" || lakefileLineOk t then none
    else some s!"lakefile.toml: {i + 1} 行: 書けない設定（`{t}`）。書けるのは、`name`、`version`、`root`、`defaultTargets` と、`[[lean_lib]]`、`[[lean_exe]]` だけ"

/-- 無ければ検査にならないファイルとディレクトリ（`lean/` でない場所で動かしたときに、1個も調べずに合格にしない） -/
def required : List String := ["CmVerify", "CmVerify.lean", "Main.lean"]

/-- モジュールの名前から、`lean/` から見たパスを作る -/
def modulePath (name : String) : String := name.replace "." "/" ++ ".lean"

/-- 検証項目のディレクトリ -/
def itemsDir : String := "CmVerify/Items"

/-- 検証項目の一覧のファイル（`scripts/lean/registry.sh` が作り、gitでは管理しない） -/
def itemsList : String := "CmVerify/Items/All.lean"

/--
ソースの全体を見て分かる違反を返す（`files` は調べるファイルで、`lean/` から見たパス）。

- 無ければ検査にならないファイルが無い
- 検証項目のディレクトリがあるのに、その一覧のファイルが無い（取得した直後には無く、検証項目のどのファイルにも届かない）
- `CmVerify/` のファイルのうち、`CmVerify.lean` から取り込みをたどっても届かないもの
- ビルドの設定（`lakefile.toml`）の、カーネルの検査を止める設定と、決めた形でない行（`lakefileLineOk`）
- 設定をLeanで書いたファイル（`lakefile.lean`。任意の処理を書けるので、置かない）
-/
def overall (root : System.FilePath) (files : List String) : IO (List String) := do
  let mut out := []
  for f in required do
    unless ← (root / f).pathExists do
      out := out ++ [s!"{f}: 無い（`lean/` で動かす）"]
  -- 一覧が無いときは、届かないファイルを全て並べずに、一覧の作り方だけを知らせる
  let listed ← if ← (root / itemsDir).isDir then (root / itemsList).pathExists else pure true
  unless listed do
    out := out ++ [s!"{itemsList}: 無い（`scripts/lean/registry.sh` で作る。gitで管理していないので、取得した直後には無い）"]
  let mut table : List (String × List String) := []
  for f in files do
    if ← (root / f).pathExists then
      table := (f, (imports (stripCommentsAndStrings (← IO.FS.readFile (root / f)))).map modulePath) :: table
  -- 1回に1つのファイルを取り出す（積む数は取り込みの数を超えないので、回数の上限が決まる）
  let mut seen : List String := []
  let mut todo := ["CmVerify.lean"]
  for _ in [0:files.length + table.foldl (· + ·.2.length) 0 + 1] do
    match todo with
    | [] => break
    | f :: rest =>
      todo := rest
      unless seen.contains f do
        seen := f :: seen
        todo := ((table.lookup f).getD []).filter (!seen.contains ·) ++ todo
  for f in files do
    if listed && f.startsWith "CmVerify/" && !seen.contains f then
      out := out ++ [s!"{f}: `CmVerify.lean` から取り込まれていない（ビルドも検査もされない）"]
  if ← (root / "lakefile.toml").pathExists then
    let text ← IO.FS.readFile (root / "lakefile.toml")
    if Str.hasSub text "skipKernelTC" then
      out := out ++ ["lakefile.toml: カーネルの検査を止める設定（`debug.skipKernelTC`）を書いてはいけない"]
    out := out ++ lakefileProblems text
  if ← (root / "lakefile.lean").pathExists then
    out := out ++ ["lakefile.lean: 置いてはいけない（ビルドの設定は `lakefile.toml` に書く）"]
  pure out

/-- `lean/` のソースを検査し、違反の一覧を返す -/
def check (root : System.FilePath) : IO (List String) := do
  let mut files := ["Main.lean", "BnfMain.lean", "CmVerify.lean", "Solution.lean", "Challenge.lean"]
  for dir in ["CmVerify", "Solution", "Challenge"] do
    if ← (root / dir).isDir then
      files := files ++ (← leanFiles root dir)
  let mut out := []
  for f in files do
    if ← (root / f).pathExists then
      out := out ++ violations f (← IO.FS.readFile (root / f))
  -- 決めた場所の外に置いた `.lean` は、調べる対象に入らないので、置けないようにする（ライブラリを足して、そこから検査の命令を差し替えられる）
  for f in ← allLeanFiles root do
    unless files.contains f do
      out := out ++ [s!"{f}: 決めた場所（`CmVerify/`、`Solution/`、`Challenge/` と、入口のファイル）の外にある（検査の対象に入らない）"]
  pure (out ++ (← overall root files))

/-- 調べたファイルの数（ディレクトリごと。合格の表示に出して、調べる場所の誤りに気づけるようにする） -/
def inventory (root : System.FilePath) : IO (List (String × Nat)) := do
  let mut out := []
  for dir in ["CmVerify", "Solution", "Challenge"] do
    let mut n := 0
    if ← (root / dir).isDir then
      n := (← leanFiles root dir).length
    out := out ++ [(dir, n)]
  pure out

end CmVerify.Meta
