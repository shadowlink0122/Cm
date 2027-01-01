import CmVerify.Spec.Generic
import CmVerify.Witness

/-!
# ジェネリック構造体と、型の別名の意味論

ジェネリック構造体の特殊化が持つフィールドと、フィールドの読み書きの結果、型の別名の展開を定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/generics.md` の「ジェネリック構造体」「複数の型パラメータ」「ジェネリック構造体のリテラル構築」
  - 「宣言型から型引数が推論されるため、リテラルの型名には型引数を書かずに構築できます」
  - 「明示型引数付きリテラル（`Box<int>{v: 7}`）も書けます」「フィールド個別代入（`Box<int> b; b.v = 7;`）も従来どおり使えます」
- `docs/architecture/codegen/structs/struct-decl-access.md`
  - 「ジェネリック構造体は使用された型引数の組ごとに単相化され」、型引数を入れたフィールドの並びの型になる
- `docs/design/CANONICAL_SPEC.md` の4節（`impl<T> Vec<T> { … }` のメソッド）と、5節（型の別名）
- `docs/design/CANONICAL_SPEC.md` の10.9節
  - 「ジェネリック構造体のメソッド呼び出しでも、実引数の型を束縛済みの型引数と照合する」
- `docs/design/CANONICAL_SPEC.md` の4.2節
  - 「typedef別名は実体の型へ展開してから比較する」
- `docs/tutorials/ja/types/typedef.md` の「基本的な型エイリアス」

規則は次のとおりである。

1. 特殊化のフィールドは、宣言のフィールドの型の型パラメータを、型引数に置き換えたものである
2. フィールドへ書くと、そのフィールドだけが変わる（型引数の大きさによらず、ほかのフィールドは変わらない）
3. 特殊化したメソッドの本体は、型パラメータを型引数に置き換えた、ジェネリックでない構造体のメソッドと同じ動作をする
4. 別名は、元の型と同じ型である。別名を型引数にした特殊化は、元の型を型引数にした特殊化と同じ型である
-/

namespace CmVerify.Spec.GenericStruct

open CmVerify.Spec.Generic (Ty)

/-! ## 特殊化のフィールド（規則1） -/

/-- ジェネリック構造体の宣言（型パラメータと、宣言の順のフィールド） -/
structure Template where
  name : String
  params : List String
  fields : List (String × Ty)
  deriving Repr, Inhabited

/-- 型パラメータの置き換え -/
def Template.env (t : Template) (args : List Ty) (n : String) : Option Ty :=
  ((t.params.zip args).find? (·.1 == n)).map (·.2)

/-- 特殊化のフィールド -/
def Template.fieldsWith (t : Template) (args : List Ty) : List (String × Ty) :=
  t.fields.map fun (n, ty) => (n, ty.subst (t.env args))

/-! ## フィールドの読み書き（規則2） -/

/-- 構造体の値（フィールドの名前と値） -/
abbrev Obj (α : Type) := List (String × α)

namespace Obj

variable {α : Type}

/-- フィールドの読み出し -/
def get : Obj α → String → Option α
  | [], _ => none
  | (m, w) :: fs, n => if m = n then some w else get fs n

/-- フィールドへの代入 -/
def set : Obj α → String → α → Obj α
  | [], _, _ => []
  | (m, w) :: fs, n, v => if m = n then (m, v) :: fs else (m, w) :: set fs n v

/-- 書いたフィールドは、書いた値になる -/
theorem get_set_same (o : Obj α) (n : String) (v : α) (h : (o.get n).isSome) : (o.set n v).get n = some v := by
  induction o with
  | nil => simp [get] at h
  | cons f fs ih => by_cases hf : f.1 = n <;> simp_all [get, set]

witness Obj.get_set_same [("x", (1 : Nat))] "x" 2 rfl

/-- ほかのフィールドは、変わらない -/
theorem get_set_other (o : Obj α) (n m : String) (v : α) (h : m ≠ n) : (o.set n v).get m = o.get m := by
  induction o with
  | nil => rfl
  | cons f fs ih =>
    by_cases hf : f.1 = n
    · have hm : f.1 ≠ m := fun e => h (e.symm.trans hf)
      simp_all [get, set]
    · by_cases hm : f.1 = m <;> simp_all [get, set]

witness Obj.get_set_other [("x", (1 : Nat))] "x" "y" 2 (by decide)

end Obj

/-! ## 型の別名（規則4） -/

/-- 別名の表（名前と、宣言の右辺の型） -/
abbrev Aliases := List (String × Ty)

/-- 別名を1回だけ展開する -/
def step (as : Aliases) : Ty → Ty
  | .named n => ((as.find? (·.1 == n)).map (·.2)).getD (.named n)
  | .param n => .param n
  | .pointer e => .pointer (step as e)
  | .slice e => .slice (step as e)
  | .array e n => .array (step as e) n
  | .app n a => .app n (step as a)
  | .app2 n a b => .app2 n (step as a) (step as b)
  | .func r a => .func (step as r) (step as a)
  | .func2 r a b => .func2 (step as r) (step as a) (step as b)

/-- 別名を、元の型まで展開する（別名の別名があるので、別名の個数だけ繰り返す） -/
def expand (as : Aliases) (t : Ty) : Ty := (List.range as.length).foldl (fun t _ => step as t) t

/-- 2つの型が、同じ型かどうか -/
def same (as : Aliases) (a b : Ty) : Bool := expand as a == expand as b

/-- 展開は、型の作りを変えない（特殊化の型引数の展開は、型引数を展開した特殊化と同じである） -/
theorem expand_app (as : Aliases) (n : String) (a : Ty) : expand as (.app n a) = .app n (expand as a) := by
  unfold expand
  generalize List.range as.length = ks
  induction ks generalizing a with
  | nil => rfl
  | cons k ks ih => simp only [List.foldl_cons, step]; exact ih _

/-- 同じ型を型引数にした特殊化は、同じ型である -/
theorem same_app (as : Aliases) (n : String) (a b : Ty) (h : same as a b = true) : same as (.app n a) (.app n b) = true := by
  simp only [same, expand_app, beq_iff_eq] at h ⊢
  rw [h]

witness same_app [] "Box" (.named "int") (.named "int") rfl

end CmVerify.Spec.GenericStruct
