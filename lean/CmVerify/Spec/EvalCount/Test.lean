import CmVerify.Spec.EvalCount

/-!
# 評価の回数の定義の確認

規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.EvalCount

/-- `i++`（`i` の最初の値は `v`） -/
def postStep (v : Int) : Effect := { value := fun n => v + n, state := fun n => v + n }

/-- 呼ばれた回数を数えて、いつも `v` を返す関数 -/
def counted (v : Int) : Effect := { value := fun _ => v, state := fun n => n }

-- `a[i++] = 7` は、最初の `i` の要素へ書き込み、`i` は1だけ進む
#guard (evalOnce (fun _ => postStep 3) 1).got 0 == 3
#guard (postStep 3).state ((evalOnce (fun _ => postStep 3) 1).times 0) == 4

-- 同じ `i++` を2回評価すると、2回目の値は1だけ大きく、`i` は2だけ進む
#guard (evalAll (fun _ => postStep 3) [0, 0]).got 0 == 4
#guard (postStep 3).state ((evalAll (fun _ => postStep 3) [0, 0]).times 0) == 5

-- 評価しなかった部分式は、回数が0で、値を持たない
#guard (evalAll (fun k => counted (10 + k)) [1]).times 0 == 0
#guard (evalAll (fun k => counted (10 + k)) [1]).got 0 == 0

-- `f(g(), h(), k())` の3つの呼び出しは、右から評価しても、左から評価しても、同じ値と回数になる
example : evalAll (fun k => counted (10 + k)) [2, 1, 0] = evalOnce (fun k => counted (10 + k)) 3 := once_eq _ (by unfold Once; decide)
example : evalAll (fun k => postStep k) [1, 2, 0] = evalAll (fun k => postStep k) [0, 1, 2] := evalAll_perm _ (by decide)

-- 2回の評価を含む並びと、抜けのある並びは、1回ずつの順序ではない
example : ¬Once 2 [0, 0, 1] := by unfold Once; decide
example : ¬Once 2 [1] := by unfold Once; decide

end CmVerify.Spec.EvalCount
