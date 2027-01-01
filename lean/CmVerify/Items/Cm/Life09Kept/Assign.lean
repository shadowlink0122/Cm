import CmVerify.Items.Cm.Life09Kept.Base

/-!
# 変数へもう一度代入しても、残した値が壊れない

- `kept_<場所>_<残す形>`: 変数の場所と、値を残す形の全ての組（代入は、どちらも `+=`）
- `kept_<場所>_by_<残す形>`: 呼んだ関数の中で値を残す形
- `kept_ways_<残す形>_<1つ目>_<2つ目>`: グローバル変数への代入の形の全ての組
-/

namespace CmVerify.Items.Cm.Life09Kept

def directCases : List ExecCase :=
  spots.flatMap fun s => holds.map fun h => keep s!"kept_{s.tag}_{h.tag}" s h (way "append") (way "append")

def callCases : List ExecCase :=
  (spots.filter (·.reach)).flatMap fun s => callHolds.map fun h => keep s!"kept_{s.tag}_by_{h.tag}" s h (way "append") (way "append")

def wayCases : List ExecCase :=
  let global := spots.headD default
  ((callHolds.filter fun h => ["got", "stored"].contains h.tag) ++ holds.take 1).flatMap fun h =>
    (ways.flatMap fun w1 => ways.map fun w2 => (w1, w2)).map fun (w1, w2) => keep s!"kept_ways_{h.tag}_{w1.tag}_{w2.tag}" global h w1 w2

end CmVerify.Items.Cm.Life09Kept
