import CmVerify.Witness

/-!
# 式を1回書いたら、1回だけ評価される

1つの文の中にある、副作用のある部分式の評価を定める。

- 部分式の値と、評価した後に見える状態は、その部分式を評価した回数だけで決まる（他の部分式の評価には左右されない）
- 文の結果は、部分式の値から求める
- 部分式を評価する順序は決めない（順序を引数に取る）

どの順序で評価しても、部分式の値、評価の回数、文の結果が同じになることを、`evalAll_perm` で示す。
そのため、順序を決めなくても、期待する値を1つに決められる。
-/

namespace CmVerify.Spec.EvalCount

/-- 副作用のある部分式 -/
structure Effect where
  /-- `n` 回評価した後に、もう1回評価したときの値 -/
  value : Nat → Int
  /-- `n` 回評価した後に、プログラムから見える状態 -/
  state : Nat → Int

/-- 評価の途中の様子（部分式を番号で表す） -/
structure Run where
  /-- 評価した回数 -/
  times : Nat → Nat
  /-- 最後に評価したときの値（まだ評価していなければ `0`） -/
  got : Nat → Int

/-- まだ何も評価していない -/
def Run.start : Run := { times := fun _ => 0, got := fun _ => 0 }

/-- 番号 `k` の部分式を1回評価する -/
def Run.eval (es : Nat → Effect) (r : Run) (k : Nat) : Run :=
  { times := fun i => if i = k then r.times i + 1 else r.times i
    got := fun i => if i = k then (es i).value (r.times i) else r.got i }

/-- 部分式を、並びの順に評価する -/
def evalAll (es : Nat → Effect) (order : List Nat) : Run := order.foldl (Run.eval es) Run.start

/-- `n` 個の部分式を、それぞれ1回だけ評価する順序 -/
def Once (n : Nat) (order : List Nat) : Prop := order.Perm (List.range n)

/-- `n` 個の部分式を1回ずつ評価した結果（順序は `evalAll_perm` により結果に影響しない） -/
def evalOnce (es : Nat → Effect) (n : Nat) : Run := evalAll es (List.range n)

/-! ## 定理 -/

theorem foldl_times (es : Nat → Effect) (order : List Nat) (r : Run) (k : Nat) :
    (order.foldl (Run.eval es) r).times k = r.times k + order.count k := by
  induction order generalizing r with
  | nil => simp
  | cons x xs ih =>
    rw [List.foldl_cons, ih, List.count_cons]
    by_cases h : k = x
    · subst h
      simp [Run.eval]
      omega
    · have h' : ¬x = k := fun e => h e.symm
      simp [Run.eval, h, h']

theorem foldl_got (es : Nat → Effect) (order : List Nat) (r : Run) (k : Nat) :
    (order.foldl (Run.eval es) r).got k = if order.count k = 0 then r.got k else (es k).value (r.times k + order.count k - 1) := by
  induction order generalizing r with
  | nil => simp
  | cons x xs ih =>
    rw [List.foldl_cons, ih, List.count_cons]
    by_cases h : k = x
    · subst h
      by_cases h0 : xs.count k = 0
      · simp [Run.eval, h0]
      · have hs : r.times k + 1 + xs.count k - 1 = r.times k + (xs.count k + 1) - 1 := by omega
        simp [Run.eval, h0, hs]
    · have h' : ¬x = k := fun e => h e.symm
      simp [Run.eval, h, h']

/-- 評価の回数は、並びの中に現れる回数である -/
theorem evalAll_times (es : Nat → Effect) (order : List Nat) (k : Nat) : (evalAll es order).times k = order.count k := by
  simp [evalAll, foldl_times, Run.start]

/-- 評価の順序を入れ替えても、値と回数は変わらない -/
theorem evalAll_perm (es : Nat → Effect) {o₁ o₂ : List Nat} (h : o₁.Perm o₂) : evalAll es o₁ = evalAll es o₂ := by
  have hc : ∀ k, o₁.count k = o₂.count k := fun k => h.count_eq k
  have ht : (evalAll es o₁).times = (evalAll es o₂).times := by
    funext k
    rw [evalAll_times, evalAll_times, hc]
  have hg : (evalAll es o₁).got = (evalAll es o₂).got := by
    funext k
    simp only [evalAll, foldl_got, hc]
  cases ha : evalAll es o₁
  cases hb : evalAll es o₂
  simp_all

witness evalAll_perm (fun _ => ⟨fun _ => 0, fun _ => 0⟩) (o₁ := [0, 1]) (o₂ := [1, 0]) (List.Perm.swap 1 0 [])

/-- 1回ずつ評価する順序は、どれも同じ結果になる -/
theorem once_eq (es : Nat → Effect) {n : Nat} {order : List Nat} (h : Once n order) : evalAll es order = evalOnce es n :=
  evalAll_perm es h

witness once_eq (fun _ => ⟨fun _ => 0, fun _ => 0⟩) (n := 2) (order := [1, 0]) (List.Perm.swap 0 1 [])

/-- 1回ずつ評価すると、どの部分式も、評価の回数は1で、値は最初の評価の値である -/
theorem evalOnce_spec (es : Nat → Effect) {n k : Nat} (h : k < n) : (evalOnce es n).times k = 1 ∧ (evalOnce es n).got k = (es k).value 0 := by
  have hc : (List.range n).count k = 1 := List.nodup_range.count_of_mem (List.mem_range.mpr h)
  constructor
  · rw [evalOnce, evalAll_times, hc]
  · simp [evalOnce, evalAll, foldl_got, hc, Run.start]

witness evalOnce_spec (fun _ => ⟨fun _ => 0, fun _ => 0⟩) (n := 2) (k := 0) (by decide)

/-- 評価の回数が `1` でない部分式があれば、並びは1回ずつの順序ではない -/
theorem not_once (es : Nat → Effect) {n k : Nat} {order : List Nat} (h : k < n) (ht : (evalAll es order).times k ≠ 1) : ¬Once n order := by
  intro ho
  exact ht (by rw [once_eq es ho]; exact (evalOnce_spec es h).1)

witness not_once (fun _ => ⟨fun _ => 0, fun _ => 0⟩) (n := 2) (k := 0) (order := []) (by decide) (by decide)

end CmVerify.Spec.EvalCount
