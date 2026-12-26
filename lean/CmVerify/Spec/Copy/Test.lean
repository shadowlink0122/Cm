import CmVerify.Spec.Copy

/-!
# 値の複製の定義の確認

文書の例と、小さい例の値を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Copy

private def num (n : Int) : Value := .leaf (toString n)
private def point (x y : Int) : Value := .struct [num x, num y]

/-- 操作の後の、全ての変数の値 -/
private def finish (ops : List Op) : List Value :=
  let s := run {} ops
  (List.range s.vars.length).map (read s)

-- `structs.md` の「値渡し」: `p1` を複製した仮引数の `x` に `100` を書いても、`p1.x` は `10` のままである
#guard finish [.make (point 10 20), .copy 0, .write 1 [0] (num 100)] == [point 10 20, point 100 20]
-- `functions.md` の「固定長配列の引数」: 複製の `xs[0]` に `777` を書いても、`a[0]` は `1` のままである
#guard finish [.make (.array [num 1, num 2, num 3]), .copy 0, .write 1 [0] (num 777)] == [.array [num 1, num 2, num 3], .array [num 777, num 2, num 3]]
-- `with-keyword.md` の「Clone」: `s1` を複製した `s2` の `radius` に `30` を書いても、`s1.radius` は `10` のままである
#guard finish [.make (.struct [num 0, num 0, num 10]), .clone 0, .write 1 [2] (num 30)] == [.struct [num 0, num 0, num 10], .struct [num 0, num 0, num 30]]

private def bag (id : Int) (items : List Int) : Value := .struct [num id, .elems (items.map num)]

-- `structs.md` の「コピーの意味論」: 素のコピーの、スライスのフィールドの要素への書き込みと、要素の追加は、元からも見える。他のフィールドは独立している
#guard finish [.make (bag 1 [5, 6]), .copy 0, .write 1 [1, 0] (num 9), .push 1 [1] (num 7), .write 1 [0] (num 2)] == [bag 1 [9, 6, 7], bag 2 [9, 6, 7]]
-- `clone()` の後は、要素への書き込みと、要素の追加が、互いに見えない
#guard finish [.make (bag 1 [5, 6]), .clone 0, .write 1 [1, 0] (num 9), .push 0 [1] (num 7)] == [bag 1 [5, 6, 7], bag 1 [9, 6]]
-- フィールドの全体へ新しいスライスを書くと、書いた側だけが、新しいスライスを見る
#guard finish [.make (bag 1 [5, 6]), .copy 0, .write 1 [1] (.elems [num 8]), .push 0 [1] (num 7)] == [bag 1 [5, 6, 7], bag 1 [8]]
-- 変数の全体への代入も、浅いコピーである
#guard finish [.make (bag 1 [5]), .make (bag 2 [6]), .assign 1 0, .push 0 [1] (num 7)] == [bag 1 [5, 7], bag 1 [5, 7]]
-- 複製の複製
#guard finish [.make (point 1 2), .copy 0, .copy 1, .write 1 [1] (num 5), .write 0 [0] (num 6)] == [point 6 2, point 1 5, point 1 2]
-- 変種の中身も、同じように複製される
#guard finish [.make (.variant 1 [point 1 2]), .copy 0, .write 0 [] (.variant 0 [])] == [.variant 0 [], .variant 1 [point 1 2]]

end CmVerify.Spec.Copy
