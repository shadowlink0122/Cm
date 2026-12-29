import CmVerify.Bnf.Grammar
import CmVerify.Str

/-!
# BNFのファイルの読み込み

`docs/bnf/` の1つのファイルを読み、文法と、書式の誤りを返す。

- 規則と指示は、行の先頭から書く。字下げした行は、前の規則の続きとして読む
- `#` から行末までは注釈で、`'x'` と `[ ]` の中の `#` は注釈にしない
- 書式の誤りは、見つけた行と一緒に全て返す（1つ見つけても、残りを読み続ける）
-/

namespace CmVerify.Bnf.Read

/-- 書式の字句 -/
inductive Tok where
  /-- 規則や文法の名前（`.` を含むことがある） -/
  | name (s : String)
  /-- `@名前`（指示か、選択肢の名前） -/
  | directive (s : String)
  | define
  | bar
  | star
  | plus
  | quest
  | lparen
  | rparen
  | lit (s : String)
  | cls (negated : Bool) (ranges : List (Char × Char))
  deriving Repr, BEq, Inhabited

/-- 書式の字句と、その位置 -/
structure Piece where
  tok : Tok
  line : Nat
  col : Nat
  deriving Repr, Inhabited

/-- 指示の名前 -/
def directives : List String := ["grammar", "import", "start", "token", "skip", "fragment", "extend", "reject"]

def isNameStart (c : Char) : Bool := c.isAlpha || c == '_'

def isNameChar (c : Char) : Bool := c.isAlphanum || c == '_'

/-- `'x'` の中のエスケープ -/
def litEscape : Char → Option Char
  | '\'' => some '\''
  | '\\' => some '\\'
  | 'n' => some '\n'
  | 't' => some '\t'
  | 'r' => some '\r'
  | _ => none

/-- `[ ]` の中のエスケープ -/
def clsEscape : Char → Option Char
  | ']' => some ']'
  | '\\' => some '\\'
  | '-' => some '-'
  | '^' => some '^'
  | 'n' => some '\n'
  | 't' => some '\t'
  | 'r' => some '\r'
  | _ => none

/--
リテラルの中身を読む（開く `'` の次から）。
返すのは、中身か誤りの種類、残りの文字、読んだ文字の数である。
-/
def scanLit (cs : List Char) (acc : List Char := []) (n : Nat := 0) (bad : Bool := false) :
    Except Kind String × List Char × Nat :=
  match cs with
  | [] => (.error .unclosedLiteral, [], n)
  | '\n' :: _ => (.error .unclosedLiteral, cs, n)
  | '\'' :: rest => (if bad then .error .badEscape else .ok (String.ofList acc.reverse), rest, n + 1)
  | '\\' :: '\n' :: rest => (.error .unclosedLiteral, '\n' :: rest, n + 1)
  | '\\' :: c :: rest =>
    match litEscape c with
    | some x => scanLit rest (x :: acc) (n + 2) bad
    | none => scanLit rest acc (n + 2) true
  | c :: rest => scanLit rest (c :: acc) (n + 1) bad

/--
文字の集合の中身を、閉じる `]` まで取り出す（開く `[` の次から）。
返すのは、中身（文字と、エスケープしたかどうか）か誤りの種類、残りの文字、読んだ文字の数である。
-/
def scanCls (cs : List Char) (acc : List (Char × Bool) := []) (n : Nat := 0) (bad : Bool := false) :
    Except Kind (List (Char × Bool)) × List Char × Nat :=
  match cs with
  | [] => (.error .unclosedClass, [], n)
  | '\n' :: _ => (.error .unclosedClass, cs, n)
  | ']' :: rest => (if bad then .error .badEscape else .ok acc.reverse, rest, n + 1)
  | '\\' :: '\n' :: rest => (.error .unclosedClass, '\n' :: rest, n + 1)
  | '\\' :: c :: rest =>
    match clsEscape c with
    | some x => scanCls rest ((x, true) :: acc) (n + 2) bad
    | none => scanCls rest acc (n + 2) true
  | c :: rest => scanCls rest ((c, false) :: acc) (n + 1) bad

/-- 集合の中身を範囲の並びにする（エスケープしていない `-` は、両側に文字のある範囲にしか書けない） -/
def ranges : List (Char × Bool) → Option (List (Char × Char))
  | [] => some []
  | ('-', false) :: _ => none
  | (lo, _) :: ('-', false) :: (hi, escaped) :: rest =>
    if (hi == '-' && !escaped) || hi < lo then none else (ranges rest).map ((lo, hi) :: ·)
  | (c, _) :: rest => (ranges rest).map ((c, c) :: ·)

/-- 集合の中身を読む（先頭の、エスケープしていない `^` は否定） -/
def classOf (items : List (Char × Bool)) : Except String (Bool × List (Char × Char)) :=
  let (negated, items) := match items with
    | ('^', false) :: rest => (true, rest)
    | _ => (false, items)
  if items.isEmpty then .error "文字の集合が空である"
  else if items.any (fun (c, _) => c.toNat > 127) then
    .error "文字の集合に書けるのは、ASCIIの文字だけである（否定の集合は、ASCIIでないバイトを全て含む）"
  else match ranges items with
    | some rs => .ok (negated, rs)
    | none => .error "文字の集合の `-` は、`a-z` の形の範囲にしか書けない（`-` そのものは `\\-` と書き、範囲は小さい方を先に書く）"

/-- 誤りを足す -/
def note (ps : Array Problem) (kind : Kind) (file : String) (line : Nat) (message : String) : Array Problem :=
  ps.push { kind, file, line, message }

/--
ファイルの中身を、書式の字句に分ける。
`fuel` は残りの文字の数より大きければよい（1回に1文字以上進む）。
-/
def scan (file : String) : Nat → List Char → Nat → Nat → Array Piece → Array Problem → Array Piece × Array Problem
  | 0, _, _, _, out, ps => (out, ps)
  | fuel + 1, cs, line, col, out, ps =>
    let emit := fun (t : Tok) (rest : List Char) (n : Nat) =>
      scan file fuel rest line (col + n) (out.push { tok := t, line, col }) ps
    -- 読めなかったリテラルや集合は、誤りを足し、代わりの字句を置いて読み進める（「選択肢が空」などの、続きの誤りを出さないため）
    let broken := fun (rest : List Char) (n : Nat) (kind : Kind) (message : String) =>
      scan file fuel rest line (col + n) (out.push { tok := .lit "?", line, col }) (note ps kind file line message)
    match cs with
    | [] => (out, ps)
    | '\n' :: rest => scan file fuel rest (line + 1) 1 out ps
    | '#' :: rest => scan file fuel (rest.dropWhile (· != '\n')) line col out ps
    | ':' :: ':' :: '=' :: rest => emit .define rest 3
    | '|' :: rest => emit .bar rest 1
    | '*' :: rest => emit .star rest 1
    | '+' :: rest => emit .plus rest 1
    | '?' :: rest => emit .quest rest 1
    | '(' :: rest => emit .lparen rest 1
    | ')' :: rest => emit .rparen rest 1
    | '\'' :: rest =>
      match scanLit rest with
      | (.ok s, rest, n) =>
        if s.isEmpty then broken rest (n + 1) .emptyLiteral "空のリテラル `''` は書けない"
        else emit (.lit s) rest (n + 1)
      | (.error .unclosedLiteral, rest, n) => broken rest (n + 1) .unclosedLiteral "`'` が閉じていない（リテラルは1行に書く）"
      | (.error k, rest, n) =>
        broken rest (n + 1) k "リテラルの中の知らないエスケープ（書けるのは `\\'`、`\\\\`、`\\n`、`\\t`、`\\r`）"
    | '[' :: rest =>
      match scanCls rest with
      | (.ok items, rest, n) =>
        match classOf items with
        | .ok (negated, rs) => emit (.cls negated rs) rest (n + 1)
        | .error m => broken rest (n + 1) .badClass m
      | (.error .unclosedClass, rest, n) => broken rest (n + 1) .unclosedClass "`[` が閉じていない（文字の集合は1行に書く）"
      | (.error k, rest, n) =>
        broken rest (n + 1) k "文字の集合の中の知らないエスケープ（書けるのは `\\]`、`\\\\`、`\\-`、`\\^`、`\\n`、`\\t`、`\\r`）"
    | '@' :: rest =>
      let word := rest.takeWhile isNameChar
      if word.isEmpty || !(word.head?.map isNameStart).getD false then
        scan file fuel rest line (col + 1) out (note ps .badDirective file line "`@` の後に名前が無い")
      else emit (.directive (String.ofList word)) (rest.drop word.length) (word.length + 1)
    | c :: rest =>
      if c == ' ' || c == '\t' || c == '\r' then scan file fuel rest line (col + 1) out ps
      else if isNameStart c then
        let word := cs.takeWhile fun x => isNameChar x || x == '.'
        emit (.name (String.ofList word)) (cs.drop word.length) word.length
      else scan file fuel rest line (col + 1) out (note ps .unknownChar file line s!"読めない文字 `{c}`")

/-- 開いている `( )` -/
structure Frame where
  /-- `(` の行 -/
  line : Nat
  /-- 済んだ選択肢（逆順） -/
  done : List Expr := []
  /-- 今の並び（逆順） -/
  cur : List Expr := []

/-- 規則の右辺を読んでいる途中の状態 -/
structure Body where
  file : String
  /-- 開いている `( )`（内側が先） -/
  frames : List Frame := []
  /-- 済んだ選択肢（逆順） -/
  alts : List Alt := []
  /-- 今の選択肢の名前 -/
  name : Option String := none
  /-- 今の選択肢の、最初の字句の行 -/
  first : Option Nat := none
  /-- 今の並び（逆順） -/
  cur : List Expr := []
  /-- 直前の字句の行 -/
  last : Nat
  problems : Array Problem := #[]

def mkSeq : List Expr → Expr
  | [e] => e
  | es => .seq es

def mkAlt : List Expr → Expr
  | [e] => e
  | es => .alt es

namespace Body

def bad (b : Body) (kind : Kind) (line : Nat) (message : String) : Body :=
  { b with problems := note b.problems kind b.file line message }

/-- 今の並びに式を足す -/
def push (b : Body) (e : Expr) (line : Nat) : Body :=
  match b.frames with
  | f :: fs => { b with frames := { f with cur := e :: f.cur } :: fs }
  | [] => { b with cur := e :: b.cur, first := b.first <|> some line }

/-- 直前の式に `*`、`+`、`?` を付ける -/
def wrap (b : Body) (f : Expr → Expr) (sign : String) (line : Nat) : Body :=
  let missing := b.bad .danglingOperator line s!"`{sign}` の前に、繰り返す対象が無い"
  match b.frames with
  | fr :: fs =>
    match fr.cur with
    | e :: es => { b with frames := { fr with cur := f e :: es } :: fs }
    | [] => missing
  | [] =>
    match b.cur with
    | e :: es => { b with cur := f e :: es }
    | [] => missing

/-- 今の選択肢を終える（`line` は、空の選択肢を報告する行） -/
def close (b : Body) (line : Nat) : Body :=
  if b.cur.isEmpty then
    { b.bad .emptyAlternative line "選択肢が空である" with name := none, first := none }
  else
    let a : Alt := { name := b.name, body := mkSeq b.cur.reverse, file := b.file, line := b.first.getD line }
    { b with alts := a :: b.alts, name := none, first := none, cur := [] }

/-- 字句を1つ読む -/
def step (b : Body) (p : Piece) : Body :=
  let b := { b with last := p.line }
  match p.tok with
  | .name n =>
    if n.contains '.' then b.bad .badName p.line s!"規則の名前に `.` は使えない: {n}"
    else b.push (.ref n p.line) p.line
  | .lit s => b.push (.lit s p.line) p.line
  | .cls negated rs => b.push (.cls negated rs p.line) p.line
  | .star => b.wrap .star "*" p.line
  | .plus => b.wrap .plus "+" p.line
  | .quest => b.wrap .opt "?" p.line
  | .lparen =>
    let b := if b.frames.isEmpty then { b with first := b.first <|> some p.line } else b
    { b with frames := { line := p.line } :: b.frames }
  | .rparen =>
    match b.frames with
    | [] => b.bad .strayParen p.line "対応する `(` の無い `)` がある"
    | f :: fs =>
      let b := if f.cur.isEmpty then b.bad .emptyAlternative p.line "`( )` の中の選択肢が空である" else b
      ({ b with frames := fs }).push (mkAlt (mkSeq f.cur.reverse :: f.done).reverse) p.line
  | .bar =>
    match b.frames with
    | f :: fs =>
      let b := if f.cur.isEmpty then b.bad .emptyAlternative p.line "`( )` の中の選択肢が空である" else b
      { b with frames := { f with done := mkSeq f.cur.reverse :: f.done, cur := [] } :: fs }
    | [] => b.close p.line
  | .directive n =>
    if !b.frames.isEmpty then b.bad .nameInGroup p.line s!"`( )` の中の選択肢には、名前を付けられない: @{n}"
    else if directives.contains n then b.bad .misplacedName p.line s!"指示は、行の先頭から書く: @{n}"
    else if !b.cur.isEmpty || b.name.isSome then
      b.bad .misplacedName p.line s!"選択肢の名前は、選択肢の先頭に1つだけ書く: @{n}"
    else { b with name := some n, first := some p.line }
  | .define => b.bad .defineInBody p.line "規則の途中に `::=` がある（新しい規則は、行の先頭から書く）"

/-- 右辺の終わりの処理をして、選択肢と誤りを返す -/
def finish (b : Body) : List Alt × Array Problem :=
  if b.frames.isEmpty then
    let b := b.close b.last
    (b.alts.reverse, b.problems)
  else
    let ps := b.frames.foldl (init := b.problems) fun ps f => note ps .unclosedParen b.file f.line "`(` が閉じていない"
    (b.alts.reverse, ps)

end Body

/-- 規則の右辺を読む（`line` は規則の行） -/
def body (file : String) (line : Nat) (ps : List Piece) : List Alt × Array Problem :=
  (ps.foldl Body.step { file, last := line }).finish

/-- ファイルを読んでいる途中の状態 -/
structure State where
  file : String
  /-- `@grammar` に書いた名前と行 -/
  declared : Option (String × Nat) := none
  /-- 読んだ規則と指示の数 -/
  seen : Nat := 0
  imports : List (String × Nat) := []
  start : Option (String × Nat) := none
  rules : List Rule := []
  extensions : List Extend := []
  rejects : List Reject := []
  problems : Array Problem := #[]

namespace State

def bad (s : State) (kind : Kind) (line : Nat) (message : String) : State :=
  { s with problems := note s.problems kind s.file line message }

/-- 規則を足す（同じ名前の規則が既にあれば誤り） -/
def addRule (s : State) (kind : RuleKind) (name : String) (line : Nat) (rest : List Piece) : State :=
  let (alts, ps) := body s.file line rest
  let s := { s with problems := s.problems ++ ps }
  if name.contains '.' then s.bad .badName line s!"規則の名前に `.` は使えない: {name}"
  else match s.rules.find? (·.name == name) with
    | some r => s.bad .duplicateRule line s!"規則 {name} を2回定義している（1回目は {r.line} 行）"
    | none => { s with rules := s.rules ++ [{ kind, name, alts, file := s.file, line }] }

/-- 行の先頭から始まる、ひとまとまりの字句を読む -/
def statement (s : State) (ps : List Piece) : State :=
  match ps with
  | [] => s
  | p :: rest =>
    let line := p.line
    let s := { s with seen := s.seen + 1 }
    let lexical := fun (kind : RuleKind) (word : String) =>
      match rest with
      | { tok := .name n, .. } :: { tok := .define, .. } :: rest => s.addRule kind n line rest
      | _ => s.bad .missingDefine line s!"`@{word}` の後は、`規則 ::= …` の形で書く"
    match p.tok with
    | .directive "grammar" =>
      match rest with
      | [{ tok := .name n, .. }] =>
        if s.declared.isSome then s.bad .grammarNotFirst line "`@grammar` は、ファイルに1回だけ書く"
        else if s.seen > 1 then
          { s.bad .grammarNotFirst line "`@grammar` は、ファイルの先頭（注釈と空行を除く）に書く" with declared := some (n, line) }
        else { s with declared := some (n, line) }
      | _ => s.bad .badDirective line "`@grammar` の後には、文法の名前を1つ書く"
    | .directive "import" =>
      match rest with
      | [{ tok := .name n, .. }] => { s with imports := s.imports ++ [(n, line)] }
      | _ => s.bad .badDirective line "`@import` の後には、文法の名前を1つ書く"
    | .directive "start" =>
      match rest with
      | [{ tok := .name n, .. }] =>
        if n.contains '.' then s.bad .badName line s!"規則の名前に `.` は使えない: {n}"
        else if s.start.isSome then s.bad .duplicateStart line "`@start` は、ファイルに1回だけ書く"
        else { s with start := some (n, line) }
      | _ => s.bad .badDirective line "`@start` の後には、規則の名前を1つ書く"
    | .directive "token" => lexical .token "token"
    | .directive "skip" => lexical .skip "skip"
    | .directive "fragment" => lexical .fragment "fragment"
    | .directive "extend" =>
      match rest with
      | { tok := .name n, .. } :: { tok := .define, .. } :: rest =>
        let (alts, ps) := body s.file line rest
        let s := { s with problems := s.problems ++ ps }
        if n.contains '.' then s.bad .badName line s!"規則の名前に `.` は使えない: {n}"
        else { s with extensions := s.extensions ++ [{ rule := n, alts := alts.map ({ · with extended := true }), line }] }
      | _ => s.bad .missingDefine line "`@extend` の後は、`規則 ::= …` の形で書く"
    | .directive "reject" =>
      match rest with
      | [{ tok := .name target, .. }, { tok := .name diag, .. }] =>
        match target.splitOn ".", diag.contains '.' with
        | [rule, alt], false =>
          if rule.isEmpty || alt.isEmpty then s.bad .badDirective line "`@reject` の後は、`規則.名前 診断` の形で書く"
          else { s with rejects := s.rejects ++ [{ rule, alt, diag, line }] }
        | _, _ => s.bad .badDirective line "`@reject` の後は、`規則.名前 診断` の形で書く"
      | _ => s.bad .badDirective line "`@reject` の後は、`規則.名前 診断` の形で書く"
    | .directive d => s.bad .unknownDirective line s!"知らない指示: @{d}"
    | .name n =>
      match rest with
      | { tok := .define, .. } :: rest => s.addRule .rule n line rest
      | _ => s.bad .missingDefine line s!"規則 {n} に `::=` が無い（規則の続きの行は、字下げして書く）"
    | _ => s.bad .badLineStart line "行の先頭に書けるのは、規則の名前と指示だけである（規則の続きの行は、字下げして書く）"

end State

/-- パスから決まる文法の名前（`common/lexical.bnf` なら `common.lexical`） -/
def nameOf (file : String) : String :=
  let stem := if file.endsWith ".bnf" then Str.dropLast file 4 else file
  ".".intercalate (stem.splitOn "/")

/-- パスの中の、`.` を含むディレクトリやファイルの名前（終わりの `.bnf` は除く） -/
def dotted (file : String) : List String :=
  let stem := if file.endsWith ".bnf" then Str.dropLast file 4 else file
  (stem.splitOn "/").filter (·.contains '.')

/-- 1つのファイルを読み、文法と、書式の誤りを返す -/
def read (file : String) (text : String) : Grammar × List Problem :=
  let cs := text.toList
  let (pieces, ps) := scan file (cs.length + 1) cs 1 1 #[] #[]
  -- 行の先頭から始まる字句ごとに分ける（先頭の、字下げした字句だけの集まりは `orphans`）
  let (orphans, groups) := pieces.toList.foldr (init := (([] : List Piece), ([] : List (List Piece)))) fun p (cur, groups) =>
    if p.col == 1 then ([], (p :: cur) :: groups) else (p :: cur, groups)
  let s : State := { file, problems := ps }
  let s := match orphans with
    | p :: _ => s.bad .badLineStart p.line "規則と指示は、行の先頭から書く"
    | [] => s
  let s := groups.foldl State.statement s
  let name := nameOf file
  -- 名前に `.` があると、別のパスのファイルと、文法の名前が同じになりうる（`a.b.bnf` と `a/b.bnf`）
  let s := match dotted file with
    | part :: _ => s.bad .badName 1 s!"文法のファイルやディレクトリの名前に `.` は使えない（文法の名前の区切りと紛れる）: {part}"
    | [] => s
  let s := match s.declared with
    | none => s.bad .missingGrammar 1 s!"`@grammar` が無い（ファイルの先頭に `@grammar {name}` と書く）"
    | some (n, line) =>
      if n == name then s
      else s.bad .nameMismatch line s!"`@grammar` の名前 {n} が、パスから決まる名前 {name} と違う"
  ({ name, file, imports := s.imports, start := s.start, rules := s.rules, extensions := s.extensions, rejects := s.rejects },
    s.problems.toList)

end CmVerify.Bnf.Read
