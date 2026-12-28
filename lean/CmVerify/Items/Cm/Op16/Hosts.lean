import CmVerify.Item

/-!
# CM-OP-16 の、コンパイラ自身の割り算で計算すると止まる式

関数の中の `const` の初期化子に、`long` の最小値を `-1` で割る式と、剰余を取る式を書いても、決まった値になることを確かめる。

- 期待する値は、`docs/design/CANONICAL_SPEC.md` の10.10節が定めている（商は被除数、余りは `0`。「定数畳み込みとコード生成の両方が同じラップ値へ確定させる」）
- コンパイラが、この式を自分の64ビットの割り算で計算すると、x86-64の機械では、除算の命令が例外を起こして、コンパイラが止まる
- `Places.lean` の経路は、この式をまとまりごと外しているので、ここで、式を1つだけ書いたプログラムにして確かめる
- `int` の最小値は、64ビットで計算しても止まらないので、対照として確かめる
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen

/-- `long` の最小値を書く式 -/
def longLeast : String := "(-9223372036854775807 - 1)"

/-- 関数の中の `const` の初期化子に、最小値を `-1` で割る式を書く検査 -/
def hostCases : List ExecCase := [
  { name := "host_quotient_literal", body := [s!"const long q = {longLeast} / -1;", "println(\"{q}\");"], expect := [.exact "-9223372036854775808"] },
  { name := "host_remainder_literal", body := [s!"const long r = {longLeast} % -1;", "println(\"{r}\");"], expect := [.exact "0"] },
  { name := "host_quotient_global", decls := [s!"const long HOST_LEAST = {longLeast};", "const long HOST_BACK = -1;"],
    body := ["const long q = HOST_LEAST / HOST_BACK;", "println(\"{q}\");"], expect := [.exact "-9223372036854775808"] },
  { name := "host_remainder_local", body := [s!"const long least = {longLeast};", "const long back = -1;", "const long r = least % back;", "println(\"{r}\");"],
    expect := [.exact "0"] },
  { name := "host_int", body := ["const int least = -2147483647 - 1;", "const int q = least / -1;", "const int r = least % -1;", "println(\"{q} {r}\");"],
    expect := [.exact "-2147483648 0"] } ]

#guard hostCases.length == 5

end CmVerify.Items.Cm.Op16
