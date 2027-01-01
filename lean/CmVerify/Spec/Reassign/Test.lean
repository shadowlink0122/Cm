import CmVerify.Spec.Reassign

/-!
# スライスの変数への再代入の意味論の確認

`CmVerify/Spec/Reassign.lean` の定義が、チュートリアルの例のとおりの値を返すことと、定めない場合を `none` にすることを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Reassign.Test

open CmVerify.Spec.Reassign

-- 「スライスの作成」と「部分スライス」の例
#guard part [1, 2, 3, 4, 5] 1 (some 4) == [2, 3, 4] && part [1, 2, 3, 4, 5] 0 (some 2) == [1, 2]
#guard part [1, 2, 3, 4, 5] 3 none == [4, 5] && part [1, 2, 3, 4, 5] 0 none == [1, 2, 3, 4, 5]
#guard part [1, 2, 3, 4, 5] (-2) none == [4, 5] && part [1, 2, 3, 4, 5] 3 (some 99) == [4, 5] && part [1, 2, 3, 4, 5] 4 (some 2) == []
-- 末尾からの位置が先頭を越える開始は、先頭になる
#guard part [1, 2] (-5) none == [1, 2]

/-- 変数 `0` へ順に再代入した後の中身 -/
def last (s : State Nat) (rs : List (Rhs Nat)) : Option (List Nat) := (rs.foldlM (fun t r => assign t 0 r) s).bind (value · 0)

-- 短くする、長くする、同じ長さ、空にする再代入
#guard last (start [[1, 2, 3]]) [.fresh [9, 8]] == some [9, 8]
#guard last (start [[1]]) [.fresh [4, 5, 6]] == some [4, 5, 6]
#guard last (start [[1, 2]]) [.fresh [3, 4]] == some [3, 4]
#guard last (start [[1, 2]]) [.fresh []] == some []
#guard last (start [[]]) [.fresh [5, 6]] == some [5, 6]
-- 繰り返した後は、最後の右辺の値だけが残る
#guard last (start [[1]]) [.fresh [1, 2, 3, 4], .fresh [7], .fresh [], .fresh [5, 6]] == some [5, 6]
-- 自分自身を使った右辺は、再代入の前の中身から求める
#guard last (start [[1, 2, 3]]) [.part 0 1 none, .part 0 1 none] == some [3]
#guard last (start [[1, 2, 3]]) [.var 0] == some [1, 2, 3]
#guard last (start [[1, 2, 3, 4]]) [.made (·.filter (· % 2 == 0)) 0, .made (·.map (· * 10)) 0] == some [20, 40]

-- 「スライス専用メソッド」の例（`[10, 20, 30]` の `pop()`、`remove(0)`、`clear()`）
#guard changed [10, 20, 30] .pop == some [10, 20] && changed [10, 20] (.remove 0) == some [20] && changed [20] .clear == some []
#guard changed [1, 2, 3] (.write 1 99) == some [1, 99, 3]
#guard changed ([] : List Nat) .pop == none && changed [1] (.write 1 0) == none && changed [1] (.remove 1) == none

/-- `x = y;` の後の状態 -/
def shared : State Nat := (assign (start [[1], [2, 3]]) 0 (.var 1)).getD []

-- 再代入の直後は、両方の中身が決まる
#guard value shared 0 == some [2, 3] && value shared 1 == some [2, 3]
-- 片方を変えると、変えた側だけが決まる（どちらを変えても同じ）
#guard (change shared 0 (.push 4)).map (fun s => (value s 0, value s 1)) == some (some [2, 3, 4], none)
#guard (change shared 1 (.push 4)).map (fun s => (value s 0, value s 1)) == some (none, some [2, 3, 4])
#guard (assign shared 0 (.fresh [9])).map (fun s => (value s 0, value s 1)) == some (some [9], none)
-- 組から抜けた変数を変えても、残りの変数は変わらない
#guard ((assign (start [[1], [2], [3]]) 0 (.var 1)).bind (assign · 0 (.var 2)) |>.bind (assign · 1 (.fresh [5])) |>.bind (change · 1 .pop)).map
  (fun s => (value s 0, value s 1, value s 2)) == some (some [3], some [], some [3])
-- 新しいスライスを作るメソッドの結果は、元の変数と独立している
#guard ((assign (start [[1], [2, 3]]) 0 (.made List.reverse 1)).bind (change · 0 (.push 4))).map (fun s => (value s 0, value s 1))
  == some (some [3, 2, 4], some [2, 3])
-- 中身を定めない変数は、右辺に使えない
#guard ((change shared 0 .clear).bind (assign · 0 (.var 1))).isNone

end CmVerify.Spec.Reassign.Test
