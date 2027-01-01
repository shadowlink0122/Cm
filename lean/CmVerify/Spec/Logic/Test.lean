import CmVerify.Spec.Logic
import CmVerify.Spec.Int

/-!
# `Spec/Logic.lean` の定義の確認

`Spec/Logic.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアル（`docs/tutorials/ja/basics/operators.md` の「論理演算子」「演算子の優先順位」「三項演算子」、`docs/tutorials/ja/advanced/const.md`）に書かれた例
- 真理値表の全ての行
- 規則から手で決まる例（三項演算子が、選んだ枝の値をそのまま返すこと）
-/

namespace CmVerify.Spec.Logic.Test

open CmVerify.Spec

/-- `int` の値 -/
def i (v : Int) : BitVec 32 := BitVec.ofInt 32 v

/-- `int` の比較 -/
def gt (a b : Int) : Bool := Spec.Int.cmp .gt true (i a) (i b)
def lt (a b : Int) : Bool := Spec.Int.cmp .lt true (i a) (i b)
def ge (a b : Int) : Bool := Spec.Int.cmp .ge true (i a) (i b)

-- チュートリアルの「AND (&&)」: `bool a = true; bool b = false;` のとき、`a && b` は `false`
#guard land true false == false
-- チュートリアルの「AND (&&)」: `int x = 5;` のとき、`x > 0 && x < 10` は成り立つ
#guard land (gt 5 0) (lt 5 10) == true
-- チュートリアルの「OR (||)」: 同じ `a` と `b` で、`a || b` は `true`
#guard lor true false == true
-- チュートリアルの「OR (||)」: `int x = 150;` のとき、`x < 0 || x > 100` は成り立つ
#guard lor (lt 150 0) (gt 150 100) == true

-- チュートリアルの「演算子の優先順位」: `5 > 3 && 10 < 20` は `true`
#guard land (gt 5 3) (lt 10 20) == true
-- チュートリアルの「演算子の優先順位」: `5 > 3 || false && true` は `true`（`&&` が先）
#guard lor (gt 5 3) (land false true) == true

-- 真理値表の全ての行
#guard land true true == true
#guard land true false == false
#guard land false true == false
#guard land false false == false
#guard lor true true == true
#guard lor true false == true
#guard lor false true == true
#guard lor false false == false

-- `&&` が先に結び付く読み方と、`||` が先に結び付く読み方は、`true || false && false` で値が分かれる
#guard lor true (land false false) == true
#guard land (lor true false) false == false

-- チュートリアルの「三項演算子」: `int a = 10; int b = 20;` のとき、`(a > b) ? a : b` は大きい方の `20`
#guard cond (gt 10 20) (10 : Int) 20 == 20
-- チュートリアルの「三項演算子」: `int age = 20;` のとき、`(age >= 20) ? "Adult" : "Minor"` は `"Adult"`
#guard cond (ge 20 20) "Adult" "Minor" == "Adult"
#guard cond (ge 19 20) "Adult" "Minor" == "Minor"
-- チュートリアルの「三項演算子」: `(x > 0) ? 1 : (x < 0) ? -1 : 0` は、正なら `1`、負なら `-1`、ゼロなら `0`
#guard [5, -5, 0].map (fun x => cond (gt x 0) (1 : Int) (cond (lt x 0) (-1) 0)) == [1, -1, 0]
-- チュートリアルの「定数と定数式」: `const int A = 10; const int B = 20;` のとき、`A > B ? A : B` は `20`
#guard cond (gt 10 20) (10 : Int) 20 == 20

-- 条件が真なら真の枝、偽なら偽の枝を、そのまま返す
#guard cond true (7 : Int) 8 == 7
#guard cond false (7 : Int) 8 == 8
#guard cond true true false == true
#guard cond false true false == false
#guard cond true (0xff#8) (0x00#8) == 0xff#8
#guard cond false (0xff#8) (0x00#8) == 0x00#8
#guard cond true [1, 2, 3] [4, 5, 6] == [1, 2, 3]
#guard cond false [1, 2, 3] [4, 5, 6] == [4, 5, 6]

-- 偽の枝が右へ結び付く読み方と、左へ結び付く読み方は、`true ? true : false ? false : false` で値が分かれる
#guard cond true true (cond false false false) == true
#guard cond (cond true true false) false false == false

-- 全ての組について、通常の論理積、論理和、選択と一致する
#guard [true, false].all fun a => [true, false].all fun b =>
  land a b == (a && b) && lor a b == (a || b) &&
  land a b == land b a && lor a b == lor b a &&
  land a b == !(lor (!a) (!b))
#guard [true, false].all fun c => [true, false].all fun x => [true, false].all fun y =>
  cond c x y == lor (land c x) (land (!c) y)

end CmVerify.Spec.Logic.Test
