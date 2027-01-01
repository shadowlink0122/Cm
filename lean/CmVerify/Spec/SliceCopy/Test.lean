import CmVerify.Spec.SliceCopy

/-!
# 固定長の配列からスライスへの変換の意味論の確認

`CmVerify/Spec/SliceCopy.lean` の定義が、チュートリアルの例と規則のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.SliceCopy.Test

open CmVerify.Spec.SliceCopy

-- 「スライスの作成」の例: `int[5] arr = [1, 2, 3, 4, 5]; int[] zs = arr;`
#guard convert [1, 2, 3, 4, 5] == [1, 2, 3, 4, 5]
#guard len (convert [1, 2, 3, 4, 5]) == 5
-- 「リテラルで初期化」の例: `int[] ys = [1, 2, 3];`
#guard convert [1, 2, 3] == [1, 2, 3] && len (convert [1, 2, 3]) == 3
-- 「固定長配列をスライス引数へ渡す」の例: `sum(fixed)` は `6` である
#guard (convert [1, 2, 3]).foldl (· + ·) 0 == 6

-- 長さ1の配列と、要素が数十ある配列
#guard convert [7] == [7] && len (convert [7]) == 1
#guard len (convert (List.range 40)) == 40 && convert (List.range 40) == List.range 40
-- 要素の型によらない
#guard convert ["ab", "", "cd"] == ["ab", "", "cd"]
#guard convert [true, false] == [true, false]

-- 要素への代入は、その位置だけを置き換える
#guard write [1, 2, 3] 0 9 == [9, 2, 3] && write [1, 2, 3] 2 9 == [1, 2, 9]
#guard len (write [1, 2, 3] 1 9) == 3
-- `push` は、末尾に1つ足す
#guard push [1, 2, 3] 4 == [1, 2, 3, 4] && push ([] : List Nat) 4 == [4]
#guard len (push [1, 2, 3] 4) == 4

-- 並びの1つだけを置き換える
#guard onNth 0 (· + 10) [1, 2, 3] == [11, 2, 3] && onNth 2 (· + 10) [1, 2, 3] == [1, 2, 13]
#guard onNth 3 (· + 10) [1, 2, 3] == [1, 2, 3] && onNth 0 (· + 10) ([] : List Nat) == []

-- 変換の後で配列を書き換えても、スライスは変わらない
#guard run [1, 2, 3] [.convert, .writeArray 0 100] == { array := [100, 2, 3], slices := [[1, 2, 3]] }
-- 変換の後でスライスを書き換えても、`push` しても、配列は変わらない
#guard run [1, 2, 3] [.convert, .writeSlice 0 1 200, .pushSlice 0 6] ==
  { array := [1, 2, 3], slices := [[1, 200, 3, 6]] }
-- 「固定長配列をスライス引数へ渡す」の説明: 呼び出し先での `push` や要素への代入は、呼び出し元の配列へ反映されない
#guard (run [1, 2, 3] [.convert, .writeSlice 0 0 777, .pushSlice 0 9]).array == [1, 2, 3]
#guard (run [1, 2, 3] [.convert, .writeSlice 0 0 777, .pushSlice 0 9]).slices == [[777, 2, 3, 9]]
-- 同じ配列を2回変換した2つのスライスは、互いに影響しない
#guard run [1, 2, 3] [.convert, .convert, .writeSlice 0 0 7, .pushSlice 1 8] ==
  { array := [1, 2, 3], slices := [[7, 2, 3], [1, 2, 3, 8]] }
#guard run [1, 2, 3] [.convert, .convert, .writeSlice 1 2 7, .writeArray 1 5] ==
  { array := [1, 5, 3], slices := [[1, 2, 3], [1, 2, 7]] }
-- 変換は、変換する時点の配列の中身を複製する
#guard run [1, 2, 3] [.writeArray 1 50, .convert] == { array := [1, 50, 3], slices := [[1, 50, 3]] }
#guard run [1, 2, 3] [.convert, .writeArray 1 50, .convert] ==
  { array := [1, 50, 3], slices := [[1, 2, 3], [1, 50, 3]] }
-- 操作が無ければ、スライスは無い
#guard run [1, 2, 3] ([] : List (Step Nat)) == { array := [1, 2, 3], slices := [] }
-- 操作を1つずつ行っても、まとめて行っても同じである
#guard step (step (start [1, 2]) .convert) (.pushSlice 0 3) == run [1, 2] [.convert, .pushSlice 0 3]

end CmVerify.Spec.SliceCopy.Test
