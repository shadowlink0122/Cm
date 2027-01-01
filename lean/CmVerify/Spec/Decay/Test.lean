import CmVerify.Spec.Decay

/-!
# 固定長の配列からポインタへの変換の意味論の確認

`CmVerify/Spec/Decay.lean` の定義が、チュートリアルの例と規則のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Decay.Test

open CmVerify.Spec.Decay

-- 「ポインタへの変換」の例: `int[5] arr = [1, 2, 3, 4, 5]; int* p = arr;` は `arr[0]` のアドレスで、`*p` は `1` である
#guard same decay (elemAddr 0)
#guard deref [1, 2, 3, 4, 5] decay == some 1
-- 「ポインタ演算」の例: `*p` は `1`、`*(p + 1)` は `2`、`*(p + 2)` は `3` である
#guard deref [1, 2, 3, 4, 5] (advance decay 1) == some 2 && deref [1, 2, 3, 4, 5] (advance decay 2) == some 3
-- 「ポインタと配列の等価性」の例: `arr[2]`、`p[2]`、`*(p + 2)` は、どれも `30` である
#guard [10, 20, 30, 40, 50][2]? == some 30
#guard index [10, 20, 30, 40, 50] decay 2 == some 30
#guard deref [10, 20, 30, 40, 50] (advance decay 2) == some 30
-- 「Array Decay」の例: `process(arr, 5)` は、全ての要素を2倍にする（呼び出し元の配列が変わる）
#guard run [1, 2, 3, 4, 5] ((List.range 5).map fun i => Step.writePointer i (2 * (i + 1))) == [2, 4, 6, 8, 10]
-- 「固定長配列の引数」の例: `fill_copy(a)` の後の `a[0]` は `1` のままで、`fill_ptr(a)` の後は `777` になる
#guard (run [1, 2, 3] [.writeCopy 0 777])[0]? == some 1
#guard (run [1, 2, 3] [.writeCopy 0 777, .writePointer 0 777])[0]? == some 777
#guard run [1, 2, 3] [.writeCopy 0 777, .writePointer 0 777] == [777, 2, 3]

-- 変換したポインタは、先頭の他の要素のアドレスとは等しくない
#guard !same decay (elemAddr 1) && !same decay (elemAddr 4)
-- 同じ配列から変換した2つのポインタは等しい
#guard same decay decay
-- `p + i` は、`&a[i]` と等しい
#guard same (advance decay 3) (elemAddr 3) && !same (advance decay 3) (elemAddr 2)

-- 変換したポインタ越しに全ての要素を読むと、配列の中身と同じ並びになる
#guard view [10, 20, 30] 3 == [some 10, some 20, some 30]
#guard view ["ab", "", "cd"] 3 == [some "ab", some "", some "cd"]
#guard view [true] 1 == [some true]
#guard view (List.range 40) 40 == (List.range 40).map some
-- 配列の外を指す位置の値は決めない
#guard index [10, 20, 30] decay 3 == none && deref ([] : List Nat) decay == none
#guard view [10, 20] 3 == [some 10, some 20, none]

-- ポインタ越しの書き込みは、配列の同じ位置の要素を置き換える
#guard store [1, 2, 3] decay 9 == [9, 2, 3]
#guard storeAt [1, 2, 3] decay 0 9 == [9, 2, 3] && storeAt [1, 2, 3] decay 2 9 == [1, 2, 9]
#guard storeAt [1, 2, 3] decay 1 9 == write [1, 2, 3] 1 9
-- 書き込みは、配列の長さを変えない
#guard (storeAt [1, 2, 3] decay 1 9).length == 3 && (write [1, 2, 3] 1 9).length == 3

-- 元の配列を書き換えた後、ポインタ越しに新しい値が読める
#guard index (run [1, 2, 3] [.writeArray 1 50]) decay 1 == some 50
#guard view (run [1, 2, 3] [.writeArray 0 7, .writeArray 2 9]) 3 == [some 7, some 2, some 9]
-- ポインタ越しに書いた値が、元の配列に届く
#guard run [1, 2, 3] [.writePointer 1 50] == [1, 50, 3]
-- 片方のポインタで書いた値が、同じ配列から変換したもう片方のポインタから読める（どちらも同じ配列の同じ位置を指す）
#guard index (run [1, 2, 3] [.writePointer 2 60]) decay 2 == some 60
-- 配列への代入と、ポインタ越しの書き込みを続けても、後の書き込みが残る
#guard run [1, 2, 3] [.writeArray 0 7, .writePointer 0 8, .writeArray 1 5, .writePointer 2 6] == [8, 5, 6]
-- 複製への代入は、配列を変えない
#guard run [1, 2, 3] [.writeCopy 0 777, .writeCopy 2 5] == [1, 2, 3]
-- 操作が無ければ、配列は変わらない
#guard run [1, 2, 3] ([] : List (Step Nat)) == [1, 2, 3]
-- 操作を1つずつ行っても、まとめて行っても同じである
#guard step (step [1, 2] (.writePointer 0 3)) (.writeArray 1 4) == run [1, 2] [.writePointer 0 3, .writeArray 1 4]

end CmVerify.Spec.Decay.Test
