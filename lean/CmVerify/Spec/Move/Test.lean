import CmVerify.Spec.Move

/-!
# `move` の規則の確認

`docs/tutorials/ja/types/ownership.md` の例の、コメントに「エラー」と書かれた行が違反になり、書かれていない行が受理されることを確かめる。
条件の分岐の中の `move` では、どちらの経路でも、値がちょうど1回破棄されることを確かめる。
-/

namespace CmVerify.Spec.Move.Test

open CmVerify.Spec
open CmVerify.Spec.Move

/-! ## 使い方の規則 -/

-- 「moveキーワードの使用」: `move` した変数の使用と、再代入
#guard faults [.move, .use] == [.used]
#guard faults [.move, .assign 1] == [.assigned]
-- 「ループ内moveの制限」: ループの外で宣言した変数は `move` できず、本体の中で宣言した変数は `move` できる
#guard faults [.loop [.move]] == [.looped]
#guard faults [.loop [.fresh]] == []
-- 「deferが参照する変数のmove」: `defer` を登録したブロックを抜けた後なら `move` できる
#guard faults [.defer, .move] == [.deferred]
#guard faults [.defer, .block [.move]] == [.deferred]
#guard faults [.block [.defer], .move] == []
-- 「借用の制限」
#guard faults [.borrow, .move] == [.borrowed]
#guard faults [.borrow, .assign 1] == [.changed]
-- 分岐の中で `move` した変数は、分岐の後では使えない
#guard faults [.branch [.move], .use] == [.used]
#guard faults [.branch [.move]] == []
-- 2つの規則に同時に反する `move`
#guard faults [.borrow, .loop [.move]] == [.borrowed, .looped]

/-! ## 受理した並びの実行 -/

-- 代入の後の値を `move` する
#guard output true [.use, .assign 1, .move] == some [("u", 0), ("m", 1)]
-- 分岐を通るときと、通らないとき
#guard output true [.branch [.move]] == some [("m", 0)] && output false [.branch [.move]] == some []
-- `defer` は、ブロックを抜けるときに、その時点の値を読む
#guard output true [.block [.defer, .assign 1], .move] == some [("d", 1), ("m", 1)]
-- ループは、本体を2回実行する
#guard output true [.loop [.fresh, .use], .move] == some [("f", 0), ("u", 0), ("f", 0), ("u", 0), ("m", 0)]
-- 違反のある並びは、`move` した変数を読むと、実行できない
#guard (output true [.move, .use]).isNone && (output true [.loop [.move]]).isNone && (output true [.defer, .move]).isNone && (output true [.branch [.move], .use]).isNone

/-! ## 条件の分岐の中の `move` -/

/-- `struct Res { int id; }`（デストラクタは、`D` と番号を出力する） -/
def res : Drop.Ty := .record "Res" (some "D") true []

/-- `Res a` を、`n == 1` の分岐の中だけで `consume` へ渡す関数 -/
def fns : List Drop.Fn := [
  { name := "consume", params := [("r", some res)], body := [.tell "consume " (.id ⟨"r", []⟩)] },
  { name := "main", params := [("n", none)]
    body := [.bind "a" res (.literal res 0 (.lit 1)), .branch (.same (.var "n") 1) [.call "consume" [.own (.take ⟨"a", []⟩)]] none, .say "after"] }]

-- 分岐を通ると、`consume` を抜けるときに破棄する
#guard (Drop.run fns "main" [1]).map (·.1) == some ["consume 1", "D1", "after"]
-- 分岐を通らないと、変数のスコープを抜けるときに破棄する
#guard (Drop.run fns "main" [0]).map (·.1) == some ["after", "D1"]

end CmVerify.Spec.Move.Test
