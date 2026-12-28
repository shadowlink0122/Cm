import CmVerify.Spec.Derive
import CmVerify.Witness

/-!
# 自動実装の意味論が満たす性質

`Spec/Derive.lean` の定義が、互いに矛盾しないことを、全ての値について証明する。

- 順序が定まる値では、`==` は、順序が等しいことと同じである（`eq_of_order`）
- 順序が定まる値では、`<`、`==`、`>` のうち、ちょうど1つが成り立つ（`trichotomy`）
- 順序が定まる値では、`a <= b` は、`a < b` か `a == b` が成り立つことと同じである（`le_iff`）
- 等しい構造体の `hash()` は等しい（`hash_of_eq`）
-/

namespace CmVerify.Spec.Derive

/-! ## 整数の順序 -/

theorem ordBits_eq (s : Bool) (a b : BitVec w) : ordBits s a b = .eq ↔ a = b := by
  unfold ordBits Int.cmp
  cases s
  · simp only [Bool.false_eq_true, ↓reduceIte, BitVec.ult_eq_decide, decide_eq_true_eq]
    constructor
    · intro h
      apply BitVec.eq_of_toNat_eq
      split at h <;> try contradiction
      split at h <;> try contradiction
      omega
    · rintro rfl; simp
  · simp only [↓reduceIte, BitVec.slt_eq_decide, decide_eq_true_eq]
    constructor
    · intro h
      apply BitVec.eq_of_toInt_eq
      split at h <;> try contradiction
      split at h <;> try contradiction
      omega
    · rintro rfl; simp

theorem ordBits_swap (s : Bool) (a b : BitVec w) : ordBits s b a = (ordBits s a b).swap := by
  unfold ordBits Int.cmp
  cases s
  · simp only [Bool.false_eq_true, ↓reduceIte, BitVec.ult_eq_decide, decide_eq_true_eq]
    split <;> split <;> first | rfl | omega
  · simp only [↓reduceIte, BitVec.slt_eq_decide, decide_eq_true_eq]
    split <;> split <;> first | rfl | omega

/-! ## 文字列と浮動小数の順序 -/

theorem lexLt_irrefl (xs : List Nat) : Text.lexLt xs xs = false := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [Text.lexLt, ih]

theorem lexLt_asymm (xs ys : List Nat) : Text.lexLt xs ys = true → Text.lexLt ys xs = false := by
  induction xs generalizing ys with
  | nil => cases ys <;> simp [Text.lexLt]
  | cons x xs ih =>
    cases ys with
    | nil => simp [Text.lexLt]
    | cons y ys =>
      simp only [Text.lexLt, Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq, Bool.or_eq_false_iff, decide_eq_false_iff_not, Bool.and_eq_false_imp]
      rintro (h | ⟨rfl, h⟩)
      · exact ⟨by omega, fun e => by omega⟩
      · exact ⟨by omega, fun _ => ih ys h⟩

witness lexLt_asymm [1] [2] rfl

theorem lexLt_total (xs ys : List Nat) : Text.lexLt xs ys = false → Text.lexLt ys xs = false → xs = ys := by
  induction xs generalizing ys with
  | nil => cases ys <;> simp [Text.lexLt]
  | cons x xs ih =>
    cases ys with
    | nil => simp [Text.lexLt]
    | cons y ys =>
      simp only [Text.lexLt, Bool.or_eq_false_iff, decide_eq_false_iff_not, Bool.and_eq_false_imp, beq_iff_eq, List.cons.injEq]
      rintro ⟨h1, h2⟩ ⟨h3, h4⟩
      have e : x = y := by omega
      exact ⟨e, ih ys (h2 e) (h4 e.symm)⟩

witness lexLt_total [1] [1] rfl rfl

theorem ordText_eq (a b : String) : ordText a b = .eq ↔ Text.eq a b = true := by
  unfold ordText Text.lt Text.eq
  constructor
  · intro h
    split at h <;> try contradiction
    split at h <;> try contradiction
    rename_i h1 h2
    simpa using lexLt_total _ _ (by simpa using h1) (by simpa using h2)
  · intro h
    have h : Text.codepoints a = Text.codepoints b := by simpa using h
    simp [h, lexLt_irrefl]

theorem ordText_swap (a b : String) : ordText b a = (ordText a b).swap := by
  unfold ordText Text.lt
  have h1 := lexLt_asymm (Text.codepoints a) (Text.codepoints b)
  split <;> split <;> simp_all

theorem ordReal_swap (f : Float.Format) (a b : Nat) : Float.cmp f b a = (Float.cmp f a b).map Ordering.swap := by
  unfold Float.cmp
  cases Float.decode f a <;> cases Float.decode f b <;> simp
  all_goals try (split <;> split <;> simp_all)
  all_goals try (split <;> simp_all)
  exact (Int.compare_swap ..).symm

/-! ## 値の順序と等値 -/

mutual

/-- `==` は、順序が等しいことと同じである -/
theorem eq_of_order (a b : Value) (h : eq a b = some p) (h' : order a b = some o) : p = (o == .eq) := by
  cases a <;> cases b <;> try (simp [order] at h'; done)
  case int.int t a u b =>
    unfold eq at h; unfold order at h'
    split at h <;> simp_all
    subst h'; subst h
    rw [Bool.eq_iff_iff]; simp [ordBits_eq]
  case bool.bool a b => unfold eq at h; unfold order at h'; cases a <;> cases b <;> simp_all <;> (subst h h'; decide)
  case real.real f a g b => unfold eq at h; unfold order at h'; split at h <;> simp_all [Float.eq]
  case text.text a b =>
    unfold eq at h; unfold order at h'; simp only [Option.some.injEq] at h h'; subst h h'
    rw [Bool.eq_iff_iff]; simp [ordText_eq]
  case names.names a b =>
    unfold eq at h; unfold order at h'; simp only [Option.some.injEq] at h h'; subst h h'
    rw [Bool.eq_iff_iff]; simp [ordBits_eq]
  case record.record xs _ _ ys => unfold eq at h; unfold order at h'; exact eqs_of_orders xs ys h h'

/-- `eq_of_order` の、フィールドの並びについてのもの -/
theorem eqs_of_orders (xs ys : List Value) (h : eqs xs ys = some p) (h' : orders xs ys = some o) : p = (o == .eq) := by
  match xs, ys with
  | [], [] => simp_all [eqs, orders]
  | [], _ :: _ | _ :: _, [] => simp [orders] at h'
  | x :: xs, y :: ys =>
    simp only [eqs, orders, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h h'
    obtain ⟨p1, e1, p2, e2, rfl⟩ := h
    obtain ⟨o1, f1, f2⟩ := h'
    have i1 := eq_of_order x y e1 f1
    split at f2
    · rename_i e; subst e
      have i2 := eqs_of_orders xs ys e2 f2
      simp [i1, i2]
    · simp only [Option.some.injEq] at f2; subst f2
      simp_all

end

witness eq_of_order (.bool true) (.bool true) rfl rfl
witness eqs_of_orders [.bool true] [.bool true] rfl rfl

mutual

/-- 左右を入れ替えると、順序は逆になる -/
theorem order_swap (a b : Value) : order b a = (order a b).map Ordering.swap := by
  cases a <;> cases b <;> try (simp [order]; done)
  case int.int t a u b =>
    unfold order
    by_cases e : t = u
    · subst e; simp [ordBits_swap t.signed (bits t a) (bits t b)]
    · simp [e, Ne.symm e]
  case bool.bool a b => unfold order; simp [ordBits_swap false (Int.ofBool 1 a) (Int.ofBool 1 b)]
  case real.real f a g b =>
    unfold order
    have e : (g == f) = (f == g) := by
      cases f; cases g; simp only [BEq.beq, Float.instBEqFormat.beq]; grind
    rw [e]
    cases h : (f == g)
    · rfl
    · have : f = g := by cases f; cases g; simp only [BEq.beq, Float.instBEqFormat.beq] at h; simp_all
      subst this; simp [ordReal_swap f a b]
  case text.text a b => unfold order; simp [ordText_swap a b]
  case names.names a b => unfold order; simp [ordBits_swap true (BitVec.ofInt 32 a) (BitVec.ofInt 32 b)]
  case record.record xs _ _ ys => unfold order; exact orders_swap xs ys

/-- `order_swap` の、フィールドの並びについてのもの -/
theorem orders_swap (xs ys : List Value) : orders ys xs = (orders xs ys).map Ordering.swap := by
  match xs, ys with
  | [], [] | [], _ :: _ | _ :: _, [] => rfl
  | x :: xs, y :: ys =>
    simp only [orders, order_swap x y]
    cases order x y with
    | none => rfl
    | some o => cases o <;> simp [orders_swap xs ys]

end

/-! ## ハッシュ -/

mutual

/-- 等しい値を混ぜた結果は等しい -/
theorem mix_of_eq (h : BitVec 32) (a b : Value) (e : eq a b = some true) : mixField h a = mixField h b := by
  cases a <;> cases b <;> try (simp [eq] at e; done)
  case int.int t a u b =>
    unfold eq at e
    by_cases c : t = u
    · subst c; have e : bits t a = bits t b := by simpa using e
      simp [mixField, e]
    · simp [c] at e
  case bool.bool a b => have e : a = b := by simpa [eq] using e
                        simp [e]
  case names.names a b => have e : BitVec.ofInt 32 a = BitVec.ofInt 32 b := by simpa [eq] using e
                          simp [mixField, e]
  case record.record xs _ _ ys => simp [mixField, mixes_of_eqs basis xs ys (by simpa [eq] using e)]
  case array.array xs ys => simp [mixField, mixes_of_eqs h xs ys (by simpa [eq] using e)]
  all_goals simp [mixField]

/-- `mix_of_eq` の、フィールドの並びについてのもの -/
theorem mixes_of_eqs (h : BitVec 32) (xs ys : List Value) (e : eqs xs ys = some true) : mixFields h xs = mixFields h ys := by
  match xs, ys with
  | [], [] => rfl
  | [], _ :: _ | _ :: _, [] => simp [eqs] at e
  | x :: xs, y :: ys =>
    simp only [eqs, Option.bind_eq_some_iff, Option.map_eq_some_iff, Bool.and_eq_true] at e
    obtain ⟨p, e1, q, e2, rfl, rfl⟩ := e
    simp only [mixFields, mix_of_eq h x y e1]
    cases mixField h y with
    | none => rfl
    | some k => exact mixes_of_eqs k xs ys e2

end

witness mix_of_eq 0 (.bool true) (.bool true) rfl
witness mixes_of_eqs 0 [.bool true] [.bool true] rfl

/-- 等しい構造体の `hash()` は等しい -/
theorem hash_of_eq (e : eq a b = some true) : hash a = hash b := by
  cases a <;> cases b <;> simp [eq, hash] at e ⊢
  exact mixes_of_eqs basis _ _ e

witness hash_of_eq (a := .bool true) (b := .bool true) rfl

/-- 順序が定まる値では、`a <= b` は、`a < b` か `a == b` が成り立つことと同じである -/
theorem le_iff (o : order a b = some r) (e : eq a b = some p) : le a b = some (r == .lt || p) := by
  have := eq_of_order a b e o
  subst this
  simp only [le, lt, order_swap a b, o]
  cases r <;> rfl

witness le_iff (a := .bool true) (b := .bool true) rfl rfl

/-- 順序が定まる値では、`<`、`==`、`>` のうち、ちょうど1つが成り立つ -/
theorem trichotomy (o : order a b = some r) (e : eq a b = some p) :
    [lt a b, some p, gt a b] ∈ [[some true, some false, some false], [some false, some true, some false], [some false, some false, some true]] := by
  have := eq_of_order a b e o
  subst this
  simp only [gt, lt, order_swap a b, o]
  cases r <;> decide

witness trichotomy (a := .bool true) (b := .bool true) rfl rfl

end CmVerify.Spec.Derive
