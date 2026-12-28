import CmVerify.Item

/-!
# CM-OP-13 の、配列とスライスの順序の比較

配列とスライスの `<`、`>`、`<=`、`>=` を定めた文書は無い。
コンパイラが診断を出して拒否するか、受理するなら、`==` と矛盾しない順序になることを確かめる（`ExecCase.undecided`）。
どの順序に決めても、次のことが成り立つ。

- 同じ内容の2つの値は等しいので、`<` と `>` は偽、`<=` と `>=` は真になる
- 内容の違う2つの値は、左右を入れ替えると、結果が逆になる
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen

/-- 順序の演算子（名前に使う語、記号、等しい値での結果） -/
def orders : List (String × String × Bool) :=
  [("less", "<", false), ("greater", ">", false), ("less_equal", "<=", true), ("greater_equal", ">=", true)]

/-- 値 `a` と、同じ内容の `b`、違う内容の `c` を比べる文（最後の1つは、左右を入れ替えた結果が逆かどうか） -/
def orderLines (op : String) : List String := [
  s!"bool x = a {op} b;", s!"bool y = b {op} a;",
  s!"bool z = a {op} c;", s!"bool w = c {op} a;",
  "bool opposite = z != w;",
  "println(\"{x} {y} {opposite}\");" ]

/-- 配列とスライスの順序の比較の検査 -/
def undecidedCases : List ExecCase :=
  [("slice", "int[]"), ("array", "int[3]")].flatMap fun (word, ty) =>
    orders.map fun (name, op, want) =>
      .undecided s!"order_{word}_{name}" []
        ([s!"{ty} a = [1, 2, 3];", s!"{ty} b = [1, 2, 3];", s!"{ty} c = [1, 2, 4];"] ++ orderLines op)
        [.exact s!"{want} {want} true"]

#guard undecidedCases.length == 8
#guard (undecidedCases.map (·.name)).take 2 == ["undecided_order_slice_less", "undecided_order_slice_greater"]

end CmVerify.Items.Cm.Op13
