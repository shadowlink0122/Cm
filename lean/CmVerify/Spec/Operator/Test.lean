import CmVerify.Spec.Operator

/-!
# `Spec/Operator.lean` の定義の確認

- `docs/tutorials/ja/advanced/operators.md` の例（`Vec2`、`Point`、ジェネリック構造体の `Vec2<int>`、複合代入）
- 導出の式の表と、`<` が全順序でないときの値
- `docs/tutorials/ja/basics/operators.md` の優先順位の例の形と、括弧の付け方
- 演算子の本体が呼ばれる回数
-/

namespace CmVerify.Spec.Operator.Test

open CmVerify.Spec (BinOp CmpOp)

/-- チュートリアルの `Vec2`（`x` と `y` の組） -/
abbrev V := Int × Int

/-- 「基本的な使い方」の `Vec2` と、「比較演算子」の `Point` の定義 -/
def vec : Defs V :=
  { arith := fun
      | .add => some fun a b => (a.1 + b.1, a.2 + b.2)
      | .sub => some fun a b => (a.1 - b.1, a.2 - b.2)
      | .mul => some fun a b => (a.1 * b.1, a.2 * b.2)
      | _ => none
    eq := some fun a b => a.1 == b.1 && a.2 == b.2
    lt := some fun a b => if a.1 != b.1 then a.1 < b.1 else a.2 < b.2 }

/-- 名前の付いた葉 -/
def v (t : String) (x y : Int) : Expr V := .leaf t (x, y)
/-- `Vec2 a = Vec2{x: 10, y: 20};` -/
def a := v "a" 10 20
/-- `Vec2 b = Vec2{x: 3, y: 7};` -/
def b := v "b" 3 7
/-- 3つ目の値 -/
def c := v "c" 2 5

-- `Vec2{13, 27}`、`Vec2{7, 13}`、`Vec2{30, 140}`（チュートリアルの注釈の値）
#guard (Expr.bin .add a b).eval vec == some (13, 27)
#guard (Expr.bin .sub a b).eval vec == some (7, 13)
#guard (Expr.bin .mul a b).eval vec == some (30, 140)
-- 定義していない演算子の式には、値が無い
#guard (Expr.bin .div a b).eval vec == none
#guard compare { arith := vec.arith } .eq (1, 2) (1, 2) == none
#guard compare { eq := vec.eq } .ge (1, 2) (1, 2) == none

-- `Point{1, 2}` と `Point{3, 4}` は、等しくなく、`p1 < p2` になる
#guard compare vec .eq (1, 2) (3, 4) == some false
#guard compare vec .lt (1, 2) (3, 4) == some true
-- `Vec2<int>` の `{1, 2}` と `{1, 3}` は、`true false` になる
#guard compare vec .lt (1, 2) (1, 3) == some true && compare vec .eq (1, 2) (1, 3) == some false
-- 導かれる比較の全て（等しい値と、大小の違う値）
#guard [CmpOp.eq, .ne, .lt, .gt, .le, .ge].map (compare vec · (1, 2) (3, 4)) ==
  [some false, some true, some true, some false, some true, some false]
#guard [CmpOp.eq, .ne, .lt, .gt, .le, .ge].map (compare vec · (1, 2) (1, 2)) ==
  [some true, some false, some false, some false, some true, some true]
-- どちらも小さくない2つの値では、`<=` と `>=` が両方とも真になる（`!(b < a)` と `!(a < b)`）
def partialLt : Defs V := { lt := some fun a b => a.1 < b.1 && a.2 < b.2 }
#guard [CmpOp.lt, .gt, .le, .ge].map (compare partialLt · (1, 5) (2, 3)) ==
  [some false, some false, some true, some true]

-- 複合代入の例（`v += {5, 3}; v -= {2, 1}; v *= {3, 2};` は、`{10, 20}` から `{39, 44}` になる）
#guard
  let step (op : BinOp) (x w : V) := (vec.arith op).map fun f => compound f x w
  (do step .mul (← step .sub (← step .add (10, 20) (5, 3)) (2, 1)) (3, 2)) == some (39, 44)

-- 掛け算は足し算より先で、同じ強さの演算子は左から結び付く
#guard (Expr.bin .add a (.bin .mul b c)).source == "a + b * c"
#guard (Expr.bin .mul (.bin .add a b) c).source == "(a + b) * c"
#guard (Expr.bin .sub (.bin .sub a b) c).source == "a - b - c"
#guard (Expr.bin .sub a (.bin .sub b c)).source == "a - (b - c)"
#guard (Expr.bin .bor a (.bin .bxor b (.bin .band c (.bin .shl a (.bin .add b (.bin .mod c a)))))).source ==
  "a | b ^ c & a << b + c % a"
#guard (Expr.bin .mod (.bin .add (.bin .shl (.bin .band (.bin .bxor (.bin .bor a b) c) a) b) c) a).source ==
  "(((((a | b) ^ c) & a) << b) + c) % a"
#guard (Expr.bin .shl (.bin .band a b) c).source == "(a & b) << c"
#guard (Expr.bin .sub (.bin .sub a b) c).eval vec == some (5, 8)
#guard (Expr.bin .sub a (.bin .sub b c)).eval vec == some (9, 18)
#guard (Cond.cmp .lt (.bin .add a b) c).source == "a + b < c"
#guard (Cond.cmp .eq (.bin .band a b) c).source == "(a & b) == c"
#guard (Cond.or (.cmp .eq a b) (.and (.cmp .lt a b) (.not (.cmp .ge b c)))).source == "a == b || a < b && !(b >= c)"
#guard (Cond.and (.or (.cmp .eq a b) (.cmp .ne a b)) (.cmp .le b c)).source == "(a == b || a != b) && b <= c"

-- 呼ばれる回数は、演算子の数と同じで、`&&` と `||` の右は、左の値で決まれば数えない
#guard (Expr.bin .add a (.bin .mul b c)).calls == 2
#guard (Cond.cmp .ge (.bin .add a b) c).calls vec == some 2
#guard (Cond.and (.cmp .eq a b) (.cmp .lt a b)).calls vec == some 1
#guard (Cond.or (.cmp .eq a b) (.cmp .lt a b)).calls vec == some 2
#guard (Cond.or (.cmp .ne a b) (.cmp .lt a b)).eval vec == some true

end CmVerify.Spec.Operator.Test
