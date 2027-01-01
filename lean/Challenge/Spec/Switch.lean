import CmVerify.Spec.Switch

/-!
# `CmVerify.Spec.Switch` の定理の命題

`lean/CmVerify/Spec/Switch.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Switch

theorem toInt_ofInt.stmt (t : IntTy) (v : Int) (h : t.minVal ≤ v ∧ v ≤ t.maxVal) :
    toInt t (BitVec.ofInt t.width v) = v := sorry

theorem toInt_inj.stmt (t : IntTy) (x y : BitVec t.width) : toInt t x = toInt t y ↔ x = y := sorry

theorem le_iff.stmt (t : IntTy) (x y : BitVec t.width) :
    (if t.signed then x.sle y else x.ule y) = decide (toInt t x ≤ toInt t y) := sorry

theorem arm_hits.stmt (t : IntTy) (x : BitVec t.width) (p : Pat) (h : p.fits t) :
    (p.arm t).hits t.signed x = p.hits (toInt t x) := sorry

theorem armHits_eq.stmt (t : IntTy) (x : BitVec t.width) (ps : List Pat) (h : ps.all (·.fits t)) :
    armHits t.signed x (ps.map (·.arm t)) = caseHits (Pat.hits (toInt t x)) ps := sorry

theorem result_eq_select.stmt (t : IntTy) (x : BitVec t.width) (other : α) (cs : List (List Pat × α))
    (h : cs.all fun c => c.1.all (·.fits t)) :
    result t.signed x other (cs.map fun c => (c.1.map (·.arm t), c.2)) =
      ((select (Pat.hits (toInt t x)) (cs.map (·.1))).bind fun i => cs[i]?.map (·.2)).getD other := sorry

end CmVerify.Spec.Switch
