import CmVerify.Item

/-!
# CM-OP-08 の、浮動小数のビット演算とシフト

浮動小数を被演算子にしたビット演算とシフトが、型エラーになることを確かめる。
`docs/tutorials/ja/basics/operators.md` の「ビット演算子」は「ビット単位で整数を操作します」と書いていて、浮動小数に使えるとした文書は無いので、型エラーになるとした。

型エラーになる理由が、確かめたい1行だけであることを、同じ形で、ビット演算を四則に変えたプログラム（`accept_bit_`）で確かめる。
-/

namespace CmVerify.Items.Cm.Op08

open CmVerify.Gen

/-- 浮動小数の値を計算する1行を書いたプログラム（関数の宣言、呼び出す式） -/
structure BitProbe where
  name : String
  decl : String
  call : String

/-- 被演算子の型と、演算子を書く場所を変えたプログラム -/
def bitProbes : List BitProbe :=
  [("and", "&"), ("or", "|"), ("xor", "^"), ("shl", "<<"), ("shr", ">>")].map (fun (word, op) =>
    ⟨s!"{word}_double", s!"double bits_{word}(double a, double b) \{ return a {op} b; }", s!"bits_{word}(6.0, 3.0)"⟩) ++
  [ ⟨"and_float", "float bits_float(float a, float b) { return a & b; }", "bits_float(6.0, 3.0)"⟩,
    ⟨"and_right_double", "int bits_right(int a, double b) { return (a & b) as int; }", "bits_right(6, 3.0)"⟩,
    ⟨"shl_left_double", "double bits_left(double a, int b) { return a << b; }", "bits_left(6.0, 1)"⟩,
    ⟨"and_assign", "double bits_assign(double a, double b) { a &= b; return a; }", "bits_assign(6.0, 3.0)"⟩,
    ⟨"or_assign", "int bits_or_assign(int a, double b) { a |= b; return a; }", "bits_or_assign(6, 3.0)"⟩,
    ⟨"shl_assign", "double bits_shl_assign(double a, int b) { a <<= b; return a; }", "bits_shl_assign(6.0, 1)"⟩,
    ⟨"and_constant", "double bits_constant() { return 6.0 & 3.0; }", "bits_constant()"⟩,
    ⟨"not_double", "double bits_not(double a) { return ~a; }", "bits_not(6.0)"⟩ ]

/-- 浮動小数のビット演算とシフトが、型エラーになる検査 -/
def rejectCases : List ExecCase := bitProbes.map fun p =>
  { name := s!"reject_bit_{p.name}"
    decls := [p.decl]
    body := ["println(\"{" ++ p.call ++ "}\");"]
    expect := []
    ending := .reject ["error: ", " --> "] }

/-- 同じ形のプログラムで、演算子を四則に変えると、受理されて動く検査 -/
def acceptCases : List ExecCase := [
  { name := "accept_bit_forms"
    decls := [
      "double plain_double(double a, double b) { return a * b; }",
      "float plain_float(float a, float b) { return a * b; }",
      "int plain_right(int a, double b) { return (a * b) as int; }",
      "double plain_left(double a, int b) { return a * b; }",
      "double plain_assign(double a, double b) { a *= b; return a; }",
      "double plain_constant() { return 6.0 * 3.0; }",
      "double plain_not(double a) { return -a; }" ]
    body := ["println(\"{plain_double(6.0, 3.0)} {plain_float(6.0, 3.0)} {plain_right(6, 3.0)} {plain_left(6.0, 2)} {plain_assign(6.0, 3.0)} {plain_constant()} {plain_not(6.0)}\");"]
    expect := [.exact "18 18 18 12 18 18 -6"] } ]

#guard rejectCases.length == 13 && acceptCases.length == 1

end CmVerify.Items.Cm.Op08
