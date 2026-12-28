import CmVerify.Witness

/-!
# 関数ポインタの値と、置き場所への代入

関数ポインタの値は、指している関数か、`null` である。
関数を番号で区別し、値を `Option Nat`（`none` は `null`）で表す。

関数ポインタを置く場所（変数、フィールド、配列の要素など）も番号で区別し、代入と呼び出しと制御の流れだけを持つ小さな文の列を、実行の経路に従って実行する。

- 代入は、書いた場所の値だけを、代入の時点の値に置き換える
- 呼び出しは、その時点で場所が指している関数を呼ぶ
- 選ばれなかった枝の代入は、何も変えない
- `null` の関数ポインタの呼び出しは、未定義の動作である（`exec` は `none` を返す）
-/

namespace CmVerify.Spec.FnPtr

/-- 関数ポインタの値（指している関数の番号。`none` は `null`） -/
abbrev Value := Option Nat

/-- 関数ポインタの置き場所の中身（場所の番号から、値へ） -/
abbrev Store := Nat → Value

/-- 代入する値の書き方 -/
inductive Source where
  /-- 関数の名前（ラムダの式も、関数を1つ指す） -/
  | name (n : Nat)
  /-- `null` -/
  | null
  /-- 別の場所にある、関数ポインタの値 -/
  | place (p : Nat)
  deriving Repr, BEq, Inhabited

/-- 分岐の条件 -/
inductive Cond where
  /-- 入力の数が `k` に等しい -/
  | input (k : Nat)
  /-- いちばん内側のループの、今の周回の番号が `r` に等しい -/
  | round (r : Nat)
  /-- いちばん内側のループの、今の周回の番号が、入力の数に等しい -/
  | reached
  deriving Repr, BEq, Inhabited

/-- 文 -/
inductive Stmt where
  | skip
  /-- 場所 `p` へ、値を代入する -/
  | assign (p : Nat) (v : Source)
  /-- 場所 `p` の関数ポインタを呼び出す -/
  | call (p : Nat)
  | seq (a b : Stmt)
  | choose (c : Cond) (yes no : Stmt)
  /-- `body` を `n` 回くり返す（周回の番号は、`0` から数える） -/
  | loop (n : Nat) (body : Stmt)
  deriving Repr, Inhabited

/-- 実行の途中の状態 -/
structure State where
  store : Store
  /-- 呼び出した関数の番号（呼び出した順） -/
  calls : List Nat := []

/-- 値の書き方が表す、今の値 -/
def Source.eval (s : Store) : Source → Value
  | .name n => some n
  | .null => none
  | .place p => s p

/-- 場所 `p` の値だけを置き換える -/
def write (s : Store) (p : Nat) (v : Value) : Store := fun q => if q = p then v else s q

/-- 条件が成り立つかどうか（`input` は入力の数、`round` は今の周回の番号） -/
def Cond.holds (input round : Nat) : Cond → Bool
  | .input k => input == k
  | .round r => round == r
  | .reached => round == input

/-- 文を実行する（`null` の関数ポインタを呼び出すと `none`） -/
def exec (input : Nat) : (round : Nat) → Stmt → State → Option State
  | _, .skip, s => some s
  | _, .assign p v, s => some { s with store := write s.store p (v.eval s.store) }
  | _, .call p, s => (s.store p).map fun n => { s with calls := s.calls ++ [n] }
  | round, .seq a b, s => (exec input round a s).bind (exec input round b)
  | round, .choose c yes no, s => if c.holds input round then exec input round yes s else exec input round no s
  | _, .loop n body, s => (List.range n).foldlM (fun s r => exec input r body s) s

/-- 最初の中身 `store` から実行したときに、呼び出した関数の番号（呼び出した順） -/
def called (store : Store) (input : Nat) (p : Stmt) : Option (List Nat) := (exec input 0 p { store }).map (·.calls)

/-- 関数ポインタの値 `v` を、実引数 `x` で呼び出した結果（`fs` は、番号から関数への表） -/
def apply (fs : Nat → α → β) (v : Value) (x : α) : Option β := v.map (fs · x)

/-- 値を1つ受け取る関数を、呼び出した順に、前の結果へ適用した値 -/
def chain (fs : Nat → α → α) (calls : List Nat) (x : α) : α := calls.foldl (fun x n => fs n x) x

/-! ## 定義の性質 -/

/-- 代入した場所を読むと、代入した値である -/
theorem write_same (s : Store) (p : Nat) (v : Value) : write s p v p = v := by simp [write]

/-- 代入は、ほかの場所の値を変えない -/
theorem write_other (s : Store) (p q : Nat) (v : Value) (h : q ≠ p) : write s p v q = s q := by simp [write, h]

witness write_other (fun _ => none) 0 1 (some 3) (by decide)

/-- 関数の名前を代入した直後の呼び出しは、前の値に関係なく、その関数を呼ぶ -/
theorem call_after_assign (input round p n : Nat) (s : State) :
    (exec input round (.seq (.assign p (.name n)) (.call p)) s).map (·.calls) = some (s.calls ++ [n]) := by
  simp [exec, Source.eval, write]

/-- 続けて代入すると、後の代入の値だけが残る -/
theorem assign_twice (input round p : Nat) (n : Nat) (v : Source) (s : State) :
    exec input round (.seq (.assign p v) (.assign p (.name n))) s = exec input round (.assign p (.name n)) s := by
  simp only [exec, Option.bind_some, Source.eval, Option.some.injEq, State.mk.injEq, and_true]
  funext q
  simp only [write]
  split <;> rfl

/-- 別の場所へ複製した後で、元の場所へ代入しても、複製した側の値は変わらない -/
theorem copy_is_independent (input round p q : Nat) (v : Source) (s : State) (h : q ≠ p) :
    ((exec input round (.seq (.assign q (.place p)) (.assign p v)) s).map (·.store q)) = some (s.store p) := by
  simp [exec, Source.eval, write, h]

witness copy_is_independent 0 0 0 1 (.name 3) ⟨fun _ => none, []⟩ (by decide)

/-- 分岐は、選ばれた枝だけを実行したときと同じである（選ばれなかった枝の代入は、何も変えない） -/
theorem choose_runs_one (input round : Nat) (c : Cond) (yes no : Stmt) (s : State) :
    exec input round (.choose c yes no) s = exec input round (if c.holds input round then yes else no) s := by
  simp only [exec]
  split <;> rfl

/-- ループの最後の周回は、それまでの周回が残した中身から始まる -/
theorem loop_succ (input round n : Nat) (body : Stmt) (s : State) :
    exec input round (.loop (n + 1) body) s = (exec input round (.loop n body) s).bind (exec input n body) := by
  simp only [exec, List.range_succ, List.foldlM_append, List.foldlM_cons, List.foldlM_nil, bind_pure]
  rfl

/-- 呼び出しは、その後の代入の影響を受けない -/
theorem call_before_assign (input round p : Nat) (v : Source) (s : State) :
    (exec input round (.seq (.call p) (.assign p v)) s).map (·.calls) = (exec input round (.call p) s).map (·.calls) := by
  cases h : s.store p <;> simp [exec, h]

/-- `null` を指す場所の呼び出しは、未定義の動作である -/
theorem call_null (input round p : Nat) (s : State) (h : s.store p = none) : exec input round (.call p) s = none := by
  simp [exec, h]

witness call_null 0 0 0 ⟨fun _ => none, []⟩ rfl

/-- `null` の関数ポインタの呼び出しには、結果が無い -/
theorem apply_null (fs : Nat → α → β) (x : α) : apply fs none x = none := rfl

/-- 呼び出しを続けた結果は、途中で分けて求めても同じである -/
theorem chain_append (fs : Nat → α → α) (a b : List Nat) (x : α) : chain fs (a ++ b) x = chain fs b (chain fs a x) := by
  simp [chain, List.foldl_append]

end CmVerify.Spec.FnPtr
