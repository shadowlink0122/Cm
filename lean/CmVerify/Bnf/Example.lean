import CmVerify.Bnf.Lex

/-!
# 字句の文法の例

`common.lexical` で字句に分けた結果を、決めておく入力である。
コーパスに現れない形（ブロックの注釈など）と、字句の境目が紛らわしい形を、`cmbnf check` が毎回確かめる。

結果は、実装の字句解析が出す字句と比べて決めた。
実装と違うものには、その旨を書いてある（`docs/bnf/common/limits.md` の「表せないもの（字句）」に挙げたものだけである）。
-/

namespace CmVerify.Bnf

/-- 字句に分けた結果 -/
inductive Split where
  /-- 字句の種類と文字列の並び -/
  | tokens (found : List (String × String))
  /-- 字句に分けられずに止まる位置 -/
  | stop (line col : Nat)
  deriving BEq, Repr, Inhabited

/-- 入力と、字句に分けた結果 -/
structure Example where
  input : String
  expect : Split

namespace Example

/-- 字句に分けられる入力 -/
def ok (input : String) (tokens : List (String × String)) : Example := { input, expect := .tokens tokens }

/-- 字句に分けられない入力（`line` と `col` は、止まる位置） -/
def no (input : String) (line col : Nat) : Example := { input, expect := .stop line col }

def kw (s : String) : String × String := ("keyword", s)
def id (s : String) : String × String := ("identifier", s)
def int (s : String) : String × String := ("integer_literal", s)
def mask (s : String) : String × String := ("masked_binary_literal", s)
def float (s : String) : String × String := ("float_literal", s)
def char (s : String) : String × String := ("char_literal", s)
def str (s : String) : String × String := ("string_literal", s)

/-- 1文字ずつの記号の並び -/
def puncts (s : String) : List (String × String) := s.toList.map fun c => ("punct", c.toString)

/-- 空白で区切った字句が、全て同じ種類になる入力 -/
def each (kind : String → String × String) (input : String) : Example :=
  ok input (((input.splitOn " ").filter (· != "")).map kind)

/-- 例の全て -/
def all : List Example := [
  -- 空白と注釈
  ok "" [],
  ok " \t\r\n" [],
  ok "a // c\nb" [id "a", id "b"],
  ok "// c" [],
  ok "a //c\r\nb" [id "a", id "b"],
  ok "a\rb" [id "a", id "b"],
  ok "a /* c */ b" [id "a", id "b"],
  ok "/**/a/***/b/* * / */c/*\n*/d" [id "a", id "b", id "c", id "d"],
  -- ブロックの注釈は入れ子にならない
  ok "a /* x /* y */ b */" ([id "a", id "b"] ++ puncts "*/"),
  -- 閉じていない注釈は、注釈にならない（実装は、ファイルの終わりまでを注釈にする）
  ok "a /* b" ([id "a"] ++ puncts "/*" ++ [id "b"]),
  ok "a /*/ b" ([id "a"] ++ puncts "/*/" ++ [id "b"]),
  -- 予約語と識別子
  ok "if iff _if If int8 self __sizeof__ x1_y _" [kw "if", id "iff", id "_if", id "If", id "int8", kw "self", kw "__sizeof__", id "x1_y", id "_"],
  -- SystemVerilogのときだけの予約語は、識別子になる
  each id "posedge negedge wire reg always always_ff always_comb always_latch assign initial bit",
  no "é" 1 1,
  no "a é" 1 3,
  no "a$b" 1 2,
  no "\\" 1 1,
  no "a\n \x00" 2 2,
  no "\t\x0b" 1 2,
  no "\ufeffint" 1 1,
  -- 整数
  each int "0 007 1_000 1_0_0 18446744073709551615",
  -- 値の範囲は表せない（実装は、64ビットを超える整数と、大きすぎる浮動小数点数を、例外で止める）
  ok "18446744073709551616 1e999" [int "18446744073709551616", float "1e999"],
  ok "1_ 1__0 _1" [int "1", id "_", int "1", id "__0", id "_1"],
  each int "0x1F 0XfF 0x_1_f 0x",
  ok "0x1__2 0xG" [int "0x1", id "__2", int "0x", id "G"],
  each int "0o17 0O7 0o_7",
  each int "0b101 0B1 0b_1_0",
  each mask "0b1?0 0b? 0B_? 0b?_1",
  -- 桁の無い `0o` と `0b` は、`0` と識別子になる（実装は、例外で止まる）
  ok "0o8 0b2 0b" [int "0", id "o8", int "0", id "b2", int "0", id "b"],
  ok "123abc 0x1.5 0b1e1" [int "123", id "abc", int "0x1", ("punct", "."), int "5", int "0b1", id "e1"],
  each int "0x1e5 0xe",
  -- 幅の付いた整数
  each int "8'd170 4'b1010 16'hFFFF 8'D5 8'HfF 65535'd1",
  ok "16'hFF_FF 8'd5'a'" [int "16'hFF", id "_FF", int "8'd5", char "'a'"],
  -- 幅と値の範囲は表せない（実装は、幅が0の `0'd5` を整数と文字に分け、幅に収まらない `4'd99` を誤りにする）
  each int "0'd5 4'd99",
  no "8'd" 1 2,
  no "8'b2" 1 2,
  -- 値の無い形の後ろが文字として読めると、整数と文字になる（実装は、誤りにする）
  ok "8'd'" [int "8", char "'d'"],
  -- 浮動小数点数
  each float "1.5 0.5 1.5e10 1e5 1E-3 1e+3 1e 1e+ 1.5e 1_0.2_5e10",
  ok "1. .5 1.e5" [int "1", ("punct", "."), ("punct", "."), int "5", int "1", ("punct", "."), id "e5"],
  ok "1.5.2 1..2" [float "1.5", ("punct", "."), int "2", int "1", ("punct", "."), ("punct", "."), int "2"],
  ok "1e1_0 1.5_ 1e5x 1else" [float "1e1", id "_0", float "1.5", id "_", float "1e5", id "x", float "1e", id "lse"],
  -- 文字
  each char "'a' '\\n' '\\'' '\"' ''' '\\\\' '\\0' '\\{' '\\}' '\\$' '\\x41' '\\u0041' '\\U0000007f'",
  ok "'\n' ' '" [char "'\n'", char "' '"],
  ok "x'y'" [id "x", char "'y'"],
  no "'\\q'" 1 1,
  no "'\\x4'" 1 1,
  no "'\\u0080'" 1 1,
  -- 閉じていない文字は、受け付けない（実装は、診断を出さずに、`'` と次の1バイトを字句にする）
  no "x = 'a;" 1 5,
  no "'ab'" 1 1,
  no "'あ'" 1 1,
  no "''" 1 1,
  no "8'o7" 1 2,
  -- 文字列
  each str "\"\" \"a\" \"\\n\\t\\r\\0\\\\\\\"\\'\" \"\\x41\\u3042\\U0001F600\" \"a{x}b\" \"{{}}\" \"\\{\\}\" \"$\" \"${x}\"",
  ok "\"a b\" \"あ\" \"//\" \"/*\"" [str "\"a b\"", str "\"あ\"", str "\"//\"", str "\"/*\""],
  each str "\"\\$\" \"\\$\\$\" \"\\$x\" \"\\$\\{\" \"\\\\$\"",
  -- `\\$` の直後の `{ }` の中は、`\"` もそのままの文字になる
  each str "\"\\${a}\" \"\\${a\"b}\" \"\\${a{b}c}\" \"\\$\\${a\"b}\"",
  -- 補間の中に文字列は書けない（外の文字列が、そこで終わる）
  ok "\"{a + \"x\"}\"" [str "\"{a + \"", id "x", str "\"}\""],
  no "\"\\q\"" 1 1,
  no "\"\\x4\"" 1 1,
  no "\"\\uD800\"" 1 1,
  no "\"\\U00110000\"" 1 1,
  no "\"a\\\nb\"" 1 1,
  no "x \"あ\" $" 1 7,
  -- 波括弧の入れ子は2段までしか表せない（実装は、3段以上も受け付ける）
  no "\"\\${a{b{c}d}e}\"" 1 1,
  -- 閉じていない文字列は、受け付けない（実装は、診断を出さずに、行の終わりまでを字句にする）
  no "\"abc" 1 1,
  no "x = \"abc\n;" 1 5,
  no "\"\\${a\"" 1 1,
  -- バッククォートの文字列
  ok "`a` `` `a\nb` `{x}` `${x}` `$` `a$`" [str "`a`", str "``", str "`a\nb`", str "`{x}`", str "`${x}`", str "`$`", str "`a$`"],
  ok "`a\\`b` `\\n` `${a`b}` `\\${x}`" [str "`a\\`b`", str "`\\n`", str "`${a`b}`", str "`\\${x}`"],
  -- `\\` が続くときは、最後の `\\` がバッククォートに付く（文字列は、そこで終わらない）
  ok "`\\\\`` x" [str "`\\\\``", id "x"],
  -- 閉じていないバッククォートの文字列も、受け付けない（実装は、ファイルの終わりまでを字句にする）
  no "`\\\\`" 1 1,
  no "`abc" 1 1,
  no "`${`" 1 1,
  -- 記号は、1文字ずつの字句になる
  ok ">>= ... :: -> => ++ +: !=" (puncts ">>=...::->=>+++:!="),
  ok "#[test] @x ~a ? b" (puncts "#[" ++ [id "test"] ++ puncts "]@" ++ [id "x"] ++ puncts "~" ++ [id "a"] ++ puncts "?" ++ [id "b"]),
  ok "a?0b1:2 a ? 0b1?1 : 2" ([id "a"] ++ puncts "?" ++ [int "0b1"] ++ puncts ":" ++ [int "2", id "a"] ++ puncts "?" ++ [mask "0b1?1"] ++ puncts ":" ++ [int "2"])]

/-- 例を字句に分けた結果 -/
def actual (lx : Lexer) (e : Example) : Split :=
  match lx.tokenizeString e.input with
  | .ok tokens => .tokens (tokens.toList.map fun t => (t.kind, t.text))
  | .error e => .stop e.line e.col

/-- 結果の書き方 -/
def render : Split → String
  | .tokens found => "字句 [" ++ ", ".intercalate (found.map fun (k, t) => s!"{k} {t.quote}") ++ "]"
  | .stop line col => s!"{line} 行 {col} 列で止まる"

/-- 決めた結果と違う例の説明（同じなら `none`） -/
def mismatch (lx : Lexer) (e : Example) : Option String :=
  let got := actual lx e
  if got == e.expect then none
  else some s!"入力 {e.input.quote} の結果が、決めたものと違う（決めたもの: {render e.expect}、今の結果: {render got}）"

end Example

end CmVerify.Bnf
