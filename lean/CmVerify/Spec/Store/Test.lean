import CmVerify.Spec.Store

/-!
# スライスへの格納と取り出しの意味論の確認

`CmVerify/Spec/Store.lean` の定義が、チュートリアルの例のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Store.Test

open CmVerify.Spec.Store

-- 「要素のアクセスと書き込み」の例（`int[] xs = [1, 2, 3]; int a = xs[0]; xs[1] = 99;`）
#guard run [1, 2, 3] [.read 0, .write 1 99, .read 1, .all] == some ([1, 99, 3], [.value 1, .value 99, .whole [1, 99, 3]])
-- 「スライス専用メソッド」の例（空のスライスへ3つ足した後の `pop()` は `30`）
#guard run [] [.push 10, .push 20, .push 30, .pop, .len] == some ([10, 20], [.value 30, .size 2])
-- 「スライスの作成」の例
#guard run [] [.push 10, .push 20, .all] == some ([10, 20], [.whole [10, 20]])
-- 先頭と末尾は、長さを変えない
#guard run ["a", "b"] [.first, .last, .len] == some (["a", "b"], [.value "a", .value "b", .size 2])
-- 書き込みは、他の位置を変えない
#guard run (List.range 9) [.write 4 77, .all] == some ([0, 1, 2, 3, 77, 5, 6, 7, 8], [.whole [0, 1, 2, 3, 77, 5, 6, 7, 8]])
-- 末尾まで取り出すと空になり、また足せる
#guard run [5] [.pop, .len, .push 6, .all] == some ([6], [.value 5, .size 0, .whole [6]])
-- 数十個を足しても、全ての位置が残る
#guard (run [] ((List.range 100).map .push)).map (·.1) == some (List.range 100)
-- 範囲の外と、空のスライスからの取り出しは、値を定めない
#guard run [1, 2] [.read 2] == none && run [1, 2] [.write 2 0] == none
#guard run ([] : List Nat) [.pop] == none && run ([] : List Nat) [.first] == none && run ([] : List Nat) [.last] == none

end CmVerify.Spec.Store.Test
