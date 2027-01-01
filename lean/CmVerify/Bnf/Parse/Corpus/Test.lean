import CmVerify.Bnf.Check
import CmVerify.Bnf.Parse.Corpus

/-!
# 構文のコーパスでの確認の確認

ビルドのときに、小さな文法とファイルで、数え方と誤りの出し方を確かめる。
-/

namespace CmVerify.Bnf.Parse.Corpus.Test

open CmVerify.Bnf.Corpus (Source parseExcludes)

/-- 字句の規則（確認に使う文法が取り込む） -/
def lexFile : String × String :=
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@token name ::= [a-z]+
@token number ::= [0-9]+
@token op ::= '=' | ';'
")

/-- 確認に使う構文の規則 -/
def plain : String :=
"s ::= @Items item*
item ::= @Set name '=' number ';'
       | @Use name ';'
       | @Zero ';'
"

/-- 同じ入力に2通りの導出がある構文の規則（`x;` は、`Use` とも `Name` とも読める） -/
def doubled : String :=
"s ::= @Items item*
item ::= @Set name '=' number ';'
       | @Use name ';'
       | @Name word ';'
word ::= @Word name
"

/-- 構文の規則 `rules` を持つ文法の表と、字句解析器 -/
def setupWith (rules : String) : Option (Table × Lexer) :=
  let checked := checkText [lexFile, ("g.bnf", "@grammar g\n@import lex\n@start s\n" ++ rules)]
  match checked.views.find? (·.grammar.name == "g"), checked.lexers.lookup "g" with
  | some v, some lx => (Table.make v lx).toOption.map (·, lx)
  | _, _ => none

/-- 確認に使う文法の表と、字句解析器 -/
def setup : Option (Table × Lexer) := setupWith plain

/-- 確認に使うファイル（`b.cm`、`d.cm`、`e.cm` は、構文解析できない） -/
def sources : List Source := [
  { label := "tests/common/a.cm", bytes := "x = 1;\ny;\n".toUTF8 },
  { label := "tests/common/b.cm", bytes := "x = 1;\ny = ;\n".toUTF8 },
  { label := "tests/common/c.cm", bytes := "#ifdef A\nx = 1;\n#else\ny;\n#end\n".toUTF8 },
  { label := "libs/d.cm", bytes := "#ifdef A\nx 1;\n#end\ny;\n".toUTF8 },
  { label := "libs/e.cm", bytes := "x = ?;\n".toUTF8 },
  { label := "tests/sv/f.cm", bytes := "x x;\n".toUTF8 }]

/-- 構文解析できるファイルだけの集まり -/
def good : List Source := sources.filter fun s => ["tests/common/a.cm", "tests/common/c.cm"].contains s.label

/-- 構文解析できるファイルと、対象から外すファイルの集まり -/
def mixed : List Source := good ++ sources.filter (·.label == "tests/sv/f.cm")

/-- 除外の一覧、対象から外す名前、ファイルの集まりで、確認した結果 -/
def result (excludes : String) (skips : List String) (files : List Source) (parallel : Bool := false) : Option Result :=
  setup.map fun (t, lx) => run t lx (parseExcludes excludes).1 skips files parallel

/-- 結果のうち、数えたもの（ファイル、構文解析の回数、字句、条件付きコンパイルの名前を含むファイル、ディレクトリごとの数） -/
def counts (r : Result) : Nat × Nat × Nat × Nat × List (String × Nat × Nat × Nat) :=
  (r.files, r.parses, r.tokens, r.conditional, r.groups)

-- 構文解析できないファイルは、止まった位置と、そこに書ける字句を出して、誤りにする
-- （条件付きコンパイルの名前の組み合わせの1つだけで読めないときは、その組み合わせも出す。字句に分けられないファイルも、誤りにする）
#guard (result "" ["tests/sv/"] sources).map (·.errors) == some [
  "tests/common/b.cm:2:5: 構文の規則に一致しない字句 `;`（ここに書ける字句: number）",
  "libs/d.cm:2:3: 構文の規則に一致しない字句 `1`（ここに書ける字句: '='、';'）（条件付きコンパイルの名前のうち、A を定義されているとしたとき）",
  "libs/e.cm:1:5: どの字句の規則にも一致しない: `?`（U+003F）"]

-- 構文解析できたファイルだけを数える（`c.cm` は、名前 `A` が定義されている、いないの2通りで構文解析する）
#guard (result "" ["tests/sv/"] sources).map counts == some (2, 3, 12, 1, [("tests/common", 2, 3, 12)])
#guard (result "" ["tests/sv/"] sources).map (·.skipped) == some [("tests/sv/", 1)]

-- 導出が使った選択肢を数え、1回も使われなかった選択肢を挙げる
#guard (result "" ["tests/sv/"] sources).map (·.uses.toList) == some [3, 2, 2, 0]
#guard (setup.bind fun (t, _) => (result "" ["tests/sv/"] sources).map (unused t)) == some ["item.Zero"]

-- 入力に2通りの導出があったときは、取り出さなかった方の導出が使った選択肢を、構文解析の回数と、初めにあったファイルと一緒に挙げる
#guard (setup.bind fun (t, _) => (result "" ["tests/sv/"] sources).map (ambiguous t)) == some []
#guard ((setupWith doubled).map fun (t, lx) => ambiguous t (run t lx [] [] good)) == some [("item.Name", 2, "tests/common/a.cm")]

-- 除外の一覧にあるファイルは、誤りにせず、止まった位置と理由を残す
#guard (result "tests/common/b.cm 理由" ["tests/sv/"] sources).map (·.excluded) ==
  some [("tests/common/b.cm", "2 行 5 列の `;`", "理由")]
#guard (result "tests/common/b.cm 理由" ["tests/sv/"] sources).map (·.errors.length) == some 2

-- 一覧にあるのに構文解析できるファイルと、調べたファイルの中に無いファイル（対象から外したファイルを含む）は、誤りにする
#guard (result "tests/common/a.cm 理由\ntests/z.cm 理由\ntests/sv/f.cm 理由" ["tests/sv/"] mixed).map (·.errors) == some [
  "tests/common/a.cm: 除外の一覧（1 行）にあるのに、構文解析できた（一覧から消す）",
  "除外の一覧（2 行）の tests/z.cm が、調べたファイルの中に無い（ファイルが無いか、`.error` があるか、対象から外してある）",
  "除外の一覧（3 行）の tests/sv/f.cm が、調べたファイルの中に無い（ファイルが無いか、`.error` があるか、対象から外してある）"]

-- 調べたファイルが0個なら、誤りにする（全てのファイルを対象から外したときも同じ）
#guard (result "" [] []).map (·.errors) == some ["調べたファイルが0個である（ディレクトリの指定を確かめる）"]
#guard (result "" ["tests/sv/"] (sources.filter (·.label == "tests/sv/f.cm"))).map (·.errors) ==
  some ["調べたファイルが0個である（ディレクトリの指定を確かめる）"]

-- 対象から外す名前は、名前の先頭で比べる（ファイルの名前の途中まででもよい）
#guard (result "" ["tests/sv/f"] mixed).map (fun r => (r.skipped, r.errors)) ==
  some ([("tests/sv/f", 1)], [])
-- 当てはまるファイルが無い名前と、外せないディレクトリのファイルに当てはまる名前は、誤りにする
#guard (result "" ["tests/none/"] good).map (·.errors) == some ["対象から外す tests/none/ に当てはまるファイルが、1つも無い（引数を確かめる）"]
#guard (result "" ["tests/common/a"] good).map (·.errors) ==
  some ["対象から外せない tests/common/ のファイルを、外している: tests/common/a.cm（引数を確かめる）"]

-- 条件付きコンパイルの指示の誤りと、組み合わせを作れない数の名前は、誤りにする
#guard (result "" [] [{ label := "libs/g.cm", bytes := "#ifdef A\ny;\n".toUTF8 }]).map (·.errors) ==
  some ["libs/g.cm: 条件付きコンパイルの指示に誤りがある（1 行: `A` の条件のブロックが、閉じていない）"]
#guard (result "" [] [{ label := "libs/h.cm", bytes := ("\n".intercalate (["A", "B", "C", "D", "E", "F", "G"].map ("#ifdef " ++ ·) ++ List.replicate 7 "#end")).toUTF8 }]).map (·.errors) ==
  some ["libs/h.cm: 1つの条件のブロックの中に、名前が 7 個ある（6 個までしか、組み合わせを作れない）"]

-- 空のファイルは、字句が0個のファイルとして数える（確認に使う文法は、空の入力に一致する）
#guard (result "" [] [{ label := "libs/i.cm", bytes := ByteArray.empty }]).map (fun r => (r.files, r.parses, r.tokens, r.errors)) == some (1, 1, 0, [])

-- 別々のスレッドで進めても、結果は同じになる
#guard (result "tests/common/b.cm 理由" ["tests/sv/"] (sources ++ good ++ good ++ good) true).map (fun r => (counts r, r.uses.toList, r.excluded, r.errors)) ==
  (result "tests/common/b.cm 理由" ["tests/sv/"] (sources ++ good ++ good ++ good)).map (fun r => (counts r, r.uses.toList, r.excluded, r.errors))

-- ファイルは、調べるディレクトリと、その直下のディレクトリごとに数える
#guard group "tests/common/types/a.cm" == "tests/common"
#guard group "libs/std/a.cm" == "libs/std"
#guard group "examples/a.cm" == "examples"

#guard pieces 2 [1, 2, 3, 4, 5] == [[1, 2], [3, 4], [5]]
#guard pieces 8 ([] : List Nat) == []

end CmVerify.Bnf.Parse.Corpus.Test
