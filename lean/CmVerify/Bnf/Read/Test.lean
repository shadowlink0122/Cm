import CmVerify.Bnf.Read

/-!
# BNFの読み取りの確認

ビルドのときに、小さな文法で、読んだ結果を確かめる（誤りの報告は `Bnf/Check/Test.lean` が確かめる）。
-/

namespace CmVerify.Bnf.Read.Test

/-- 確認に使う文法（8行目から15行目が、複数の行にわたる規則） -/
def sample : String :=
"# 式の文法
@grammar common.expr
@import common.lexical
@import common.type

@start expr

expr ::= @Add expr '+' term   # 行の終わりの注釈
       | @Call word '(' ( expr ( ',' expr )* )? ')'
       | term
term ::= @Num number
       | @Quote '\\'' word '\\\\'

       | @Many ( word | number )+ ';'*
@token word ::= letter ( letter | [0-9] )*
@skip space ::= [ \\t\\n\\r]+
@fragment letter ::= [a-zA-Z_]
@token other ::= [^a-z\\]\\\\\\-\\^] | [\\^x]
@extend item ::= @More word
               | @Less number
@reject item.Old E0101
"

/-- 読んだ文法 -/
def grammar : Grammar := (read "common/expr.bnf" sample).1

mutual
  /-- 式を、文法の書き方に戻す（文字の集合は、文字の番号で表す） -/
  def render : Expr → String
    | .lit text _ => s!"'{text}'"
    | .cls negated ranges _ =>
      let body := ranges.map fun (lo, hi) => if lo == hi then s!"{lo.toNat}" else s!"{lo.toNat}-{hi.toNat}"
      s!"[{if negated then "^" else ""}{" ".intercalate body}]"
    | .ref name _ => name
    | .seq xs => " ".intercalate (groupAll xs)
    | .alt xs => " | ".intercalate (renderAll xs)
    | .star x => group x ++ "*"
    | .plus x => group x ++ "+"
    | .opt x => group x ++ "?"
  /-- 並びと選択を `( )` で囲んで、文法の書き方に戻す -/
  def group : Expr → String
    | .seq xs => s!"( {" ".intercalate (groupAll xs)} )"
    | .alt xs => s!"( {" | ".intercalate (renderAll xs)} )"
    | x => render x
  /-- 式の並びについての `render` -/
  def renderAll : List Expr → List String
    | [] => []
    | x :: xs => render x :: renderAll xs
  /-- 式の並びについての `group` -/
  def groupAll : List Expr → List String
    | [] => []
    | x :: xs => group x :: groupAll xs
end

/-- 規則の選択肢（名前、行、式） -/
def alts (name : String) : List (Option String × Nat × String) :=
  ((grammar.rules.find? (·.name == name)).map (·.alts)).getD [] |>.map fun a => (a.name, a.line, render a.body)

-- 誤りは無い
#guard (read "common/expr.bnf" sample).2.isEmpty

-- 文法の名前は、パスから決まる
#guard grammar.name == "common.expr"
#guard nameOf "common/lexical.bnf" == "common.lexical"
#guard nameOf "native/x86_64/asm.bnf" == "native.x86_64.asm"
#guard nameOf "a.bnf" == "a"
-- ファイルやディレクトリの名前の `.` は、文法の名前の区切りと紛れる
#guard dotted "common/lexical.bnf" == []
#guard dotted "a.b.bnf" == ["a.b"]
#guard dotted "v1.0/x.bnf" == ["v1.0"]

-- 指示は、書いた行と一緒に読む
#guard grammar.imports == [("common.lexical", 3), ("common.type", 4)]
#guard grammar.start == some ("expr", 6)

-- 規則は、書いた順に、種類と行を持つ（指示の付かない規則は、構文の規則）
#guard grammar.rules.map (fun r => (r.name, r.kind, r.line)) ==
  [("expr", .rule, 8), ("term", .rule, 11), ("word", .token, 15), ("space", .skip, 16), ("letter", .fragment, 17), ("other", .token, 18)]

-- 規則は複数の行にわたって書ける（選択肢の行は、その選択肢が始まる行）
#guard alts "expr" ==
  [(some "Add", 8, "expr '+' term"), (some "Call", 9, "word '(' ( expr ( ',' expr )* )? ')'"), (none, 10, "term")]
-- 空行を挟んでも、字下げした行は規則の続きになる
#guard alts "term" ==
  [(some "Num", 11, "number"), (some "Quote", 12, "''' word '\\'"), (some "Many", 14, "( word | number )+ ';'*")]

-- リテラルのエスケープ（`\\'` と `\\\\`）
#guard ((grammar.rules.find? (·.name == "term")).map fun r => r.alts.flatMap (·.body.lits)) ==
  some [("'", 12), ("\\", 12), (";", 14)]

-- 文字の集合（範囲、先頭の `^`、エスケープ。途中の `^` はそのままの文字）
#guard alts "word" == [(none, 15, "letter ( letter | [48-57] )*")]
#guard alts "space" == [(none, 16, "[32 9 10 13]+")]
#guard alts "letter" == [(none, 17, "[97-122 65-90 95]")]
#guard alts "other" == [(none, 18, "[^97-122 93 92 45 94]"), (none, 18, "[94 120]")]

-- 参照する規則の名前と行
#guard ((grammar.rules.find? (·.name == "expr")).map fun r => r.refs.map fun (n, _, l) => (n, l)) ==
  some [("expr", 8), ("term", 8), ("word", 9), ("expr", 9), ("expr", 9), ("term", 10)]

-- `@extend` と `@reject`
#guard grammar.extensions.map (fun e => (e.rule, e.line, e.alts.map fun a => (a.name, a.line, a.extended, render a.body))) ==
  [("item", 19, [(some "More", 19, true, "word"), (some "Less", 20, true, "number")])]
#guard grammar.rejects.map (fun j => (j.rule, j.alt, j.diag, j.line)) == [("item", "Old", "E0101", 21)]

-- 空のファイルと、注釈だけのファイルは、`@grammar` が無い誤りになる
#guard (read "a.bnf" "").2.map (fun p => (p.kind, p.line)) == [(.missingGrammar, 1)]
#guard (read "a.bnf" "# 注釈だけ\n\n").2.map (fun p => (p.kind, p.line)) == [(.missingGrammar, 1)]

-- 行の終わりが `\r\n` でも、同じように読める
#guard (read "a.bnf" "@grammar a\r\n@token x ::= 'a'\r\n         | 'b'\r\n").2.isEmpty
#guard (read "a.bnf" "@grammar a\r\n@token x ::= 'a'\r\n         | 'b'\r\n").1.rules.map (fun r => (r.name, r.alts.length)) == [("x", 2)]

-- 最後の行に改行が無くても読める
#guard (read "a.bnf" "@grammar a\n@token x ::= 'a'").1.rules.map (·.name) == ["x"]

end CmVerify.Bnf.Read.Test
