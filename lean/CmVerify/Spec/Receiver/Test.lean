import CmVerify.Spec.Receiver

/-!
# メソッドの呼び出しの定義の確認

文書の例と、小さい例の値を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Receiver

private def point (x y : Int) : Value := .parts [.num x, .num y]

private def numAt (v : Value) (i : Nat) : Int := match get v [i] with
  | some (.num n) => n
  | _ => 0

/-- `self` の `i` 番目のフィールドへ、`d` を足す文 -/
private def add (i : Nat) (d : Int) : Step := ⟨[i], fun self => .num (numAt self i + d)⟩

/-- `Point` の `translate(dx, dy)` -/
private def translate (dx dy : Int) : List Step := [add 0 dx, add 1 dy]

-- `structs.md` の「直接実装」: `Point p(10, 20);` の後の `p.translate(5, 5);` で、`Point(15, 25)` になる
#guard call (.parts [point 10 20]) [0] (translate 5 5) == .parts [point 15 25]
-- `functions.md` の「メソッド呼び出し」: `Counter c = {value: 0};` の後の `c.increment();` で、`c.value` は `1` になる
#guard call (.parts [.parts [.num 0]]) [0] [add 0 1] == .parts [.parts [.num 1]]
-- `interfaces.md` の「インターフェース値」: 値から変換した側の2回の `inc()` は、複製に対する呼び出しで、元の変数は `0` のままである
#guard
  let m := enter (.parts [.parts [.num 0]]) (.parts [.num 0])
  call (call m [1] [add 0 1]) [1] [add 0 1] == .parts [.parts [.num 0], .parts [.num 2]]
-- 配列の要素とフィールドの呼び出しは、その要素とフィールドだけを変える
#guard call (.parts [.parts [point 1 2, point 3 4, point 5 6]]) [0, 1] (translate 10 20) == .parts [.parts [point 1 2, point 13 24, point 5 6]]
#guard call (.parts [.num 9, .parts [.num 7, point 1 2]]) [1, 1] (translate 10 20) == .parts [.num 9, .parts [.num 7, point 11 22]]
-- 2回の呼び出しの変更は、積み重なる
#guard call (call (.parts [point 1 2]) [0] (translate 1 1)) [0] (translate 10 10) == .parts [point 12 13]
-- 後の文は、前の文が書いた後の `self` を読む
#guard call (.parts [point 1 2]) [0] [add 0 5, ⟨[1], fun self => .num (numAt self 0 * 2)⟩] == .parts [point 6 12]
-- `self` の全体を書く文
#guard call (.parts [point 1 2, point 3 4]) [1] [⟨[], fun _ => point 7 8⟩, add 0 1] == .parts [point 1 2, point 8 8]
-- 場所の重なり
#guard apart [0, 1] [0, 2] && apart [0] [1, 0] && !apart [0] [0, 1] && !apart [0, 1] [0] && !apart [2] [2]

end CmVerify.Spec.Receiver
