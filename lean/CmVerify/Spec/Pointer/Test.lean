import CmVerify.Spec.Pointer

/-!
# ポインタの加減算と添字の意味論の確認

`CmVerify/Spec/Pointer.lean` の定義が、チュートリアルの例のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Pointer.Test

open CmVerify.Spec.Pointer

/-- `int[5] arr = [1, 2, 3, 4, 5];` -/
def arr : Memory Int := [[1, 2, 3, 4, 5]]
/-- `int* p = arr;` -/
def p : Ptr := ⟨0, 0⟩

-- 「ポインタ演算」の1つ目の例（`*p` は `1`、`*(p + 1)` は `2`、`*(p + 2)` は `3`、`p++;` の後の `*p` は `2`）
#guard load arr p == some 1 && load arr (add p 1) == some 2 && load arr (add p 2) == some 3 && load arr (next p) == some 2
-- 「ポインタ演算」のポインタループ（`end` は `arr + 5`）
#guard ((walk (add p 5) 1 10 p).map fun ps => ps.map (load arr)) == some [some 1, some 2, some 3, some 4, some 5]
-- 「ポインタ演算」の2つ目の例（`long[4] a = [10, 20, 30, 40];`）
#guard
  let a : Memory Int := [[10, 20, 30, 40]]
  load a (add p 2) == some 30 && index a p 2 == some 30 && load a (add p 1) == some 20 && diff ⟨0, 3⟩ p == some 3 && index a p 3 == some 40
-- 「ポインタへのポインタ」の例（`a` は `10`、`b` は `20`、`table` は `[&a, &b]`）
#guard
  let vars : Memory Int := [[10], [20]]
  let table : Memory Ptr := [[⟨0, 0⟩, ⟨1, 0⟩]]
  index table p 1 == some ⟨1, 0⟩ && load table (add p 1) == index table p 1 && index2 table vars p 1 0 == some 20
-- 「ポインタと配列の等価性」の例（`arr[2]`、`p[2]`、`*(p + 2)` は `30`）
#guard index ([[10, 20, 30, 40, 50]] : Memory Int) p 2 == some 30
-- 「デリファレンス」の例（`*p = 20;` の後の `x` は `20`）
#guard store ([[10]] : Memory Int) p 20 == some [[20]]
-- 「Array Decay」の `process`（全ての要素を2倍にする）
#guard ((List.range 5).foldlM (fun m (i : Nat) => (index m p i).bind fun v => storeAt m p i (v * 2)) arr) == some [[2, 4, 6, 8, 10]]
-- 書き込みは、他の位置と、他の並びを変えない
#guard storeAt ([[1, 2, 3], [4, 5, 6]] : Memory Int) ⟨1, 2⟩ (-1) 9 == some [[1, 2, 3], [4, 9, 6]]
#guard storeAt2 [[⟨0, 1⟩, ⟨1, 0⟩]] ([[1, 2, 3], [4, 5, 6]] : Memory Int) p 0 1 9 == some [[1, 2, 9], [4, 5, 6]]
-- 負の数だけ進めると、手前の要素を指す
#guard index arr ⟨0, 4⟩ (-3) == some 2 && sub ⟨0, 4⟩ (-1) == ⟨0, 5⟩ && prev (next p) == p
-- 逆向きと、2つおきのループ
#guard walk ⟨0, 0⟩ (-2) 9 ⟨0, 6⟩ == some [⟨0, 6⟩, ⟨0, 4⟩, ⟨0, 2⟩]
-- 末尾の1つ先は、比較と差にだけ使える
#guard load arr (add p 5) == none && diff (add p 5) p == some 5 && same (add p 5) ⟨0, 5⟩ == some true
-- 範囲の外の読み書きと、違う並びを指すポインタの差と比較は、値を定めない
#guard load arr (sub p 1) == none && storeAt arr p 5 0 == none && diff ⟨1, 0⟩ p == none && same ⟨1, 0⟩ p == none
-- 終わりに届かないループは、値を定めない
#guard walk ⟨0, 5⟩ 2 20 p == none

end CmVerify.Spec.Pointer.Test
