import CmVerify.Witness

/-!
# メソッドの呼び出しとレシーバ

メソッドの中での `self` の更新が、どの場所の値を変えるかを定める。

根拠にした文書は、次のとおりである。

- `docs/tutorials/ja/types/structs.md` の「直接実装 (Inherent Impl)」: `self` は構造体へのポインタとして扱われるので、フィールドの値を変更できる
- `docs/tutorials/ja/basics/functions.md` の「メソッド呼び出し」: 内部的には、第1引数として `self` ポインタを受け取る
- `docs/tutorials/ja/types/interfaces.md` の「self の扱い」: `self` は、対象となる構造体へのポインタとして扱われる
- `docs/tutorials/ja/basics/functions.md` の「値渡し」と、`docs/tutorials/ja/types/structs.md` の「コピーの意味論」: 値渡しの仮引数は、呼び出し元の値の複製である

メモリは、変数を並べた1つの木で表し、場所は、木の根から部品の番号を辿った並びで表す。
先頭の番号は変数を、続く番号はフィールドと要素を選ぶ。
-/

namespace CmVerify.Spec.Receiver

/-- 値 -/
inductive Value where
  /-- 整数 -/
  | num (n : Int)
  | text (s : String)
  /-- 部品に分けず、計算もしない値（`bool`、ポインタ、enum、ユニオンなど。値の表記で持つ） -/
  | word (s : String)
  /-- 構造体のフィールド、固定長配列とスライスの要素、メモリの変数 -/
  | parts (vs : List Value)
  deriving Repr, BEq, Inhabited

/-- 場所（部品の番号の並び） -/
abbrev Path := List Nat

/-- 場所の値を読む（場所が無ければ `none`） -/
def get (v : Value) : Path → Option Value
  | [] => some v
  | i :: p => match v with
    | .parts vs => match vs[i]? with
      | some w => get w p
      | none => none
    | _ => none

/-- 場所へ値を書く（場所が無ければ、そのまま） -/
def put (v : Value) (p : Path) (x : Value) : Value := match p with
  | [] => x
  | i :: p => match v with
    | .parts vs => .parts (vs.modify i fun w => put w p x)
    | v => v

/-- メソッドの本体の1つの文（`self` の中の場所へ、文を実行する時の `self` の値から決まる値を書く） -/
structure Step where
  path : Path
  value : Value → Value
  deriving Inhabited

/-- 値に対して、文を1つ実行した結果 -/
def Step.on (s : Step) (v : Value) : Value := put v s.path (s.value v)

/-- 値に対して、本体を実行した結果 -/
def run (v : Value) (body : List Step) : Value := body.foldl (fun v s => s.on v) v

/-- 文を1つ実行した後のメモリ。`self` は、レシーバの場所を指すポインタである -/
def step (self : Path) (m : Value) (s : Step) : Value := match get m self with
  | some v => put m (self ++ s.path) (s.value v)
  | none => m

/-- メソッドの呼び出しの後のメモリ -/
def call (m : Value) (self : Path) (body : List Step) : Value := body.foldl (step self) m

/-- 新しい変数を足す（値渡しの仮引数と、戻り値を置く一時の変数は、値の複製を入れた新しい変数である） -/
def enter (m : Value) (v : Value) : Value := match m with
  | .parts vs => .parts (vs ++ [v])
  | m => m

/-- 2つの場所が、互いに重ならない（途中で、違う部品に分かれる） -/
def apart : Path → Path → Bool
  | i :: p, j :: q => i != j || apart p q
  | _, _ => false

/-! ## 性質 -/

/-- 書いた場所を読むと、書いた値になる -/
theorem get_put_same (v x : Value) (p : Path) (h : (get v p).isSome) : get (put v p x) p = some x := by
  induction p generalizing v with
  | nil => simp [get, put]
  | cons i p ih =>
    cases v with
    | parts vs =>
      simp only [get] at h
      cases e : vs[i]? with
      | none => simp [e] at h
      | some w =>
        rw [e] at h
        simp only [put, get, List.getElem?_modify_eq, e]
        exact ih w h
    | _ => simp [get] at h

witness get_put_same (.parts [.num 1]) (.num 2) [0] rfl

/-- 場所の中へ書くことは、その場所の値を書き換えることと同じである -/
theorem get_put_inside (m x : Value) (p q : Path) : get (put m (p ++ q) x) p = (get m p).map fun v => put v q x := by
  induction p generalizing m with
  | nil => simp [get]
  | cons i p ih =>
    cases m with
    | parts vs =>
      simp only [List.cons_append, put, get, List.getElem?_modify_eq]
      cases vs[i]? with
      | none => rfl
      | some w => exact ih w
    | _ => rfl

/-- 重ならない場所の値は、変わらない -/
theorem get_put_apart (m x : Value) (p q : Path) (h : apart p q = true) : get (put m p x) q = get m q := by
  induction p generalizing m q with
  | nil => simp [apart] at h
  | cons i p ih =>
    cases q with
    | nil => simp [apart] at h
    | cons j q =>
      cases m with
      | parts vs =>
        simp only [apart, Bool.or_eq_true, bne_iff_ne, ne_eq] at h
        by_cases e : i = j
        · subst e
          simp only [put, get, List.getElem?_modify_eq]
          cases vs[i]? with
          | none => rfl
          | some w => exact ih w q (h.resolve_left (fun n => n rfl))
        · simp only [put, get, List.getElem?_modify_ne _ _ e]
      | _ => rfl

witness get_put_apart (.parts [.num 1, .num 3]) (.num 2) [0] [1] rfl

/-- 重ならない場所は、その中の場所とも重ならない -/
theorem apart_inside (p q r : Path) (h : apart p q = true) : apart (p ++ r) q = true := by
  induction p generalizing q with
  | nil => simp [apart] at h
  | cons i p ih =>
    cases q with
    | nil => simp [apart] at h
    | cons j q =>
      simp only [apart, Bool.or_eq_true, List.cons_append] at h ⊢
      exact h.imp id (ih q)

witness apart_inside [0] [1] [2] rfl

/-- 文を1つ実行すると、レシーバの場所の値は、値に対して文を実行した結果になる -/
theorem step_here (m : Value) (self : Path) (s : Step) (v : Value) (h : get m self = some v) : get (step self m s) self = some (s.on v) := by
  simp only [step, h, get_put_inside, Option.map_some, Step.on]

witness step_here (.parts [.num 1]) [0] ⟨[], fun v => v⟩ (.num 1) rfl

/-- メソッドの呼び出しの後の、レシーバの場所の値は、前の値に対して本体を実行した結果である（場所の種類によらない） -/
theorem call_here (m : Value) (self : Path) (body : List Step) (v : Value) (h : get m self = some v) :
    get (call m self body) self = some (run v body) := by
  induction body generalizing m v with
  | nil => simpa [call, run] using h
  | cons s body ih => exact ih (step self m s) (s.on v) (step_here m self s v h)

witness call_here (.parts [.num 1]) [0] [⟨[], fun v => v⟩] (.num 1) rfl

/-- レシーバと重ならない場所の値は、メソッドの呼び出しで変わらない -/
theorem call_apart (m : Value) (self q : Path) (body : List Step) (h : apart self q = true) : get (call m self body) q = get m q := by
  induction body generalizing m with
  | nil => rfl
  | cons s body ih =>
    refine (ih (step self m s)).trans ?_
    unfold step
    split
    · exact get_put_apart _ _ _ _ (apart_inside _ _ _ h)
    · rfl

witness call_apart (.parts [.num 1, .num 3]) [0] [1] [⟨[], fun v => v⟩] rfl

/-- 続けて2回呼び出すことは、2つの本体を続けて実行することと同じである（変更は積み重なる） -/
theorem call_twice (m : Value) (self : Path) (a b : List Step) : call (call m self a) self b = call m self (a ++ b) := by
  simp [call, List.foldl_append]

/-- 値を複製した変数に対する呼び出しは、前からある変数の値を変えない -/
theorem call_on_copy (vs : List Value) (v : Value) (body : List Step) (i : Nat) (p : Path) (h : i < vs.length) :
    get (call (enter (.parts vs) v) [vs.length] body) (i :: p) = get (.parts vs) (i :: p) := by
  rw [call_apart _ _ _ _ (by simp only [apart, Bool.or_false, bne_iff_ne]; omega)]
  simp only [enter, get, List.getElem?_append_left h]

witness call_on_copy [.num 1] (.num 2) [⟨[], fun v => v⟩] 0 [] (by decide)

end CmVerify.Spec.Receiver
