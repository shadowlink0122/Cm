import CmVerify.Bnf.Check
import CmVerify.Bnf.Parse.Earley
import CmVerify.Bnf.Parse.Sample

/-!
# 構文解析の確認

ビルドのときに、小さな文法で、読める入力と読めない入力（止まる位置と、そこに書ける字句）を確かめる。
Cmの文法での確認は、文法のファイルを読むので、`cmbnf check` が行う（`Bnf/Parse/Sample.lean`）。
-/

namespace CmVerify.Bnf.Parse.Test

/-- 字句の規則（確認に使う文法が取り込む） -/
def lexFile : String × String :=
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@token keyword ::= 'if' | 'else'
@token name ::= [a-z]+
@token number ::= [0-9]+
@token op ::= '+' | '*' | '-' | '(' | ')' | '<' | '>' | ',' | ';'
")

/-- 構文の規則 `rules` を持つ文法の表と、字句解析器（文法に誤りがあれば `none`） -/
def setup (rules : String) : Option (Table × Lexer) :=
  let checked := checkText [lexFile, ("g.bnf", "@grammar g\n@import lex\n@start s\n" ++ rules)]
  if !checked.problems.isEmpty then none
  else
    match checked.views.find? (·.grammar.name == "g"), checked.lexers.lookup "g" with
    | some v, some lx => (Table.make v lx).toOption.map (·, lx)
    | _, _ => none

/-- 入力を読んだ結果 -/
inductive Read where
  /-- 一致した（導出の1つが使った選択肢を、名前の順に並べ、同じものを1つにまとめたもの） -/
  | ok (alts : List String)
  /-- 一致しない（止まった字句の行と列と、そこに書ける字句。入力の終わりで止まったときは、行と列が 0） -/
  | stop (line col : Nat) (expected : List String)
  /-- 文法か字句に誤りがある -/
  | broken
  deriving Repr, BEq

/-- 文法 `rules` で、入力を読む -/
def read (rules input : String) : Read :=
  match setup rules with
  | none => .broken
  | some (t, lx) =>
    match lx.tokenizeString input with
    | .error _ => .broken
    | .ok tokens =>
      match t.parse tokens with
      | .ok uses _ =>
        let names := uses.toList.map fun a => t.alts[a]!.label
        .ok ((names.mergeSort (· ≤ ·)).eraseDups)
      | .stop index expected =>
        match tokens[index]? with
        | some tok => .stop tok.line tok.col expected
        | none => .stop 0 0 expected

/-- 一致するかどうか -/
def accepts (rules input : String) : Bool :=
  match read rules input with
  | .ok _ => true
  | _ => false

/-- 文法 `rules` で読んだ入力に、別の導出もあるときに、その導出が使う選択肢（名前の順。導出が1通りなら空で、読めなければ `none`） -/
def twice (rules input : String) : Option (List String) :=
  match setup rules with
  | none => none
  | some (t, lx) =>
    match lx.tokenizeString input with
    | .error _ => none
    | .ok tokens =>
      match t.parse tokens with
      | .ok _ found => some ((found.toList.map fun a => t.alts[a]!.label).mergeSort (· ≤ ·))
      | .stop _ _ => none

/-- `n` 個の `piece` を、空白で区切って並べる -/
def repeated (piece : String) (n : Nat) : String := " ".intercalate (List.replicate n piece)

/-- 左再帰の式の文法 -/
def arith : String :=
"s ::= @Add s '+' term
    | term
term ::= @Mul term '*' atom
       | atom
atom ::= @Num number
       | @Name name
       | @Paren '(' s ')'
"

-- 左再帰の規則で、長さの違う入力を読める
#guard read arith "1" == .ok ["atom.Num", "s.term", "term.atom"]
#guard read arith "1 + a * (2 + b)" == .ok ["atom.Name", "atom.Num", "atom.Paren", "s.Add", "s.term", "term.Mul", "term.atom"]
#guard accepts arith ("1 + " ++ repeated "a *" 300 ++ " 2")
-- 読めない入力は、止まった字句の位置と、そこに書ける字句を返す
#guard read arith "1 + * 2" == .stop 1 5 ["number", "name", "'('"]
#guard read arith "1 +\n  (2 3)" == .stop 2 6 ["'+'", "'*'", "')'"]
#guard read arith "1 )" == .stop 1 3 ["'+'", "'*'"]
-- 入力の終わりで止まったときは、続きに書ける字句を返す
#guard read arith "1 +" == .stop 0 0 ["number", "name", "'('"]
#guard read arith "(1" == .stop 0 0 ["'+'", "'*'", "')'"]
#guard read arith "" == .stop 0 0 ["number", "name", "'('"]

/-- 曖昧な文法（`1 + 2 + 3` に、2つの導出がある） -/
def ambiguous : String :=
"s ::= @Bin s '+' s
    | @Neg '-' s
    | @Num number
"

-- 曖昧な文法でも、一致するかどうかを決められる
#guard read ambiguous "1 + 2 + 3" == .ok ["s.Bin", "s.Num"]
#guard read ambiguous "- 1 + - - 2" == .ok ["s.Bin", "s.Neg", "s.Num"]
#guard accepts ambiguous (repeated "1 +" 40 ++ " 1")
#guard read ambiguous "1 + + 2" == .stop 1 5 ["'-'", "number"]

-- 入力に2通りの導出があるときは、別の導出が使う選択肢を挙げる（導出が1通りなら、挙げない）
#guard twice ambiguous "1 + 2 + 3" == some ["s.Bin"]
#guard twice ambiguous "- 1 + 2" == some ["s.Neg"]
#guard twice ambiguous "1 + 2" == some []
#guard twice arith "1 + a * (2 + b)" == some []
-- 2つの選択肢が同じ入力を導出するときと、規則の並びの区切り方が2通りあるときも、挙げる
#guard twice "s ::= @A name\n    | @B item\nitem ::= @Item name\n" "a" == some ["s.B"]
#guard twice "s ::= @Pair item item\nitem ::= @Item name*\n" "a b" == some ["item.Item"]

/-- 入力の途中までに2通りの導出がある文法（`( a` の `a` を、`operand` の2つの選択肢で導出できる） -/
def prefixed : String :=
"s ::= @S '(' operand ')'
operand ::= @Value value
          | @Type name tail*
value ::= @Name name
        | @Less value '<' value
tail ::= @Empty '<' '>'
"

-- 入力の全体の導出に使われない所に2通りの導出があっても、挙げない（`( a < > )` の導出は、`operand.Type` の1通りだけである）
#guard read prefixed "( a < > )" == .ok ["operand.Type", "s.S", "tail.Empty"]
#guard twice prefixed "( a < > )" == some []
#guard twice prefixed "( a < b )" == some []
#guard twice prefixed "( a )" == some ["operand.Value"]
-- 別の導出が、規則を空に導出するときも、挙げる（`a <` の `<` を、`tail?` でも `mark*` でも導出できる）
#guard twice "s ::= @Both name tail? mark*\ntail ::= @Tail '<'\nmark ::= @Mark '<'\n" "a <" == some ["s.Both"]
#guard twice "s ::= @Both name tail? mark*\ntail ::= @Tail '<'\nmark ::= @Mark '>'\n" "a < >" == some []

/-- `*`、`+`、`?`、`( )` を使う文法 -/
def repeats : String :=
"s ::= @List '(' ( item ( ',' item )* )? ')' ';'+
item ::= @Pair name number?
       | @Group '<' ( name | number )* '>'
"

-- `*`、`+`、`?`、`( )` を、0回と、1回と、複数回で読める
#guard read repeats "();" == .ok ["s.List"]
#guard read repeats "(a);;;" == .ok ["item.Pair", "s.List"]
#guard read repeats "(a 1, b, <>, <a 1 2 b>);" == .ok ["item.Group", "item.Pair", "s.List"]
-- `+` は、0回では一致しない
#guard read repeats "(a)" == .stop 0 0 ["';'"]
#guard read repeats "(a,);" == .stop 1 4 ["name", "'<'"]
#guard read repeats "(a 1 2);" == .stop 1 6 ["','", "')'"]
#guard read repeats "(<a ,>);" == .stop 1 5 ["name", "number", "'>'"]

/-- 空に導出できる規則を持つ文法（`s` は、空の入力にも一致する） -/
def empties : String :=
"s ::= @All head body tail
head ::= @Head name?
body ::= @Body number*
tail ::= @Tail ( ';' | ',' )*
"

-- 空に導出できる規則が並んでいても、読める（使った選択肢は、空の導出のものも数える）
#guard read empties "" == .ok ["body.Body", "head.Head", "s.All", "tail.Tail"]
#guard read empties "a" == .ok ["body.Body", "head.Head", "s.All", "tail.Tail"]
#guard read empties "1 2 ;,;" == .ok ["body.Body", "head.Head", "s.All", "tail.Tail"]
#guard read empties "a 1 ;" == .ok ["body.Body", "head.Head", "s.All", "tail.Tail"]
#guard read empties "a ; 1" == .stop 1 5 ["';'", "','"]
#guard read empties "a b" == .stop 1 3 ["number", "';'", "','"]

/-- 空に導出できる規則の後ろで、左再帰する文法 -/
def hidden : String :=
"s ::= @Step skip s name
    | @Stop ';'
skip ::= @Skip number?
"

#guard read hidden "; a b" == .ok ["s.Step", "s.Stop", "skip.Skip"]
#guard read hidden "1 2 ; a b" == .ok ["s.Step", "s.Stop", "skip.Skip"]
#guard read hidden "1 ; a b" == .ok ["s.Step", "s.Stop", "skip.Skip"]
#guard read hidden "; a 1" == .stop 1 5 ["name"]

/-- 互いに置き換わるだけの規則を持つ文法（導出が、いくらでも長くなる） -/
def cyclic : String :=
"s ::= @Loop loop
    | @Name name
loop ::= @Back s
"

-- 導出がいくらでも長くなる文法でも、止まる
#guard accepts cyclic "a"
#guard read cyclic "a a" == .stop 1 3 []

/-- 2文字のリテラルを持つ文法 -/
def glued : String :=
"s ::= @Shift name '>>' name
    | @Greater name '>' name
    | @Nested name '<' name '<' name '>' '>'
    | @Keyword 'if' name 'else' name
"

-- 2文字のリテラルは、くっついた字句の並びにだけ一致する
#guard read glued "a >> b" == .ok ["s.Shift"]
#guard read glued "a > b" == .ok ["s.Greater"]
#guard read glued "a > > b" == .stop 1 5 ["name", "'>'（前の字句に続けて書く）"]
-- 1文字のリテラルの並びは、くっついていても、離れていても一致する
#guard read glued "a<b<c>>" == .ok ["s.Nested"]
#guard read glued "a < b < c > >" == .ok ["s.Nested"]
-- 予約語のリテラルは、予約語の字句にだけ一致する（識別子の規則の名前は、予約語に一致しない）
#guard read glued "if a else b" == .ok ["s.Keyword"]
#guard read glued "if if else b" == .stop 1 4 ["name"]
#guard read glued "a >" == .stop 0 0 ["name", "'>'（前の字句に続けて書く）"]

/-- 右に入れ子になる文法 -/
def nested : String :=
"s ::= @Open '(' s ')'
    | @Leaf name
"

-- 深い入れ子と、長い入力を、再帰の深さを増やさずに読める
#guard accepts nested (repeated "(" 400 ++ " a " ++ repeated ")" 400)
#guard read nested (repeated "(" 400 ++ " a " ++ repeated ")" 399) == .stop 0 0 ["')'"]

-- 文法に誤りがあるとき（未定義の規則）は、表を作らない
#guard read "s ::= @A missing\n" "a" == .broken

-- 読めなかった位置の説明は、ファイル、行、列、字句、そこに書ける字句を含む
#guard (setup arith).map (fun (t, lx) =>
    match lx.tokenizeString "1 +\n  (2 3)" with
    | .ok tokens =>
      match t.parse tokens with
      | .stop index expected => describe "a.cm" tokens index expected
      | .ok _ _ => ""
    | .error _ => "") == some "a.cm:2:6: 構文の規則に一致しない字句 `3`（ここに書ける字句: '+'、'*'、')'）"
#guard describe "a.cm" #[] 0 ["name"] == "a.cm:1:1: 入力に字句が無い（ここに書ける字句: name）"
#guard describe "a.cm" #[{ kind := "name", text := "x", line := 3, col := 2, glued := false }] 1 ["'a'", "'b'", "'c'"] 2 ==
  "a.cm:3:2: 最後の字句 `x` の後ろで、入力が終わっている（ここに書ける字句: 'a'、'b' ほか 1 個）"

/-- 呼び出しを、呼び出し先の形で分けた文法（`f ( ) ( )` の2つめの呼び出しだけを、`e.CallOfValue` で読む） -/
def calls : String :=
"s ::= @Top e ';'
e ::= @Call name '(' ')'
    | @CallOfValue e '(' ')'
"

/-- 文法 `rules` で確かめた、構文の例の食い違いの説明（決めた通りなら空の文字列で、文法に誤りがあれば `none`） -/
def sampleProblem (rules : String) (s : Sample) : Option String :=
  (setup rules).map fun (t, lx) => (Sample.mismatch t lx s).getD ""

-- 構文の例は、導出が使う選択肢と、使わない選択肢を確かめる
#guard sampleProblem calls (Sample.ok "f ( ) ;" ["e.Call"] ["e.CallOfValue"]) == some ""
#guard sampleProblem calls (Sample.ok "f ( ) ( ) ;" ["e.Call", "e.CallOfValue"]) == some ""
#guard sampleProblem calls (Sample.ok "f ( ) ( ) ;" ["e.Call"] ["e.CallOfValue"]) ==
  some "構文の例 `f ( ) ( ) ;` の導出が、使わないと決めた選択肢を使っている: e.CallOfValue"
-- 使わないと決めた選択肢が文法に無ければ、失敗にする（選択肢の名前を変えたときに、確認が空にならないようにする）
#guard sampleProblem calls (Sample.ok "f ( ) ;" ["e.Call"] ["e.Other"]) ==
  some "構文の例 `f ( ) ;` に、使わないと決めた選択肢が、文法に無い: e.Other"
-- 使うと決めた選択肢を使っていなければ、そちらを先に知らせる
#guard sampleProblem calls (Sample.ok "f ( ) ;" ["e.CallOfValue"] ["e.Call"]) ==
  some "構文の例 `f ( ) ;` の導出が、決めた選択肢を使っていない: e.CallOfValue"
-- 読めないと決めた入力は、止まる位置を確かめる
#guard sampleProblem calls (Sample.no "f ( ;" 1 5) == some ""
#guard sampleProblem calls (Sample.no "f ( ) ;" 1 5) == some "読めないと決めた構文の例 `f ( ) ;` が、読めた（決めた位置は 1 行 5 列）"

end CmVerify.Bnf.Parse.Test
