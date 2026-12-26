import CmVerify.Spec.Method

/-!
# インスタンスメソッドと静的メソッドの意味論の確認

文書の例と、規則の境目の値を `#guard` で確かめる。
-/

namespace CmVerify.Spec.Method.Test

open CmVerify.Spec.Method

/-- `docs/tutorials/ja/types/structs.md` の `Point` の `translate` -/
def translate : Method (Int × Int) (Int × Int) String := fun (x, y) (dx, dy) => ("", (x + dx, y + dy))

/-- 同じ節の `print` -/
def print : Method (Int × Int) (Int × Int) String := reads fun (x, y) _ => s!"Point({x}, {y})"

-- 「直接実装」の例: `Point(10, 20)` を出力し、`translate(5, 5)` の後は `Point(15, 25)` を出力する
#guard run .record (10, 20) [(print, (0, 0)), (translate, (5, 5)), (print, (0, 0))] == some (["Point(10, 20)", "", "Point(15, 25)"], (15, 25))

/-- `docs/tutorials/ja/basics/functions.md` の `Counter` の `increment` -/
def increment : Method Int Unit Unit := fun v _ => ((), v + 1)

-- 「メソッド呼び出し」の例: `c.increment()` の後の `c.value` は `1` である
#guard (call .record increment 0 ()).2 == some 1
-- 同じ書き込みを、`self` が値である型のメソッドで行うと、呼び出し元は変わらない
#guard (call .primitive increment 0 ()).2 == some 0
#guard (call .plainEnum increment 0 ()).2 == some 0
-- ペイロード付きenumは、書き換えたときだけ規定しない
#guard (call .payloadEnum increment 0 ()).2 == none
#guard (call .payloadEnum (reads fun v (_ : Unit) => v) 7 ()) == (7, some 7)
#guard (run .payloadEnum 0 [(increment, ()), (increment, ())]).isNone

-- プリミティブ型の `self` の値が、そのまま読める
#guard (call .primitive (reads fun (s : Int) (k : Int) => s + k) (-5) 1) == (-4, some (-5))

/-- `docs/architecture/codegen/functions/method-calls.md` の `moved` -/
def moved : Method (Int × Int) (Int × Int) (Int × Int) := reads fun (x, y) (dx, dy) => (x + dx, y + dy)

-- 「チェーン呼び出し」の例: `p.moved(5, 5).moved(10, 10).x` は `16` である
#guard (chain (1, 2) [(moved, (5, 5)), (moved, (10, 10))]).1 == 16

-- `docs/tutorials/ja/basics/functions.md` の「デフォルト引数」: `log("System started")` の `level` は `1` である
#guard fill [none, some 1] [9] == some [9, 1]
#guard fill [none, some 1] [9, 3] == some [9, 3]
#guard fill [none, some 1] ([] : List Nat) == none
#guard fill [none, some 1] [9, 3, 4] == none

/-- `docs/tutorials/ja/types/interfaces.md` の「インターフェースの実装」の `draw` -/
def draws : List (String × String × (Int → String)) := [
  ("Circle", "draw", fun r => s!"Drawing a circle with radius {r}"), ("Square", "draw", fun s => s!"Drawing a square with side {s}")]

-- レシーバの型で、呼ばれる実装が決まる
#guard (select draws "Circle" "draw").map (· 10) == some "Drawing a circle with radius 10"
#guard (select draws "Square" "draw").map (· 5) == some "Drawing a square with side 5"
#guard (select draws "Square" "print").isNone
#guard (select (draws ++ draws) "Square" "draw").isNone

-- 4.1節: `private` の `helper` は、`impl MyCalc` の中からだけ呼べる
#guard callable true "MyCalc" (some "MyCalc")
#guard !callable true "MyCalc" none
#guard !callable true "MyCalc" (some "Other")
#guard callable false "MyCalc" none

end CmVerify.Spec.Method.Test
