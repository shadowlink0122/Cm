import CmVerify.Bnf.Check
import CmVerify.Bnf.Corpus

/-!
# コーパスでの確認の確認

ビルドのときに、小さな文法とファイルで、数え方と誤りの出し方を確かめる。
-/

namespace CmVerify.Bnf.Corpus.Test

/-- 確認に使う字句解析器 -/
def lexer : Option Lexer :=
  (checkText [("lex.bnf", "@grammar lex\n@skip space ::= [ \\n]+\n@token name ::= [a-z]+\n@token number ::= [0-9]+\n")]).lexers.lookup "lex"

/-- 確認に使うファイル（`b.cm` は、字句に分けられない） -/
def sources : List Source := [
  { label := "tests/a.cm", bytes := "ab 12 c\n".toUTF8 },
  { label := "tests/b.cm", bytes := "ab\n  ? c\n".toUTF8 },
  { label := "libs/c.cm", bytes := "7".toUTF8 }]

/-- 除外の一覧と、ファイルの集まりで、確認した結果 -/
def result (excludes : String) (files : List Source) : Option Result :=
  lexer.map fun lx => run lx (parseExcludes excludes).1 files

-- 除外の一覧は、パスと理由を読む（`#` で始まる行と空行は読み飛ばす）
#guard parseExcludes "# 注釈\n\ntests/b.cm 字句の誤りを確かめるテスト である\n  libs/x.cm\t理由\n" ==
  ([{ path := "tests/b.cm", reason := "字句の誤りを確かめるテスト である", line := 3 }, { path := "libs/x.cm", reason := "理由", line := 4 }], [])
-- 理由の無い行と、同じパスの2回目は、誤りにする
#guard (parseExcludes "tests/b.cm\n").2 == ["1 行: 理由が無い（パスの後ろに、空白で区切って書く）: tests/b.cm"]
#guard (parseExcludes "a.cm 理由\na.cm 別の理由\n").2 == ["2 行: 同じパスが2回ある: a.cm"]

-- 字句に分けられないファイルは、位置と文字を出して、誤りにする
#guard (result "" sources).map (·.errors) == some ["tests/b.cm:2:3: どの字句の規則にも一致しない: `?`（U+003F）"]
#guard (result "" sources).map (fun r => (r.files, r.tokens, r.skipped, r.counts.toList)) == some (2, 4, 3, [3, 2, 2])

-- 除外の一覧にあるファイルは、誤りにせず、止まった位置と理由を残す
#guard (result "tests/b.cm 理由" sources).map (·.errors) == some []
#guard (result "tests/b.cm 理由" sources).map (·.excluded) == some [("tests/b.cm", "2 行 3 列の `?`（U+003F）", "理由")]
#guard (result "tests/b.cm 理由" sources).map (·.files) == some 2

-- 一覧にあるのに字句に分けられるファイルと、調べたファイルの中に無いファイルは、誤りにする
#guard (result "tests/b.cm 理由\ntests/a.cm 理由" sources).map (·.errors) ==
  some ["tests/a.cm: 除外の一覧（2 行）にあるのに、字句に分けられた（一覧から消す）"]
#guard (result "tests/b.cm 理由\ntests/z.cm 理由" sources).map (·.errors) ==
  some ["除外の一覧（2 行）の tests/z.cm が、調べたファイルの中に無い（ファイルが無いか、`.error` がある）"]

-- 調べたファイルが0個なら、誤りにする
#guard (result "" []).map (·.errors) == some ["調べたファイルが0個である（ディレクトリの指定を確かめる）"]

-- 空のファイルは、字句が0個のファイルとして数える
#guard (result "" [{ label := "tests/e.cm", bytes := ByteArray.empty }]).map (fun r => (r.files, r.tokens, r.errors)) == some (1, 0, [])

end CmVerify.Bnf.Corpus.Test
