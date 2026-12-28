import CmVerify.Bnf.Broken

/-!
# BNFの検査の確認

ビルドのときに、誤りの無い文法に誤りが報告されないことと、誤りを含む文法（`Bnf/Broken.lean`）の誤りが報告されることを確かめる。
-/

namespace CmVerify.Bnf.Check.Test

/-- 誤りの無い文法（字句だけの文法、字句の規則も持つ `@start` の無い文法、それを取り込んで変える文法、2つの経路で取り込む文法） -/
def files : List (String × String) := [
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@token word ::= letter+
@token number ::= [0-9]+
@token sign ::= '+' | '-' | '(' | ')' | ';'
@token unused ::= '#'
@fragment letter ::= [a-z]
"),
  ("expr.bnf",
"@grammar expr
@import lex
expr ::= @Add expr '+' term
       | @Sub expr '-' term
       | term
term ::= @Num number
       | @Name word
       | @Var dollar word
       | @Paren '(' expr ')'
@token dollar ::= '$'
"),
  ("target/prog.bnf",
"@grammar target.prog
@import expr
@start program
program ::= @Program stmt*
stmt ::= @Expr expr ';'
@extend term ::= @Neg '-' '-' term
@reject expr.Sub E0001
"),
  ("other.bnf",
"@grammar other
@import lex
@import expr
@start expr
")]

/-- 合成した文法 `name` の、規則 `rule` の選択肢（名前と、`@reject` の診断） -/
def alts (name rule : String) : List (Option String × Option String) :=
  match (checkText files).views.find? (·.grammar.name == name) with
  | some v => ((v.find rule).map (·.alts)).getD [] |>.map fun a => (a.name, a.rejected)
  | none => []

/-- 合成した文法 `name` の規則の名前（優先の順） -/
def rules (name : String) : List String :=
  match (checkText files).views.find? (·.grammar.name == name) with
  | some v => v.rules.map (·.name)
  | none => []

-- 誤りは無い
-- `expr` は `@start` を持たないが、取り込む側の `@start` から届く
-- 字句だけの文法の、構文の規則が使わない字句の規則（`unused`）は、誤りにしない
-- 構文の規則も持つ文法の字句の規則（`dollar`）は、取り込む側の `@start` から届く
#guard (checkText files).problems.isEmpty
#guard (checkText files).grammars.map (·.name) == ["lex", "expr", "target.prog", "other"]
#guard (checkText files).lexers.map (·.1) == ["lex", "expr", "target.prog", "other"]

-- 取り込んだ規則が先に並び、2つの経路で取り込んだ文法の規則も1回だけ入る
#guard rules "target.prog" == ["space", "word", "number", "sign", "unused", "letter", "expr", "term", "dollar", "program", "stmt"]
#guard rules "other" == ["space", "word", "number", "sign", "unused", "letter", "expr", "term", "dollar"]

-- `@extend` は選択肢の後ろに足し、`@reject` は診断を付ける（取り込まれる側と、ほかの文法には影響しない）
#guard alts "target.prog" "term" == [(some "Num", none), (some "Name", none), (some "Var", none), (some "Paren", none), (some "Neg", none)]
#guard alts "target.prog" "expr" == [(some "Add", none), (some "Sub", some "E0001"), (none, none)]
#guard alts "expr" "term" == [(some "Num", none), (some "Name", none), (some "Var", none), (some "Paren", none)]
#guard alts "other" "expr" == [(some "Add", none), (some "Sub", none), (none, none)]

/-- 同じ字句の規則に、別々の選択肢を足す2つの文法 -/
def extended : List (String × String) := [
  ("lex.bnf", "@grammar lex\n@token sign ::= '+'\n"),
  ("a.bnf", "@grammar a\n@import lex\n@extend sign ::= '-'\n"),
  ("b.bnf", "@grammar b\n@import lex\n@extend sign ::= '*'\n")]

/-- 合成した文法 `name` の字句の規則で、入力を字句に分けられるかどうか -/
def splits (name input : String) : Bool :=
  match (checkText extended).lexers.lookup name with
  | some lx => (lx.tokenizeString input).toOption.isSome
  | none => false

-- 字句の規則への `@extend` は、足した文法の字句解析器にだけ効く
#guard (checkText extended).problems.isEmpty
#guard splits "lex" "+" && !splits "lex" "-" && !splits "lex" "*"
#guard splits "a" "+-" && !splits "a" "*"
#guard splits "b" "+*" && !splits "b" "-"

-- 誤りを含む文法の全てで、決めた誤りだけが、決めたファイルと行に報告される
#guard (Broken.all.filter (!·.detected)).map (·.name) == []
-- 誤りの種類の全てに、それを報告させる文法がある
#guard Broken.uncovered.isEmpty
#guard Kind.all.head? == some .unknownDirective
#guard Kind.all.getLast? == some .literalNotTokens
#guard groups.all fun g => Broken.all.any fun b => b.expect.any (·.1.group == g)
-- 名前は重ならない
#guard (Broken.all.map (·.name)).eraseDups.length == Broken.all.length

-- 同じ種類、同じファイル、同じ行、同じ説明の誤りは1つにまとめ、ファイルと行の順に並べる（対象のある誤りは、説明が違っても、対象が同じなら1つにまとめる）
#guard (Problem.tidy [
    { kind := .undefinedRule, file := "b.bnf", line := 2, message := "x" },
    { kind := .undefinedRule, file := "a.bnf", line := 9, message := "y" },
    { kind := .undefinedRule, file := "b.bnf", line := 2, message := "x" },
    { kind := .undefinedRule, file := "b.bnf", line := 2, message := "z" },
    { kind := .literalNotTokens, file := "a.bnf", line := 3, message := "w", subject := "+" },
    { kind := .literalNotTokens, file := "a.bnf", line := 3, message := "v", subject := "+" }]).map (fun p => (p.file, p.line, p.message)) ==
  [("a.bnf", 3, "w"), ("a.bnf", 9, "y"), ("b.bnf", 2, "x"), ("b.bnf", 2, "z")]

-- 同じ行の、対象が違う誤りは、どちらも報告する
#guard (checkText [("a.bnf", "@grammar a\n@start x\n@token t ::= 'a'\nx ::= @A foo bar t\n")]).problems.map (·.text) ==
  ["a.bnf:4: 未定義の規則 foo を参照している", "a.bnf:4: 未定義の規則 bar を参照している"]
-- 取り込む側の文法でも字句に分けられないリテラルは、1回だけ報告する
#guard (checkText [("a.bnf", "@grammar a\n@start x\n@token t ::= 'a'\nx ::= @A t '$' '%'\n"), ("b.bnf", "@grammar b\n@import a\n@start x\n")]).problems.map (·.text) ==
  ["a.bnf:4: リテラル '$' を字句に分けられない（`$`（U+0024）に一致する字句の規則が無い）",
   "a.bnf:4: リテラル '%' を字句に分けられない（`%`（U+0025）に一致する字句の規則が無い）"]

end CmVerify.Bnf.Check.Test
