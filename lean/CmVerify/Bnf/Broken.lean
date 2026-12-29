import CmVerify.Bnf.Check

/-!
# 誤りを検出できることの確認に使う文法

検査が見つけるはずの誤りを1つずつ含む、小さい文法である。
`cmbnf check` が毎回検査に通し、決めた誤りが、決めたファイルと行に報告されることを確かめる（`Bnf/Check/Test.lean` の `#guard` も同じものを確かめる）。
決めた誤りのほかに誤りが出たときも、検出できなかったものとして扱う（別の誤りに紛れて、見逃しに気づけなくなるため）。
-/

namespace CmVerify.Bnf

/-- 誤りを含む文法と、報告されるはずの誤り -/
structure Broken where
  /-- 何の誤りか -/
  name : String
  /-- ファイル（パスと中身） -/
  files : List (String × ByteArray)
  /-- 報告されるはずの誤り（種類、ファイル、行）の全て -/
  expect : List (Kind × String × Nat)
  /-- オートマトンの状態の数の上限 -/
  limit : Nat := 50000

namespace Broken

/-- 行を並べて、ファイルの中身にする -/
def text (lines : List String) : ByteArray := ("\n".intercalate lines ++ "\n").toUTF8

/-- 誤りの無い字句の文法（6行） -/
def lex : String × ByteArray :=
  ("lex.bnf", text [
    "@grammar lex",
    "@skip space ::= [ \\n]+",
    "@token word ::= letter+",
    "@token number ::= [0-9]+",
    "@token sign ::= '+' | '(' | ')'",
    "@fragment letter ::= [a-z]"])

/-- `lex` を取り込む構文の文法（`rest` は4行目から） -/
def syn (rest : List String) : String × ByteArray :=
  ("syn.bnf", text (["@grammar syn", "@import lex", "@start expr"] ++ rest))

/-- 誤りの無い構文の規則（4行目から8行目） -/
def rules : List String := [
  "expr ::= @Add expr '+' term",
  "       | term",
  "term ::= @Num number",
  "       | @Name word",
  "       | @Paren '(' expr ')'"]

/-- `syn` を取り込む文法（`rest` は4行目から） -/
def ext (rest : List String) : String × ByteArray :=
  ("ext.bnf", text (["@grammar ext", "@import syn", "@start expr"] ++ rest))

/-- `lex` を取り込む出力の文法（`rest` は4行目から。名前が `.output` で終わるので、先読みの検査の対象になる） -/
def out (rest : List String) : String × ByteArray :=
  ("x/output.bnf", text (["@grammar x.output", "@import lex", "@start top"] ++ rest))

/-- 1つのファイルだけの文法（`rest` は2行目から） -/
def one (rest : List String) : List (String × ByteArray) := [("a.bnf", text ("@grammar a" :: rest))]

/-- 誤りを含む文法の全て -/
def all : List Broken := [
  -- 書式（BNF-01）
  { name := "知らない指示", files := one ["@tokn x ::= 'a'"], expect := [(.unknownDirective, "a.bnf", 2)] },
  { name := "閉じていない `'`", files := one ["@token x ::= 'a"], expect := [(.unclosedLiteral, "a.bnf", 2)] },
  { name := "閉じていない `[`", files := one ["@token x ::= [a-z"], expect := [(.unclosedClass, "a.bnf", 2)] },
  { name := "閉じていない `(`", files := one ["@token x ::= ( 'a'", "             | 'b'"], expect := [(.unclosedParen, "a.bnf", 2)] },
  { name := "`::=` の無い規則", files := one ["@token x ::= 'a'", "y 'b'"], expect := [(.missingDefine, "a.bnf", 3)] },
  { name := "`::=` の無い `@token`", files := one ["@token x 'a'"], expect := [(.missingDefine, "a.bnf", 2)] },
  { name := "`@grammar` の無いファイル", files := [("a.bnf", text ["@token x ::= 'a'"])], expect := [(.missingGrammar, "a.bnf", 1)] },
  { name := "`@grammar` の名前とパスの食い違い"
    files := [("a/b.bnf", text ["@grammar a.c", "@token x ::= 'a'"])]
    expect := [(.nameMismatch, "a/b.bnf", 1)] },
  { name := "同じ規則の二重の定義", files := one ["@token x ::= 'a'", "@token x ::= 'b'"], expect := [(.duplicateRule, "a.bnf", 3)] },
  { name := "取り込んだ規則と同じ名前の規則"
    files := [lex, ("b.bnf", text ["@grammar b", "@import lex", "@token number ::= '#'"])]
    expect := [(.duplicateRule, "b.bnf", 3)] },
  { name := "取り込んだ文法どうしの同じ名前の規則"
    files := [("a.bnf", text ["@grammar a", "@token x ::= 'a'"]), ("b.bnf", text ["@grammar b", "@token x ::= 'b'"]),
      ("c.bnf", text ["@grammar c", "@import a", "@import b"])]
    expect := [(.duplicateRule, "c.bnf", 3)] },
  { name := "読めない文字", files := one ["@token x ::= \"a\""], expect := [(.unknownChar, "a.bnf", 2)] },
  { name := "リテラルの知らないエスケープ", files := one ["@token x ::= '\\q'"], expect := [(.badEscape, "a.bnf", 2)] },
  { name := "文字の集合の知らないエスケープ", files := one ["@token x ::= [\\q]"], expect := [(.badEscape, "a.bnf", 2)] },
  { name := "空のリテラル", files := one ["@token x ::= ''"], expect := [(.emptyLiteral, "a.bnf", 2)] },
  { name := "空の文字の集合", files := one ["@token x ::= [^]"], expect := [(.badClass, "a.bnf", 2)] },
  { name := "逆向きの範囲", files := one ["@token x ::= [z-a]"], expect := [(.badClass, "a.bnf", 2)] },
  { name := "端の無い範囲", files := one ["@token x ::= [a-]"], expect := [(.badClass, "a.bnf", 2)] },
  { name := "文字の集合の中のASCIIでない文字", files := one ["@token x ::= [あ]"], expect := [(.badClass, "a.bnf", 2)] },
  { name := "規則の名前の `.`", files := one ["@token x.y ::= 'a'"], expect := [(.badName, "a.bnf", 2)] },
  { name := "ファイルの名前の `.`"
    files := [("a.b.bnf", text ["@grammar a.b", "@token x ::= 'a'"])]
    expect := [(.badName, "a.b.bnf", 1)] },
  { name := "引数の無い指示", files := one ["@import", "@token x ::= 'a'"], expect := [(.badDirective, "a.bnf", 2)] },
  { name := "形の違う `@reject`", files := one ["@reject x E001", "@token x ::= 'a'"], expect := [(.badDirective, "a.bnf", 2)] },
  { name := "字下げした行から始まるファイル"
    files := [("a.bnf", text ["  @token x ::= 'a'", "@grammar a"])]
    expect := [(.badLineStart, "a.bnf", 1)] },
  { name := "字下げしていない続きの行", files := one ["@token x ::= 'a'", "| 'b'"], expect := [(.badLineStart, "a.bnf", 3)] },
  { name := "対応する `(` の無い `)`", files := one ["@token x ::= 'a' )"], expect := [(.strayParen, "a.bnf", 2)] },
  { name := "空の選択肢", files := one ["@token x ::= 'a' | | 'b'"], expect := [(.emptyAlternative, "a.bnf", 2)] },
  { name := "右辺の無い規則", files := one ["@token x ::="], expect := [(.emptyAlternative, "a.bnf", 2)] },
  { name := "繰り返す対象の無い `*`", files := one ["@token x ::= * 'a'"], expect := [(.danglingOperator, "a.bnf", 2)] },
  { name := "選択肢の途中の名前"
    files := [lex, syn ["expr ::= term @Add term", "term ::= @Num number"]]
    expect := [(.misplacedName, "syn.bnf", 4)] },
  { name := "`( )` の中の選択肢の名前"
    files := [lex, syn ["expr ::= @Sum ( @Left number | word )"]]
    expect := [(.nameInGroup, "syn.bnf", 4)] },
  { name := "字下げした行の `::=`", files := one ["@token x ::= 'a'", "  y ::= 'b'"], expect := [(.defineInBody, "a.bnf", 3)] },
  { name := "字下げした行の指示"
    files := one ["@token x ::= 'a'", "  @skip y ::= ' '"]
    expect := [(.misplacedName, "a.bnf", 3), (.defineInBody, "a.bnf", 3)] },
  { name := "先頭でない `@grammar`"
    files := [("a.bnf", text ["@token x ::= 'a'", "@grammar a"])]
    expect := [(.grammarNotFirst, "a.bnf", 2)] },
  { name := "2回目の `@grammar`", files := one ["@grammar a", "@token x ::= 'a'"], expect := [(.grammarNotFirst, "a.bnf", 2)] },
  { name := "2回目の `@start`"
    files := [lex, syn ("@start term" :: rules)]
    expect := [(.duplicateStart, "syn.bnf", 4)] },
  { name := "UTF-8として読めないファイル"
    files := [("a.bnf", ByteArray.mk #[0x40, 0xFF, 0x0A])]
    expect := [(.notUtf8, "a.bnf", 1)] },
  { name := "書式の誤りがある文法を取り込む文法（直すまで、先の検査をしない）"
    files := [("lex.bnf", text ["@grammar lex", "@token number ::= [0-9]+", "@token sign ::= '+"]), syn rules]
    expect := [(.unclosedLiteral, "lex.bnf", 3)] },
  -- 規則の参照と到達（BNF-02）
  { name := "構文の規則からの、未定義の規則の参照"
    files := [lex, syn ["expr ::= @Add expr '+' term", "       | term", "term ::= @Num digits", "       | @Name word"]]
    expect := [(.undefinedRule, "syn.bnf", 6)] },
  { name := "字句の規則からの、未定義の規則の参照", files := one ["@token x ::= y+"], expect := [(.undefinedRule, "a.bnf", 2)] },
  { name := "未定義の規則を指す `@start`"
    files := [lex, ("syn.bnf", text (["@grammar syn", "@import lex", "@start program"] ++ rules))]
    expect := [(.undefinedRule, "syn.bnf", 3)] },
  { name := "構文の規則でない規則を指す `@start`"
    files := one ["@start x", "@token x ::= 'a'"]
    expect := [(.startNotRule, "a.bnf", 2)] },
  { name := "無い文法の `@import`", files := one ["@import b", "@token x ::= 'a'"], expect := [(.importMissing, "a.bnf", 2)] },
  { name := "循環した `@import`"
    files := [("a.bnf", text ["@grammar a", "@import b", "@token x ::= 'a'"]), ("b.bnf", text ["@grammar b", "@import a", "@token y ::= 'b'"])]
    expect := [(.importCycle, "a.bnf", 2), (.importCycle, "b.bnf", 2)] },
  { name := "自分自身の `@import`", files := one ["@import a", "@token x ::= 'a'"], expect := [(.importCycle, "a.bnf", 2)] },
  { name := "開始の規則から届かない規則"
    files := [lex, syn (rules ++ ["extra ::= @Extra number"])]
    expect := [(.unreachableRule, "syn.bnf", 9)] },
  { name := "`@start` がどこにも無い構文の規則"
    files := [lex, ("syn.bnf", text ["@grammar syn", "@import lex", "expr ::= @Num number"])]
    expect := [(.unreachableRule, "syn.bnf", 3)] },
  { name := "`@start` のある文法の、使われない字句の規則"
    files := [lex, syn (rules ++ ["@token unused ::= '#'"])]
    expect := [(.unreachableRule, "syn.bnf", 9)] },
  { name := "構文の規則も持つ、`@start` の無い文法の、使われない字句の規則"
    files := [lex, ("mid.bnf", text ["@grammar mid", "@import lex", "term ::= @Num number", "@token unused ::= '#'"]),
      ("top.bnf", text ["@grammar top", "@import mid", "@start term"])]
    expect := [(.unreachableRule, "mid.bnf", 4)] },
  { name := "使われない部品", files := one ["@token x ::= 'a'", "@fragment y ::= 'b'"], expect := [(.unusedFragment, "a.bnf", 3)] },
  { name := "使われない部品だけが使う部品"
    files := one ["@token x ::= 'a'", "@fragment y ::= z", "@fragment z ::= 'b'"]
    expect := [(.unusedFragment, "a.bnf", 3), (.unusedFragment, "a.bnf", 4)] },
  -- 選択肢の名前（BNF-03）
  { name := "選択肢の名前の重複"
    files := [lex, syn ["expr ::= @Add expr '+' term", "       | term", "term ::= @Num number", "       | @Num word"]]
    expect := [(.altNameDuplicate, "syn.bnf", 7)] },
  { name := "並びの選択肢の、名前の付け忘れ"
    files := [lex, syn ["expr ::= @Add expr '+' term", "       | term", "term ::= number", "       | '(' expr ')'"]]
    expect := [(.altNameMissing, "syn.bnf", 7)] },
  { name := "リテラルだけの選択肢の、名前の付け忘れ"
    files := [lex, syn ["expr ::= term", "term ::= number", "       | '+'"]]
    expect := [(.altNameMissing, "syn.bnf", 6)] },
  { name := "繰り返しの選択肢の、名前の付け忘れ"
    files := [lex, syn ["expr ::= number*"]]
    expect := [(.altNameMissing, "syn.bnf", 4)] },
  -- `@extend` と `@reject`（BNF-04）
  { name := "取り込み元に無い規則の `@extend`"
    files := [lex, syn rules, ext ["@extend nothing ::= @More number"]]
    expect := [(.extendMissingRule, "ext.bnf", 4)] },
  { name := "自分の規則の `@extend`"
    files := [lex, syn rules, ext ["@extend term ::= @Own own", "own ::= @Word word", "@extend own ::= @More number"]]
    expect := [(.extendMissingRule, "ext.bnf", 6)] },
  { name := "`@extend` で足した名前と、取り込んだ名前の重複"
    files := [lex, syn rules, ext ["@extend term ::= @Num word"]]
    expect := [(.extendNameDuplicate, "ext.bnf", 4)] },
  { name := "`@extend` で足した名前どうしの重複"
    files := [lex, syn rules, ext ["@extend term ::= @More word", "@extend term ::= @More number"]]
    expect := [(.extendNameDuplicate, "ext.bnf", 5)] },
  { name := "取り込み元に無い規則の `@reject`"
    files := [lex, syn rules, ext ["@reject nothing.Num E001"]]
    expect := [(.rejectMissingRule, "ext.bnf", 4)] },
  { name := "取り込み元に無い選択肢の `@reject`"
    files := [lex, syn rules, ext ["@reject term.Nothing E001"]]
    expect := [(.rejectMissingAlt, "ext.bnf", 4)] },
  { name := "自分が足した選択肢の `@reject`"
    files := [lex, syn rules, ext ["@extend term ::= @More word", "@reject term.More E001"]]
    expect := [(.rejectMissingAlt, "ext.bnf", 5)] },
  { name := "同じ選択肢の2回の `@reject`"
    files := [lex, syn rules, ext ["@reject term.Num E001", "@reject term.Num E002"]]
    expect := [(.rejectDuplicate, "ext.bnf", 5)] },
  -- 字句の規則
  { name := "字句の規則の再帰", files := one ["@token x ::= y", "@fragment y ::= 'a' y?"], expect := [(.lexRecursion, "a.bnf", 3)] },
  { name := "字句の規則の、互いの再帰"
    files := one ["@token x ::= y", "@fragment y ::= 'a' z?", "@fragment z ::= 'b' y?"]
    expect := [(.lexRecursion, "a.bnf", 3), (.lexRecursion, "a.bnf", 4)] },
  { name := "`@fragment` でない規則の参照"
    files := one ["@token x ::= 'a'", "@token y ::= x 'b'"]
    expect := [(.lexRefNotFragment, "a.bnf", 3)] },
  { name := "字句の規則の選択肢の名前", files := one ["@token x ::= @One 'a'"], expect := [(.lexAltName, "a.bnf", 2)] },
  { name := "空の文字列に一致する `@token`", files := one ["@token x ::= 'a'*"], expect := [(.emptyMatch, "a.bnf", 2)] },
  { name := "空の文字列に一致する `@skip`"
    files := one ["@token x ::= 'a'", "@skip y ::= ' '* '\\n'?"]
    expect := [(.emptyMatch, "a.bnf", 3)] },
  { name := "どの入力でも選ばれない字句の規則（識別子の後に書いた予約語）"
    files := one ["@token name ::= [a-z]+", "@token keyword ::= 'if' | 'else'"]
    expect := [(.tokenNeverWins, "a.bnf", 3)] },
  { name := "大きすぎる字句の規則"
    files := one ["@token x ::= [ab]* 'a' [ab] [ab] [ab] [ab]"]
    expect := [(.lexTooLarge, "a.bnf", 1)]
    limit := 8 },
  -- 構文の規則
  { name := "構文の規則の中の `[ ]`"
    files := [lex, syn ["expr ::= @Digit [0-9]"]]
    expect := [(.syntaxClass, "syn.bnf", 4)] },
  { name := "`@skip` の規則の参照"
    files := [lex, syn ["expr ::= @Gap number space number"]]
    expect := [(.syntaxRefSkip, "syn.bnf", 4)] },
  { name := "`@fragment` の規則の参照"
    files := [lex, syn ["expr ::= @Letter letter"]]
    expect := [(.syntaxRefFragment, "syn.bnf", 4)] },
  { name := "どの字句の規則にも一致しないリテラル"
    files := [lex, syn (rules ++ ["       | @Hash '#' term"])]
    expect := [(.literalNotTokens, "syn.bnf", 9)] },
  { name := "読み飛ばす字句を含むリテラル"
    files := [lex, syn (rules ++ ["       | @Gap 'a b'"])]
    expect := [(.literalNotTokens, "syn.bnf", 9)] },
  { name := "字句の規則が無い文法のリテラル"
    files := one ["@start x", "x ::= @One 'a'"]
    expect := [(.literalNotTokens, "a.bnf", 3)] },
  { name := "取り込む側の字句の規則で、字句に分けられなくなるリテラル"
    files := [lex, syn ["expr ::= @Inc number '++'"], ext ["@skip inc ::= '++'"]]
    expect := [(.literalNotTokens, "syn.bnf", 4)] },
  -- 先読み（BNF-05）
  { name := "出力の文法の左再帰"
    files := [lex, out ["top ::= @Add top '+' number", "      | @Num number"]]
    expect := [(.leftRecursion, "x/output.bnf", 4)] },
  { name := "出力の文法の、別の規則を通る左再帰"
    files := [lex, out ["top ::= @Top item '+'", "item ::= @Back top number", "       | @Num number"]]
    expect := [(.leftRecursion, "x/output.bnf", 4), (.leftRecursion, "x/output.bnf", 5)] },
  { name := "出力の文法の、省略できる部分の後ろの左再帰"
    files := [lex, out ["top ::= @Call word? top '('", "      | @Num number"]]
    expect := [(.leftRecursion, "x/output.bnf", 4)] },
  { name := "出力の文法の、中身が空になれる繰り返し"
    files := [lex, out ["top ::= @List", "        ( word? )* number"]]
    expect := [(.leftRecursion, "x/output.bnf", 5)] },
  { name := "先頭の2個の字句が同じ選択肢"
    files := [lex, out ["top ::= @Plus word number '+'", "      | @Open word number '('"]]
    expect := [(.lookaheadAlt, "x/output.bnf", 5)] },
  { name := "同じ規則を2回書いた、名前の無い選択肢"
    files := [lex, out ["top ::= item", "      | item", "item ::= @Item word"]]
    expect := [(.lookaheadAlt, "x/output.bnf", 5)] },
  { name := "空になれる選択肢と、後ろの字句で始まる選択肢"
    files := [lex, out ["top ::= @Top part number number", "part ::= @Pair number number", "       | @Name word?"]]
    expect := [(.lookaheadAlt, "x/output.bnf", 6)] },
  { name := "同じ規則を参照する2つの選択肢の、後ろの違いが3個目の字句から"
    files := [lex, out ["top ::= @Left pair '+'", "      | @Right pair '('", "pair ::= @Pair word number"]]
    expect := [(.lookaheadAlt, "x/output.bnf", 5)] },
  { name := "`@extend` で足した選択肢と、取り込んだ選択肢の先頭が同じ"
    files := [lex, out ["top ::= @Plus word number '+'"],
      ("y/output.bnf", text ["@grammar y.output", "@import x.output", "@start top", "@extend top ::= @Open word number '('"])]
    expect := [(.lookaheadAlt, "y/output.bnf", 4)] },
  { name := "`@start` の無い出力の文法の、先頭が同じ選択肢（取り込む2つの文法で見つかっても、1回だけ報告する）"
    files := [lex, ("x/output.bnf", text ["@grammar x.output", "@import lex", "top ::= @Plus word number '+'", "      | @Open word number '('"]),
      ("y/output.bnf", text ["@grammar y.output", "@import x.output", "@start top"]),
      ("z/output.bnf", text ["@grammar z.output", "@import x.output", "@start top"])]
    expect := [(.lookaheadAlt, "x/output.bnf", 4)] },
  { name := "`*` の中身と、後ろの字句の並びが同じ"
    files := [lex, out ["top ::= @List", "        ( word number )*", "        word number '+'"]]
    expect := [(.lookaheadRepeat, "x/output.bnf", 5)] },
  { name := "`+` の中身と、後ろの字句の並びが同じ"
    files := [lex, out ["top ::= @List ( word '+' )+ word '+' number"]]
    expect := [(.lookaheadRepeat, "x/output.bnf", 4)] },
  { name := "区切りの後ろに、繰り返しの続きも、終わりの印も書ける並び"
    files := [lex, out ["top ::= @List number ( '+' number )* ( '+' number '(' )?"]]
    expect := [(.lookaheadRepeat, "x/output.bnf", 4)] },
  { name := "`?` の中身と、後ろの字句の並びが同じ"
    files := [lex, out ["top ::= @Pair word? word word"]]
    expect := [(.lookaheadOptional, "x/output.bnf", 4)] },
  { name := "`( )` の中の、先頭の2個の字句が同じ選択"
    files := [lex, out ["top ::= @Top", "        ( word number | number | word number '+' ) '('"]]
    expect := [(.lookaheadGroup, "x/output.bnf", 5)] }]

/-- 検査が報告した誤り（種類、ファイル、行） -/
def found (b : Broken) : List (Kind × String × Nat) :=
  (check b.files b.limit).problems.map fun p => (p.kind, p.file, p.line)

/-- 決めた誤りだけが報告されたかどうか -/
def detected (b : Broken) : Bool := b.found == b.expect

/-- 報告させる文法が1つも無い、誤りの種類 -/
def uncovered : List Kind :=
  Kind.all.filter fun k => !all.any fun b => b.expect.any (·.1 == k)

end Broken

end CmVerify.Bnf
