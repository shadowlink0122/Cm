import CmVerify.Spec.Switch

/-!
# `switch` の枝の選び方の確認

文書の例と、規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Switch.Test

open CmVerify.Spec

/-- 判別する値 `x` で選ばれる `case` の番号 -/
def pick (cases : List (List Pat)) (x : Int) : Option Nat := select (Pat.hits x) cases

/-- 「基本的なswitch」の曜日 -/
def days : List (List Pat) := [[.one 1], [.one 2], [.one 3], [.one 4], [.one 5], [.one 6, .one 7]]

#guard (List.range 9).map (fun (x : Nat) => pick days (x : Int)) ==
  [none, some 0, some 1, some 2, some 3, some 4, some 5, some 5, none]

/-- 「ORパターン（複数値）」 -/
def groups : List (List Pat) := [[.one 1, .one 2, .one 3], [.one 4, .one 5]]

#guard (List.range 7).map (fun (x : Nat) => pick groups (x : Int)) ==
  [none, some 0, some 0, some 0, some 1, some 1, none]

/-- 「範囲パターン」の成績 -/
def scores : List (List Pat) := [[.range 90 100], [.range 80 89], [.range 70 79], [.range 60 69]]

#guard [101, 100, 90, 89, 80, 79, 70, 69, 60, 59, -1].map (pick scores) ==
  [none, some 0, some 0, some 1, some 1, some 2, some 2, some 3, some 3, none, none]

/-- 「複合パターン」 -/
def mixed : List (List Pat) := [[.range 1 5, .one 10, .range 20 30]]

-- 文書は、`(1 <= x <= 5) || x == 10 || (20 <= x <= 30)` と説明している
#guard (List.range 40).all fun x =>
  (pick mixed (x : Int) == some 0) == ((1 ≤ x && x ≤ 5) || x == 10 || (20 ≤ x && x ≤ 30))

-- 範囲は両端を含み、下端が上端より大きい範囲には何も当たらない
#guard [4, 5, 6].map (pick [[.range 5 5]]) == [none, some 0, none]
#guard (List.range 20).all fun x => pick [[.range 10 5]] (x : Int) == none

-- 負の値も、同じ規則で当たる
#guard [-6, -5, 0, 5, 6].map (pick [[.range (-5) 5]]) == [none, some 0, some 0, some 0, none]

-- 値が重なるときは、先に書いた `case` に当たる
#guard [1, 3, 6].map (pick [[.range 1 5], [.one 3, .one 6]]) == [some 0, some 0, some 1]

-- 文字列の `case` は、内容が同じものに当たる
#guard ["alpha", "beta", "", "al"].map (fun s => select (· == s) [["alpha"], ["beta", "gamma"], [""]]) ==
  [some 0, some 1, some 2, none]

-- 型の幅で書いた定義は、最上位のビットが立った値を、型の符号に合わせて比べる
#guard result false 200#8 9#8 [([.range 128#8 255#8], 1#8)] == 1#8
#guard result true 200#8 9#8 [([.range 128#8 255#8], 1#8)] == 1#8
#guard result true 200#8 9#8 [([.range 0#8 127#8], 1#8)] == 9#8
#guard result false 0#8 9#8 [([.range 128#8 255#8], 1#8)] == 9#8
#guard result true 0#8 9#8 [([.range 251#8 5#8], 1#8)] == 1#8
#guard result false 0#8 9#8 [([.range 251#8 5#8], 1#8)] == 9#8

-- 2つの定義は、8ビットの全ての値で同じ枝を選ぶ（一般の場合は `result_eq_select` が示す）
#guard (List.range 256).all fun n =>
  let x := BitVec.ofNat 8 n
  let cs : List (List Pat × Nat) := [([.one 7], 1), ([.range 100 120, .one 127], 2), ([.one 0], 3)]
  result true x 9 (cs.map fun c => (c.1.map (·.arm .tiny), c.2)) ==
    match pick (cs.map (·.1)) (toInt .tiny x) with
    | some i => (cs[i]?.map (·.2)).getD 9
    | none => 9

example (x : BitVec 32) :
    result true x 0#32 [([.one 3#32], 1#32)] = if x == 3#32 then 1#32 else 0#32 := by
  simp only [result, armHits, Arm.hits, Bool.or_false]

end CmVerify.Spec.Switch.Test
