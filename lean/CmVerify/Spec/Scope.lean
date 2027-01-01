import CmVerify.Witness

/-!
# 名前空間とネストした型の、名前の解決

次の文書に対応する。

- `docs/design/CANONICAL_SPEC.md` の6.2節 — ネストした型の正準の名前は `Outer::Inner` で、外側の型の本体の中では修飾しない名前（`Inner`）と部分的に修飾した名前（`Mid::Inner`）で、外側からは完全に修飾したパスで参照する
- 同じ節 — ネストした宣言は、enumの値のスロットを消費しない
- `docs/design/CANONICAL_SPEC.md` の10.20節と `docs/tutorials/ja/advanced/inline-asm.md` — 名前空間の中では、同じ名前空間の定数と変数を修飾せずに書ける（`K` は `hw::K` を指す）
- `docs/design/cm_grammar.md` の「型」 — 型の名前は、識別子を `::` でつないだものである

宣言は木で表し、「正準の名前から宣言を引く表」へ平らにする。
書かれた名前は、書いた場所から外側へ向かって、正準の名前を順に作って探す。
-/

namespace CmVerify.Spec.Scope

/-- 修飾した名前（`a::b::c` は `["a", "b", "c"]`） -/
abbrev Path := List String

/-- Cmのソースでの書き方 -/
def Path.text (p : Path) : String := "::".intercalate p

/-- 宣言の木（`α` は、宣言を見分ける印の型） -/
inductive Decl (α : Type) where
  /-- 名前空間 -/
  | space (name : String) (items : List (Decl α))
  /-- 型（中に、ネストした型を持つ） -/
  | type (name : String) (tag : α) (nested : List (Decl α))
  /-- 関数、定数、変数 -/
  | value (name : String) (tag : α)
  deriving Repr, Inhabited

/-- 正準の名前から宣言を引く表 -/
abbrev Table (α : Type) := List (Path × α)

mutual

/-- 1つの宣言から作る表（`at'` は、宣言を書いた場所） -/
def Decl.table (at' : Path) : Decl α → Table α
  | .space n items => Decl.tables (at' ++ [n]) items
  | .type n tag nested => (at' ++ [n], tag) :: Decl.tables (at' ++ [n]) nested
  | .value n tag => [(at' ++ [n], tag)]

/-- 宣言の並びから作る表 -/
def Decl.tables (at' : Path) : List (Decl α) → Table α
  | [] => []
  | d :: ds => d.table at' ++ Decl.tables at' ds

end

/-- 書いた場所から外側へ向かう、有効範囲の並び（`a::b` の中なら、`a::b`、`a`、トップレベルの順） -/
def scopes (at' : Path) : List Path := (List.range (at'.length + 1)).reverse.map (at'.take ·)

/-- 書かれた名前 `name` が指す宣言（`at'` は、書いた場所。有効範囲を内側から順に、名前の全体で探す） -/
def resolve (t : Table α) (at' name : Path) : Option α := (scopes at').findSome? fun s => t.lookup (s ++ name)

/-- 名前の並び `p` が、宣言か、宣言を囲む名前空間や型であるかどうか -/
def declared (t : Table α) (p : Path) : Bool := t.any fun (q, _) => p.isPrefixOf q

/--
名前の解決の、もう1つの読み方。
先頭の名前だけを有効範囲の内側から順に探し、見つかった名前空間か型の中で、残りの名前を探す（見つからなければ、外側へは戻らない）。
-/
def resolveHead (t : Table α) (at' name : Path) : Option α :=
  match name with
  | [] => none
  | h :: _ => ((scopes at').find? fun s => declared t (s ++ [h])).bind fun s => t.lookup (s ++ name)

/-- 修飾した名前を、完全に修飾した名前として読むときに指す宣言（書いた場所によらない） -/
def absolute (t : Table α) (name : Path) : Option α := if name.length ≤ 1 then none else t.lookup name

/--
読み方によらず、同じ宣言を指すかどうか。
次の3つのどの読み方をするかを決めた文書は無いので、検査には、どれでも同じ宣言を指す名前だけを使う。

- 有効範囲を内側から順に、名前の全体で探す（`resolve`）
- 先頭の名前だけを、内側から順に探す（`resolveHead`）
- 完全に修飾した名前の宣言があれば、それを先に選ぶ（`absolute`）
-/
def settled [BEq α] (t : Table α) (at' name : Path) : Bool :=
  let r := resolve t at' name
  r.isSome && r == resolveHead t at' name && ((absolute t name).isNone || absolute t name == r)

/-! ## enumの値の割り当て -/

/-- enumの本体に書くもの -/
inductive EnumItem where
  /-- ネストした型の宣言 -/
  | nested (decl : String)
  /-- メンバ（値を書かなければ、直前のメンバの次の値になる） -/
  | variant (name : String) (value : Option Int)
  deriving Repr, BEq, Inhabited

/-- メンバの値（`next` は、値を書かないメンバに割り当てる値） -/
def number (next : Int) : List EnumItem → List (String × Int)
  | [] => []
  | .nested _ :: rest => number next rest
  | .variant n v :: rest => let x := v.getD next; (n, x) :: number (x + 1) rest

/-! ## 定義の性質 -/

/-- トップレベルに書いた名前は、完全に修飾した正準の名前だけを指す -/
theorem resolve_top (t : Table α) (name : Path) : resolve t [] name = t.lookup name := by
  simp only [resolve, scopes, List.length_nil, Nat.zero_add, List.range_one, List.reverse_singleton, List.map_cons, List.map_nil, List.take_nil]
  cases h : t.lookup name <;> simp [h]

/-- 今の有効範囲にある宣言は、外側に何を宣言しても、修飾しない名前で参照できる（後から他の宣言 `u` を足しても変わらない） -/
theorem resolve_here (t u : Table α) (at' name : Path) (d : α) (h : t.lookup (at' ++ name) = some d) : resolve (t ++ u) at' name = some d := by
  simp [resolve, scopes, List.range_succ, List.lookup_append, h]

witness resolve_here [(["a", "f"], 1)] [] ["a"] ["f"] 1 rfl

/-- 内側の有効範囲に同じ並びの名前が無ければ、完全に修飾した名前は、どこから書いても、同じ宣言を指す -/
theorem resolve_full (t : Table α) (at' name : Path) (h : ∀ s ∈ scopes at', s ≠ [] → t.lookup (s ++ name) = none) :
    resolve t at' name = t.lookup name := by
  have split : ∀ ss : List Path, (∀ s ∈ ss, s ≠ [] → t.lookup (s ++ name) = none) → [] ∈ ss → ss.findSome? (fun s => t.lookup (s ++ name)) = t.lookup name := by
    intro ss
    induction ss with
    | nil => intro _ hm; cases hm
    | cons s rest ih =>
      intro hs hm
      rw [List.findSome?_cons]
      by_cases he : s = []
      · subst he
        cases hl : t.lookup name with
        | some d => simp [hl]
        | none =>
          simp only [List.nil_append, hl]
          by_cases hr : [] ∈ rest
          · rw [ih (fun s h1 h2 => hs s (List.mem_cons_of_mem _ h1) h2) hr, hl]
          · apply List.findSome?_eq_none_iff.mpr
            intro s' hs'
            exact hs s' (List.mem_cons_of_mem _ hs') (fun e => hr (e ▸ hs'))
      · rw [hs s List.mem_cons_self he]
        have hr : [] ∈ rest := by
          cases hm with
          | head => exact absurd rfl he
          | tail _ h' => exact h'
        exact ih (fun s h1 h2 => hs s (List.mem_cons_of_mem _ h1) h2) hr
  apply split _ h
  simp only [scopes, List.mem_map, List.mem_reverse, List.mem_range]
  exact ⟨0, Nat.succ_pos _, List.take_zero⟩

witness resolve_full [(["f"], 1)] ["a"] ["f"] (by decide)

/-- ネストした型の宣言を、enumの本体のどこに足しても、メンバの値は変わらない -/
theorem number_nested (next : Int) (xs ys : List EnumItem) (decl : String) : number next (xs ++ .nested decl :: ys) = number next (xs ++ ys) := by
  induction xs generalizing next with
  | nil => rfl
  | cons x xs ih => cases x <;> simp [number, ih]

end CmVerify.Spec.Scope
