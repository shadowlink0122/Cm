import CmVerify.Spec.StringOps

/-!
# `StringOps` の定義の確認

文書の例の値と、境界の値を確かめる。
-/

namespace CmVerify.Spec.StringOps

open CmVerify.Spec.Text

-- `docs/design/CANONICAL_SPEC.md` の10.4節の例
#guard utf8 "aé😀" == [97, 195, 169, 240, 159, 152, 128] && codepoints "aé😀" == [97, 233, 128512]
#guard first "あbc" == 0 && last "あbc" == 'c'.toNat && first "" == 0 && last "" == 0

-- `docs/tutorials/ja/stdlib/strings/length.md` の例
#guard len "こんにちは" == 5 && byteLen "こんにちは" == 15 && len "😀🚀" == 2 && byteLen "😀🚀" == 8
#guard indexOf "あいうえお" "うえ" == some 2 && indexOf "あいうえお" "x" == some (-1)

-- `docs/tutorials/ja/advanced/strings.md` の例
#guard trim " \t\x0b\x0c hi \r\n" == "hi" && len (trim "\u00a0x") == 2
#guard first "Hello" == 'H'.toNat && last "Hello" == 'o'.toNat && last "abあ" == 0 && codepointAt "abあ" 2 == 12354
#guard substring "Hello, World!" 0 5 == "Hello" && substring "Hello, World!" 7 12 == "World"
#guard drop "Hello, World!" 7 == "World!" && drop "Hello, World!" (-3) == "ld!" && drop "Hello, World!" 0 == "Hello, World!"
#guard repeated "Ha" 3 == some "HaHaHa" && replace "Hello, World!" "World" "Cm" == some "Hello, Cm!"
#guard startsWith "Hello, World!" "Hello" == some true && endsWith "Hello, World!" "!" == some true
#guard contains "Hello, World!" "World" == some true && indexOf "Hello, World!" "World" == some 7
#guard upper "Hello, World!" == "HELLO, WORLD!" && lower "Hello, World!" == "hello, world!"

-- 範囲の外の位置
#guard codepointAt "aé" 1 == 233 && codepointAt "aé" 2 == 0 && codepointAt "aé" (-1) == 0
#guard charAt "aé" 0 == 97 && charAt "aé" 1 == 0 && charAt "\x7f\u0080" 0 == 127 && charAt "\x7f\u0080" 1 == 0
#guard byteAt "aé" 2 == 169 && byteAt "aé" 3 == 0 && byteAt "aé" (-1) == 0

-- 範囲の外の開始と終端、逆順の範囲、負の開始と終端
#guard substring "abcde" 3 99 == "de" && substring "abcde" 9 99 == "" && substring "abcde" 3 1 == "" && substring "abcde" (-99) 2 == "ab"
#guard substring "abcde" (-2) 5 == "de" && substring "abcde" 0 (-1) == "abcd" && substring "abcde" (-3) (-1) == "cd"

-- ASCIIの空白だけを取り除き、中の空白は残す
#guard trim "  " == "" && trim " a b " == "a b" && trim "\u3000x\u3000" == "\u3000x\u3000"

-- 非ASCIIの文字は変えない
#guard upper "héß" == "Héß" && lower "HÉ" == "hÉ"

-- 値を定めない場合
#guard repeated "a" (-1) == none && repeated "a" 0 == some "" && indexOf "abc" "" == none && contains "" "" == none
#guard replace "aXbX" "X" "-" == none && replace "aaa" "aa" "b" == none && replace "abc" "" "-" == none && replace "abc" "x" "-" == some "abc"
#guard replace "aéb" "é" "" == some "ab" && replace "aéb" "b" "bb" == some "aébb"

-- 重なる出現も数える
#guard count "aa".toList "aaaa".toList == 3 && count "x".toList "abc".toList == 0

end CmVerify.Spec.StringOps
