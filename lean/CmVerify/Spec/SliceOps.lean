import CmVerify.Spec.Bounds
import CmVerify.Spec.Index

/-!
# スライスと固定長配列の組み込みメソッドの意味論

スライスと固定長配列の中身を、要素の並び（Leanの `List`）で表し、関数を受け取らない組み込みメソッドの戻り値と、呼び出した後の中身を定める。
要素の型は型の引数 `α` で持ち、要素の等しさ、大小、ゼロ値は `Elem` で渡す。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「メソッド一覧」（固定長配列のメソッドの表で、「スライス `T[]` でも全て使用できます」と書いている）
  - `size()`、`len()`、`length()` は「要素数」、`dim()` は「次元数（多次元配列用）」
  - `indexOf(v)` は「最初に一致する位置（なければ-1）」、`includes(v)` と `contains(v)` は「要素が含まれるか」
  - `sort()` は「昇順に並べた新しいスライス」、`reverse()` は「逆順の新しいスライス」
  - `first()` と `last()` は「先頭 / 末尾の要素」、`arr[a:b]` は「部分スライス」
- 同じ文書の「検索メソッド」と「並べ替え・先頭末尾」（例の値と、「元の配列は不変」）
- `docs/tutorials/ja/advanced/slices.md` の「部分スライス」（値は `Spec/Index.lean` の `slicePart` で求める）
- 同じ文書の「スライス専用メソッド」
  - `push(v)` は「末尾に要素を追加」、`pop()` は「末尾の要素を取り出して削除」
  - `remove(i)` と `delete(i)` は「位置iの要素を削除」、`clear()` は「全要素を削除」、`cap()` と `capacity()` は「確保済み容量」
- 同じ文書の「範囲外アクセスの既定挙動」
  - 「空スライスの `pop()`/`first()`/`last()` は `0` を返し、長さは変わりません」
  - 「`remove(i)`/`delete(i)` に範囲外・負の添字を渡しても何も起こりません」
  - `string` の要素の、空のスライスの `pop()`、`first()`、`last()` の値は、規約の対象外である

仕様に明記が無く、次のように決めた（人が確認する点）。

- 要素の大小は、同じ型の値の `<` と同じにした（`bool` は、数値にした値の順で、`false` を `true` より前に置く）
- `indexOf`、`includes`、`contains` の一致は、同じ型の値の `==` と同じにした（浮動小数の `NaN` と、`0.0` と `-0.0` の組は扱わない）
- `sort()` と `reverse()` が返す「新しいスライス」は、元と領域を共有しないとした
- `cap()` と `capacity()` の値は定めず、「確保済み容量」なので、要素の数以上であることだけを定めた
-/

namespace CmVerify.Spec.SliceOps

/-- 要素の型ごとに違う、メソッドの結果を決めるもの -/
structure Elem (α : Type) where
  /-- 2つの値が等しいか -/
  eq : α → α → Bool
  /-- 左の値が、右の値より前に並ぶか -/
  lt : α → α → Bool
  /-- 空のスライスの `pop()`、`first()`、`last()` が返す値（文書が定めていない型では `none`） -/
  zero : Option α

/-- 配列とスライスの型の形（次元の数を決めるのに要る区別だけを持つ） -/
inductive Shape where
  | elem
  | array (n : Nat) (inner : Shape)
  | slice (inner : Shape)
  deriving Repr, BEq, Inhabited

/-- `dim()` の値（要素が配列かスライスなら、その分も数える） -/
def dim : Shape → Nat
  | .elem => 0
  | .array _ s | .slice s => dim s + 1

/-- 最初に一致する位置（無ければ `-1`） -/
def indexOf (e : Elem α) (xs : List α) (v : α) : Int := ((xs.findIdx? (e.eq · v)).map (Int.ofNat ·)).getD (-1)

/-- 一致する要素が含まれるか -/
def includes (e : Elem α) (xs : List α) (v : α) : Bool := xs.any (e.eq · v)

/-- 昇順に並べた並び -/
def sort (e : Elem α) (xs : List α) : List α := xs.mergeSort fun a b => !e.lt b a

/-- メソッドの呼び出し -/
inductive Call (α : Type) where
  | size
  | indexOf (v : α)
  | includes (v : α)
  | sort
  | reverse
  | first
  | last
  /-- `xs[a:b]`（省いた端は `none`） -/
  | part (a b : Option Int)
  | push (v : α)
  | pop
  | remove (i : Int)
  | clear
  /-- `cap()` が要素の数以上か -/
  | roomy
  /-- 全ての要素を、添字の順に読む -/
  | all
  deriving Repr, BEq, Inhabited

/-- 呼び出しの結果 -/
inductive Seen (α : Type) where
  | num (n : Int)
  | flag (b : Bool)
  | value (v : α)
  | list (vs : List α)
  /-- 戻り値が無い -/
  | unit
  deriving Repr, BEq, Inhabited

/-- 呼び出しを1つ行った後の中身と、結果（文書が値を定めていない場合は `none`） -/
def step (e : Elem α) (xs : List α) : Call α → Option (List α × Seen α)
  | .size => some (xs, .num xs.length)
  | .indexOf v => some (xs, .num (indexOf e xs v))
  | .includes v => some (xs, .flag (includes e xs v))
  | .sort => some (xs, .list (sort e xs))
  | .reverse => some (xs, .list xs.reverse)
  | .first => (xs.head?.or e.zero).map fun v => (xs, .value v)
  | .last => (xs.getLast?.or e.zero).map fun v => (xs, .value v)
  | .part a b => (Index.slicePart xs a b).map fun ys => (xs, .list ys)
  | .push v => some (xs ++ [v], .unit)
  | .pop => (xs.getLast?.or e.zero).map fun v => (xs.dropLast, .value v)
  | .remove i => some (Bounds.remove xs i, .unit)
  | .clear => some ([], .unit)
  | .roomy => some (xs, .flag true)
  | .all => some (xs, .list xs)

/-- 呼び出しの列を順に行った後の中身と、それぞれの結果 -/
def run (e : Elem α) (xs : List α) : List (Call α) → Option (List α × List (Seen α))
  | [] => some (xs, [])
  | c :: rest => do
    let (ys, seen) ← step e xs c
    let (zs, more) ← run e ys rest
    return (zs, seen :: more)

/-- `sort()` の結果は、元の要素の並べ替えである -/
theorem sort_perm (e : Elem α) (xs : List α) : (sort e xs).Perm xs := List.mergeSort_perm xs _

/-- `sort()` の結果の長さは、元と同じである -/
theorem sort_length (e : Elem α) (xs : List α) : (sort e xs).length = xs.length := (sort_perm e xs).length_eq

/-- `push` の直後の `pop` は、足した値を返して、元の中身に戻す -/
theorem pop_push (e : Elem α) (xs : List α) (v : α) : step e (xs ++ [v]) .pop = some (xs, .value v) := by
  simp [step]

/-- 逆順の逆順は、元の並びである -/
theorem reverse_twice (xs : List α) : xs.reverse.reverse = xs := by simp

end CmVerify.Spec.SliceOps
