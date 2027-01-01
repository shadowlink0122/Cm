import CmVerify.Bnf.Automaton
import CmVerify.Bnf.Grammar

/-!
# 字句への分け方

文法の字句の規則（`@token`、`@skip`、`@fragment`）から字句解析器を作り、入力を字句に分ける。

- 入力の先頭から、`@token` と `@skip` の全ての規則のうち、最も長く一致するものを選ぶ
- 同じ長さなら、先に書かれた規則を選ぶ（取り込んだ文法の規則が先）
- どの規則にも一致しない位置は誤りにして、行、列、その文字を返す
- 入力はUTF-8のバイトの並びとして読み、列は文字の数で数える
-/

namespace CmVerify.Bnf

/-- リテラルや集合の中の文字を、UTF-8のバイトの並びにする -/
def utf8 (s : String) : List Nat := s.toUTF8.toList.map (·.toNat)

mutual
  /-- 字句の規則の式を正規表現にする（`table` は、部品の名前から正規表現への対応。無い名前があれば `none`） -/
  def Expr.toRegex (table : List (String × Regex)) : Expr → Option Regex
    | .lit text _ => some (Regex.ofBytes (utf8 text))
    | .cls negated ranges _ =>
      let s := ranges.foldl (fun acc (lo, hi) => acc.union (ByteSet.range lo.toNat hi.toNat)) ByteSet.empty
      some (.set (if negated then s.negate else s))
    | .ref name _ => table.lookup name
    | .seq xs => Expr.seqRegex table xs
    | .alt xs => Expr.altRegex table xs
    | .star x => (x.toRegex table).map .star
    | .plus x => (x.toRegex table).map .plus
    | .opt x => (x.toRegex table).map (.alt · .eps)
  /-- 式の並びを、順に一致する正規表現にする -/
  def Expr.seqRegex (table : List (String × Regex)) : List Expr → Option Regex
    | [] => some .eps
    | x :: xs =>
      match x.toRegex table, Expr.seqRegex table xs with
      | some a, some .eps => some a
      | some a, some b => some (.seq a b)
      | _, _ => none
  /-- 式の並びを、どれかに一致する正規表現にする -/
  def Expr.altRegex (table : List (String × Regex)) : List Expr → Option Regex
    | [] => none
    | [x] => x.toRegex table
    | x :: xs =>
      match x.toRegex table, Expr.altRegex table xs with
      | some a, some b => some (.alt a b)
      | _, _ => none
end

/-- 規則の右辺（選択肢のどれか）の正規表現 -/
def Rule.toRegex (table : List (String × Regex)) (r : Rule) : Option Regex :=
  Expr.altRegex table (r.alts.map (·.body))

/--
部品（`@fragment`）の正規表現を求める。
ほかの部品を使う部品は、使う部品が先に求まるまで待つので、規則の数だけ繰り返す（再帰した部品は、求まらずに残る）。
-/
def fragmentTable (rules : List Rule) : List (String × Regex) :=
  let fragments := rules.filter (·.kind == .fragment)
  (List.range fragments.length).foldl (init := []) fun table _ =>
    fragments.foldl (init := table) fun table r =>
      if (table.lookup r.name).isSome then table
      else match r.toRegex table with
        | some x => table ++ [(r.name, x)]
        | none => table

/-- 字句解析器 -/
structure Lexer where
  /-- 字句の規則の名前（選ぶときの優先の順） -/
  names : Array String
  /-- 規則ごとの、読み飛ばすかどうか -/
  skips : Array Bool
  dfa : Dfa
  deriving Inhabited

/-- 字句に分けられなかった位置 -/
structure LexError where
  /-- 先頭からのバイトの数 -/
  offset : Nat
  line : Nat
  col : Nat
  /-- その位置の文字の説明 -/
  char : String
  deriving Repr, BEq, Inhabited

/-- 行と列（どちらも1から）を、バイトの並びの分だけ進める。列は文字の数で数える（UTF-8の続きのバイトは数えない） -/
def advance (bytes : ByteArray) (start stop : Nat) (line col : Nat) : Nat × Nat :=
  let rec go : Nat → Nat → Nat → Nat → Nat × Nat
    | 0, _, line, col => (line, col)
    | fuel + 1, i, line, col =>
      if i < stop then
        let b := bytes[i]!
        if b == 10 then go fuel (i + 1) (line + 1) 1
        else if b &&& 0xC0 == 0x80 then go fuel (i + 1) line col
        else go fuel (i + 1) line (col + 1)
      else (line, col)
  go (stop - start + 1) start line col

/-- 16進の表記（`width` 桁まで `0` で埋める） -/
def hex (n width : Nat) : String :=
  let digits := (Nat.toDigits 16 n).map Char.toUpper
  String.ofList (List.replicate (width - digits.length) '0' ++ digits)

/-- バイトの並びを文字列にする（UTF-8として読めないバイトは `\xHH` の形にする） -/
def textOf (bytes : ByteArray) : String :=
  match String.fromUTF8? bytes with
  | some s => s
  | none => String.join (bytes.toList.map fun b =>
    if b < 0x80 then String.singleton (Char.ofNat b.toNat) else s!"\\x{hex b.toNat 2}")

/-- 位置 `pos` の文字の説明（文字とコードポイント。UTF-8として読めなければ、バイトの値） -/
def describeAt (bytes : ByteArray) (pos : Nat) : String :=
  let decoded := [1, 2, 3, 4].findSome? fun n =>
    if pos + n ≤ bytes.size then (String.fromUTF8? (bytes.extract pos (pos + n))).bind (·.toList.head?) else none
  match decoded with
  | some c =>
    let code := s!"U+{hex c.toNat 4}"
    if c.toNat < 0x20 || c.toNat == 0x7F then code else s!"`{c}`（{code}）"
  | none => s!"バイト 0x{hex bytes[pos]!.toNat 2}"

namespace Lexer

/--
字句の規則から字句解析器を作る。
規則は、優先の順（取り込んだ文法の規則が先、その中では書かれた順）に渡す。
-/
def ofRules (rules : List Rule) : Except String Lexer := do
  let table := fragmentTable rules
  let lexical := rules.filter fun r => r.kind == .token || r.kind == .skip
  let regexes ← lexical.mapM fun r =>
    match r.toRegex table with
    | some x => pure x
    | none => throw s!"字句の規則 {r.name} を正規表現にできない（未定義の規則か、再帰した部品を使っている）"
  match Dfa.make regexes with
  | some dfa => pure { names := (lexical.map (·.name)).toArray, skips := (lexical.map (·.kind == .skip)).toArray, dfa }
  | none => throw "字句の規則が大きすぎて、オートマトンを作れない"

/-- 位置 `pos` で字句に分けられなかったときの誤り -/
def errorAt (bytes : ByteArray) (pos : Nat) : LexError :=
  let (line, col) := advance bytes 0 pos 1 1
  { offset := pos, line, col, char := describeAt bytes pos }

/-- 入力を字句に分ける（読み飛ばす字句は、結果に入れない） -/
def tokenize (lx : Lexer) (bytes : ByteArray) : Except LexError (Array Token) :=
  let (found, stopped) := lx.dfa.lexemes bytes
  match stopped with
  | some pos => .error (errorAt bytes pos)
  | none =>
    let (out, _) := found.foldl (init := ((#[] : Array Token), (1, 1, false))) fun (out, line, col, glued) x =>
      let (line2, col2) := advance bytes x.start x.stop line col
      if lx.skips[x.rule]! then (out, line2, col2, false)
      else
        let token : Token := { kind := lx.names[x.rule]!, text := textOf (bytes.extract x.start x.stop), line, col, glued }
        (out.push token, line2, col2, true)
    .ok out

/-- 文字列を字句に分ける -/
def tokenizeString (lx : Lexer) (s : String) : Except LexError (Array Token) := lx.tokenize s.toUTF8

/--
構文の規則のリテラルを字句に分ける。
読み飛ばす字句を挟まずに、1つ以上の字句に分けられたときだけ、字句の種類と文字列の並びを返す。
-/
def literal (lx : Lexer) (text : String) : Except String (List (String × String)) :=
  let bytes := text.toUTF8
  let (found, stopped) := lx.dfa.lexemes bytes
  match stopped with
  | some pos => .error s!"{describeAt bytes pos}に一致する字句の規則が無い"
  | none =>
    match found.find? fun x => lx.skips[x.rule]! with
    | some x => .error s!"読み飛ばす字句（{lx.names[x.rule]!}）を含む"
    | none =>
      if found.isEmpty then .error "字句が1つも無い"
      else .ok (found.toList.map fun x => (lx.names[x.rule]!, textOf (bytes.extract x.start x.stop)))

end Lexer

/--
字句の並び `tokens` の `i` 番目から、リテラルを分けた字句の並び `lit`（`Lexer.literal` の結果）が一致するかどうか。
種類と文字列が同じで、2つ目からの字句が前の字句とくっついているときに一致する（`'>>'` は、くっついた2つの `>` に一致する）。
-/
def literalAt (tokens : Array Token) (i : Nat) (lit : List (String × String)) : Bool :=
  !lit.isEmpty && lit.zipIdx.all fun ((kind, text), k) =>
    match tokens[i + k]? with
    | some t => t.kind == kind && t.text == text && (k == 0 || t.glued)
    | none => false

end CmVerify.Bnf
