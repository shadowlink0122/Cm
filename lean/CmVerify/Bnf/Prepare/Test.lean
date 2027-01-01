import CmVerify.Bnf.Prepare

/-!
# 字句に分ける前の書き換えの確認

ビルドのときに、条件付きコンパイルと、`import` の行の書き換えを、実装の結果と比べて決めた入力で確かめる。
-/

namespace CmVerify.Bnf.Prepare.Test

/-- 定義されている名前を `defined` として書き換えた結果（誤りにする形があれば、その説明も返す） -/
def run (defined : List String) (source : String) : String × List String :=
  let r := conditional defined.contains source.toUTF8
  ((String.fromUTF8? r.bytes).getD "?", r.issues)

/-- 書き換えた結果だけ -/
def text (defined : List String) (source : String) : String := (run defined source).1

-- 指示の行と、無効な枝の行は、空行になる（行の数は変わらない）
#guard text ["A"] "a\n#ifdef A\nb\n#else\nc\n#end\nd\n" == "a\n\nb\n\n\n\nd\n"
#guard text [] "a\n#ifdef A\nb\n#else\nc\n#end\nd\n" == "a\n\n\n\nc\n\nd\n"
#guard text [] "#ifndef A\nb\n#endif\n" == "\nb\n\n"
#guard text ["A"] "#ifndef A\nb\n#endif\n" == "\n\n\n"
-- 最後の行が改行で終わっていなければ、結果も改行で終わらない
#guard text [] "a\n#ifdef A\nb\n#end" == "a\n\n\n"
#guard text [] "a" == "a"
#guard text [] "" == ""
#guard text [] "\n" == "\n"
-- 入れ子のブロックは、外側が無効なら、内側の枝も全て無効になる
#guard text ["B"] "#ifdef A\n#ifdef B\nx\n#else\ny\n#end\n#else\nz\n#end\n" == "\n\n\n\n\n\n\nz\n\n"
#guard text ["A"] "#ifdef A\n#ifdef B\nx\n#else\ny\n#end\n#else\nz\n#end\n" == "\n\n\n\ny\n\n\n\n\n"
#guard text ["A", "B"] "#ifdef A\n#ifdef B\nx\n#else\ny\n#end\n#else\nz\n#end\n" == "\n\nx\n\n\n\n\n\n\n"
-- 2つ目の `#else` は、有効な枝が既にあるので、無効になる
#guard text [] "#ifdef A\nx\n#else\ny\n#else\nz\n#end\n" == "\n\n\ny\n\n\n\n"
-- 行の先頭の空白とタブは読み飛ばし、`#` と指示の名前の間に空白があると、指示にならない
#guard text [] "  \t#ifdef A\nx\n \t #end\n" == "\n\n\n"
#guard text [] "# ifdef A\nx\n" == "# ifdef A\nx\n"
#guard text [] "x #ifdef A\ny\n" == "x #ifdef A\ny\n"
-- 知らない指示と、名前が続いた指示は、普通の行になる
#guard text [] "#include A\n#ifdefA\n#[attr]\n" == "#include A\n#ifdefA\n#[attr]\n"
-- 名前の後ろに続く文字は、読み飛ばす（名前は、英数字と `_` の並び）
#guard text ["A"] "#ifdef A // 注釈\nx\n#end // 注釈\n" == "\nx\n\n"
#guard text ["A"] "#ifdef A-B\nx\n#endif\n" == "\nx\n\n"
-- 名前の無い `#ifdef` は、定義されていない名前として扱う
#guard text ["A"] "#ifdef\nx\n#end\n" == "\n\n\n"
-- `\r\n` の行は、`\r` を残したまま出力し、指示の行は `\n` だけになる
#guard text ["A"] "a\r\n#ifdef A\r\nb\r\n#end\r\n" == "a\r\n\nb\r\n\n"
-- 文字列や注釈の中でも、行の先頭が指示なら、指示として読む
#guard text [] "/*\n#ifdef A\n*/\nx\n#end\n" == "/*\n\n\n\n\n"

-- 実装が誤りにする形は、説明を返す
#guard (run [] "#else\n").2 == ["1 行: 対応する `#ifdef` の無い `#else`"]
#guard (run [] "x\n#end\n").2 == ["2 行: 対応する `#ifdef` の無い `#end`"]
#guard (run [] "#ifdef A\n#ifndef B\n").2 == ["1 行: `A` の条件のブロックが、閉じていない", "2 行: `B` の条件のブロックが、閉じていない"]
#guard (run [] "#define A\n").2 == ["1 行: `#define` は使えない"]
#guard (run [] "#ifdef A\n#end\n").2 == []

/-- `import` の行を書き換えた結果 -/
def imports (source : String) : String := (String.fromUTF8? (wildcards source.toUTF8)).getD "?"

-- `import ` と `export import ` で始まる行の `/*` だけを、置き換える
#guard imports "import ./a/*;\n" == "import ./a/__cm_dir_wildcard__;\n"
#guard imports "  \texport import a/*::{b};\nint x = 1; /* 注釈 */\n" == "  \texport import a/__cm_dir_wildcard__::{b};\nint x = 1; /* 注釈 */\n"
#guard imports "import a/*/*;" == "import a/__cm_dir_wildcard__/__cm_dir_wildcard__;"
#guard imports "import a; /* 注釈 */\n" == "import a; /__cm_dir_wildcard__ 注釈 */\n"
-- `import` の後ろが空白でない行と、行の途中の `import` は、書き換えない
#guard imports "importer/*x*/\nx import a/*;\nexport  import a/*;\n" == "importer/*x*/\nx import a/*;\nexport  import a/*;\n"
#guard imports "import a/\n*;\n" == "import a/\n*;\n"
#guard imports "" == ""

-- 名前は、出てきた順に、1回ずつ集める（無効な枝の中の指示も含む）
#guard names "#ifdef A\n#ifndef B\n#end\n#else\n#ifdef A\n#end\n#end\n#ifdef C\n#end\n".toUTF8 == ["A", "B", "C"]
#guard blocks "#ifdef A\n#ifndef B\n#end\n#else\n#ifdef A\n#end\n#end\n#ifdef C\n#end\n".toUTF8 == [["A", "B"], ["C"]]

-- 名前が6個までなら、全ての組み合わせを作る
#guard (combinations "x\n".toUTF8).toOption == some [[]]
#guard (combinations "#ifdef A\n#end\n#ifdef B\n#end\n".toUTF8).toOption == some [[], ["B"], ["A"], ["A", "B"]]
#guard ((combinations "#ifdef A\n#ifdef B\n#ifdef C\n#ifdef D\n#ifdef E\n#ifdef F\n".toUTF8).toOption.map (·.length)) == some 64

/-- 名前が7個のソース（一番外側のブロックは、名前が2個のものと、1個のものが5個） -/
def many : String := "#ifdef A\n#ifdef B\n#end\n#end\n" ++ String.join (["C", "D", "E", "F", "G"].map fun n => s!"#ifdef {n}\n#end\n")

-- 名前が6個を超えると、一番外側のブロックごとの組み合わせに絞る
#guard ((combinations many.toUTF8).toOption.map (·.length)) == some 18
#guard ((combinations many.toUTF8).toOption.map (·.take 4)) == some [[], ["C", "D", "E", "F", "G"], ["B"], ["B", "C", "D", "E", "F", "G"]]
-- 1つのブロックの中の名前が6個を超えると、誤りにする
#guard (combinations ("#ifdef A\n" ++ many ++ "#end\n").toUTF8).toOption == none

end CmVerify.Bnf.Prepare.Test
