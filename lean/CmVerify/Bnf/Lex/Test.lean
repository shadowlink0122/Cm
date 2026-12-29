import CmVerify.Bnf.Check

/-!
# 字句への分け方の確認

ビルドのときに、小さな文法で、字句に分けた結果を確かめる。
-/

namespace CmVerify.Bnf.Lex.Test

/-- 字句だけの文法 -/
def lexFile : String × String :=
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@skip comment ::= '//' [^\\n]*
@token keyword ::= 'if' | 'else'
@token name ::= [a-z]+
@token number ::= [0-9]+
@token text ::= '\"' [^\"]* '\"'
@token op ::= '<' | '=' | '+'
")

/-- `lex` を取り込んで、字句の規則を足す文法 -/
def moreFile : String × String :=
  ("more.bnf",
"@grammar more
@import lex
@token word ::= 'if' | 'end' | '=='
")

/-- 文法 `name` の字句解析器 -/
def lexer (name : String) : Option Lexer := (checkText [lexFile, moreFile]).lexers.lookup name

/-- 入力を字句に分ける（分けられなければ `none`） -/
def tokens (name input : String) : Option (List Token) :=
  (lexer name).bind fun lx => (lx.tokenizeString input).toOption.map (·.toList)

/-- 字句の種類と文字列 -/
def kinds (name input : String) : Option (List (String × String)) :=
  (tokens name input).map (·.map fun t => (t.kind, t.text))

/-- 字句に分けられなかった位置（分けられれば `none`） -/
def stop (name : String) (input : ByteArray) : Option LexError :=
  (lexer name).bind fun lx =>
    match lx.tokenize input with
    | .ok _ => none
    | .error e => some e

/-- 入力の `i` 番目の字句から、リテラル `text` が一致するかどうか -/
def agrees (name input : String) (i : Nat) (text : String) : Bool :=
  match lexer name with
  | some lx =>
    match lx.tokenizeString input, lx.literal text with
    | .ok ts, .ok lit => literalAt ts i lit
    | _, _ => false
  | none => false

/-- リテラルを字句に分けた結果（分けられなければ、その理由） -/
def literal (name text : String) : Option (List (String × String) ⊕ String) :=
  (lexer name).map fun lx =>
    match lx.literal text with
    | .ok ts => .inl ts
    | .error why => .inr why

-- 文法に誤りは無い
#guard (checkText [lexFile, moreFile]).problems.isEmpty

-- 最も長く一致する規則を選ぶ
#guard kinds "lex" "iffy elsewhere 12ab" == some [("name", "iffy"), ("name", "elsewhere"), ("number", "12"), ("name", "ab")]
-- 同じ長さなら、先に書いた規則を選ぶ
#guard kinds "lex" "if else" == some [("keyword", "if"), ("keyword", "else")]
-- 取り込んだ文法の規則が先になる（`if` と `end` は取り込んだ規則が選ばれ、`==` は長く一致する `word` が選ばれる）
#guard kinds "more" "if end == = =" == some [("keyword", "if"), ("name", "end"), ("word", "=="), ("op", "="), ("op", "=")]
#guard kinds "lex" "==" == some [("op", "="), ("op", "=")]

-- 読み飛ばす字句は、結果に入らない
#guard kinds "lex" " a // b c\n d " == some [("name", "a"), ("name", "d")]
#guard kinds "lex" "" == some []
#guard kinds "lex" " \n " == some []

-- 前の字句との間に、読み飛ばした字句が無いかどうか（先頭の字句は、前の字句が無いので偽）
#guard (tokens "lex" "a<<= b//c\n+").map (·.map (·.glued)) == some [false, true, true, true, false, false]

-- 行と列（列は、文字の数で数える）
#guard (tokens "lex" "if x\n  \"あい\" y\n").map (·.map fun t => (t.line, t.col)) == some [(1, 1), (1, 4), (2, 3), (2, 8)]
-- 字句の中に改行があるときは、その後ろの字句の行が進む
#guard (tokens "lex" "\"a\nb\" x").map (·.map fun t => (t.kind, t.line, t.col)) == some [("text", 1, 1), ("name", 2, 4)]
-- 否定の集合は、ASCIIでない文字（UTF-8の全てのバイト）にも一致する
#guard kinds "lex" "\"é😀\"" == some [("text", "\"é😀\"")]

-- どの規則にも一致しない位置は、行、列、文字と一緒に返す
#guard stop "lex" "if ?".toUTF8 == some { offset := 3, line := 1, col := 4, char := "`?`（U+003F）" }
#guard stop "lex" "x\n  é".toUTF8 == some { offset := 4, line := 2, col := 3, char := "`é`（U+00E9）" }
#guard stop "lex" "\"あ\" A".toUTF8 == some { offset := 6, line := 1, col := 5, char := "`A`（U+0041）" }
-- 制御文字は、番号だけを返す
#guard stop "lex" "a\x01".toUTF8 == some { offset := 1, line := 1, col := 2, char := "U+0001" }
-- UTF-8として読めないバイトは、バイトの値を返す
#guard stop "lex" (ByteArray.mk #[0x61, 0x20, 0xFF]) == some { offset := 2, line := 1, col := 3, char := "バイト 0xFF" }
-- 閉じていない字句は、始まりの位置で止まる
#guard stop "lex" "a \"bc".toUTF8 == some { offset := 2, line := 1, col := 3, char := "`\"`（U+0022）" }
#guard stop "lex" "a b".toUTF8 == none

-- 構文の規則のリテラルは、同じ字句の規則で、1つ以上の字句に分ける
#guard literal "lex" "<=" == some (.inl [("op", "<"), ("op", "=")])
#guard literal "lex" "if" == some (.inl [("keyword", "if")])
#guard literal "more" "==" == some (.inl [("word", "==")])
-- 読み飛ばす字句を含むリテラルと、字句にならないリテラルは、分けられない
#guard literal "lex" "a b" == some (.inr "読み飛ばす字句（space）を含む")
#guard literal "lex" "a?" == some (.inr "`?`（U+003F）に一致する字句の規則が無い")

-- 入力の側では、種類と文字列が同じで、2つ目からの字句が前の字句とくっついているときに一致する
#guard agrees "lex" "a<=b" 1 "<="
#guard agrees "lex" "a <= b" 1 "<="
#guard !agrees "lex" "a< =b" 1 "<="
#guard !agrees "lex" "a<" 1 "<="
-- 予約語のリテラルは、予約語の字句に一致し、同じ文字で始まる識別子には一致しない
#guard agrees "lex" "x if" 1 "if"
#guard !agrees "lex" "x iffy" 1 "if"

end CmVerify.Bnf.Lex.Test
