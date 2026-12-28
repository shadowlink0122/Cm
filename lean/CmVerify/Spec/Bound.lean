import CmVerify.Witness

/-!
# 型パラメータの境界の意味論

型引数が境界を満たすかどうかと、境界を通した呼び出しで選ばれる実装を定める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の2.1節
  - 「インターフェース境界は「型Tがインターフェースを実装している」ことを要求します。」
  - `T: I + J` は「TはIとJの両方を実装している」、`T: I | J` は「TはIまたはJを実装している」
- `docs/tutorials/ja/types/constraints.md`（単一、AND、ORの境界、組み込みのインターフェース、`Neg` と `BitNot` を満たす型）
- `docs/architecture/interface/static-dispatch.md`（境界を通した呼び出しは、特殊化の後で、型引数の型の実装への直接の呼び出しになる）

規則は次のとおりである。

1. 型引数は、境界の式が挙げるインターフェースの実装の有無から、境界を満たすかどうかが決まる
2. 本体で呼べるメソッドは、ANDの境界ではどちらかのインターフェースが宣言するもの、ORの境界では両方のインターフェースが宣言するものである
3. 呼び出しで選ばれるのは、型引数の型が、メソッドの名前で持つ実装である

2のORの部分は、文書に明記が無く、次の理由で決めた（どちらのインターフェースが実装されているかは、型引数によって変わる）。
検査は、ORの境界の本体では、メソッドを呼ばない。
-/

namespace CmVerify.Spec.Bound

/-- 境界の式 -/
inductive Bound where
  | one (iface : String)
  | all (a b : Bound)
  | any (a b : Bound)
  deriving Repr, DecidableEq, Inhabited

/-- Cmのソースでの書き方 -/
def Bound.text : Bound → String
  | .one i => i
  | .all a b => s!"{a.text} + {b.text}"
  | .any a b => s!"{a.text} | {b.text}"

/-- 境界を満たすかどうか（`has` は、型引数が実装しているインターフェース。規則1） -/
def Bound.holds (has : String → Bool) : Bound → Bool
  | .one i => has i
  | .all a b => a.holds has && b.holds has
  | .any a b => a.holds has || b.holds has

/-- 本体で、型パラメータの値へ呼べるメソッドかどうか（`declares` は、インターフェースの宣言。規則2） -/
def Bound.provides (declares : String → String → Bool) (m : String) : Bound → Bool
  | .one i => declares i m
  | .all a b => a.provides declares m || b.provides declares m
  | .any a b => a.provides declares m && b.provides declares m

/-! ## 組み込みの境界 -/

/-- 整数型 -/
def integers : List String := ["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "isize", "usize"]
/-- 浮動小数点数型 -/
def floats : List String := ["float", "double", "ufloat", "udouble"]

/-- 単項演算子の境界を、型 `t` が満たすかどうか（`docs/tutorials/ja/types/constraints.md` の表。構造体は満たさない） -/
def unary (t : String) : String → Bool
  | "Neg" => integers.contains t || floats.contains t
  | "BitNot" => integers.contains t
  | _ => false

/-! ## 実装の選択 -/

/-- 型の実装（型の名前、インターフェースの名前、メソッドの名前と実装） -/
structure Impl (β : Type) where
  type : String
  iface : String
  methods : List (String × β)

/-- 型 `t` が、インターフェース `i` を実装しているかどうか -/
def implements (impls : List (Impl β)) (t i : String) : Bool := impls.any fun m => m.type == t && m.iface == i

/-- 型引数の型と、メソッドの名前で決まる実装（規則3） -/
def select (impls : List (Impl β)) (t m : String) : Option β :=
  (impls.filter (·.type == t)).findSome? (·.methods.lookup m)

/-- 境界を満たす型引数の実装は、境界が与えるどのメソッドも持つ（実装が、宣言の全てのメソッドを持つとき） -/
theorem provided_is_implemented (impls : List (Impl β)) (declares : String → String → Bool) (t m : String)
    (complete : ∀ x ∈ impls, declares x.iface m = true → (x.methods.lookup m).isSome = true) (b : Bound)
    (h : b.holds (implements impls t) = true) (p : b.provides declares m = true) : (select impls t m).isSome = true := by
  induction b with
  | one i =>
    simp only [Bound.holds, implements, List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨x, hx, ht, hi⟩ := h
    simp only [Bound.provides] at p
    simp only [select, List.findSome?_isSome_iff, List.mem_filter, beq_iff_eq]
    exact ⟨x, ⟨hx, ht⟩, complete x hx (hi ▸ p)⟩
  | all a b iha ihb =>
    simp only [Bound.holds, Bool.and_eq_true] at h
    simp only [Bound.provides, Bool.or_eq_true] at p
    exact p.elim (iha h.1) (ihb h.2)
  | any a b iha ihb =>
    simp only [Bound.holds, Bool.or_eq_true] at h
    simp only [Bound.provides, Bool.and_eq_true] at p
    exact h.elim (iha · p.1) (ihb · p.2)

witness provided_is_implemented [⟨"T", "I", [("m", (1 : Nat))]⟩] (fun i m => i == "I" && m == "m") "T" "m"
  (by simp) (.one "I") (by decide) (by decide)

/-- ほかの型の実装を足しても、選ばれる実装は変わらない -/
theorem select_other (impls : List (Impl β)) (x : Impl β) (t m : String) (h : x.type ≠ t) : select (x :: impls) t m = select impls t m := by
  simp [select, h]

witness select_other ([] : List (Impl Nat)) ⟨"T", "I", []⟩ "U" "m" (by decide)

end CmVerify.Spec.Bound
