import CmVerify.Spec.GenericStruct
import CmVerify.Witness

/-!
# 入れ子にしたジェネリックな型の意味論

特殊化を、ほかの型の型引数、フィールド、ペイロードに書いた型について、値の中の値の並びと、その読み書きの結果を定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/generics.md` の「ネストした特殊化を型引数に持つ構造体」
  - 「ジェネリック特殊化を別のジェネリックの型引数として渡せます。内側リテラルの型も宣言型から推論されます。」
- `docs/tutorials/ja/types/enums.md` の「Result/Option（組み込みエラーハンドリング型）」（構築、`match`、`unwrap` などのメソッド、`?`）
- `docs/architecture/codegen/enums-unions/result-option.md`
  - 「組み込みの `Result<T,E>` と `Option<T>` はユーザ定義のデータ付きenumと同一の機構でloweringされ」る

規則は次のとおりである。

1. 特殊化のフィールドが、ほかのジェネリック構造体の特殊化（`Seg<U>` の `V2<U>`）のとき、その型引数は、外側の型引数を代入したものである
2. フィールドやペイロードへ入れた値を読み出すと、入れた値になる
3. 値の中のフィールドへ代入すると、その先だけが変わる
4. ペイロードは、構築に使ったバリアントの名前でだけ取り出せる

値は、葉（構造体とペイロード付きenumのほかの型の値）を、そこまでの道と組にして並べたもので表す。
-/

namespace CmVerify.Spec.GenericNest

open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericStruct (Template)

/-! ## 入れ子の特殊化のフィールド（規則1） -/

/-- 値の中の場所（フィールドかバリアントの名前の並び） -/
abbrev Path := List String

/-- 構造体の型のフィールド（宣言の表に無い型は、`none`） -/
def fieldsOf (ds : List Template) : Ty → Option (List (String × Ty))
  | .named n => (ds.find? (·.name == n)).map (·.fieldsWith [])
  | .app n a => (ds.find? (·.name == n)).map (·.fieldsWith [a])
  | .app2 n a b => (ds.find? (·.name == n)).map (·.fieldsWith [a, b])
  | _ => none

/-- 型の葉の、道と型（`depth` 段まで降りる） -/
def leaves (ds : List Template) : Nat → Ty → List (Path × Ty)
  | 0, t => [([], t)]
  | depth + 1, t =>
    match fieldsOf ds t with
    | none => [([], t)]
    | some fs => fs.flatMap fun (f, u) => (leaves ds depth u).map fun (p, l) => (f :: p, l)

/-- 型引数への代入は、型パラメータの置き換えの結果への代入と同じである -/
theorem env_map (t : Template) (args : List Ty) (g : String → Option Ty) (n : String) :
    t.env (args.map (·.subst g)) n = (t.env args n).map (·.subst g) := by
  simp only [Template.env]
  generalize t.params = ps
  induction ps generalizing args with
  | nil => rfl
  | cons p ps ih =>
    cases args with
    | nil => rfl
    | cons a as =>
      by_cases h : p = n
      · simp [h]
      · simpa [h] using ih as

/-- 2回の置き換えは、置き換えた結果をまとめて代入する、1回の置き換えと同じである -/
theorem subst_subst (t : Ty) (f g : String → Option Ty) (h : ∀ p ∈ t.params, (f p).isSome) :
    (t.subst f).subst g = t.subst (fun p => (f p).map (·.subst g)) := by
  induction t with
  | param n =>
    obtain ⟨u, hu⟩ := Option.isSome_iff_exists.mp (h n (by simp [Ty.params]))
    simp [Ty.subst, hu]
  | named n => rfl
  | pointer e ih | slice e ih | array e _ ih | app _ e ih => simp_all [Ty.subst, Ty.params]
  | app2 _ a b iha ihb | func a b iha ihb => simp_all [Ty.subst, Ty.params]
  | func2 r a b ihr iha ihb => simp_all [Ty.subst, Ty.params]

witness subst_subst (.param "T") (fun _ => some (.named "int")) (fun _ => none) (fun _ _ => rfl)

/-- 外側の型引数を代入した特殊化のフィールドは、型引数へ先に代入した特殊化のフィールドと同じである（規則1） -/
theorem fieldsWith_subst (t : Template) (args : List Ty) (g : String → Option Ty)
    (h : ∀ f ∈ t.fields, ∀ p ∈ f.2.params, (t.env args p).isSome) :
    (t.fieldsWith args).map (fun f => (f.1, f.2.subst g)) = t.fieldsWith (args.map (·.subst g)) := by
  simp only [Template.fieldsWith, List.map_map]
  refine List.map_congr_left fun f hf => ?_
  simp only [Function.comp_apply, Prod.mk.injEq, true_and]
  rw [subst_subst f.2 _ g (h f hf)]
  congr 1
  funext n
  exact (env_map t args g n).symm

witness fieldsWith_subst ⟨"Box", ["T"], [("value", .param "T")]⟩ [.named "int"] (fun _ => none) (by decide)

/-! ## 値の中の値の読み書き（規則2から4） -/

/-- 値（葉の道と、葉の値） -/
abbrev Nest (α : Type) := List (Path × α)

/-- 道 `q` の先頭から、`p` を取り除く（`p` から始まらない道は、`none`） -/
def strip : Path → Path → Option Path
  | [], q => some q
  | _ :: _, [] => none
  | a :: p, b :: q => if a = b then strip p q else none

namespace Nest

variable {α : Type}

/-- 葉の値 -/
def leaf : Nest α → Path → Option α
  | [], _ => none
  | (q, v) :: o, p => if q = p then some v else leaf o p

/-- 道 `p` の先にある値 -/
def inner (o : Nest α) (p : Path) : Nest α := o.filterMap fun (q, v) => (strip p q).map fun r => (r, v)

/-- 値 `w` を、フィールドやペイロードの道 `p` の先へ入れた値 -/
def under (p : Path) (w : Nest α) : Nest α := w.map fun (q, v) => (p ++ q, v)

/-- 道 `p` の先への、値 `w` の代入 -/
def write (o : Nest α) (p : Path) (w : Nest α) : Nest α := o.map fun (q, v) => (q, ((strip p q).bind w.leaf).getD v)

end Nest

theorem strip_append (p q : Path) : strip p (p ++ q) = some q := by
  induction p with
  | nil => rfl
  | cons a p ih => simp [strip, ih]

/-- どちらも他方の先に無い2つの道は、同じ葉へ届かない -/
theorem strip_disjoint {p q k r : Path} (h : strip p q = none) (h' : strip q p = none) (hk : strip q k = some r) : strip p k = none := by
  induction p generalizing q k with
  | nil => simp [strip] at h
  | cons a p ih =>
    cases q with
    | nil => simp [strip] at h'
    | cons b q =>
      cases k with
      | nil => rfl
      | cons c k =>
        by_cases hab : a = b
        · subst hab
          by_cases hc : a = c
          · subst hc; simp_all [strip]; exact ih h h' hk
          · simp_all [strip]
        · by_cases hc : b = c
          · subst hc; simp [strip, hab]
          · simp [strip, hc] at hk

witness strip_disjoint (p := ["a"]) (q := ["b"]) (k := ["b", "c"]) rfl rfl rfl

/-- 入れた値を読み出すと、入れた値になる（規則2。ペイロードでは、同じバリアントの名前で取り出したとき） -/
theorem inner_under {α : Type} (p : Path) (w : Nest α) : (Nest.under p w).inner p = w := by
  induction w with
  | nil => rfl
  | cons e w ih => simp_all [Nest.under, Nest.inner, strip_append]

/-- 違うバリアントの名前では、何も取り出せない（規則4） -/
theorem inner_other {α : Type} (a b : String) (w : Nest α) (h : a ≠ b) : (Nest.under [a] w).inner [b] = [] := by
  induction w with
  | nil => rfl
  | cons e w ih => simp_all [Nest.under, Nest.inner, strip, Ne.symm h]

witness inner_other "a" "b" ([([], 1)] : Nest Nat) (by decide)

/-- 代入した道の先に無い値は、変わらない（規則3） -/
theorem inner_write_other {α : Type} (o w : Nest α) (p q : Path) (h : strip p q = none) (h' : strip q p = none) : (o.write p w).inner q = o.inner q := by
  induction o with
  | nil => rfl
  | cons e o ih =>
    have ih' : List.filterMap (fun x => (strip q x.1).map fun r => (r, x.2)) (Nest.write o p w) = Nest.inner o q := ih
    cases hk : strip q e.1 with
    | none => simp_all [Nest.write, Nest.inner]
    | some r => simp_all [Nest.write, Nest.inner, strip_disjoint h h' hk]

witness inner_write_other [(["a"], (1 : Nat)), (["b"], 2)] [([], 5)] ["a"] ["b"] rfl rfl

/-- 同じ葉を持つ値を代入すると、代入した道の先は、その値になる（規則3） -/
theorem inner_write_same {α : Type} (o w : Nest α) (p : Path) (hk : (o.inner p).map (·.1) = w.map (·.1)) (hn : (w.map (·.1)).Nodup) :
    (o.write p w).inner p = w := by
  have step : (o.write p w).inner p = (o.inner p).map fun (r, v) => (r, (w.leaf r).getD v) := by
    clear hk
    induction o with
    | nil => rfl
    | cons e o ih =>
      have ih' : List.filterMap (fun x => (strip p x.1).map fun r => (r, x.2)) (Nest.write o p w)
          = (List.filterMap (fun x => (strip p x.1).map fun r => (r, x.2)) o).map fun (r, v) => (r, (w.leaf r).getD v) := ih
      cases hs : strip p e.1 <;> simp_all [Nest.write, Nest.inner]
  rw [step]
  generalize o.inner p = a at hk
  clear step
  induction w generalizing a with
  | nil => simpa using hk
  | cons e w ih =>
    cases a with
    | nil => simp at hk
    | cons x a =>
      simp only [List.map_cons, List.cons.injEq] at hk
      simp only [List.map_cons, List.nodup_cons] at hn
      have rest := ih hn.2 a hk.2
      have same : (a.map fun (r, v) => (r, (Nest.leaf (e :: w) r).getD v)) = a.map fun (r, v) => (r, (Nest.leaf w r).getD v) := by
        refine List.map_congr_left fun y hy => ?_
        have hy' : y.1 ∈ w.map (·.1) := hk.2 ▸ List.mem_map_of_mem hy
        have hne : e.1 ≠ y.1 := fun h => hn.1 (h ▸ hy')
        simp [Nest.leaf, hne]
      simp only [List.map_cons]
      rw [same, rest]
      simp [Nest.leaf, hk.1]

witness inner_write_same [(["a"], (1 : Nat))] [([], 5)] ["a"] rfl (by simp)

end CmVerify.Spec.GenericNest
