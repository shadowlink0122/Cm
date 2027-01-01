import CmVerify.Spec.Text

/-!
# `Spec/Text.lean` の定義の確認

`Spec/Text.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアルと仕様書に書かれた例（`docs/tutorials/ja/basics/operators.md` の「文字列比較」、`docs/tutorials/ja/stdlib/strings/length.md`、`docs/tutorials/ja/advanced/strings.md`、`docs/design/CANONICAL_SPEC.md` の10.4節と10.7節）
- 規則から手で決まる例（空の文字列、先頭が同じで長さが違う組、大文字と小文字、埋め込みのNUL、非ASCIIの文字）
- UTF-8の定義から直接に書いた符号化との比較（`String.toUTF8` の結果が、UTF-8の規則どおりのバイトの並びであること）
- コードポイントの順の比較が、UTF-8のバイトの並びの辞書式の順と一致すること
- 6つの比較が互いに矛盾しないことと、連結の基本の性質

UTF-8の符号化と、UTF-16の符号単位の並びは、定義の書き間違いを見つけるための道具で、期待値の根拠にはしない。
-/

namespace CmVerify.Spec.Text.Test

open CmVerify.Spec

-- チュートリアルの「文字列比較」: `s1 = "abc"`、`s2 = "abc"`、`s3 = "def"` のとき、`s1 == s2` は `true`、`s1 != s3` は `true`
#guard cmp .eq "abc" "abc" == true
#guard cmp .ne "abc" "def" == true
#guard cmp .eq "abc" "def" == false
#guard cmp .ne "abc" "abc" == false

-- チュートリアルの `length.md`: `"hello"` は5文字で5バイト、`"こんにちは"` は5文字で15バイト、`"😀🚀"` は2文字で8バイト
#guard len "hello" == 5 && byteLen "hello" == 5
#guard len "こんにちは" == 5 && byteLen "こんにちは" == 15
#guard len "😀🚀" == 2 && byteLen "😀🚀" == 8
-- チュートリアルの `advanced/strings.md`: `"é"` は `len` が1で `byte_len` が2
#guard len "\u00e9" == 1 && byteLen "\u00e9" == 2
-- 10.4節: `"aé😀"` のバイトは `97,195,169,240,159,152,128`、コードポイントは `97,233,128512`
#guard utf8 "aé😀" == [97, 195, 169, 240, 159, 152, 128]
#guard codepoints "aé😀" == [97, 233, 128512]

-- 連結は、左の内容の後ろに右の内容を続ける
#guard concat "ab" "cd" == "abcd"
#guard concat "cd" "ab" == "cdab"
#guard concat "" "ab" == "ab" && concat "ab" "" == "ab" && concat "" "" == ""
-- チュートリアルの `enums.md` と10.7節: `part = "ab"` のとき、`part + "c"` は `"abc"` と同じ内容になる
#guard cmp .eq (concat "ab" "c") "abc"
-- チュートリアルの `chars-parse.md`: `"fo" + "o"` は `"foo"` と同じ内容になる
#guard cmp .eq (concat "fo" "o") "foo"
-- チュートリアルの `advanced/strings.md`: 埋め込みのNULは、連結でも保持される（例は、補間で `<` と `>` の間に挟んだ `"A\0B"` が5バイトになると書いていて、連結で挟んでも同じ長さになる）
#guard byteLen (concat (concat "<" "A\x00B") ">") == 5
#guard utf8 (concat "A\x00B" "C\x00D") == [65, 0, 66, 67, 0, 68]
#guard len (concat "A\x00B" "C\x00D") == 6
-- 非ASCIIの文字は、文字の途中で切れたりつながったりしない
#guard utf8 (concat "é" "あ😀") == [195, 169, 227, 129, 130, 240, 159, 152, 128]
#guard len (concat "é" "あ😀") == 3 && byteLen (concat "é" "あ😀") == 9

-- 等しいかどうかは、内容で決まる
#guard cmp .eq "" "" && !cmp .eq "" "a" && !cmp .eq "a" ""
#guard !cmp .eq "ab" "abc" && !cmp .eq "abc" "ab"
#guard !cmp .eq "abc" "abd" && !cmp .eq "abc" "ABC"
#guard !cmp .eq "é" "e" && cmp .eq "é" "\u00e9"
-- 埋め込みのNULの後ろも比べる
#guard !cmp .eq "A\x00B" "A\x00C" && !cmp .eq "A" "A\x00" && cmp .eq "A\x00B" "A\x00B"
-- 合成済みの文字と、結合文字を使った並びは、別の内容である
#guard !cmp .eq "\u00e9" "e\u0301"

-- 順序は、最初に違う位置のコードポイントで決まる
#guard cmp .lt "abc" "abd" && !cmp .lt "abd" "abc"
#guard cmp .lt "ab" "b" && cmp .lt "Z" "a" && cmp .lt "9" "A" && cmp .lt " " "!"
-- 片方がもう片方の先頭の部分と同じなら、短い方が前になる
#guard cmp .lt "" "a" && cmp .lt "ab" "abc" && !cmp .lt "abc" "ab" && !cmp .lt "" ""
#guard cmp .lt "A" "A\x00" && cmp .lt "A\x00" "A\x00B" && cmp .lt "A\x00B" "A\x00C" && cmp .lt "A\x00C" "AB"
-- 長さでは決まらない（長くても、先に小さいコードポイントが来れば前になる）
#guard cmp .lt "aaaa" "b" && cmp .gt "b" "aaaa"
-- ASCIIの文字は、全ての非ASCIIの文字より前になる
#guard cmp .lt "z" "é" && cmp .lt "~" "\u0080" && cmp .lt "\u007f" "\u0080"
-- 非ASCIIの文字どうしも、コードポイントの順になる
#guard cmp .lt "é" "あ" && cmp .lt "あ" "い" && cmp .lt "い" "～" && cmp .lt "～" "😀"
-- 等しい文字列では、`<=` と `>=` が真、`<` と `>` が偽
#guard cmp .le "abc" "abc" && cmp .ge "abc" "abc" && !cmp .lt "abc" "abc" && !cmp .gt "abc" "abc"

/-- 1つのコードポイントだけの文字列（Leanの文字列リテラルの4桁の16進の形では書けない、U+10000以上のコードポイントに使う） -/
def cp (n : Nat) : String := String.singleton (Char.ofNat n)

/-- 確認に使う文字列（空、ASCIIの記号と数字と大文字と小文字、埋め込みのNUL、符号化のバイト数が変わる境目のコードポイント） -/
def samples : List String := [
  "", " ", "!", "0", "9", "10", "A", "AB", "Z", "a", "ab", "abc", "abd", "b", "~", "\u007f",
  "\x00", "A\x00", "A\x00B", "A\x00C",
  "\u0080", "\u00e9", "\u00e9a", "\u00ff", "\u0100", "\u07ff", "\u0800", "あ", "あい", "い",
  "\ud7ff", "\ue000", "～", "\uffff", cp 0x10000, "😀", "😀a", cp 0x10ffff ]

/-- 1つのコードポイントの、UTF-8の規則どおりの符号化 -/
def encode (c : Nat) : List Nat :=
  if c < 0x80 then [c]
  else if c < 0x800 then [0xC0 + c / 0x40, 0x80 + c % 0x40]
  else if c < 0x10000 then [0xE0 + c / 0x1000, 0x80 + c / 0x40 % 0x40, 0x80 + c % 0x40]
  else [0xF0 + c / 0x40000, 0x80 + c / 0x1000 % 0x40, 0x80 + c / 0x40 % 0x40, 0x80 + c % 0x40]

/-- 1つのコードポイントの、UTF-16の符号単位の並び -/
def encode16 (c : Nat) : List Nat :=
  if c < 0x10000 then [c] else [0xD800 + (c - 0x10000) / 0x400, 0xDC00 + (c - 0x10000) % 0x400]

-- `utf8` は、UTF-8の規則どおりのバイトの並びである
#guard samples.all fun s => utf8 s == (codepoints s).flatMap encode
-- 符号化のバイト数は、コードポイントの大きさで決まる（1、2、3、4バイトの境目）
#guard (["\u007f", "\u0080", "\u07ff", "\u0800", "\uffff", cp 0x10000, cp 0x10ffff].map byteLen) == [1, 2, 2, 3, 3, 4, 4]

-- コードポイントの順の比較は、UTF-8のバイトの並びの辞書式の順と一致する
#guard samples.all fun a => samples.all fun b => lt a b == lexLt (utf8 a) (utf8 b)
-- 等しいかどうかも、UTF-8のバイトの並びが同じかどうかと一致する
#guard samples.all fun a => samples.all fun b => eq a b == (utf8 a == utf8 b)
-- UTF-16の符号単位の順とは、一致しない（`～` はU+FF5E、`😀` はU+1F600で、符号単位では `😀` が前になる）
#guard lt "～" "😀" && lexLt ((codepoints "😀").flatMap encode16) ((codepoints "～").flatMap encode16)
-- Leanの `String` の順序とも一致する（定義の書き間違いを見つけるための比較）
#guard samples.all fun a => samples.all fun b => lt a b == decide (a < b)

-- `eq` は、Leanの `String` の `==` と一致する（定義の書き間違いを見つけるための比較）
#guard samples.all fun a => samples.all fun b => eq a b == (a == b)

-- 6つの比較は、互いに矛盾しない
#guard samples.all fun a => samples.all fun b =>
  -- `<`、`==`、`>` のうち、ちょうど1つが真になる
  ([cmp .lt a b, cmp .eq a b, cmp .gt a b].filter id).length == 1 &&
  cmp .ne a b == !cmp .eq a b &&
  cmp .gt a b == cmp .lt b a &&
  cmp .ge a b == cmp .le b a &&
  cmp .le a b == !cmp .gt a b &&
  cmp .ge a b == !cmp .lt a b &&
  cmp .le a b == (cmp .lt a b || cmp .eq a b) &&
  cmp .eq a b == cmp .eq b a
-- `<` は推移する
#guard samples.all fun a => samples.all fun b => samples.all fun c =>
  !(cmp .lt a b && cmp .lt b c) || cmp .lt a c
-- 同じ文字列どうしは、`==` と `<=` と `>=` が真になる
#guard samples.all fun a => cmp .eq a a && cmp .le a a && cmp .ge a a && !cmp .lt a a && !cmp .gt a a && !cmp .ne a a

-- 連結の性質: 長さとバイトの並びは足し合わせになり、空の文字列は何も足さず、結合の向きで値が変わらない
#guard samples.all fun a => samples.all fun b =>
  len (concat a b) == len a + len b &&
  byteLen (concat a b) == byteLen a + byteLen b &&
  utf8 (concat a b) == utf8 a ++ utf8 b &&
  codepoints (concat a b) == codepoints a ++ codepoints b
#guard samples.all fun a => concat a "" == a && concat "" a == a
#guard ["", "a", "bc", "\x00", "é", "😀"].all fun a => ["", "x", "\x00y", "あ"].all fun b => ["", "z", "😀\x00"].all fun c =>
  concat (concat a b) c == concat a (concat b c)
-- 連結は、被演算子の順を入れ替えると、一般には別の値になる
#guard concat "ab" "cd" != concat "cd" "ab"
-- 先頭に同じ文字列を連結しても、順序は変わらない
#guard samples.all fun a => samples.all fun b => ["", "x", "\x00", "😀"].all fun p =>
  cmp .lt (concat p a) (concat p b) == cmp .lt a b

end CmVerify.Spec.Text.Test
