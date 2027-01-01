import CmVerify.Spec.Nested

/-!
# 入れ子の並びの意味論の確認

`CmVerify/Spec/Nested.lean` の定義が、チュートリアルの例のとおりの値を返すことと、規則どおりに独立することを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Nested.Test

open CmVerify.Spec.Nested

/-- 1段の並び -/
def row (xs : List Nat) : Tree Nat := .node (xs.map .leaf)

/-- スライスのスライスと、スライスの、2つの変数 -/
def two (rows : List (List Nat)) (src : List Nat) : Env Nat := [⟨[.slice, .slice], ofRows rows⟩, ⟨[.slice], row src⟩]

/-- 操作の後の、`i` 番目の変数の値 -/
def after (e : Env Nat) (ops : List (Op Nat)) (i : Nat) : Option (Tree Nat) := (run e ops).bind fun (e', _) => e'[i]?.map (·.tree)

/-- 読んだもの -/
def seen (e : Env Nat) (ops : List (Op Nat)) : Option (List (Seen Nat)) := (run e ops).map (·.2)

-- `arrays.md` の「多次元スライスの要素操作」の例（`push` の後の長さは `2`、`rows[0][1]` は `42`、`pop` の後の長さは `1`）
#guard seen (two [] [1]) [.pushCopy ⟨0, []⟩ ⟨1, []⟩, .push ⟨0, [0]⟩ (.leaf 42), .len ⟨0, [0]⟩, .read ⟨0, [0, 1]⟩, .drop ⟨0, [0]⟩, .len ⟨0, [0]⟩] ==
  some [.size 2, .value (.leaf 42), .size 1]
-- 1つの位置への書き込みは、他の行と、同じ行の他の位置を変えない
#guard after (two [[1, 2, 3], [4], [5, 6]] []) [.write ⟨0, [0, 1]⟩ (.leaf 9)] 0 == some (ofRows [[1, 9, 3], [4], [5, 6]])
-- 内側の `push`、`pop`、`remove`、`clear` は、その行の長さだけを変える
#guard after (two [[1, 2, 3], [4], [5, 6]] []) [.push ⟨0, [1]⟩ (.leaf 7), .pop ⟨0, [2]⟩, .remove ⟨0, [0]⟩ 1] 0 == some (ofRows [[1, 3], [4, 7], [5]])
#guard after (two [[1, 2], [3]] []) [.clear ⟨0, [0]⟩] 0 == some (ofRows [[], [3]])
-- 行の置き換えは、その行の長さと中身を変える
#guard after (two [[1, 2], [3]] [7, 8, 9]) [.copy ⟨0, [0]⟩ ⟨1, []⟩] 0 == some (ofRows [[7, 8, 9], [3]])
-- 外側へ入れた後で元の変数を変えても、格納した行は変わらない（逆も同じ）
#guard after (two [] [1, 2]) [.pushCopy ⟨0, []⟩ ⟨1, []⟩, .push ⟨1, []⟩ (.leaf 3), .write ⟨1, [0]⟩ (.leaf 42)] 0 == some (ofRows [[1, 2]])
#guard after (two [] [1, 2]) [.pushCopy ⟨0, []⟩ ⟨1, []⟩, .push ⟨0, [0]⟩ (.leaf 3), .write ⟨0, [0, 0]⟩ (.leaf 42)] 1 == some (row [1, 2])
-- 3段でも、入れた時点の複製になる
#guard after [⟨[.slice, .slice, .slice], .node []⟩, ⟨[.slice, .slice], ofRows [[1], [2, 3]]⟩]
  [.pushCopy ⟨0, []⟩ ⟨1, []⟩, .write ⟨1, [1, 0]⟩ (.leaf 9), .push ⟨1, [0]⟩ (.leaf 8)] 0 == some (.node [ofRows [[1], [2, 3]]])
-- 固定長配列の段は、長さを変える操作と、長さの違う値を入れる操作の値を定めない
#guard run [⟨[.slice, .fixed 2], ofRows [[1, 2]]⟩] [.push ⟨0, [0]⟩ (.leaf 3)] == none
#guard run [⟨[.fixed 1, .slice], ofRows [[1, 2]]⟩] [.push ⟨0, []⟩ (row [3])] == none
#guard run [⟨[.slice, .fixed 2], ofRows [[1, 2]]⟩] [.write ⟨0, [0]⟩ (row [3, 4, 5])] == none
#guard after [⟨[.slice, .fixed 2], ofRows [[1, 2]]⟩] [.push ⟨0, []⟩ (row [3, 4])] 0 == some (ofRows [[1, 2], [3, 4]])
-- 範囲の外の添字と、空のスライスの `pop` は、値を定めない
#guard run (two [[1]] []) [.read ⟨0, [1, 0]⟩] == none && run (two [[1]] []) [.write ⟨0, [0, 1]⟩ (.leaf 0)] == none
#guard run (two [[]] []) [.pop ⟨0, [0]⟩] == none && run (two [[]] []) [.drop ⟨0, [0]⟩] == none
-- 添字の列が分かれるかどうか（途中までが同じ列どうしは、分かれない）
#guard apart [0, 1] [0, 2] && apart [0, 1] [1, 1] && !apart [0] [0, 1] && !apart [2, 1] [2, 1]

end CmVerify.Spec.Nested.Test
