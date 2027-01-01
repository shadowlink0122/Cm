import CmVerify.Item

/-!
# CM-CONV-05 の、`int` に収まらない値のバリアント

値enumのバリアントに、`int` に収まらない値を書いたときの扱いを定めた文書は無い。
`docs/design/CANONICAL_SPEC.md` の10.16節は値enumを「`int`と互換である」と定めているので、拒否するか、受理するなら `int` の値（下位32ビット）として扱うのが自然である。

どちらでもよいことにして、コンパイラが診断を出して拒否するか、受理するなら次のとおりに動くことを確かめる（`ExecCase.undecided`）。

- 変数に入れたバリアントは、同じバリアントの名前と等しく、別のバリアントの名前と等しくない
- 変数に入れたバリアントで `match` をすると、同じ名前の腕が選ばれる

`4294967296` は、下位32ビットが `0` なので、受理したときに `Zero` と同じ値になってもよい。
このバリアントは、同じバリアントの名前と等しいことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen

/-- バリアントの値の書き方（名前に使う語と、バリアントの並び）。確かめるのは、バリアント `High` である -/
def wideEnums : List (String × String) := [
  ("hex_80000000", "Zero = 0, High = 0x80000000"),
  ("hex_ffffffff", "Zero = 0, High = 0xFFFFFFFF"),
  ("above_max", "Zero = 0, High = 2147483648"),
  ("below_min", "Zero = 0, High = -2147483649"),
  ("after_max", "Zero = 2147483647, High") ]

/-- `int` に収まらない値のバリアントの検査 -/
def undecidedCases : List ExecCase :=
  wideEnums.flatMap fun (word, arms) =>
    let decl := "enum Wide { " ++ arms ++ " }"
    [ .undecided s!"wide_name_{word}" [decl]
        ["Wide w = Wide::High;", "bool same = w == Wide::High;", "bool other = w == Wide::Zero;", "println(\"{same} {other}\");"]
        [.exact "true false"],
      .undecided s!"wide_match_{word}" [decl]
        ["Wide w = Wide::High;", "int arm = match (w) { Wide::Zero => 1, Wide::High => 2 };", "println(\"{arm}\");"]
        [.exact "2"] ]

/-- 下位32ビットが `0` の値のバリアントの検査 -/
def lowBitsZero : ExecCase :=
  .undecided "wide_name_low_bits_zero" ["enum Wide { Zero = 0, High = 4294967296 }"]
    ["Wide w = Wide::High;", "bool same = w == Wide::High;", "println(\"{same}\");"] [.exact "true"]

#guard undecidedCases.length == 10

end CmVerify.Items.Cm.Conv05
