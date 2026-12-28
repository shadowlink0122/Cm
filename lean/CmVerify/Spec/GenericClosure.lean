import CmVerify.Witness

/-!
# ジェネリックの本体の中のラムダの意味論

型パラメータ `T` の値だけを扱う本体（変数、ラムダ、呼び出し、条件による選択）を、小さな言語の評価として書く。
値の型を引数に取るので、同じ定義で、型引数ごとの結果と、値の番号の結果の両方を求められる。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/lambda.md` の「クロージャのキャプチャは値コピー（読み取り専用）」「キャプチャになる変数」
  - 「キャプチャした値は、クロージャを呼び出すたびに、その時点の外側の変数からコピーされます」
- `docs/tutorials/ja/types/generics.md` の「ジェネリック関数」（型引数ごとに特殊化した関数が作られる）
- `docs/design/CANONICAL_SPEC.md` の10.9節（関数ポインタのシグネチャによる型引数の推論）

規則は次のとおりである。

1. ラムダの本体は、仮引数、本体のローカル変数、呼び出した時点の外側の変数を見る
2. ラムダの中での宣言は、外側の変数を変えない（キャプチャした変数への代入は、コンパイルエラーなので、この言語では書けない）
3. 名前で渡した関数の結果は、実引数だけで決まる
4. 型引数を変えても、結果は、対応する値になる（`run_map`。値を調べる手段が無いので、値の番号で求めた結果を、どの型引数にも使える）

次のときは、結果を定めない（`none`）。

- 見えない変数や関数の使用、個数の合わない実引数、`return` の無い本体
-/

namespace CmVerify.Spec.GenericClosure

/-- 型パラメータの値を返す式 -/
inductive Term where
  | var (x : String)
  /-- 関数ポインタの仮引数、名前の付いた関数、ラムダを入れた変数の呼び出し（実引数は、2つまで） -/
  | call0 (f : String)
  | call1 (f : String) (a : Term)
  | call2 (f : String) (a b : Term)
  /-- 条件の仮引数（`bool`）による三項演算子 -/
  | pick (c : String) (yes no : Term)
  deriving Repr, DecidableEq, Inhabited

inductive Stmt where
  /-- 型パラメータの変数の宣言 -/
  | bind (x : String) (t : Term)
  /-- 型パラメータの変数への代入 -/
  | assign (x : String) (t : Term)
  /-- ラムダを入れた変数の宣言 -/
  | lambda (f : String) (params : List String) (body : List Stmt) (result : Term)
  deriving Repr, Inhabited

/-- 関数の値 -/
inductive Fn (α : Type) where
  /-- 名前の付いた関数（結果が、実引数だけで決まる） -/
  | named (run : List α → Option α)
  | lambda (params : List String) (body : List Stmt) (result : Term)

/-- 実行の状態（変数、関数、条件。見えない名前は、`none`） -/
structure Env (α : Type) where
  vars : String → Option α := fun _ => none
  fns : String → Option (Fn α) := fun _ => none
  flags : String → Option Bool := fun _ => none

namespace Env

def put (e : Env α) (x : String) (v : α) : Env α := { e with vars := fun y => if y = x then some v else e.vars y }

def define (e : Env α) (f : String) (g : Fn α) : Env α := { e with fns := fun y => if y = f then some g else e.fns y }

/-- 仮引数へ、実引数を入れる -/
def enter (e : Env α) : List String → List α → Option (Env α)
  | [], [] => some e
  | p :: ps, v :: vs => (e.put p v).enter ps vs
  | _, _ => none

end Env

mutual

/-- 式の値（`fuel` は、呼び出しと文の入れ子の上限） -/
def eval (fuel : Nat) (e : Env α) (t : Term) : Option α :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match t with
    | .var x => e.vars x
    | .call0 f => apply fuel e f []
    | .call1 f a => do
      let x ← eval fuel e a
      apply fuel e f [x]
    | .call2 f a b => do
      let x ← eval fuel e a
      let y ← eval fuel e b
      apply fuel e f [x, y]
    | .pick c yes no =>
      match e.flags c with
      | some true => eval fuel e yes
      | some false => eval fuel e no
      | none => none

/-- 関数の値を、実引数で呼ぶ（規則1） -/
def apply (fuel : Nat) (e : Env α) (f : String) (args : List α) : Option α :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match e.fns f with
    | some (.named run) => run args
    | some (.lambda params body result) => do
      let inner ← e.enter params args
      let final ← exec fuel inner body
      eval fuel final result
    | none => none

/-- 文の並びの後の状態（規則2。ラムダの本体の後の状態は、呼び出し元へ戻さない） -/
def exec (fuel : Nat) (e : Env α) (ss : List Stmt) : Option (Env α) :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match ss with
    | [] => some e
    | .bind x t :: rest => do
      let v ← eval fuel e t
      exec fuel (e.put x v) rest
    | .assign x t :: rest => do
      let v ← eval fuel e t
      let _ ← e.vars x
      exec fuel (e.put x v) rest
    | .lambda f params body result :: rest => exec fuel (e.define f (.lambda params body result)) rest

end

/-- ジェネリック関数の本体の結果 -/
def run (fuel : Nat) (e : Env α) (body : List Stmt) (result : Term) : Option α := do
  let final ← exec fuel e body
  eval fuel final result

/-! ## 型引数を変えても、対応する値になること（規則4） -/

/-- 関数の値が、`h` で対応する -/
def Fn.related (h : α → β) : Fn α → Fn β → Prop
  | .named f, .named g => ∀ xs, g (xs.map h) = (f xs).map h
  | .lambda p b r, .lambda p' b' r' => p = p' ∧ b = b' ∧ r = r'
  | _, _ => False

/-- 状態が、`h` で対応する -/
structure Env.related (h : α → β) (e : Env α) (e' : Env β) : Prop where
  vars : ∀ x, e'.vars x = (e.vars x).map h
  flags : e'.flags = e.flags
  fns : ∀ f, match e.fns f, e'.fns f with
    | some a, some b => a.related h b
    | none, none => True
    | _, _ => False

/-- 結果の状態が、`h` で対応する（どちらも定まらないか、対応する状態になる） -/
def agree (h : α → β) : Option (Env α) → Option (Env β) → Prop
  | some e, some e' => e.related h e'
  | none, none => True
  | _, _ => False

theorem Env.related.put {h : α → β} {e : Env α} {e' : Env β} (r : e.related h e') (x : String) (v : α) : (e.put x v).related h (e'.put x (h v)) where
  vars y := by
    by_cases hy : y = x
    · simp [Env.put, hy]
    · simp [Env.put, hy, r.vars]
  flags := r.flags
  fns := r.fns

witness Env.related.put (h := (id : Nat → Nat)) (e := {}) (e' := {}) ⟨fun _ => rfl, rfl, fun _ => trivial⟩ "x" 1

theorem Env.related.define {h : α → β} {e : Env α} {e' : Env β} (r : e.related h e') (f : String) {a : Fn α} {b : Fn β} (hf : a.related h b) :
    (e.define f a).related h (e'.define f b) where
  vars := r.vars
  flags := r.flags
  fns g := by
    by_cases hg : g = f
    · simp [Env.define, hg, hf]
    · simpa [Env.define, hg] using r.fns g

witness Env.related.define (h := (id : Nat → Nat)) (e := {}) (e' := {}) ⟨fun _ => rfl, rfl, fun _ => trivial⟩ "f"
  (a := .named fun _ => none) (b := .named fun _ => none) (fun _ => rfl)

theorem Env.related.enter {h : α → β} (ps : List String) : ∀ (vs : List α) {e : Env α} {e' : Env β}, e.related h e' → agree h (e.enter ps vs) (e'.enter ps (vs.map h)) := by
  induction ps with
  | nil => intro vs e e' r; cases vs <;> simp [Env.enter, agree, r]
  | cons p ps ih =>
    intro vs e e' r
    cases vs with
    | nil => simp [Env.enter, agree]
    | cons v vs => simpa [Env.enter] using ih vs (r.put p v)

witness Env.related.enter (h := (id : Nat → Nat)) ["x"] [1] (e := {}) (e' := {}) ⟨fun _ => rfl, rfl, fun _ => trivial⟩

/-- 値を `h` で写した状態での評価は、評価の結果を `h` で写したものになる -/
theorem eval_map (h : α → β) (fuel : Nat) :
    (∀ (e : Env α) (e' : Env β) (t : Term), e.related h e' → eval fuel e' t = (eval fuel e t).map h) ∧
    (∀ (e : Env α) (e' : Env β) (f : String) (args : List α), e.related h e' → apply fuel e' f (args.map h) = (apply fuel e f args).map h) ∧
    (∀ (e : Env α) (e' : Env β) (ss : List Stmt), e.related h e' → agree h (exec fuel e ss) (exec fuel e' ss)) := by
  induction fuel with
  | zero => simp [eval, apply, exec, agree]
  | succ fuel ih =>
    obtain ⟨ihe, iha, ihx⟩ := ih
    refine ⟨?_, ?_, ?_⟩
    · intro e e' t r
      cases t with
      | var x => simp [eval, r.vars]
      | call0 f => simpa [eval] using iha e e' f [] r
      | call1 f a =>
        simp only [eval, ihe e e' a r]
        cases ha : eval fuel e a with
        | none => simp
        | some x => simpa using iha e e' f [x] r
      | call2 f a b =>
        simp only [eval, ihe e e' a r, ihe e e' b r]
        cases ha : eval fuel e a with
        | none => simp
        | some x =>
          cases hb : eval fuel e b with
          | none => simp
          | some y => simpa using iha e e' f [x, y] r
      | pick c yes no =>
        simp only [eval, r.flags]
        cases e.flags c with
        | none => simp
        | some b => cases b <;> simp [ihe e e' _ r]
    · intro e e' f args r
      have hf := r.fns f
      simp only [apply]
      cases h1 : e.fns f with
      | none => cases h2 : e'.fns f with
        | none => simp
        | some b => simp [h1, h2] at hf
      | some a => cases h2 : e'.fns f with
        | none => simp [h1, h2] at hf
        | some b =>
          simp only [h1, h2] at hf
          cases a with
          | named run => cases b with
            | named run' => simpa [Fn.related] using hf args
            | lambda => simp [Fn.related] at hf
          | lambda p b1 r1 => cases b with
            | named => simp [Fn.related] at hf
            | lambda p' b' r' =>
              obtain ⟨hp, hb, hr⟩ := hf
              subst hp hb hr
              have h3 := r.enter p args
              cases h4 : e.enter p args with
              | none => cases h5 : e'.enter p (args.map h) with
                | none => simp [h4, h5]
                | some _ => simp [h4, h5, agree] at h3
              | some i => cases h5 : e'.enter p (args.map h) with
                | none => simp [h4, h5, agree] at h3
                | some i' =>
                  simp only [h4, h5, agree] at h3
                  have h6 := ihx i i' b1 h3
                  cases h7 : exec fuel i b1 with
                  | none => cases h8 : exec fuel i' b1 with
                    | none => simp [h4, h5, h7, h8]
                    | some _ => simp [h7, h8, agree] at h6
                  | some j => cases h8 : exec fuel i' b1 with
                    | none => simp [h7, h8, agree] at h6
                    | some j' =>
                      simp only [h7, h8, agree] at h6
                      simpa [h4, h5, h7, h8] using ihe j j' r1 h6
    · intro e e' ss r
      cases ss with
      | nil => simpa [exec, agree] using r
      | cons s rest =>
        cases s with
        | bind x t =>
          simp only [exec, ihe e e' t r]
          cases eval fuel e t with
          | none => simp [agree]
          | some v => simpa using ihx _ _ rest (r.put x v)
        | assign x t =>
          simp only [exec, ihe e e' t r, r.vars]
          cases eval fuel e t with
          | none => simp [agree]
          | some v => cases e.vars x with
            | none => simp [agree]
            | some _ => simpa using ihx _ _ rest (r.put x v)
        | lambda f ps body result =>
          simp only [exec]
          exact ihx _ _ rest (r.define f ⟨rfl, rfl, rfl⟩)

/-- 型引数ごとの結果は、値の番号で求めた結果に、対応する値である -/
theorem run_map (h : α → β) (fuel : Nat) (e : Env α) (e' : Env β) (body : List Stmt) (result : Term) (r : e.related h e') :
    run fuel e' body result = (run fuel e body result).map h := by
  have h1 := (eval_map h fuel).2.2 e e' body r
  cases h2 : exec fuel e body with
  | none => cases h3 : exec fuel e' body with
    | none => simp [run, h2, h3]
    | some _ => simp [h2, h3, agree] at h1
  | some f => cases h3 : exec fuel e' body with
    | none => simp [h2, h3, agree] at h1
    | some f' =>
      simp only [h2, h3, agree] at h1
      simpa [run, h2, h3] using (eval_map h fuel).1 f f' result h1

witness run_map (id : Nat → Nat) 1 {} {} [] (.var "x") ⟨fun _ => rfl, rfl, fun _ => trivial⟩

end CmVerify.Spec.GenericClosure
