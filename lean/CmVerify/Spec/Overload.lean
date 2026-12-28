import CmVerify.Spec.Construct
import CmVerify.Witness

/-!
# コンストラクタの多重定義の規則と、選択の意味論

1つの構造体に書いたコンストラクタの定義の集まりについて、次の2つを決める。

- 集まりが、書いてよい集まりかどうか（反する規則の一覧を `faults` が返す）
- 書いてよい集まりのとき、実引数の個数から選ばれる定義（`select`）

書いてよい集まりでは、選ばれる定義が1つに決まり、定義を書いた順序によらないことを、定理で示した（`select_iff`、`select_perm`）。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の3.1節
  - 「コンストラクタのみ `overload` キーワードによる多重定義が可能」
  - 例の注釈は、`self()` が「デフォルトコンストラクタ（overload不要）」、`overload self(int v)` が「追加コンストラクタ（overload必須）」である
  - 「引数の数が同じで型だけが違うコンストラクタの多重定義…は未対応である」
  - 「多重定義は引数の数で区別するか、型ごとに別の名前の`static`メソッドで値を作る。」
- `docs/design/CANONICAL_SPEC.md` の3.0節
  - 「同名の関数を本体付きで2回定義すると、シグネチャが同じ場合もコンパイルエラーになる」
- `docs/tutorials/ja/types/structs.md` の「複数のコンストラクタ」
  - 「複数のコンストラクタは引数の数で区別します。」

仕様に明記が無く、次のように決めた（人が確認する点）。

- `overload` の無い定義は、1つまで書ける
  - 引数なしのコンストラクタに限らない（`ownership.md` の `Res` は、`self(int id)` だけを `overload` なしで書いている）
- 引数なしのコンストラクタにも、`overload` を付けてよい（「不要」は、付けられないという意味ではないと読んだ）
- 仮引数の型の並びが同じ定義を2つ書くと、コンパイルエラーになる（3.0節の、関数の規則に合わせた）
- `impl` ブロックを分けて書いた定義も、1つの集まりとして扱う
-/

namespace CmVerify.Spec.Overload

open CmVerify.Spec.Construct (Ty)

/-- コンストラクタの定義 -/
structure Def where
  /-- `overload` を付けて書いたかどうか -/
  marked : Bool
  /-- 仮引数の型の並び -/
  params : List Ty
  deriving Repr, DecidableEq, BEq

/-- 仮引数の個数 -/
def Def.arity (d : Def) : Nat := d.params.length

/-- 定義の集まりが反する規則 -/
inductive Fault where
  /-- `overload` の無い定義が、2つ以上ある -/
  | unmarked
  /-- 仮引数の型の並びが同じ定義が、2つ以上ある -/
  | repeated
  /-- 仮引数の個数が同じで、型が違う定義がある（3.1節が未対応としている） -/
  | sameCount
  deriving Repr, DecidableEq, BEq

/-- 型の並びが、2つずつ違う -/
def Fresh (ds : List Def) : Prop := ds.Pairwise fun a b => a.params ≠ b.params

/-- 型の並びが違えば、個数も違う -/
def Counted (ds : List Def) : Prop := ds.Pairwise fun a b => a.params ≠ b.params → a.arity ≠ b.arity

instance (ds : List Def) : Decidable (Fresh ds) := inferInstanceAs (Decidable (List.Pairwise _ _))
instance (ds : List Def) : Decidable (Counted ds) := inferInstanceAs (Decidable (List.Pairwise _ _))

/-- 定義の集まりが反する規則の一覧（空なら、書いてよい集まりである） -/
def faults (ds : List Def) : List Fault :=
  (if (ds.filter (!·.marked)).length > 1 then [.unmarked] else []) ++
  (if Fresh ds then [] else [.repeated]) ++
  (if Counted ds then [] else [.sameCount])

/-- 実引数の個数が `n` の呼び出しで、選ばれる定義（合うものが無ければ `none`） -/
def select (ds : List Def) (n : Nat) : Option Def := ds.find? (·.arity == n)

/-- 選ばれる定義の、書いた順の番号（`0` から数える） -/
def index (ds : List Def) (n : Nat) : Option Nat := ds.findIdx? (·.arity == n)

/-! ## 選択の性質 -/

/-- 書いてよい集まりでは、仮引数の個数が、2つずつ違う -/
theorem distinct_of_faults (ds : List Def) (h : faults ds = []) : ds.Pairwise fun a b => a.arity ≠ b.arity := by
  simp only [faults, List.append_eq_nil_iff] at h
  obtain ⟨⟨_, hf⟩, hc⟩ := h
  have hf : Fresh ds := by
    by_cases f : Fresh ds
    · exact f
    · simp [f] at hf
  have hc : Counted ds := by
    by_cases c : Counted ds
    · exact c
    · simp [c] at hc
  exact List.Pairwise.imp₂ (fun _ _ ne imp => imp ne) hf hc

witness distinct_of_faults [⟨true, []⟩] (by decide)

/-- 個数が2つずつ違う集まりでは、選ばれる定義は、その個数を持つ唯一の定義である -/
theorem select_iff_of_distinct (ds : List Def) (h : ds.Pairwise fun a b => a.arity ≠ b.arity) (n : Nat) (d : Def) :
    select ds n = some d ↔ d ∈ ds ∧ d.arity = n := by
  induction ds with
  | nil => simp [select]
  | cons e ds ih =>
    obtain ⟨he, hds⟩ := List.pairwise_cons.mp h
    have ih := ih hds
    unfold select at ih ⊢
    by_cases c : e.arity = n
    · simp only [List.find?_cons, c, beq_self_eq_true, Option.some.injEq, List.mem_cons]
      constructor
      · rintro rfl
        exact ⟨Or.inl rfl, c⟩
      · rintro ⟨rfl | m, k⟩
        · rfl
        · exact absurd (c.trans k.symm) (he d m)
    · have c' : (e.arity == n) = false := by simpa using c
      simp only [List.find?_cons, c', List.mem_cons]
      rw [ih]
      constructor
      · rintro ⟨m, k⟩
        exact ⟨Or.inr m, k⟩
      · rintro ⟨rfl | m, k⟩
        · exact absurd k c
        · exact ⟨m, k⟩

witness select_iff_of_distinct [⟨true, []⟩] (by simp) 0 ⟨true, []⟩

/-- 書いてよい集まりでは、選ばれる定義は、その個数を持つ唯一の定義である -/
theorem select_iff (ds : List Def) (h : faults ds = []) (n : Nat) (d : Def) : select ds n = some d ↔ d ∈ ds ∧ d.arity = n :=
  select_iff_of_distinct ds (distinct_of_faults ds h) n d

witness select_iff [⟨true, []⟩] (by decide) 0 ⟨true, []⟩

/-- 書いてよい集まりでは、選ばれる定義は、定義を書いた順序によらない -/
theorem select_perm (ds es : List Def) (p : ds.Perm es) (h : faults ds = []) (n : Nat) : select ds n = select es n := by
  have hd := distinct_of_faults ds h
  have he : es.Pairwise fun a b => a.arity ≠ b.arity := (p.pairwise_iff fun ne => Ne.symm ne).mp hd
  apply Option.ext
  intro d
  rw [select_iff_of_distinct ds hd, select_iff_of_distinct es he, p.mem_iff]

witness select_perm [⟨true, []⟩] [⟨true, []⟩] (List.Perm.refl _) (by decide) 0

end CmVerify.Spec.Overload
