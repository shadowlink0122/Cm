import CmVerify.Bnf.Check
import CmVerify.Bnf.Source

/-!
# バックエンドが受け付ける構文の文法の確認

ビルドのときに、小さな文法で、`@reject` の外し方、例の確かめ方、`cm` の結果の読み方を確かめる。
-/

namespace CmVerify.Bnf.Source.Test

open CmVerify.Bnf.Parse

/-- 共通の文法と、その選択肢の2つを受け付けないバックエンドの文法 -/
def files : List (String × String) := [
  ("c.bnf",
"@grammar c
@skip space ::= [ \\n]+
@token keyword ::= 'wait' | 'go'
@token name ::= [a-z]+
@token op ::= ';'
@start program
program ::= @Program item*
item ::= @Plain name ';'
       | @Wait 'wait' name ';'
       | @Go 'go' item
"),
  ("t/source.bnf",
"@grammar t.source
@import c
@start program
@reject item.Wait DiagWait
@reject item.Go DiagGo
")]

def checked : Checked := checkText files

/-- バックエンドの文法 -/
def view : Option View := checked.views.find? (·.grammar.name == "t.source")

/-- 文法 `v` の表 -/
def tableOf (v : View) : Option Table := (checked.lexers.lookup "t.source").bind fun lx => (Table.make v lx).toOption

def wait : Refusal := { rule := "item", alt := "Wait", diag := "DiagWait" }

def go : Refusal := { rule := "item", alt := "Go", diag := "DiagGo" }

#guard checked.problems.isEmpty

-- バックエンドの名前は、文法の名前から決まる（`@start` の無い文法と、`.source` で終わらない文法は、対象でない）
#guard view.map (backendOf ·.grammar) == some (some "t")
#guard (checked.views.find? (·.grammar.name == "c")).map (backendOf ·.grammar) == some none
#guard backendOf { name := "t.source", file := "t/source.bnf" } == none
#guard backendOf { name := ".source", file := ".source.bnf", start := some ("program", 1) } == none

-- コンパイルの引数を決めたバックエンドには、動かすテストのディレクトリも決めてある（名前の先頭として比べるので、`/` で終わる）
#guard targets.all fun (backend, _) => (tests.lookup backend).any (!·.isEmpty)
#guard tests.all fun (_, dirs) => dirs.all (·.endsWith "/")

-- `@reject` の選択肢を、規則の順に並べる
#guard view.map refusals == some [wait, go]
-- 外した後に残る `@reject`
#guard view.map (fun v => refusals (whole v)) == some []
#guard view.map (fun v => refusals (only v wait)) == some [go]
#guard view.map (fun v => refusals (only v go)) == some [wait]

-- 例のファイルの場所と、場所が表す選択肢
#guard (examplePath wait).toString == "reject/item/Wait.cm"
#guard exampleOf "item/Wait.cm" == some ("item", "Wait")
#guard exampleOf "item/Wait.txt" == none
#guard exampleOf "Wait.cm" == none
#guard exampleOf "a/item/Wait.cm" == none

/-- 例 `source` が、`j` の例になっていない理由 -/
def problem (j : Refusal) (source : String) : Option (Option String) :=
  match view, checked.lexers.lookup "t.source" with
  | some v, some lx =>
    match tableOf (whole v), tableOf (only v j), tableOf v with
    | some all, some one, some accept => some (exampleProblem all one accept lx j "例" source)
    | _, _, _ => none
  | _, _ => none

-- 例は、その `@reject` だけを外した文法で読めて、付けたままの文法では読めないものにする
#guard problem wait "a ; wait b ;" == some none
#guard problem go "go a ;" == some none
#guard problem wait "a ;" == some (some "`@reject` の選択肢を使っていない（受け付ける構文だけで読める）")
#guard (problem wait "go wait a ;").map (·.map (·.startsWith "item.Wait のほかの `@reject` の選択肢も使っている")) == some (some true)
#guard (problem wait "wait ;").map (·.map (·.startsWith "`@reject` を全て外した文法で、読めない")) == some (some true)

-- 逆の確認では、識別子の例を `main` にする（ほかの例は、変えない）
#guard (examplesWith liveName).lookup "identifier" == some "main"
#guard (examplesWith liveName).length == Program.examples.length
#guard ((examplesWith liveName).filter (·.1 != "identifier")) == (Program.examples.filter (·.1 != "identifier"))
#guard examplesWith plainName == Program.examples
-- 構文エラーは、行の初めの `syntax error:` か、`syntax errors occurred` の行で見分ける
#guard stoppedAtSyntax "x\nsyntax error: a.cm:1:20: the main function cannot be exported\n"
#guard stoppedAtSyntax "syntax errors occurred\nerror: Expected ';'\n"
#guard !stoppedAtSyntax "error: no syntax error: here\n"
#guard !stoppedAtSyntax "error: async/await is only supported on the JS target\n"

-- `cm compile` の結果
#guard classify (some 0) "" "" == .compiled
#guard classify (some 1) "" "ld: warning: x\n\nerror: bad\nmore\n" == .failed 1 "error: bad"
#guard classify (some 1) "" "" == .failed 1 "出力が無い"
#guard classify (some 133) "" "error: bad" == .crashed "終了コード 133"
#guard classify (some 1) "" "x\n  internal error (main): y\n" == .crashed "internal error (main): y"
#guard classify none "時間切れ" "error: bad" == .halted "時間切れ"

/-- 確認に使う診断 -/
def onlyJs : Diagnostic.Pattern := .message "CliOnlyJs" ["error: only supported on the JS target"]

def sv : Diagnostic.Pattern := .code "SV004"

/-- 本文に `error:` を含まない診断（実装が、行の初めに `error:` か `warning:` を付けて出す） -/
def regular : Diagnostic.Pattern := .message "TcRegular" ["", " is treated as a regular function"]

/-- 判定を、比べられる形にする（決めた通りなら、`true` と診断の行。違えば、`false` と理由） -/
def verdict (r : Except String String) : Bool × String :=
  match r with
  | .ok line => (true, line)
  | .error why => (false, why)

-- `@reject` の例は、診断を出して失敗したときだけ、決めた通りである
#guard verdict (judge onlyJs (.failed 1 "x") "x\nerror: only supported on the JS target\nhint: use js\n") ==
  (true, "error: only supported on the JS target")
-- 警告、ヒント、字下げした続きの行に本文が現れても、拒否したことにしない
#guard verdict (judge regular (.failed 1 "x") "error: f is treated as a regular function\n") ==
  (true, "error: f is treated as a regular function")
#guard verdict (judge regular (.failed 1 "ld: x") "warning: f is treated as a regular function\nld: x\n") ==
  (false, "終了コード 1 で失敗したが、診断 TcRegular が出力に無い（出力の初めの行: ld: x）")
#guard verdict (judge regular (.failed 1 "error: other") "error: other\n  f is treated as a regular function\nhint: f is treated as a regular function\n") ==
  (false, "終了コード 1 で失敗したが、診断 TcRegular が出力に無い（出力の初めの行: error: other）")
#guard verdict (judge onlyJs (.failed 1 "error: other") "error: other\n") ==
  (false, "終了コード 1 で失敗したが、診断 CliOnlyJs が出力に無い（出力の初めの行: error: other）")
#guard verdict (judge onlyJs .compiled "") == (false, "コンパイルできた（診断 CliOnlyJs を出して失敗するはず）")
#guard verdict (judge onlyJs (.crashed "終了コード 133") "error: only supported on the JS target\n") ==
  (false, "コンパイラが異常終了した（終了コード 133）（診断 CliOnlyJs を出して失敗するはず）")
#guard verdict (judge onlyJs (.halted "時間切れ") "") == (false, "時間切れ（診断 CliOnlyJs を出して失敗するはず）")
#guard verdict (judge sv (.failed 1 "x") "error[SV004]: float\n") == (true, "error[SV004]: float")
#guard verdict (judge sv (.failed 1 "error[SV006]: slice") "error[SV006]: slice\n") ==
  (false, "終了コード 1 で失敗したが、診断 SV004 が出力に無い（出力の初めの行: error[SV006]: slice）")

-- 逆の確認では、同じ種類の診断を探す（エラーコードは、同じ系列のコードも見つける）
#guard hits [onlyJs, sv] "error: bad\n" == []
#guard hits [onlyJs, sv] "x\nerror: only supported on the JS target\n" == [("CliOnlyJs", "error: only supported on the JS target")]
#guard hits [onlyJs, sv] "error[SV006]: slice\n" == [("SV004", "error[SV006]: slice")]

end CmVerify.Bnf.Source.Test
