import CmVerify.Bnf.Diagnostic

/-!
# 実装の診断の確認

ビルドのときに、小さな一覧と表で、読み方と、出力との照合を確かめる。
-/

namespace CmVerify.Bnf.Diagnostic.Test

/-- 確認に使う、識別子の一覧 -/
def ids : String :=
  "enum class Lang : int {\n    En,\n    Count,\n};\n\nenum class MsgId : int {\n    // ===== cli =====\n    CliOnlyJs,\n    CliDetected,  // 注釈\n    TcShort,\n    Count,\n};\n"

/-- 確認に使う、本文の表（`rows` は、表の中身） -/
def texts (rows : String) : String :=
  "// 説明\nconstexpr const char* kMessages[kMessageCount][kLangCount] = {\n" ++ rows ++ "};\n// clang-format on\nint other() { return 0; }\n"

/-- 一覧と同じ順の、表の中身 -/
def rows : String :=
  "    // ===== cli =====\n    // CliOnlyJs\n    {\"error: async/await is only supported on the JS target\\n\",\n     \"エラー\\n\"},\n" ++
  "    // CliDetected\n    {\"  function {0} detected \"\n     \"(in \\\"{1}\\\")\\n\",\n     nullptr},\n" ++
  "    // TcShort\n    {\"{0}: {1}\",\n     \"{0}: {1}\"},\n"

/-- 確認に使う、診断の表 -/
def catalog : Option Catalog := (Catalog.make ids (texts rows)).toOption

/-- 読めなかった理由 -/
def reason (r : Except String α) : Option String :=
  match r with
  | .ok _ => none
  | .error why => some why

-- 一覧は、注釈を読み飛ばして、最後の `Count` を除く
#guard (parseIds ids).toOption == some ["CliOnlyJs", "CliDetected", "TcShort"]
-- 表は、英語の列だけを読む（続けて書いた文字列は、つなげる。エスケープは、戻す）
#guard (parseRows (texts rows)).toOption == some [
  { label := some "CliOnlyJs", english := "error: async/await is only supported on the JS target\n" },
  { label := some "CliDetected", english := "  function {0} detected (in \"{1}\")\n" },
  { label := some "TcShort", english := "{0}: {1}" }]
#guard catalog.map (·.entries.length) == some 3
#guard (catalog.bind (·.find "CliDetected")) == some "  function {0} detected (in \"{1}\")\n"
#guard (catalog.bind (·.find "CliMissing")) == none

-- 読み方に合わない書き方は、読まずに失敗にする
#guard reason (parseIds "enum class Other { A, };") == some "識別子の一覧の始まり（`enum class MsgId`）が、ちょうど1回は現れない"
#guard reason (parseIds "enum class MsgId : int {\n    A = 3,\n    Count,\n};") == some "2 行: 読めない文字 `=`"
#guard reason (parseIds "enum class MsgId : int {\n    A,\n    B,\n};") == some "識別子の一覧の最後が、`Count` でない: B"
#guard reason (parseRows "int x;") == some "本文の表の始まり（`kMessages[kMessageCount][kLangCount] = {`）が、ちょうど1回は現れない"
#guard reason (parseRows (texts "    {\"a\\q\", nullptr},\n")) == some "3 行: 文字列のリテラルの中の `\\q` を、読めない"
#guard reason (parseRows (texts "    {nullptr, \"a\"},\n")) == some "本文の表の 1 番目の行の英語の列に、文字列でないものがある"
#guard reason (parseRows (texts "    {\"a\", \"b\"},\n    {\"c\",\n")) == some "本文の表が、行の途中で終わっている"
-- 一覧と表で、数か、注釈の名前が合わなければ、失敗にする
#guard reason (Catalog.make ids (texts "    // CliOnlyJs\n    {\"a\", nullptr},\n")) == some "識別子が 3 個で、本文の表の行が 1 個である（同じ数のはず）"
#guard reason (Catalog.make ids (texts "    // CliOnlyJs\n    {\"a\", nullptr},\n    // TcShort\n    {\"b\", nullptr},\n    // CliDetected\n    {\"c\", nullptr},\n")) ==
  some "本文の表の、識別子 CliDetected の場所の行の注釈が、TcShort である（一覧と表の順が合っていない）"

-- 本文は、数のある埋め込みの所で分ける
#guard split "a {0} b {12}" == ["a ", " b ", ""]
#guard split "{0}" == ["", ""]
#guard split "f({}) {x} {1" == ["f({}) {x} {1"]
#guard split "{{0}}" == ["{", "}"]
#guard firstLine "\n  \nfirst {0}\nsecond\n" == "first {0}"

-- 分けたものが、この順に、重ならずに現れる行だけが合う
#guard inOrder ["ab", "ab"] "xabab"
#guard !inOrder ["ab", "ab"] "xab"
#guard !inOrder ["b", "a"] "ab"
#guard inOrder ["", "a", ""] "xa"
#guard inOrder ["aab"] "aaab"

/-- 診断の名前から、探すときの形を作る -/
def pattern (diag : String) : Option Pattern := catalog.bind fun c => (Pattern.of c diag).toOption

-- メッセージの識別子は、本文の初めの行で探す
#guard pattern "CliOnlyJs" == some (.message "CliOnlyJs" ["error: async/await is only supported on the JS target"])
#guard (pattern "CliOnlyJs").map (·.fits "error: async/await is only supported on the JS target") == some true
#guard (pattern "CliOnlyJs").map (·.fits "error: async/await is only supported") == some false
#guard (pattern "CliDetected").map (·.fits "error: 1:2:  function f detected (in \"g\")") == some true
#guard (pattern "CliDetected").map (·.fits "error[E1]:  function f detected (in \"g\")") == some true
#guard (pattern "CliDetected").map (·.fits "error:  function f detected") == some false
-- エラーの行でなければ、本文が現れても合わない（警告、ヒント、字下げした続きの行、行の途中の `error:`）
#guard (pattern "CliDetected").map (·.fits "  function f detected (in \"g\")") == some false
#guard (pattern "CliDetected").map (·.fits "warning:  function f detected (in \"g\")") == some false
#guard (pattern "CliDetected").map (·.fits "hint:  function f detected (in \"g\")") == some false
#guard (pattern "CliOnlyJs").map (·.fits "  error: async/await is only supported on the JS target") == some false
#guard (pattern "CliOnlyJs").map (·.fits "a.cm:1:1: error: async/await is only supported on the JS target") == some false
#guard isError "error: x" && isError "error[SV004]: x"
#guard !isError "errors: 0" && !isError "syntax error: x" && !isError " error: x" && !isError ""
-- エラーコードは、行の初めの `error[コード]` で探す
#guard pattern "SV004" == some (.code "SV004")
#guard (pattern "SV004").map (·.fits "error[SV004]: floating-point types") == some true
#guard (pattern "SV004").map (·.fits "error[SV006]: dynamic arrays") == some false
#guard (pattern "SV004").map (·.fits "note: see error[SV004]: floating-point types") == some false
-- 同じ種類の診断は、メッセージなら同じ本文、エラーコードなら同じ系列のコード
#guard (pattern "SV004").map (·.alike "error[SV006]: dynamic arrays") == some true
#guard (pattern "SV004").map (·.alike "error[SVX]: other") == some false
#guard (pattern "SV004").map (·.alike "error[JS]: other") == some false
#guard (pattern "JS").map (·.alike "error[JS]: other") == some true
#guard (pattern "CliOnlyJs").map (·.alike "error: async/await is only supported on the JS target") == some true
#guard (pattern "CliOnlyJs").map (·.alike "  function f detected (in \"g\")") == some false
-- 同じ種類の診断は、エラーの行でなくても数える（`@reject` の無い選択肢に、少しでも出れば気づくため）
#guard (pattern "CliDetected").map (·.alike "  function f detected (in \"g\")") == some true
#guard (pattern "SV004").map (·.alike "note: see error[SV006]: dynamic arrays") == some true

-- 実装に無い診断と、本文が短くて見分けられない診断は、理由を返す
#guard catalog.map (fun c => reason (Pattern.of c "CliMissing")) ==
  some (some "診断 CliMissing が、実装のメッセージの識別子の一覧に無く、エラーコードの形（英大文字と数字）でもない")
#guard catalog.map (fun c => reason (Pattern.of c "TcShort")) ==
  some (some "診断 TcShort の本文 `{0}: {1}` は、埋め込みを除くと 1 文字で、出力の中で見分けられない")

-- 出力の中の、合う初めの行を返す
#guard firstHit (fun l => inOrder ["only"] l) "first\n  the only one \nonly two\n" == some "the only one"
#guard firstHit (fun l => inOrder ["none"] l) "first\nsecond\n" == none

end CmVerify.Bnf.Diagnostic.Test
