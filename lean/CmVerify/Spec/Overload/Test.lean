import CmVerify.Spec.Overload

/-!
# コンストラクタの多重定義の規則の確認

文書の例と、規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Overload.Test

open CmVerify.Spec.Construct (Ty)
open CmVerify.Spec.Overload

private def int : Ty := .int .int
private def long : Ty := .int .long
private def double : Ty := .float .double

private def bare (ps : List Ty) : Def := { marked := false, params := ps }
private def over (ps : List Ty) : Def := { marked := true, params := ps }

/-! ## 文書の例 -/

/-- 「複数のコンストラクタ」の `Rectangle` -/
private def rectangle : List Def := [bare [], over [int], over [int, int]]

#guard faults rectangle == []
-- `Rectangle r1;`、`Rectangle r2(5);`、`Rectangle r3(3, 4);`
#guard [0, 1, 2].map (index rectangle) == [some 0, some 1, some 2]
#guard index rectangle 3 == none

-- 3.1節の `Resource`
#guard faults [bare [], over [int]] == []
-- 3.1節と `structs.md` の、書けないと説明されている組
#guard faults [bare [], over [int], over [double]] == [.sameCount]
#guard faults [bare [], over [long], over [.string]] == [.sameCount]
-- `ownership.md` の `Res`（`overload` なしの、仮引数が1つのコンストラクタだけ）
#guard faults [bare [int]] == []

/-! ## 規則から手で決まる例 -/

-- 追加のコンストラクタの、`overload` の付け忘れ
#guard faults [bare [], bare [int]] == [.unmarked]
-- 同じ並びの定義
#guard faults [bare [int], over [int]] == [.repeated]
#guard faults [over [], bare []] == [.repeated]
-- 2つの規則に同時に反する集まり
#guard faults [bare [int], bare [int]] == [.unmarked, .repeated]
#guard faults [bare [int], bare [double]] == [.unmarked, .sameCount]
-- 個数が2つ以上でも同じである
#guard faults [bare [], over [int, .string], over [.string, int]] == [.sameCount]
#guard faults [bare [], over [int, .string], over [int, .string]] == [.repeated]
-- 全てに `overload` を付けた集まり
#guard faults [over [], over [int], over [int, int]] == []

/-! ## 選択の性質を、小さい集まりの全てで調べる -/

/-- 重なりの無い、個数の並びの全て -/
private def orders : Nat → List Nat → List (List Nat)
  | 0, _ => [[]]
  | k + 1, pool => [] :: pool.flatMap fun n => (orders k (pool.erase n)).map (n :: ·)

/-- 個数が `0` から `3` のコンストラクタの並び -/
private def small : List (List Def) := (orders 4 [0, 1, 2, 3]).map fun ns => ns.map fun n => over (List.replicate n int)

#guard small.length == 65
#guard small.all fun ds => faults ds == []
-- 選ばれるのは、個数が同じ定義で、無ければ、何も選ばれない
#guard small.all fun ds => (List.range 5).all fun n => (select ds n).map (·.arity) == (if ds.any (·.arity == n) then some n else none)
-- 番号の指す定義と、選ばれる定義は、同じである
#guard small.all fun ds => (List.range 5).all fun n => (index ds n).bind (ds[·]?) == select ds n
-- 実引数の型も見る定義（`Construct.call`）と、番号が合う
#guard small.all fun ds => (List.range 5).all fun n =>
  ds.isEmpty || n == 0 || (match Construct.call (ds.map (·.params)) (List.replicate n int) with
    | some (.calls i) => index ds n == some i
    | some .reject => index ds n == none
    | _ => false)

end CmVerify.Spec.Overload.Test
