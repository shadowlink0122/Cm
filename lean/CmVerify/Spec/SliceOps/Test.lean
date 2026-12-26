import CmVerify.Spec.SliceOps

/-!
# スライスの組み込みメソッドの意味論の確認

チュートリアルの例の値と、小さな並びの全てについての性質を確かめる。
-/

namespace CmVerify.Spec.SliceOps.Test

/-- `int` の要素 -/
def int : Elem Int := { eq := (· == ·), lt := (· < ·), zero := some 0 }

/-- 呼び出しの列の結果 -/
def seen (xs : List Int) (cs : List (Call Int)) : List (Seen Int) := ((run int xs cs).map (·.2)).getD []

/-- 呼び出しの列の後の中身 -/
def after (xs : List Int) (cs : List (Call Int)) : Option (List Int) := (run int xs cs).map (·.1)

-- `arrays.md` の「検索メソッド」の例
#guard seen [1, 2, 3, 4, 5] [.indexOf 3, .indexOf 10, .includes 3, .includes 5] == [.num 2, .num (-1), .flag true, .flag true]
-- `arrays.md` の「並べ替え・先頭末尾」の例
#guard seen [3, 1, 4, 1, 5] [.sort, .reverse, .first, .last, .all] ==
  [.list [1, 1, 3, 4, 5], .list [5, 1, 4, 1, 3], .value 3, .value 5, .list [3, 1, 4, 1, 5]]
-- `slices.md` の「スライス専用メソッド」の例
#guard seen [] [.push 10, .push 20, .push 30, .pop, .remove 0, .all, .clear, .size] ==
  [.unit, .unit, .unit, .value 30, .unit, .list [20], .unit, .num 0]
-- `slices.md` の「部分スライス」の例
#guard seen [1, 2, 3, 4, 5] [.part (some 3) none, .part none none, .part (some (-2)) none, .part (some 3) (some 99), .part (some 4) (some 2)] ==
  [.list [4, 5], .list [1, 2, 3, 4, 5], .list [4, 5], .list [4, 5], .list []]
#guard seen [1, 2, 3, 4, 5] [.part (some 1) (some 4), .part none (some 2)] == [.list [2, 3, 4], .list [1, 2]]
-- 空のスライスの `pop()`、`first()`、`last()` はゼロ値で、長さは変わらない
#guard seen [] [.pop, .first, .last, .size] == [.value 0, .value 0, .value 0, .num 0]
-- ゼロ値を定めない型では、値を定めない
#guard (step { int with zero := none } [] .pop).isNone && (step { int with zero := none } [7] .pop) == some ([], .value 7)
-- 範囲の外と負の添字の `remove` は、何も変えない
#guard after [7, 8] [.remove 2, .remove (-1), .remove 99] == some [7, 8] && after [7, 8, 9] [.remove 1] == some [7, 9]
-- 負の終端の部分スライスは、値を定めない
#guard (step int [1, 2] (.part none (some (-1)))).isNone
-- 次元の数（`arrays.md` の「多次元配列」の例は `2`）
#guard dim (.array 3 (.array 4 .elem)) == 2 && dim (.slice (.slice .elem)) == 2 && dim (.slice .elem) == 1

/-- `0` から `2` の値の、長さ `n` の全ての並び -/
def lists : Nat → List (List Int)
  | 0 => [[]]
  | n + 1 => (lists n).flatMap fun xs => [0, 1, 2].map (· :: xs)

/-- 長さ `4` までの全ての並び -/
def small : List (List Int) := (List.range 5).flatMap lists

-- `sort()` の結果は、隣どうしが昇順である
#guard small.all fun xs => let ys := sort int xs; (ys.zip (ys.drop 1)).all fun (a, b) => a ≤ b
-- `indexOf` の位置には探した値があり、それより前には無い。`includes` は、位置があることと同じである
#guard small.all fun xs => [0, 1, 2, 3].all fun v =>
  let i := indexOf int xs v
  includes int xs v == (i ≥ 0) && (if i ≥ 0 then xs[i.toNat]? == some v && !(xs.take i.toNat).contains v else !xs.contains v)

end CmVerify.Spec.SliceOps.Test
