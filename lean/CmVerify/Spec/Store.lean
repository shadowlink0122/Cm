import CmVerify.Attr
import CmVerify.Witness

/-!
# スライスへの格納と取り出しの意味論

スライスの中身を、要素の並び（Leanの `List`）で表し、`push`、添字による書き込みと読み出し、`pop`、`first`、`last`、`len` の列を実行した後の、スライスの中身と読んだ値を定める。
要素の型は型の引数 `α` で持ち、どの操作も、要素の値そのものを変えない（入れた値が、同じ位置から、同じ値で出てくる）。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/slices.md` の「スライスの作成」と「要素のアクセスと書き込み」
  - 空のスライス `[]` から始めて `push` する形と、リテラル `[1, 2, 3]` で初期化する形
  - `int a = xs[0];` は「読み出し」、`xs[1] = 99;` は「書き込み」である（例の出力は `x1=99`）
- `docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」
  - `.push(v)` は「末尾に要素を追加」し、`.pop()` は「末尾の要素を取り出して削除」する（`[10, 20, 30]` の `pop()` は `30`）
  - 「要素型は任意です（プリミティブ・string・構造体・ユニオン型・ペイロード付きenum・固定長配列・インターフェース・ネストしたスライス `T[][]`）。」
- `docs/tutorials/ja/basics/arrays.md` のメソッド一覧
  - `.first()` と `.last()` は、「先頭 / 末尾の要素」を `T` で返す
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 初期化子の無いスライスは「空スライス（長さ0）になる」

規則は次のとおりである。

1. `push` は、末尾に要素を1つ足し、前からある要素を変えない
2. 添字による書き込みは、その位置の要素だけを置き換える
3. 添字による読み出し、`first`、`last`、`len` は、スライスの中身を変えない
4. `pop` は、末尾の要素を返して取り除き、残りの要素を変えない

次の場合は、この定義では値を定めない（結果を `none` にする）。

- 添字が範囲の外にある読み出しと書き込み、空のスライスの `pop`、`first`、`last`（文書に規則はあるが、別の検証項目が扱う）
-/

namespace CmVerify.Spec.Store

/-- スライスへの操作（添字は `0` から数える） -/
inductive Op (α : Type) where
  /-- 末尾に足す（`xs.push(v)`） -/
  | push (v : α)
  /-- 添字の位置を置き換える（`xs[i] = v`） -/
  | write (i : Nat) (v : α)
  /-- 添字の位置を読む（`xs[i]`） -/
  | read (i : Nat)
  /-- 末尾を取り出して取り除く（`xs.pop()`） -/
  | pop
  /-- 先頭を読む（`xs.first()`） -/
  | first
  /-- 末尾を読む（`xs.last()`） -/
  | last
  /-- 要素の数を読む（`xs.len()`） -/
  | len
  /-- 長さと全ての要素を順に読む -/
  | all
  deriving Repr, BEq, Inhabited

/-- 操作で読んだもの -/
inductive Seen (α : Type) where
  | value (v : α)
  | size (n : Nat)
  | whole (vs : List α)
  deriving Repr, BEq, Inhabited

/-- 操作を1つ行った後の中身と、読んだもの（値を定めない場合は `none`） -/
@[cm_spec] def step (xs : List α) : Op α → Option (List α × List (Seen α))
  | .push v => some (xs ++ [v], [])
  | .write i v => if i < xs.length then some (xs.set i v, []) else none
  | .read i => xs[i]?.map fun v => (xs, [.value v])
  | .pop => xs.getLast?.map fun v => (xs.dropLast, [.value v])
  | .first => xs.head?.map fun v => (xs, [.value v])
  | .last => xs.getLast?.map fun v => (xs, [.value v])
  | .len => some (xs, [.size xs.length])
  | .all => some (xs, [.whole xs])

/-- 操作の列を順に行った後の中身と、読んだものの並び -/
@[cm_spec] def run (xs : List α) : List (Op α) → Option (List α × List (Seen α))
  | [] => some (xs, [])
  | op :: rest => do
    let (ys, seen) ← step xs op
    let (zs, more) ← run ys rest
    return (zs, seen ++ more)

/-- 書いた位置を読むと、書いた値になる -/
theorem read_write_same (xs : List α) (i : Nat) (v : α) (h : i < xs.length) : (xs.set i v)[i]? = some v := by
  simp [h]

witness read_write_same [1, 2] 0 5 (by decide)

/-- 書いた位置の他を読むと、書く前の値になる -/
theorem read_write_other (xs : List α) (i j : Nat) (v : α) (h : i ≠ j) : (xs.set i v)[j]? = xs[j]? := by
  simp [h]

witness read_write_other [1, 2] 0 1 5 (by decide)

/-- `push` の後も、前からある要素は変わらない -/
theorem read_push_old (xs : List α) (i : Nat) (v : α) (h : i < xs.length) : (xs ++ [v])[i]? = xs[i]? :=
  List.getElem?_append_left h

witness read_push_old [1, 2] 0 5 (by decide)

/-- `push` した値は、元の長さの位置から読める -/
theorem read_push_new (xs : List α) (v : α) : (xs ++ [v])[xs.length]? = some v := by simp

/-- `push` の直後の `pop` は、足した値を返して、元の中身に戻す -/
theorem pop_push (xs : List α) (v : α) : step (xs ++ [v]) .pop = some (xs, [.value v]) := by
  simp [step]

/-- 書き込みは、長さを変えない -/
theorem len_write (xs : List α) (i : Nat) (v : α) : (xs.set i v).length = xs.length := by simp

/-- 要素の値を写す関数 `f` は、添字による書き込みと交換する（書き込みは、要素の値によって動きを変えない） -/
theorem set_map (f : α → β) (xs : List α) (i : Nat) (v : α) : (xs.set i v).map f = (xs.map f).set i (f v) := by
  simp [List.map_set]

end CmVerify.Spec.Store
