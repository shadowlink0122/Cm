import CmVerify.Item

/-!
# CM-OP-14 の、ペイロード付きenumの順序の比較

ペイロード付きenumの `<`、`>`、`<=`、`>=` を定めた文書は無い。
コンパイラが診断を出して拒否するか、受理するなら、`==` と矛盾しない順序になることを確かめる（`ExecCase.undecided`）。
どの順序に決めても、等しい2つの値の `<` と `>` は偽、`<=` と `>=` は真になり、違う2つの値は、左右を入れ替えると結果が逆になる。
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen

/-- ペイロード付きenumの順序の比較の検査（最後の1つは、違う2つの値の左右を入れ替えた結果が逆かどうか） -/
def undecidedCases : List ExecCase :=
  [("less", "<", false), ("greater", ">", false), ("less_equal", "<=", true), ("greater_equal", ">=", true)].map fun (name, op, want) =>
    .undecided s!"order_enum_{name}" ["enum Pay { No, Num(int) }"]
      ["Pay a = Pay::Num(5);", "Pay b = Pay::Num(5);", "Pay c = Pay::Num(6);",
        s!"bool x = a {op} b;", s!"bool y = b {op} a;", s!"bool z = a {op} c;", s!"bool w = c {op} a;",
        "bool opposite = z != w;", "println(\"{x} {y} {opposite}\");"]
      [.exact s!"{want} {want} true"]

#guard undecidedCases.length == 4

end CmVerify.Items.Cm.Op14
