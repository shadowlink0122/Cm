import CmVerify.Spec.HigherOrder

/-!
# 高階メソッドの意味論の確認

チュートリアルの例の値と、小さな並びの全てについての性質を確かめる。
-/

namespace CmVerify.Spec.HigherOrder.Test

/-- 偶数か -/
def even (x : Int) : Bool := x % 2 == 0

/-- `1` から `5` の並び -/
def five : List Int := [1, 2, 3, 4, 5]

-- `arrays.md` の「高階関数メソッド」の例
#guard any even five && all (· > 0) five && findIndex (· > 3) five == 3
#guard filter even five == [2, 4] && map (· * 2) five == [2, 4, 6, 8, 10] && reduce (· + ·) 0 five == 15
-- `slices.md` の「高階関数」の例
#guard find even five == some 2 && !all even five
-- `slices.md` の「チェーン呼び出し」の例
#guard reduce (· + ·) 0 (map (fun x => x * x) (filter even [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])) == 220
-- `slices.md` の「空スライスに対する高階関数」の例
#guard map (· * 2) ([] : List Int) == [] && reduce (· + ·) 100 (map (fun x => x * x) (filter (· > 0) ([] : List Int))) == 100
-- `arrays.md` の「並べ替え・先頭末尾」と、`lambda.md` の「ソートのカスタム比較」の例（`b - a` は降順）
#guard sortBy (fun a b => b - a) [3, 1, 4, 1, 5] == [5, 4, 3, 1, 1] && sortBy (fun a b => b - a) [3, 1, 4, 2] == [4, 3, 2, 1]
-- 見つからないとき
#guard findIndex (· > 9) five == -1 && (find (· > 9) five).isNone && !any (· > 9) five
-- 空の並び
#guard !any even [] && all even [] && findIndex even [] == -1
-- `0` になる組が、違う値を含むと、結果は1つに決まらない
#guard settled (fun a b => b - a) five && !settled (fun a b => a % 2 - b % 2) five

/-- `0` から `2` の値の、長さ `n` の全ての並び -/
def lists : Nat → List (List Int)
  | 0 => [[]]
  | n + 1 => (lists n).flatMap fun xs => [0, 1, 2].map (· :: xs)

/-- 長さ `4` までの全ての並び -/
def small : List (List Int) := (List.range 5).flatMap lists

-- `findIndex` の位置の要素は、`find` の結果であり、それより前には条件を満たす要素が無い
#guard small.all fun xs => [0, 1, 2].all fun v =>
  let i := findIndex (· == v) xs
  (if i ≥ 0 then xs[i.toNat]? == find (· == v) xs && !any (· == v) (xs.take i.toNat) else (find (· == v) xs).isNone)
-- `sortBy` の結果は、隣どうしが比較の順になっていて、比較を逆にすると、逆順になる
#guard small.all fun xs => let ys := sortBy (· - ·) xs; ((ys.zip (ys.drop 1)).all fun (a, b) => a ≤ b) && sortBy (fun a b => b - a) xs == ys.reverse
-- 畳み込みは、先頭の要素から順に行う
#guard reduce (fun acc x => acc * 10 + x) 0 five == 12345

end CmVerify.Spec.HigherOrder.Test
