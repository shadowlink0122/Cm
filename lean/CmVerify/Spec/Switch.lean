import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# `switch` の枝の選び方

`docs/tutorials/ja/basics/control-flow.md` の「switch文」に対応する。

- `case(v)` は、判別する値が `v` に等しいときに当たる
- `case(lo...hi)` は、判別する値が `lo` 以上で `hi` 以下のときに当たる（「複合パターン」の節の `1 <= x <= 5`）
- `case(p | q | r)` は、並べたパターンのどれか1つに当たればよい（同じ節の `||`）
- 当たった `case` の中身だけを実行し、次の `case` へは進まない（「自動的にbreak」）
- どの `case` にも当たらなければ `else` の中身を実行し、`else` が無ければ何も実行しない

定義は2つある。

- `Pat` と `select` は、値を整数で表す（実行の照合の期待値に使う）
- `Arm` と `result` は、値を型の幅の `BitVec` で表す（全ての入力についての証明に使う）

パターンの値が型に収まるとき、2つが同じ枝を選ぶことを、`result_eq_select` で示す。
-/

namespace CmVerify.Spec.Switch

/-- `case` に書く1つのパターン（値は整数で書く。`char` はコードの値、enumは割り当てた値にする） -/
inductive Pat where
  /-- 1つの値 -/
  | one (v : Int)
  /-- 範囲（両端を含む） -/
  | range (lo hi : Int)
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 判別する値 `x` が、パターンに当たるかどうか -/
def Pat.hits (x : Int) : Pat → Bool
  | .one v => x == v
  | .range lo hi => decide (lo ≤ x) && decide (x ≤ hi)

/-- 1つの `case`（`|` で並べたパターン）に当たるかどうか -/
def caseHits (hits : α → Bool) (ps : List α) : Bool := ps.any hits

/-- 書いた順に調べて、最初に当たった `case` の番号を返す（当たらなければ `none`） -/
def select (hits : α → Bool) (cases : List (List α)) : Option Nat :=
  cases.findIdx? (caseHits hits)

/-- 型の幅の値で書いたパターン -/
inductive Arm (w : Nat) where
  /-- 1つの値 -/
  | one (v : BitVec w)
  /-- 範囲（両端を含む） -/
  | range (lo hi : BitVec w)
  deriving Repr, Inhabited

/-- 判別する値が、型の幅で書いたパターンに当たるかどうか（`s` は、型が符号付きかどうか） -/
@[cm_spec] def Arm.hits (s : Bool) (x : BitVec w) : Arm w → Bool
  | .one v => x == v
  | .range lo hi => if s then lo.sle x && x.sle hi else lo.ule x && x.ule hi

/-- 並べたパターンのどれかに当たるかどうか -/
@[cm_spec] def armHits (s : Bool) (x : BitVec w) : List (Arm w) → Bool
  | [] => false
  | p :: ps => p.hits s x || armHits s x ps

/-- 最初に当たった `case` の値を返す（当たらなければ `other`） -/
@[cm_spec] def result (s : Bool) (x : BitVec w) (other : α) : List (List (Arm w) × α) → α
  | [] => other
  | (ps, v) :: rest => if armHits s x ps then v else result s x other rest

/-- 型の値を整数にする -/
def toInt (t : IntTy) (x : BitVec t.width) : Int := if t.signed then x.toInt else (x.toNat : Int)

/-- パターンの値が型に収まるかどうか -/
def Pat.fits (t : IntTy) : Pat → Bool
  | .one v => decide (t.minVal ≤ v) && decide (v ≤ t.maxVal)
  | .range lo hi => decide (t.minVal ≤ lo) && decide (lo ≤ t.maxVal) && decide (t.minVal ≤ hi) && decide (hi ≤ t.maxVal)

/-- 整数で書いたパターンを、型の幅の値で書き直す -/
def Pat.arm (t : IntTy) : Pat → Arm t.width
  | .one v => .one (BitVec.ofInt t.width v)
  | .range lo hi => .range (BitVec.ofInt t.width lo) (BitVec.ofInt t.width hi)

/-- 型に収まる整数は、型の幅の値へ移して戻しても変わらない -/
theorem toInt_ofInt (t : IntTy) (v : Int) (h : t.minVal ≤ v ∧ v ≤ t.maxVal) :
    toInt t (BitVec.ofInt t.width v) = v := by
  cases t <;>
    simp only [toInt, IntTy.signed, IntTy.width, IntTy.minVal, IntTy.maxVal, ite_true, ite_false,
      Bool.false_eq_true, BitVec.toInt_ofInt, BitVec.toNat_ofInt] at h ⊢ <;>
    first
      | (rw [Int.bmod_def]; split <;> omega)
      | omega

witness toInt_ofInt .int 5 (by decide)

/-- 整数にした値が等しいことと、型の幅の値が等しいことは同じである -/
theorem toInt_inj (t : IntTy) (x y : BitVec t.width) : toInt t x = toInt t y ↔ x = y := by
  unfold toInt
  split
  · exact BitVec.toInt_inj
  · constructor
    · intro h; exact BitVec.eq_of_toNat_eq (by omega)
    · intro h; rw [h]

/-- 型の符号に合わせた「以下」は、整数にした値の「以下」と同じである -/
theorem le_iff (t : IntTy) (x y : BitVec t.width) :
    (if t.signed then x.sle y else x.ule y) = decide (toInt t x ≤ toInt t y) := by
  unfold toInt
  split
  · simp only [BitVec.sle]
  · simp only [BitVec.ule]
    congr 1
    exact propext Int.ofNat_le.symm

/-- パターンの値が型に収まるなら、型の幅で書いたパターンは、整数で書いたパターンと同じ値に当たる -/
theorem arm_hits (t : IntTy) (x : BitVec t.width) (p : Pat) (h : p.fits t) :
    (p.arm t).hits t.signed x = p.hits (toInt t x) := by
  cases p with
  | one v =>
    simp only [Pat.fits, Bool.and_eq_true, decide_eq_true_eq] at h
    have e := toInt_ofInt t v h
    simp only [Pat.arm, Arm.hits, Pat.hits]
    rw [Bool.eq_iff_iff, beq_iff_eq, beq_iff_eq]
    constructor
    · intro hx; rw [hx, e]
    · intro hx; exact (toInt_inj t _ _).mp (by rw [hx, e])
  | range lo hi =>
    simp only [Pat.fits, Bool.and_eq_true, decide_eq_true_eq] at h
    have el := toInt_ofInt t lo ⟨h.1.1.1, h.1.1.2⟩
    have eh := toInt_ofInt t hi ⟨h.1.2, h.2⟩
    have a := le_iff t (BitVec.ofInt t.width lo) x
    have b := le_iff t x (BitVec.ofInt t.width hi)
    rw [el] at a
    rw [eh] at b
    simp only [Pat.arm, Arm.hits, Pat.hits, ← a, ← b]
    cases t.signed <;> rfl

witness arm_hits .int 5#32 (.one 5) rfl

/-- 並べたパターンについても、2つの書き方は同じ値に当たる -/
theorem armHits_eq (t : IntTy) (x : BitVec t.width) (ps : List Pat) (h : ps.all (·.fits t)) :
    armHits t.signed x (ps.map (·.arm t)) = caseHits (Pat.hits (toInt t x)) ps := by
  induction ps with
  | nil => rfl
  | cons p ps ih =>
    simp only [List.all_cons, Bool.and_eq_true] at h
    simp only [List.map_cons, armHits, caseHits, List.any_cons, arm_hits t x p h.1]
    rw [ih h.2]
    rfl

witness armHits_eq .int 5#32 [.one 5] rfl

/-- `result` は、`select` が選んだ `case` の値を返す（選ばれなければ `other`） -/
theorem result_eq_select (t : IntTy) (x : BitVec t.width) (other : α) (cs : List (List Pat × α))
    (h : cs.all fun c => c.1.all (·.fits t)) :
    result t.signed x other (cs.map fun c => (c.1.map (·.arm t), c.2)) =
      ((select (Pat.hits (toInt t x)) (cs.map (·.1))).bind fun i => cs[i]?.map (·.2)).getD other := by
  induction cs with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.all_cons, Bool.and_eq_true] at h
    simp only [List.map_cons, result, select, List.findIdx?_cons, armHits_eq t x c.1 h.1]
    cases hc : caseHits (Pat.hits (toInt t x)) c.1 with
    | true => simp
    | false =>
      simp only [Bool.false_eq_true, ite_false, ih h.2, select]
      cases List.findIdx? (caseHits (Pat.hits (toInt t x))) (cs.map (·.1)) <;> simp

witness result_eq_select .int 5#32 0 [([.one 5], 1)] rfl

end CmVerify.Spec.Switch
