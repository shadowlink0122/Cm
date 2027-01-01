import CmVerify.Witness

/-!
# グローバル変数の初期化子を評価する時点と順序

グローバル変数の宣言の並びから、入口の関数（`main`）の本体に入るときの、全ての変数の値を定める。

- 定数だけで決まる初期化子の値は、実行時に評価するどの初期化子よりも前に揃っている
- それ以外の初期化子は、宣言の順に1回ずつ評価し、値をその変数へ格納する
- 評価する前に読んだ変数は、定数だけの初期化子ならその値、それ以外はゼロ値である

1つの初期化子の中の評価の順序は決めない（`EvalCount.lean`）。
-/

namespace CmVerify.Spec.GlobalInit

/-- 全ての変数の値（変数は、宣言の番号で表す） -/
abbrev Vals (α : Type) := Nat → α

/-- 番号 `i` の変数へ、値を格納する -/
def store {α : Type} (s : Vals α) (i : Nat) (v : α) : Vals α := fun k => if k = i then v else s k

/-- 初期化子 -/
inductive Init (α : Type) where
  /-- 定数だけで決まる初期化子 -/
  | fixed (v : α)
  /-- 実行時に評価する初期化子（評価した後の全ての変数の値と、初期化子の値を返す） -/
  | run (f : Vals α → Vals α × α)

/-- 評価の途中の様子 -/
structure Run (α : Type) where
  vals : Vals α
  /-- 評価した初期化子の番号（評価した順） -/
  done : List Nat

/-- どの初期化子も評価する前の値 -/
def ready {α : Type} (zero : Vals α) (gs : List (Init α)) : Vals α := fun k =>
  match gs[k]? with
  | some (.fixed v) => v
  | _ => zero k

/-- 番号 `i` の初期化子を評価して、値を格納する（定数だけの初期化子は、値が揃っているので、何もしない） -/
def step {α : Type} (r : Run α) (g : Init α × Nat) : Run α :=
  match g.1 with
  | .fixed _ => r
  | .run f => let (s, v) := f r.vals; { vals := store s g.2 v, done := r.done ++ [g.2] }

/-- 番号 `i` から始まる並びを、宣言の順に評価する -/
def evalFrom {α : Type} (i : Nat) (gs : List (Init α)) (r : Run α) : Run α := (gs.zipIdx i).foldl step r

/-- 入口の関数の本体に入るときの様子 -/
def atEntry {α : Type} (zero : Vals α) (gs : List (Init α)) : Run α := evalFrom 0 gs { vals := ready zero gs, done := [] }

/-- 番号 `i` から始まる並びの、実行時に評価する初期化子の番号（宣言の順） -/
def runs {α : Type} : Nat → List (Init α) → List Nat
  | _, [] => []
  | i, .fixed _ :: gs => runs (i + 1) gs
  | i, .run _ :: gs => i :: runs (i + 1) gs

/-! ## 定理 -/

/-- 定数だけの初期化子の値は、どの初期化子を評価するよりも前に揃っている -/
theorem ready_fixed {α : Type} (zero : Vals α) {gs : List (Init α)} {k : Nat} {v : α} (h : gs[k]? = some (.fixed v)) : ready zero gs k = v := by
  simp [ready, h]

witness ready_fixed (fun _ => 0) (gs := [.fixed 3]) (k := 0) (v := 3) rfl

/-- 実行時に評価する初期化子の変数は、評価する前はゼロ値である -/
theorem ready_run {α : Type} (zero : Vals α) {gs : List (Init α)} {k : Nat} {f : Vals α → Vals α × α} (h : gs[k]? = some (.run f)) :
    ready zero gs k = zero k := by
  simp [ready, h]

witness ready_run (fun _ => 0) (gs := [.run fun s => (s, 3)]) (k := 0) (f := fun s => (s, 3)) rfl

/-- 並びを2つに分けると、前の並びを全て評価した後の様子から、後の並びを評価する -/
theorem evalFrom_append {α : Type} (i : Nat) (xs ys : List (Init α)) (r : Run α) :
    evalFrom i (xs ++ ys) r = evalFrom (i + xs.length) ys (evalFrom i xs r) := by
  simp [evalFrom, List.zipIdx_append, List.foldl_append]

theorem evalFrom_done {α : Type} (i : Nat) (gs : List (Init α)) (r : Run α) : (evalFrom i gs r).done = r.done ++ runs i gs := by
  induction gs generalizing i r with
  | nil => simp [evalFrom, runs]
  | cons g gs ih =>
    have h : evalFrom i (g :: gs) r = evalFrom (i + 1) gs (step r (g, i)) := by simp [evalFrom]
    rw [h, ih]
    cases g <;> simp [step, runs]

/-- 評価するのは、実行時に評価する初期化子の全てで、順序は宣言の順である -/
theorem atEntry_done {α : Type} (zero : Vals α) (gs : List (Init α)) : (atEntry zero gs).done = runs 0 gs := by
  simp [atEntry, evalFrom_done]

theorem runs_ge {α : Type} (i : Nat) (gs : List (Init α)) : ∀ k ∈ runs i gs, i ≤ k := by
  induction gs generalizing i with
  | nil => simp [runs]
  | cons g gs ih =>
    intro k hk
    cases g with
    | fixed v => exact Nat.le_of_succ_le (ih (i + 1) k hk)
    | run f =>
      rcases List.mem_cons.mp hk with rfl | hk
      · exact Nat.le_refl _
      · exact Nat.le_of_succ_le (ih (i + 1) k hk)

witness runs_ge 3 [Init.run fun s => (s, 0)] 3 (List.mem_singleton.mpr rfl)

/-- 評価する初期化子の番号は、増えていく（同じ初期化子を2回評価しない） -/
theorem runs_increasing {α : Type} (i : Nat) (gs : List (Init α)) : (runs i gs).Pairwise (· < ·) := by
  induction gs generalizing i with
  | nil => simp [runs]
  | cons g gs ih =>
    cases g with
    | fixed v => exact ih (i + 1)
    | run f => exact List.pairwise_cons.mpr ⟨fun k hk => runs_ge (i + 1) gs k hk, ih (i + 1)⟩

/-- 最後の実行時の初期化子の値は、それまでの全ての初期化子を評価した後の値から求めて、その変数へ格納する -/
theorem atEntry_last {α : Type} (zero : Vals α) (gs : List (Init α)) (f : Vals α → Vals α × α) :
    (atEntry zero (gs ++ [.run f])).vals gs.length = (f (evalFrom 0 gs { vals := ready zero (gs ++ [.run f]), done := [] }).vals).2 := by
  rw [atEntry, evalFrom_append]
  simp [evalFrom, step, store]

/-- 定数だけの初期化子は、評価の途中の値を変えない（前の初期化子が書き込んだ値を、上書きしない） -/
theorem evalFrom_fixed {α : Type} (i : Nat) (vs : List α) (r : Run α) : evalFrom i (vs.map .fixed) r = r := by
  induction vs generalizing i with
  | nil => rfl
  | cons v vs ih => simpa [evalFrom, step] using ih (i + 1)

/-- 実行時の初期化子が、後で宣言した定数だけの初期化子の変数へ書き込んだ値は、残る -/
theorem written_fixed {α : Type} (zero : Vals α) (f : Vals α → Vals α × α) (v : α) :
    (atEntry zero [.run f, .fixed v]).vals 1 = (f (ready zero [.run f, .fixed v])).1 1 := by
  simp [atEntry, evalFrom, step, store]

/-- 実行時の初期化子が、後で宣言した実行時の初期化子の変数へ書き込んだ値は、上書きされる -/
theorem written_run {α : Type} (zero : Vals α) (f g : Vals α → Vals α × α) :
    (atEntry zero [.run f, .run g]).vals 1 = (g (atEntry zero [.run f, .fixed (zero 1)]).vals).2 := by
  have h : ready zero [.run f, .run g] = ready zero [.run f, .fixed (zero 1)] := by
    funext k
    match k with
    | 0 => rfl
    | 1 => rfl
    | k + 2 => rfl
  simp [atEntry, evalFrom, step, store, h]

end CmVerify.Spec.GlobalInit
