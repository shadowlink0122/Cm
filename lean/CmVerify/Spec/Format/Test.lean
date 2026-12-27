import CmVerify.Spec.Format

/-!
# `Format` の定義の確認

文書の例の値と、境界の値を確かめる。
-/

namespace CmVerify.Spec.Format

/-- 10進の有理数の `double` のビット列 -/
private def dbl (num : Int) (den : Nat := 1) : Nat := Float.ofRat Float.binary64 num den false
private def flt (num : Int) (den : Nat := 1) : Nat := Float.ofRat Float.binary32 num den false
private def show64 (s : Spec) (num : Int) (den : Nat := 1) : String := (float s Float.binary64 (dbl num den)).getD "?"

-- `docs/tutorials/ja/basics/string-interpolation.md` の「フォーマット指定子」の例
#guard int { kind := some .hex } 32 255 == "ff" && int { kind := some .hexUpper } 32 255 == "FF"
#guard int { kind := some .binary } 32 255 == "11111111" && int { kind := some .octal } 32 255 == "377"
#guard show64 { prec := some 2 } 314159 100000 == "3.14"
#guard int { width := 6 } 32 255 == "   255" && int { width := 6, align := some (' ', .left) } 32 255 == "255   " && int { width := 6, align := some (' ', .center) } 32 255 == " 255  "
#guard int { width := 6, zero := true } 32 255 == "000255" && int { width := 6, zero := true } 32 (-42) == "-00042" && int { width := 6, align := some ('*', .right) } 32 255 == "***255"
#guard int { width := 8, kind := some .hex } 32 255 == "      ff"
#guard show64 { prec := some 2, kind := some .scientific } 314159265 100000000 == "3.14e+00" && show64 { kind := some .scientific } 314159265 100000000 == "3.141593e+00"
#guard show64 { prec := some 2 } 2675 1000 == "2.67" && show64 { prec := some 0 } 99999 10000 == "10"

-- 書式の指定の表記
#guard ({ width := 8, kind := some .hex } : Spec).text == "8x" && ({ width := 6, align := some ('*', .right) } : Spec).text == "*>6" && ({ width := 6, zero := true } : Spec).text == "06"
#guard ({ width := 6, align := some (' ', .center) } : Spec).text == "^6" && ({ prec := some 2, kind := some .scientific } : Spec).text == ".2e" && ({} : Spec).text == ""

-- 端の値と、負の値の基数つきの表記
#guard int {} 32 0 == "0" && int {} 64 (-9223372036854775808) == "-9223372036854775808" && int {} 64 18446744073709551615 == "18446744073709551615"
#guard int { kind := some .hex } (radixBits 8) (-1) == "ffffffff" && int { kind := some .octal } (radixBits 64) (-1) == "1777777777777777777777" && int { kind := some .binary } 32 0 == "0"

-- 半偶数丸め、桁の繰り上がり、負の値
#guard show64 { prec := some 0 } 1 2 == "0" && show64 { prec := some 0 } 3 2 == "2" && show64 { prec := some 0 } 5 2 == "2" && show64 { prec := some 0 } (-1) 2 == "-0"
#guard show64 { prec := some 1 } 999 1000 == "1.0" && show64 { prec := some 2, kind := some .scientific } 9999 1000 == "1.00e+01" && show64 { prec := some 1, kind := some .scientific } 1 1000000 == "1.0e-06"
#guard show64 { prec := some 3, width := 9, zero := true } (-5) 2 == "-0002.500" && show64 { kind := some .scientific } 0 == "0.000000e+00"

-- 精度を指定しない表記（最も少ない桁数、JavaScriptの整形）
#guard show64 {} 1 10 == "0.1" && show64 {} 1 == "1" && show64 {} (-5) 2 == "-2.5" && show64 {} 1 3 == "0.3333333333333333" && show64 {} 123456789 1000 == "123456.789"
#guard show64 {} (10 ^ 20) == "100000000000000000000" && show64 {} (10 ^ 21) == "1e+21" && show64 {} 1 1000000 == "0.000001" && show64 {} 1 10000000 == "1e-7"
#guard show64 {} 9007199254740992 == "9007199254740992" && show64 {} (15 * 10 ^ 299) == "1.5e+300" && show64 {} 5 (10 ^ 324) == "5e-324"
#guard float {} Float.binary32 (flt 314 100) == some "3.14" && float {} Float.binary32 (flt 1 10) == some "0.1" && float {} Float.binary32 (flt 16777217) == some "16777216"
-- `float` の整数の値で、2つの表記が違うもの（`999999986991104` と `1000000000000000`）は、規定しない
#guard float {} Float.binary32 (flt (10 ^ 15)) == none && float { prec := some 1 } Float.binary32 (flt (10 ^ 15)) == some "999999986991104.0" && float {} Float.binary32 (flt (10 ^ 21)) == some "1e+21"
#guard float {} Float.binary64 (Float.infBits Float.binary64 true) == some "-inf" && float {} Float.binary64 (Float.nanBits Float.binary64) == some "nan"
-- `-0.0` の表記は、精度を指定しないときだけ決まる
#guard let minus := Float.zeroBits Float.binary64 true
  float {} Float.binary64 minus == some "0" && float { width := 3, zero := true } Float.binary64 minus == some "000" && float { prec := some 1 } Float.binary64 minus == none && float { kind := some .scientific } Float.binary64 minus == none
#guard float { width := 6 } Float.binary32 (Float.infBits Float.binary32 true) == some "  -inf" && float { width := 6, zero := true } Float.binary32 (Float.nanBits Float.binary32) == none
#guard int { kind := some .char } 32 65 == "A" && ({ kind := some .char } : Spec).text == "c"

-- 文字列の幅は、文字の数で数える
#guard text { width := 5, align := some (' ', .center) } "あé" == some " あé  " && text { width := 2, align := some ('*', .left) } "abc" == some "abc" && text { width := 5 } "a" == none

end CmVerify.Spec.Format
