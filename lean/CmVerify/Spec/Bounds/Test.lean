import CmVerify.Spec.Bounds

/-!
# 範囲の検査の定義の確認

チュートリアルの例と、規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Bounds.Test

open CmVerify.Spec.Bounds

/-- 数の並び -/
def nums (xs : List Int) : List Value := xs.map .num

/-- 例の `struct Point { int x; int y; }` -/
def point : Ty := .struct [.num, .num]

-- 「範囲外アクセスの既定挙動」の例: `Point p = ps[i];` は `0 0`、`ps[i].x = 9;` の後の長さは `1`、`ps[i].x` は `0`
#guard read point [.struct (nums [1, 2])] 5 == some (.struct (nums [0, 0]))
#guard (update [Value.struct (nums [1, 2])] 5 fun _ => .struct (nums [9, 2])) == [.struct (nums [1, 2])]
-- 範囲の中の読み出し
#guard read .num (nums [1, 2, 3]) 0 == some (.num 1)
#guard read .num (nums [1, 2, 3]) 2 == some (.num 3)
-- 範囲の外と負の添字の読み出し
#guard [3, 4, 2147483647, 4294967297, -1, -3, -2147483648].all fun i => read .num (nums [1, 2, 3]) i == some (.num 0)
-- 要素の型ごとのゼロ値
#guard zero (.struct [.num, .text, .float, .bool, .array 2 .num, .slice .num]) ==
  .struct [.num 0, .text "", .bits 0, .bool false, .seq (nums [0, 0]), .seq []]
#guard zero (.union [.num, .text]) == .variant 0 (.num 0)
#guard zero (.union [point, .num]) == .variant 0 (.struct (nums [0, 0]))
#guard zero (.enum [.unit, .num]) == .variant 0 .unit
#guard zero (.enum [.num, .text, .unit]) == .variant 0 (.num 0)
#guard zero (.array 2 point) == .seq [.struct (nums [0, 0]), .struct (nums [0, 0])]
-- `string` の要素の範囲の外の値は、定めない（範囲の中と、構造体の中の文字列は定める）
#guard read .text [.text "a"] 1 == none
#guard read .text [.text "a"] 0 == some (.text "a")
#guard (pop .text []).1 == none
#guard read (.struct [.text]) [] 0 == some (.struct [.text ""])
-- 書き込みと削除
#guard write (nums [1, 2, 3]) 1 (.num 9) == nums [1, 9, 3]
#guard [3, 7, -1].all fun i => write (nums [1, 2, 3]) i (.num 9) == nums [1, 2, 3]
#guard remove (nums [1, 2, 3]) 0 == nums [2, 3]
#guard [3, 7, -1].all fun i => remove (nums [1, 2, 3]) i == nums [1, 2, 3]
-- 空のスライス
#guard pop .num [] == (some (.num 0), [])
#guard pop .num (nums [10, 20]) == (some (.num 20), nums [10])
#guard first .num [] == some (.num 0)
#guard last .num [] == some (.num 0)
#guard last .num (nums [10, 20]) == some (.num 20)
-- `get`
#guard get [10, 20, 30] 2 == some 30
#guard [3, -1, 4294967296].all fun i => get [10, 20, 30] i == none
-- 検査の文面（`bounds-checking.md` の書式）
#guard trap 3 5 == some "error: index out of bounds: index 5, length 3"
#guard trap 0 0 == some "error: index out of bounds: index 0, length 0"
#guard trap 3 (-1) == some "error: index out of bounds: index -1, length 3"
#guard trap 3 2 == none

end CmVerify.Spec.Bounds.Test
