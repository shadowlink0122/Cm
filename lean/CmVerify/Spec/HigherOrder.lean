/-!
# 配列とスライスの高階メソッドの意味論

固定長配列とスライスの中身を、要素の並び（Leanの `List`）で表し、関数を受け取る組み込みメソッドの戻り値を定める。
コールバックは、Leanの関数で表す（名前つきの関数、ラムダ、キャプチャつきのラムダのどれで書いても、同じ関数である）。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「メソッド一覧」（固定長配列のメソッドの表で、「スライス `T[]` でも全て使用できます」と書いている）
  - `find(fn)` は「条件を満たす最初の要素」、`findIndex(fn)` は「条件を満たす最初の位置（なければ-1）」
  - `some(fn)` は「いずれかが条件を満たすか」、`every(fn)` は「すべてが条件を満たすか」
  - `map(fn)` は「各要素を変換した新しいスライス」、`filter(fn)` は「条件を満たす要素の新しいスライス」
  - `reduce(fn, init)` は「畳み込み（引数順は関数, 初期値）」、`forEach(fn)` は「各要素に関数を適用」
  - `sortBy(cmp)` は「比較関数で並べた新しいスライス」
- 同じ文書の「高階関数メソッド」と「並べ替え・先頭末尾」（例の値）
- `docs/tutorials/ja/advanced/slices.md` の「空スライスに対する高階関数」（`map` と `filter` は空のスライス、`reduce` は初期値）
- `docs/tutorials/ja/advanced/lambda.md` の「高階関数への渡し」と「ソートのカスタム比較」（例の値と、比較の関数の戻り値の符号の向き）

仕様に明記が無く、次のように決めた（人が確認する点）。

- `map`、`filter`、`reduce`、`forEach` は、先頭の要素から順に、要素ごとに1回ずつコールバックを呼ぶ
- `filter` の結果は、元の順序を保つ
- `find` で見つからないときの値と、`some`、`every`、`find`、`findIndex`、`sortBy` がコールバックを呼ぶ回数と、`sortBy` の等しい要素の順序は、定めない
-/

namespace CmVerify.Spec.HigherOrder

/-- `map(fn)`: 各要素を変換した並び -/
def map (f : α → β) (xs : List α) : List β := xs.map f

/-- `filter(fn)`: 条件を満たす要素の並び -/
def filter (p : α → Bool) (xs : List α) : List α := xs.filter p

/-- `reduce(fn, init)`: 初期値から始めて、先頭の要素から順に畳み込んだ値 -/
def reduce (f : β → α → β) (init : β) (xs : List α) : β := xs.foldl f init

/-- `find(fn)`: 条件を満たす最初の要素（無ければ、値を定めないので `none`） -/
def find (p : α → Bool) (xs : List α) : Option α := xs.find? p

/-- `findIndex(fn)`: 条件を満たす最初の位置（無ければ `-1`） -/
def findIndex (p : α → Bool) (xs : List α) : Int := ((xs.findIdx? p).map (Int.ofNat ·)).getD (-1)

/-- `some(fn)`: どれかの要素が、条件を満たすか -/
def any (p : α → Bool) (xs : List α) : Bool := xs.any p

/-- `every(fn)`: 全ての要素が、条件を満たすか -/
def all (p : α → Bool) (xs : List α) : Bool := xs.all p

/-- `sortBy(cmp)`: `cmp(a, b)` が負なら `a` を前に、正なら `b` を前に置いた並び（`0` の組の順序は、定めない） -/
def sortBy (cmp : α → α → Int) (xs : List α) : List α := xs.mergeSort fun a b => cmp a b ≤ 0

/-- `sortBy` の結果が、1つに決まるか（`0` になる組が、同じ値だけであること） -/
def settled [BEq α] (cmp : α → α → Int) (xs : List α) : Bool := xs.all fun a => xs.all fun b => cmp a b != 0 || a == b

/-! ## メソッドの間の関係 -/

/-- `map` の結果の長さは、元と同じである -/
theorem map_length (f : α → β) (xs : List α) : (map f xs).length = xs.length := by simp [map]

/-- `map` を続けると、2つの関数を続けて適用した `map` と同じである -/
theorem map_map (g : β → γ) (f : α → β) (xs : List α) : map g (map f xs) = map (g ∘ f) xs := by simp [map]

/-- `filter` の結果の要素は、全て条件を満たす -/
theorem all_filter (p : α → Bool) (xs : List α) : all p (filter p xs) = true := by simp [all, filter]

/-- `find` は、`filter` の結果の先頭である -/
theorem find_eq_head_filter (p : α → Bool) (xs : List α) : find p xs = (filter p xs).head? := by simp [find, filter]

/-- `some` が真になるのは、`findIndex` が `-1` でないときである -/
theorem any_eq_findIndex (p : α → Bool) (xs : List α) : any p xs = (findIndex p xs != -1) := by
  unfold any findIndex
  cases h : xs.findIdx? p with
  | none =>
    have := List.findIdx?_eq_none_iff.mp h
    simp only [Option.map_none, Option.getD_none, bne_self_eq_false, List.any_eq_false]
    intro x hx; simp [this x hx]
  | some i =>
    obtain ⟨hi, hp, _⟩ := List.findIdx?_eq_some_iff_getElem.mp h
    have : xs.any p = true := List.any_eq_true.mpr ⟨xs[i], List.getElem_mem hi, hp⟩
    simp only [this, Option.map_some, Option.getD_some]
    symm; simp only [bne_iff_ne, ne_eq]; intro e; simp only [Int.ofNat_eq_natCast] at e; omega

/-- `every` は、条件を満たさない要素が無いことと同じである -/
theorem all_eq_not_any (p : α → Bool) (xs : List α) : all p xs = !any (fun x => !p x) xs := by
  simp [all, any, List.not_any_eq_all_not]

/-- 2つに分けた並びの `reduce` は、前の部分の結果を初期値にした、後ろの部分の `reduce` である -/
theorem reduce_append (f : β → α → β) (init : β) (xs ys : List α) : reduce f init (xs ++ ys) = reduce f (reduce f init xs) ys := by
  simp [reduce]

/-- `sortBy` の結果は、元の要素の並べ替えである -/
theorem sortBy_perm (cmp : α → α → Int) (xs : List α) : (sortBy cmp xs).Perm xs := List.mergeSort_perm xs _

end CmVerify.Spec.HigherOrder
