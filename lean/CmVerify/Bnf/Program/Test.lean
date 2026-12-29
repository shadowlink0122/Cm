import CmVerify.Bnf.Check
import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Program
import CmVerify.Bnf.Program.Run
import CmVerify.Str

/-!
# 最小のプログラムの確認

ビルドのときに、小さな文法で、作る入力と、実装の出力の読み方を確かめる。
-/

namespace CmVerify.Bnf.Program.Test

open CmVerify.Bnf.Parse

/-- 字句の規則（確認に使う文法が取り込む） -/
def lexFile : String × String :=
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@token keyword ::= 'if' | 'else'
@token name ::= [a-z]+
@token number ::= [0-9]+
@token op ::= '+' | '*' | '-' | '(' | ')' | '{' | '}' | '>' | '=' | ';'
")

/-- 字句の種類ごとの例 -/
def table : List (String × String) := [("name", "a"), ("number", "0")]

/-- 構文の規則 `rules` を持つ文法の表と、字句解析器（文法に誤りがあれば `none`） -/
def setup (rules : String) : Option (Table × Lexer) :=
  let checked := checkText [lexFile, ("g.bnf", "@grammar g\n@import lex\n@start s\n" ++ rules)]
  if !checked.problems.isEmpty then none
  else
    match checked.views.find? (·.grammar.name == "g"), checked.lexers.lookup "g" with
    | some v, some lx => (Table.make v lx).toOption.map (·, lx)
    | _, _ => none

/-- 文法 `rules` から作った入力（名前と入力）と、作れなかった理由 -/
def made (rules : String) (pairs : Bool := false) (examples : List (String × String) := table) :
    Option (List (String × String) × List String) :=
  (setup rules).map fun (t, lx) =>
    let r := cases t lx examples pairs
    (r.cases.map fun c => (c.label, c.source), r.errors)

/-- `*`、`+`、`?`、`( )` と、2文字のリテラルを使う文法 -/
def small : String :=
"s ::= @Items item*
item ::= @Set name '=' value ';'
       | @Block '{' item+ '}'
       | @Opt 'if' name ( 'else' name )? ';'
value ::= @Num number
        | @Neg '-' value
        | @Sum '(' value ( '+' | '*' ) value ')'
        | @Shift name '>>' name
"

-- 選択肢ごとに、それを使う一番短い入力を作る（規則の中身は、一番短い導出にし、開始の規則からの使い方は、周りの字句が一番少ないものにする）
-- 選択肢の中の分かれ方（`*` と `+` の繰り返しを1回増やした形、`?` を書いた形、`( )` の中の別の選択）のうち、選択肢の入力と違うものにも、入力を作る
-- 2文字のリテラル（`>>`）は、続けて書く
#guard made small == some ([
  ("s.Items", ""),
  ("item.Set", "a = 0 ;"),
  ("item.Block", "{ if a ; }"),
  ("item.Opt", "if a ;"),
  ("value.Num", "a = 0 ;"),
  ("value.Neg", "a = - 0 ;"),
  ("value.Sum", "a = ( 0 + 0 ) ;"),
  ("value.Shift", "a = a >> a ;"),
  ("s.Items#2", "if a ;"),
  ("item.Block#2", "{ if a ; if a ; }"),
  ("item.Opt#2", "if a else a ;"),
  ("value.Sum#2", "a = ( 0 * 0 ) ;")], [])

-- 作った入力は、全て、元の文法で読める
#guard (setup small).map (fun (t, lx) => (cases t lx table).cases.all fun c => (parses t lx c.label c.source).isNone) == some true
#guard (setup small).bind (fun (t, lx) => parses t lx "x.cm" "a = ;") ==
  some "x.cm:1:5: 構文の規則に一致しない字句 `;`（ここに書ける字句: name、number、'-'、'('）"

-- 同じ入力は、1つにまとめる（名前は、全て残す）
#guard (setup small).map (fun (t, lx) => ((distinct (cases t lx table).cases).filter (·.labels.length > 1)).map fun p => (p.source, p.labels)) ==
  some [("a = 0 ;", ["item.Set", "value.Num"]), ("if a ;", ["item.Opt", "s.Items#2"])]
#guard (setup small).map (fun (t, lx) => (distinct (cases t lx table).cases).length) == some 10

-- 組み合わせは、選択肢の中の規則の1つを、その規則の別の選択肢にした入力で、他の入力と同じになるものは作らない
#guard (made small true).map (fun (found, _) => found.filter fun (label, _) => label.startsWith "value.Neg~" || label.startsWith "item.Set~") ==
  some [("value.Neg~1", "a = - - 0 ;"), ("value.Neg~2", "a = - ( 0 + 0 ) ;"), ("value.Neg~3", "a = - a >> a ;")]
#guard (made small true).map (fun (found, _) => (found.take 12) == ((made small).map (·.1)).getD []) == some true
-- 組み合わせの入力も、元の文法で読める。組み合わせだけが使う入力には、探索の印が付く
#guard (setup small).map (fun (t, lx) => (cases t lx table true).cases.all fun c => (parses t lx c.label c.source).isNone) == some true
#guard (setup small).map (fun (t, lx) =>
    let explored := (distinct (cases t lx table true).cases).filter fun (p : Program) => p.explore
    (explored.length, explored.all fun (p : Program) => p.labels.all (Str.hasSub · "~"))) == some (21, true)
#guard (setup small).map (fun (t, lx) => (distinct (cases t lx table true).cases).length) == some 31

-- 字句の規則の例が無いときと、例がその種類の字句1つにならないときは、入力を作らずに、理由を返す
#guard made small false [] == some ([], [
  "字句の規則 name の例が無い（`lean/CmVerify/Bnf/Program.lean` の `examples` に足す）",
  "字句の規則 number の例が無い（`lean/CmVerify/Bnf/Program.lean` の `examples` に足す）"])
#guard made small false [("name", "a"), ("number", "a")] == some ([], ["字句の規則 number の例 `a` が、name の字句になる"])
#guard made small false [("name", "a b"), ("number", "0")] == some ([], ["字句の規則 name の例 `a b` が、1つの字句にならない"])

-- 有限の入力にならない選択肢は、入力を作れないことを報告する
#guard made "s ::= @A name\n    | @B loop\nloop ::= @Loop loop\n" == some ([("s.A", "a")], [
  "選択肢 s.B を使う入力を、作れない（開始の規則から届かないか、有限の入力にならない）",
  "選択肢 loop.Loop を使う入力を、作れない（開始の規則から届かないか、有限の入力にならない）"])

/-- `cm check` の標準出力（`files` は、構文解析の段階を通ったファイルの数と、調べたファイルの数） -/
def summary (files : String) (errors : Nat) : String :=
  s!"\n=== Check complete ===\nfiles: {files}\nerrors: {errors}, warnings: 0\n"

-- 構文解析の段階を通れば、受け付けたことにする（型の誤りなどの、後の段階の診断は、あってもよい）
#guard judge (some 0) "" (summary "1/1" 0) "" == .accepted
#guard judge (some 1) "" (summary "1/1" 1)
  "error: Type mismatch in variable declaration 'x': expected 'int', got 'string'\n   --> /w/a.cm:1:14\n" == .accepted
-- 構文エラーは、位置と説明を残す
#guard judge (some 1) "" (summary "0/1" 1) "syntax error: /w/a.cm:1:23: Expected ';'\n  int main() { return 0 }\n" ==
  .refused "構文エラー" "1:23: Expected ';'"
-- 取り込めない `import` などの、構文解析より前の誤りも、通らなかったことにする
#guard judge (some 1) "" (summary "0/1" 1) "a.cm: preprocessor error: cannot resolve import 'b' in '/w/a.cm'\n" ==
  .refused "構文解析の段階を通らない" "a.cm: preprocessor error: cannot resolve import 'b' in '/w/a.cm'"
-- 内部エラー、異常終了（シグナル）、時間切れは、通らなかったことにする
#guard judge (some 1) "" (summary "1/1" 1) "internal error (parse): vector\n" == .refused "内部エラー" "internal error (parse): vector"
#guard judge (some 139) "" "" "" == .refused "異常終了" "終了コード 139"
#guard judge none "時間切れ" (summary "1/1" 0) "" == .refused "時間切れ" ""
-- 出力が無いときも、通らなかったことにする
#guard judge (some 0) "" "" "" == .refused "構文解析の段階を通らない" "出力が無い"

-- 除外の一覧の書式の誤りは、選択肢の名前の誤りとして報告する
#guard (Corpus.parseExcludes "statement.Break\n" "選択肢の名前").2 ==
  ["1 行: 理由が無い（選択肢の名前の後ろに、空白で区切って書く）: statement.Break"]
#guard (Corpus.parseExcludes "a.B 理由\na.B 別の理由\n" "選択肢の名前").2 == ["2 行: 同じ選択肢の名前が2回ある: a.B"]

-- 入力を置くファイルの名前は、通し番号で区別する（大文字と小文字だけが違う名前の2つが、同じファイルにならない）
#guard Run.fileName 0 "item.Group" == "00001-item.Group.cm"
#guard Run.fileName 11 "item.group#2" == "00012-item.group-2.cm"
#guard (Run.fileName 0 "item.Group").toLower != (Run.fileName 1 "item.group").toLower
#guard Run.fileName 123455 "a.B" == "123456-a.B.cm"

-- `examples` の例は、Cmの字句の文法で確かめる（文法のファイルを読むので、`cmbnf programs` が行う）
#guard (setup small).map (fun (_, lx) => (exampleOf lx table "name").toOption) == some (some "a")

end CmVerify.Bnf.Program.Test
