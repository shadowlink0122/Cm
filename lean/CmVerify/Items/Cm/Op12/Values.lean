import CmVerify.Item
import CmVerify.Spec.Text

/-!
# CM-OP-12 の文字列の値と、出力の書き方

検査に使う文字列の値、値をCmの文字列リテラルにする書き方、結果を標準出力に出す書き方を置く。

- 文字列の値は、Leanの `String`（コードポイントの並び）で持つ
- Cmのソースには、`docs/tutorials/ja/advanced/strings.md` の「エスケープシーケンスとraw文字列」の表のエスケープで書く
  - 全ての文字列リテラルが補間のテンプレートになるので、波括弧は `\{` と `\}`、`$` は `\$` と書く
  - 制御文字と、表示できる文字の範囲に無い非ASCIIの文字は、`\0`、`\t`、`\n`、`\r`、`\xHH`、`\uHHHH`、`\UHHHHHHHH` で書く
- 埋め込みのNULを含む値は、リテラルに書かず、UTF-8のバイトの並びから `std::strings::from_bytes` で実行時に作る（`build`）
  - `docs/tutorials/ja/stdlib/strings/length.md` と `docs/tutorials/ja/stdlib/os.md` は、`from_bytes(utiny[])` が埋め込みのNULを含むバイトの並びを保持すると書いている
  - 埋め込みのNULを含むリテラルは、実行ファイルの中での置き場所によって、NULの後ろが切り捨てられることがある（リテラルのデータがページの先頭に置かれたとき）
  - 置き場所は、プログラムの他の部分と機械の種類で変わるので、数個のリテラルを書いた検査は、関係の無い変更で結果が変わってしまう
  - 埋め込みのNULを含むリテラルは、置き場所によらずに確かめられる専用の検査（`NulLiteral.lean`）だけに書く
- 結果の文字列は、次の3つの書き方のどれかで出力する
  - `show_text`: 値を `v=[...]` の形で1行に出力し、続けて長さとバイトを出力する（制御文字と波括弧を含まない値だけ）
  - `show_bytes`: 長さ（`len()` と `byte_len()`）と、全てのバイトの値（`byte_at(i)`）を出力する
  - `show_sum`: 長さと、全てのバイトから計算した検査値を出力する（長い文字列に使う）
- 出力する行は、必ず `v=`、`len=`、`b=` などの接頭辞で始める（検査の区切りの目印の `#` と数字、`#end` と紛れないようにするため）

長さとバイトの値を読むメソッドの規則は、`docs/design/CANONICAL_SPEC.md` の10.4節にある。
期待する値は、`CmVerify/Spec/Text.lean` の `len`、`byteLen`、`utf8` で求める。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 1つのコードポイントだけの文字列（Leanの文字列リテラルの4桁の16進の形では書けない、U+10000以上のコードポイントに使う） -/
def cp (n : Nat) : String := String.singleton (Char.ofNat n)

/-- 16進の表記（`digits` 桁になるまで、左を `0` で埋める） -/
def hex (digits v : Nat) : String :=
  let ds := Nat.toDigits 16 v
  String.ofList (List.replicate (digits - ds.length) '0' ++ ds)

#guard hex 2 9 == "09" && hex 4 0xe9 == "00e9" && hex 8 0x1F600 == "0001f600"

/-- ソースにUTF-8のまま書く非ASCIIの文字かどうか（表示できる文字の範囲だけを、そのまま書く） -/
def isPlainNonAscii (n : Nat) : Bool :=
  -- ラテン文字の補助と拡張
  (0xA1 ≤ n && n ≤ 0x24F) ||
  -- ひらがなとカタカナ
  (0x3041 ≤ n && n ≤ 0x30FF) ||
  -- 漢字
  (0x4E00 ≤ n && n ≤ 0x9FFF) ||
  -- 全角の英数字と記号
  (0xFF01 ≤ n && n ≤ 0xFF5E) ||
  -- 絵文字
  (0x1F300 ≤ n && n ≤ 0x1FAFF)

/-- 1文字を、Cmの文字列リテラルの中に書く形にする -/
def litChar (c : Char) : String :=
  let n := c.toNat
  if n == 0x5C then "\\\\"
  else if n == 0x22 then "\\\""
  else if n == 0x7B then "\\{"
  else if n == 0x7D then "\\}"
  else if n == 0x24 then "\\$"
  else if n == 0 then "\\0"
  else if n == 9 then "\\t"
  else if n == 10 then "\\n"
  else if n == 13 then "\\r"
  else if n < 0x20 || n == 0x7F then "\\x" ++ hex 2 n
  else if n < 0x7F then String.singleton c
  else if isPlainNonAscii n then String.singleton c
  else if n < 0x10000 then "\\u" ++ hex 4 n
  else "\\U" ++ hex 8 n

/-- 文字列の値を、Cmの文字列リテラルにする -/
def lit (s : String) : String := "\"" ++ String.join (s.toList.map litChar) ++ "\""

#guard lit "" == "\"\""
#guard lit "ab cd" == "\"ab cd\""
#guard lit "a{b}c" == "\"a\\{b\\}c\""
#guard lit "A\x00B\t\n\r" == "\"A\\0B\\t\\n\\r\""
#guard lit "\\\"$" == "\"\\\\\\\"\\$\""
#guard lit "\x01\x7f" == "\"\\x01\\x7f\""
#guard lit "éあ😀" == "\"éあ😀\""
#guard lit "\u0080\uffff" == "\"\\u0080\\uffff\""
#guard lit (cp 0x10000) == "\"\\U00010000\""

/-- 埋め込みのNULを含むかどうか -/
def hasNul (s : String) : Bool := s.toList.any (·.toNat == 0)

#guard hasNul "A\x00B" && hasNul "\x00" && !hasNul "" && !hasNul "A0B"

/-- `from_bytes` のimport -/
def fromBytesImport : String := "std::strings::from_bytes"

/-- 値の並びを、Cmの式の並びにしたもの -/
structure Built where
  /-- 式より前に置く文（バイトの並びを入れる変数の宣言） -/
  prelude : List String
  /-- 値ごとの式 -/
  exprs : List String
  /-- 要るimport -/
  imports : List String
  deriving Inhabited

/--
値の並びを、Cmの式の並びにする。
埋め込みのNULを含まない値は、文字列リテラルにする。
埋め込みのNULを含む値は、UTF-8のバイトの並びを `utiny[]` の変数に入れ、`from_bytes` で実行時に作る（`stem` は、変数の名前の頭）。
-/
def build (stem : String) (values : List String) : Built :=
  let rows := values.zipIdx.map fun (v, j) =>
    if hasNul v then
      (some s!"utiny[] {stem}{j} = [{", ".intercalate ((Text.utf8 v).map toString)}];", s!"from_bytes({stem}{j})")
    else (none, lit v)
  { prelude := rows.filterMap (·.1)
    exprs := rows.map (·.2)
    imports := if values.any hasNul then [fromBytesImport] else [] }

#guard (build "zb" ["ab", "A\x00B", "", "é\x00"]).prelude == ["utiny[] zb1 = [65, 0, 66];", "utiny[] zb3 = [195, 169, 0];"]
#guard (build "zb" ["ab", "A\x00B", "", "é\x00"]).exprs == ["\"ab\"", "from_bytes(zb1)", "\"\"", "from_bytes(zb3)"]
#guard (build "zb" ["ab", "A\x00B"]).imports == [fromBytesImport] && (build "zb" ["ab", ""]).imports == []
-- 作った式に、埋め込みのNULを含むリテラルは無い
#guard (build "zb" ["ab", "A\x00B", "\x00"]).exprs.all fun e => (e.splitOn "\\0").length == 1

/-- 値を、そのまま1行に出力して比べられるかどうか（制御文字と波括弧を含まず、表示できる文字だけでできている） -/
def printable (s : String) : Bool :=
  s.toList.all fun c =>
    let n := c.toNat
    (0x20 ≤ n && n < 0x7F && n != 0x7B && n != 0x7D) || isPlainNonAscii n

#guard printable "" && printable "ab cd" && printable "é😀" && printable "#1" && printable "\\\""
#guard !printable "a\x00b" && !printable "\t" && !printable "\n" && !printable "{" && !printable "}" && !printable "\u0080"

/-- `bool` の値を出力したときの表記 -/
def boolText (b : Bool) : String := if b then "true" else "false"

/-- 長さと、全てのバイトの値を出力する関数 -/
def showBytesDecl : String :=
  "void show_bytes(string s) { println(\"len={s.len()} blen={s.byte_len()}\"); for (int i = 0; i < s.byte_len(); i++) { println(\"b={s.byte_at(i)}\"); } }"

/-- 値を出力してから、長さと、全てのバイトの値を出力する関数 -/
def showTextDecl : String :=
  "void show_text(string s) { println(\"v=[{s}]\"); show_bytes(s); }"

/-- 長さと、全てのバイトから計算した検査値を出力する関数 -/
def showSumDecl : String :=
  "void show_sum(string s) { int h = 7; for (int i = 0; i < s.byte_len(); i++) { h = (h * 31 + s.byte_at(i)) % 1000003; } println(\"len={s.len()} blen={s.byte_len()} sum={h}\"); }"

/-- `show_sum` の検査値（途中の値は `int` に収まる） -/
def checksum (s : String) : Nat := (Text.utf8 s).foldl (fun h b => (h * 31 + b) % 1000003) 7

#guard checksum "" == 7
#guard checksum "a" == 7 * 31 + 97
#guard checksum "ab" != checksum "ba"

/-- 結果の文字列の出力の書き方 -/
inductive Display where
  /-- 値、長さ、全てのバイト -/
  | text
  /-- 長さと、全てのバイト -/
  | bytes
  /-- 長さと、検査値 -/
  | sum
  deriving Repr, BEq, Inhabited

namespace Display

/-- 出力に使う関数の名前 -/
def fn : Display → String
  | .text => "show_text"
  | .bytes => "show_bytes"
  | .sum => "show_sum"

/-- 出力に使う関数の宣言 -/
def decls : Display → List String
  | .text => [showBytesDecl, showTextDecl]
  | .bytes => [showBytesDecl]
  | .sum => [showSumDecl]

/-- 文字列の式 `e` の値を出力する文 -/
def stmt (d : Display) (e : String) : String := s!"{d.fn}({e});"

/-- 値が `s` のときに出力されるはずの行（`what` は、何の結果か） -/
def lines (d : Display) (what : String) (s : String) : List Line :=
  let lenLine := s!"len={Text.len s} blen={Text.byteLen s}"
  let byteLines := (Text.utf8 s).zipIdx.map fun (b, i) => Line.exact s!"b={b}" s!"{what} の {i} 番目のバイト"
  match d with
  | .text => Line.exact s!"v=[{s}]" s!"{what} の値" :: Line.exact lenLine s!"{what} の長さ" :: byteLines
  | .bytes => Line.exact lenLine s!"{what} の長さ" :: byteLines
  | .sum => [Line.exact s!"{lenLine} sum={checksum s}" s!"{what} の長さと検査値"]

/-- 結果の並びに合う書き方（全てがそのまま出力できる値なら `text`、そうでなければ `bytes`） -/
def of (results : List String) : Display := if results.all printable then .text else .bytes

end Display

#guard (Display.text.lines "x" "aé").map (·.text) == ["v=[aé]", "len=2 blen=3", "b=97", "b=195", "b=169"]
#guard (Display.bytes.lines "x" "A\x00B").map (·.text) == ["len=3 blen=3", "b=65", "b=0", "b=66"]
#guard (Display.bytes.lines "x" "").map (·.text) == ["len=0 blen=0"]
#guard (Display.sum.lines "x" "a").map (·.text) == ["len=1 blen=1 sum=314"]
#guard Display.of ["ab", "é"] == .text && Display.of ["ab", "\x00"] == .bytes

/-- そのまま出力して比べられる文字列（2つの仮引数の全ての組に使う） -/
def plainPool : List String := ["", "a", "ab", " ", " x ", "Hello, ", "é", "あい", "😀", "#1", "\\", "\""]

/-- バイトの値だけで比べる文字列（埋め込みのNUL、タブ、改行、波括弧、`$`、制御文字を含む） -/
def rawPool : List String := ["", "A\x00B", "\x00", "t\tq", "\n", "{x}", "}{", "$", "${v}", "\x7f", "é\x00あ"]

/-- 3つの仮引数の全ての組に使う文字列 -/
def plainFew : List String := ["", "x", "yz", "あ", "😀!"]
def rawFew : List String := ["", "\x00", "a\x00", "{", "\t}"]

/-- 4つの仮引数の全ての組に使う文字列 -/
def plainTiny : List String := ["", "p", "q😀"]
def rawTiny : List String := ["", "\x00", "{é}"]

/-- 被演算子の多い式に、順をずらしながら渡す文字列（全て違う内容にする） -/
def rotPool : List String := ["a", "", "bc", "é", "\x00", "あい", "d", "{", "😀", "e ", "\t", "fg"]

/--
比較に使う文字列。

- 空の文字列、ASCIIの記号と数字と大文字と小文字
- 先頭が同じで長さが違う組、途中の1文字だけが違う組
- 埋め込みのNULを含む文字列（NULの前後で違う組）
- 符号化のバイト数が変わる境目のコードポイント（U+007F と U+0080、U+07FF と U+0800、U+FFFF と U+10000）
- UTF-16の符号単位の順と、コードポイントの順が食い違う組（U+FF5E と U+1F600）

並びは、コードポイントの順と違う順にしてある。
-/
def cmpPool : List String := [
  "abc", "", "é", "A\x00B", "b", "😀", "ab", "Z", "\x00", "あい", "~", "10", "\u0080", "abd",
  "A", " ", "～", "A\x00C", "9", "éa", "\uffff", "a", "あ", "AB", "\x7f", cp 0x10000, "!", "A\x00",
  "ÿ", "い", "\u07ff", "0", "\u0800", "Ā", "😀a", "\ud7ff", cp 0x10FFFF, "\ue000" ]

-- 値の集まりの性質
#guard plainPool.all printable && plainFew.all printable && plainTiny.all printable
#guard rawPool.any (!printable ·) && rawFew.any (!printable ·) && rawTiny.any (!printable ·)
#guard (dedup plainPool).length == plainPool.length && (dedup rawPool).length == rawPool.length
#guard (dedup rotPool).length == rotPool.length && (dedup cmpPool).length == cmpPool.length
-- 比較に使う文字列は、コードポイントの順に並んでいない
#guard (cmpPool.zip (cmpPool.drop 1)).any fun (x, y) => Text.cmp .gt x y

/-- 疑似乱数から文字列を作る（`alphabet` の要素を、`0` 個から `maxLen` 個まで並べる） -/
def randomTexts (seed salt count maxLen : Nat) (alphabet : List String) : List String :=
  let rs := randoms (seed * 1000 + salt) (count * (maxLen + 1))
  (List.range count).map fun k =>
    let base := k * (maxLen + 1)
    let n := rs.getD base 0 % (maxLen + 1)
    String.join ((List.range n).map fun j => alphabet.getD (rs.getD (base + 1 + j) 0 % alphabet.length) "")

/-- `full` のときに足す、そのまま出力できる文字列の数と、バイトだけで比べる文字列の数 -/
def extraCount (level : Level) : Nat :=
  match level with
  | .quick => 0
  | .full => 4

/-- 値の集まりに、`full` のときだけ疑似乱数の文字列を足す（同じ内容のものは1つにする） -/
def widen (level : Level) (seed salt : Nat) (alphabet : List String) (pool : List String) (maxLen : Nat := 4) : List String :=
  dedup (pool ++ randomTexts seed salt (extraCount level) maxLen alphabet)

/-- そのまま出力できる文字列を作る部品 -/
def plainAlphabet : List String := ["a", "b", " ", "é", "あ", "😀", "\""]

/-- バイトだけで比べる文字列を作る部品 -/
def rawAlphabet : List String := ["\x00", "\t", "{", "}", "a", "é"]

/-- 比較に使う文字列を作る部品 -/
def cmpAlphabet : List String := ["a", "b", "A", "\x00", "é", "あ", "😀"]

-- `quick` では、値の集まりは変わらない
#guard widen .quick 1 0 plainAlphabet plainPool == plainPool
-- `full` で足す文字列は、種で変わる
#guard randomTexts 1 0 8 4 cmpAlphabet != randomTexts 2 0 8 4 cmpAlphabet
#guard (randomTexts 1 0 8 4 plainAlphabet).all printable

end CmVerify.Items.Cm.Op12
