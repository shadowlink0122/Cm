import CmVerify.Witness

/-!
# 多段の左辺値の意味論

構造体と固定長配列を重ねた値を木で表し、フィールドと添字を重ねた左辺値（`a.b[i].c[j]` など）を、木の中の経路で表す。

根拠にした文書は、次のとおりである。

- `docs/tutorials/ja/types/structs.md` の「ネストした構造体」と「構造体配列」（`line.start.x = 0;`、`points[1].y = 20;` の例）
- `docs/tutorials/ja/basics/arrays.md` の「構造体配列」と「多次元配列」（`int[4][3]` は、`int[4]` が3個で、外側の添字が行、内側の添字が列）
- `docs/tutorials/ja/basics/pointers.md` の「構造体ポインタ」（ポインタを通したフィールドは、指す先の構造体のフィールドである）
- `docs/design/cm_grammar.md` の `assignment_expr` と `postfix_expr`（左辺には、添字、`.`、`->` を何段でも続けられる）
- `docs/architecture/codegen/structs/struct-decl-access.md` の「フィールドの読み書き」と「構造体配列」（入れ子のフィールドは外側から内側へたどり、入れ子の構造体は、ポインタではなく値そのものが埋め込まれる）

規則は、次のとおりである。

1. 経路は、外側から1段ずつ、フィールドの名前か添字でたどる
2. 経路の先への代入は、経路の先の値だけを、新しい値に置き換える
3. 経路の途中で分かれる別の場所の値は、変わらない

無いフィールド、範囲の外の添字、スカラの先へ続く経路は、値を定めない（`none`）。
-/

namespace CmVerify.Spec.Place

/-- 値の木（`α` は、スカラの値の表し方） -/
inductive Val (α : Type) where
  /-- スカラ -/
  | leaf (value : α)
  /-- 構造体（宣言の順の、フィールドの名前と値） -/
  | struct (fields : List (String × Val α))
  /-- 固定長配列（添字の順の要素） -/
  | array (elems : List (Val α))
  deriving Repr, BEq, Inhabited

/-- 左辺値の1段 -/
inductive Step where
  | field (name : String)
  | index (i : Nat)
  deriving Repr, DecidableEq, Inhabited

/-- 左辺値の経路（外側から内側への並び。`a.b[i].c` は、`b`、`i`、`c` の順） -/
abbrev Path := List Step

/-- 1段だけ内側の値を読む -/
def child? : Val α → Step → Option (Val α)
  | .struct fields, .field n => fields.lookup n
  | .array elems, .index i => elems[i]?
  | _, _ => none

/-- フィールドの並びの中の、名前が `n` のフィールドの値を置き換える -/
def setField (n : String) (v : β) : List (String × β) → List (String × β)
  | [] => []
  | (m, x) :: rest => if n == m then (m, v) :: rest else (m, x) :: setField n v rest

/-- 1段だけ内側の値を置き換える（その段が無いときは、元のまま） -/
def setChild : Val α → Step → Val α → Val α
  | .struct fields, .field n, v => .struct (setField n v fields)
  | .array elems, .index i, v => .array (elems.set i v)
  | other, _, _ => other

/-- 経路の先を読む -/
def get? : Val α → Path → Option (Val α)
  | v, [] => some v
  | v, s :: rest => (child? v s).bind (get? · rest)

/-- 経路の先へ `new` を書いた後の、値の全体（規則2） -/
def set? : Val α → Path → Val α → Option (Val α)
  | _, [], new => some new
  | v, s :: rest, new => (child? v s).bind fun c => (set? c rest new).map (setChild v s)

/-- 2つの経路が、途中で別の場所へ分かれるかどうか（片方がもう片方を含むときは、分かれない） -/
def apart : Path → Path → Bool
  | a :: p, b :: q => a != b || apart p q
  | _, _ => false

mutual
/-- 全てのスカラの、経路と値（宣言の順と、添字の順） -/
def leaves : Val α → List (Path × α)
  | .leaf a => [([], a)]
  | .struct fields => fieldLeaves fields
  | .array elems => elemLeaves 0 elems

/-- フィールドの並びの、全てのスカラ -/
def fieldLeaves : List (String × Val α) → List (Path × α)
  | [] => []
  | (n, v) :: rest => (leaves v).map (fun (p, a) => (.field n :: p, a)) ++ fieldLeaves rest

/-- 要素の並びの、全てのスカラ（`i` は、先頭の要素の添字） -/
def elemLeaves (i : Nat) : List (Val α) → List (Path × α)
  | [] => []
  | v :: rest => (leaves v).map (fun (p, a) => (.index i :: p, a)) ++ elemLeaves (i + 1) rest
end

/-- 経路の先がスカラのときの、その値 -/
def leaf? (v : Val α) (p : Path) : Option α :=
  match get? v p with
  | some (.leaf a) => some a
  | _ => none

/-! ## 定義が規則のとおりであること -/

/-- 置き換えたフィールドを読むと、置き換えた値になる -/
theorem lookup_setField_same (n : String) (v : β) : (fs : List (String × β)) → (fs.lookup n).isSome →
    (setField n v fs).lookup n = some v
  | [], h => by simp at h
  | (m, x) :: rest, h => by
    unfold setField
    by_cases e : (n == m) = true
    · simp [e, List.lookup]
    · simp only [Bool.not_eq_true] at e
      simp only [List.lookup, e] at h
      simp only [e, Bool.false_eq_true, ite_false, List.lookup]
      exact lookup_setField_same n v rest h

witness lookup_setField_same "x" 2 [("x", 1)] rfl

/-- 置き換えていないフィールドは、変わらない -/
theorem lookup_setField_other (n m : String) (v : β) (h : m ≠ n) : (fs : List (String × β)) →
    (setField n v fs).lookup m = fs.lookup m
  | [] => rfl
  | (k, x) :: rest => by
    unfold setField
    by_cases e : (n == k) = true
    · have : n = k := by simpa using e
      subst this
      have : (m == n) = false := by simpa using h
      simp [List.lookup, this]
    · simp only [Bool.not_eq_true] at e
      simp only [e, Bool.false_eq_true, ite_false, List.lookup]
      rw [lookup_setField_other n m v h rest]

witness lookup_setField_other "x" "y" 2 (by decide) [("x", 1)]

/-- 置き換えた段を読むと、置き換えた値になる -/
theorem child_setChild_same (v c new : Val α) (s : Step) (h : child? v s = some c) :
    child? (setChild v s new) s = some new := by
  cases v <;> cases s <;> simp only [child?, setChild, reduceCtorEq] at h ⊢
  · exact lookup_setField_same _ _ _ (by simp [h])
  · obtain ⟨hi, _⟩ := List.getElem?_eq_some_iff.mp h
    simp [hi]

witness child_setChild_same (.array [.leaf (1 : Nat)]) (.leaf 1) (.leaf 2) (.index 0) rfl

/-- 置き換えていない段は、変わらない -/
theorem child_setChild_other (v new : Val α) (s t : Step) (h : s ≠ t) :
    child? (setChild v s new) t = child? v t := by
  cases v <;> cases s <;> cases t <;> simp only [child?, setChild]
  · exact lookup_setField_other _ _ _ (fun e => h (by rw [e])) _
  · rename_i i j
    exact List.getElem?_set_ne (fun e => h (by rw [e]))

witness child_setChild_other (.array [.leaf (1 : Nat)]) (.leaf 2) (.index 0) (.index 1) (by decide)

/-- 書いた後に同じ経路を読むと、書いた値になる -/
theorem get_set_same : (p : Path) → (v new w : Val α) → set? v p new = some w → get? w p = some new
  | [], _, _, _, h => by simpa [set?, get?] using h.symm
  | s :: rest, v, new, w, h => by
    simp only [set?, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
    obtain ⟨c, hc, d, hd, rfl⟩ := h
    simp only [get?, child_setChild_same v c d s hc, Option.bind_some]
    exact get_set_same rest c new d hd

witness get_set_same [.index 0] (.array [.leaf (1 : Nat)]) (.leaf 2) _ rfl

/-- 書いた後に、途中で分かれる別の経路を読むと、書く前の値のままである（規則3） -/
theorem get_set_other : (p q : Path) → (v new w : Val α) → apart p q = true → set? v p new = some w →
    get? w q = get? v q
  | [], _, _, _, _, h, _ => by simp [apart] at h
  | _ :: _, [], _, _, _, h, _ => by simp [apart] at h
  | s :: p, t :: q, v, new, w, h, hs => by
    simp only [set?, Option.bind_eq_some_iff, Option.map_eq_some_iff] at hs
    obtain ⟨c, hc, d, hd, rfl⟩ := hs
    by_cases e : s = t
    · subst e
      have hp : apart p q = true := by simpa [apart] using h
      simp only [get?, child_setChild_same v c d s hc, hc, Option.bind_some]
      exact get_set_other p q c new d hp hd
    · simp only [get?, child_setChild_other v d s t e]

witness get_set_other [.index 0] [.index 1] (.array [.leaf (1 : Nat), .leaf 3]) (.leaf 2) _ rfl rfl

end CmVerify.Spec.Place
