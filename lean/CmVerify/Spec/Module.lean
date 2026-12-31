import CmVerify.Witness

/-!
# モジュールの取り込みで使える名前と、呼び出しの値

次の文書に対応する。

- `docs/tutorials/ja/basics/modules.md` の「相対パスのインポート」「ワイルドカードインポート」「エイリアスインポート」「選択的インポート」 — 書き方ごとに、取り込んだ側で使える名前
- 同じ文書の「エクスポート」と「未エクスポートのシンボル」 — `export` を付けた関数だけを、ほかのファイルから使える
- 同じ文書の「同名シンボルの多重import」 — 別名を付けると、別名のほうが公開する名前になる
- `docs/architecture/modules/visibility-and-dedup.md` の「同一ファイルの重複排除」 — 同じファイルを何度取り込んでも、中身は1つだけである（状態を共有する）

| 書き方 | 使える名前 |
|---|---|
| `import ./shop;` | `shop::area` と `area` |
| `import ./shop as s;` | `s::area` |
| `import ./shop::*;` | `area` |
| `import ./shop::{area, code as shop_code};` | `area` と `shop_code` |

関数の本体に書いた名前は、その本体を書いたファイルの宣言と、そのファイルが取り込んだものだけを指す。
-/

namespace CmVerify.Spec.Module

/-- `import` の書き方 -/
inductive Form where
  /-- `import ./shop;` -/
  | whole
  /-- `import ./shop as s;` -/
  | renamed (alias : String)
  /-- `import ./shop::*;` -/
  | star
  /-- `import ./shop::{x, y as z};`（元の名前と、使う名前の組） -/
  | chosen (items : List (String × String))
  deriving Repr, BEq, Inhabited

/-- 関数1つ。値は、`引数 * factor` と、このファイルの関数を呼んだ回数と、中で呼ぶ関数の値の和である -/
structure Func where
  name : String
  exported : Bool
  factor : Int
  /-- 中で呼ぶ関数（書いた名前。修飾を含む） -/
  calls : List String := []
  deriving Repr, BEq, Inhabited

/-- 1つのファイル（`path` は、拡張子を除いた相対パス） -/
structure File where
  path : String
  /-- 取り込むファイルと、書き方 -/
  imports : List (String × Form) := []
  funcs : List Func
  deriving Repr, BEq, Inhabited

/-- `import ./dir/shop;` で付く名前空間の名前（パスの最後の部分） -/
def spaceOf (path : String) : String := (path.splitOn "/").getLast?.getD path

/-- `path` のファイルが公開する名前 `names` を、`form` の書き方で取り込んだときに、使える名前と元の名前の組 -/
def visible (form : Form) (path : String) (names : List String) : List (String × String) :=
  match form with
  | .whole => names.map (fun n => (s!"{spaceOf path}::{n}", n)) ++ names.map fun n => (n, n)
  | .renamed a => names.map fun n => (s!"{a}::{n}", n)
  | .star => names.map fun n => (n, n)
  | .chosen items => (items.filter fun (n, _) => names.contains n).map fun (n, shown) => (shown, n)

/-- ファイルが公開する関数の名前 -/
def File.exports (u : File) : List String := (u.funcs.filter (·.exported)).map (·.name)

/-- 関数を指す組（ファイルのパスと、関数の名前） -/
abbrev Target := String × String

/-- ファイル `u` の中に書いた名前 `name` が指しうる関数の全て -/
def candidates (files : List File) (u : File) (name : String) : List Target :=
  (u.funcs.filter (·.name == name)).map (fun f => (u.path, f.name)) ++ u.imports.flatMap fun (path, form) =>
    match files.find? (·.path == path) with
    | some v => ((visible form path v.exports).filter (·.1 == name)).map fun (_, n) => (path, n)
    | none => []

/-- 書いた名前が指す関数（指しうる関数が1つに決まらなければ `none`） -/
def resolve (files : List File) (u : File) (name : String) : Option Target :=
  match candidates files u name with
  | c :: cs => if cs.all (· == c) then some c else none
  | [] => none

/-- ファイルごとの、関数を呼んだ回数（どこから呼んでも、1つのファイルの回数は1つだけである） -/
abbrev Counts := List (String × Int)

/-- 回数を1つ増やして、増やした後の回数を返す -/
def bump (path : String) (s : Counts) : Int × Counts :=
  let n := (s.lookup path).getD 0 + 1
  (n, (path, n) :: s.filter (·.1 != path))

/-- 関数 `target` を、引数 `x` で呼んだときの値（`fuel` は、呼び出しの深さの上限） -/
def call (files : List File) : Nat → Target → Int → StateT Counts Option Int
  | 0, _, _ => failure
  | fuel + 1, target, x => do
    let u ← files.find? (·.path == target.1)
    let f ← u.funcs.find? (·.name == target.2)
    let n ← modifyGet (bump u.path)
    let parts ← f.calls.mapM fun c => do call files fuel (← resolve files u c) x
    pure (x * f.factor + n + parts.sum)

/-! ## 定義の性質 -/

/-- 取り込んで使えるようになるのは、公開した名前だけである -/
theorem visible_subset (form : Form) (path : String) (names : List String) (p : String × String) (h : p ∈ visible form path names) : p.2 ∈ names := by
  cases form <;> simp only [visible, List.mem_append, List.mem_map, List.mem_filter] at h
  · rcases h with ⟨m, hm, rfl⟩ | ⟨m, hm, rfl⟩ <;> exact hm
  · obtain ⟨m, hm, rfl⟩ := h; exact hm
  · obtain ⟨m, hm, rfl⟩ := h; exact hm
  · obtain ⟨⟨m, s⟩, ⟨_, hm⟩, rfl⟩ := h; simpa using hm

witness visible_subset .star "shop" ["area"] ("area", "area") (by simp [visible])

/-- 選んで取り込むと、使える名前は、選んだ数より多くならない -/
theorem chosen_at_most (items : List (String × String)) (path : String) (names : List String) :
    (visible (.chosen items) path names).length ≤ items.length := by
  simp only [visible, List.length_map]
  exact List.length_filter_le _ _

/-- 書いた名前が指す関数は、指しうる関数の1つである -/
theorem resolve_mem (files : List File) (u : File) (name : String) (c : Target) (h : resolve files u name = some c) : c ∈ candidates files u name := by
  unfold resolve at h
  split at h
  · rename_i d ds e
    split at h
    · cases h; rw [e]; exact List.mem_cons_self
    · cases h
  · cases h

/-- 書いた名前が、ほかのファイルの関数を指すなら、それは公開した関数である（公開していない関数は、どの書き方で取り込んでも呼べない） -/
theorem resolve_exported (files : List File) (u : File) (name : String) (c : Target) (h : resolve files u name = some c) (other : c.1 ≠ u.path) :
    ∃ v ∈ files, v.path = c.1 ∧ c.2 ∈ v.exports := by
  have mem := resolve_mem files u name c h
  simp only [candidates, List.mem_append, List.mem_map, List.mem_filter, List.mem_flatMap] at mem
  rcases mem with ⟨f, _, rfl⟩ | ⟨⟨path, form⟩, _, hm⟩
  · exact absurd rfl other
  · split at hm
    · rename_i v hv
      simp only [List.mem_map, List.mem_filter] at hm
      obtain ⟨p, ⟨hp, _⟩, rfl⟩ := hm
      exact ⟨v, List.mem_of_find?_eq_some hv, by simpa using List.find?_some hv, visible_subset form path v.exports p hp⟩
    · simp at hm

/-- 説明に使う2つのファイル（`shop` は、`area` だけを公開する） -/
def sample : List File := [
  { path := "main", imports := [("shop", .star)], funcs := [] },
  { path := "shop", funcs := [{ name := "area", exported := true, factor := 2, calls := ["inner"] }, { name := "inner", exported := false, factor := 3 }] } ]

witness resolve_mem sample sample[0]! "area" ("shop", "area") (by rfl)
witness resolve_exported sample sample[0]! "area" ("shop", "area") (by rfl) (by decide)

end CmVerify.Spec.Module
