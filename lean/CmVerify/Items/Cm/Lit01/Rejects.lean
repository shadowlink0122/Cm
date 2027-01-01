import CmVerify.Items.Cm.Lit01.Forms

/-!
# CM-LIT-01 の、数値として書けない形

- 型のサフィックス（`42L`）は無い
- 桁の区切りの `_` は、数字の直前に1つだけ書ける
- 基数に無い数字は書けない
- 64ビットに収まらない整数と、`double` で表せない大きさの小数は、値を決められない

文面は文書に無いので、位置の付いたエラーになることだけを見る。
-/

namespace CmVerify.Items.Cm.Lit01

open CmVerify.Spec

/-- 書けない形（区切りの後ろや数字の途中で、リテラルが終わる） -/
def wrong : List (String × String) := [
  ("suffix_long", "42L"), ("suffix_unsigned", "10u"), ("suffix_sized", "100u64"), ("suffix_float", "1.5f"), ("suffix_hex", "0xFFu"),
  ("gap_last", "1_"), ("gap_twice", "1__0"), ("gap_before_dot", "1_.5"), ("gap_after_dot", "1._5"), ("gap_hex_last", "0xFF_"), ("gap_hex_twice", "0xF__F"), ("gap_bin_last", "0b1_"), ("gap_oct_twice", "0o7__7"),
  ("gap_exp", "1e5_0"), ("gap_exp_first", "1e_5"),
  ("digit_bin", "0b12"), ("digit_bin_only", "0b2"), ("digit_oct", "0o78"), ("digit_oct_only", "0o8"), ("digit_hex", "0xFG"), ("empty_bin", "0b"), ("empty_oct", "0o"),
  ("dots", "1.2.3"), ("dot_last", "1."), ("dot_first", ".5")]

/-- 大きすぎる値 -/
def huge : List (String × String) := [
  ("dec", "18446744073709551616"), ("dec_long", "99999999999999999999999"), ("hex", "0x1_0000_0000_0000_0000"), ("bin", "0b1" ++ String.ofList (List.replicate 64 '0')), ("oct", "0o2000000000000000000000"),
  ("real", "1e309"), ("real_far", "1e400"), ("real_digits", "1.7976931348623159e308")]

def rejectCases : List ExecCase :=
  let all := (wrong.map fun (tag, src) => ("reject_form_" ++ tag, src)) ++ (huge.map fun (tag, src) => ("reject_huge_" ++ tag, src))
  all.map fun (name, src) => { name, body := [s!"auto a = {src};", "println(\"{a}\");"], expect := [], ending := .reject ["error", ".cm:"] }

#guard wrong.all fun (_, src) => (Literal.read src).isNone
#guard huge.all fun (_, src) => match Literal.read src with
  | some (.int _ v) => v ≥ 2 ^ 64
  | some (.real num den) => Literal.bits Float.binary64 num den == Float.infBits Float.binary64 false
  | none => false

end CmVerify.Items.Cm.Lit01
