import CmVerify.Attr
import CmVerify.Witness

/-!
# 固定長の配列からスライスへの変換の意味論

固定長の配列（`T[N]`）の値を、スライス型（`T[]`）が期待される場所へ書いたときにできるスライスの中身と、変換の後で配列とスライスを別々に書き換えたときの両方の中身を書く。
配列とスライスの値は、要素の並び（Leanの `List`）で表す。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/slices.md` の「スライスの作成」
  - 「固定長配列から変換（要素はコピーされる）」（`int[5] arr = [1, 2, 3, 4, 5]; int[] zs = arr;` の注釈）
  - 「リテラルで初期化」（`int[] ys = [1, 2, 3];` の注釈）
- `docs/tutorials/ja/advanced/slices.md` の「固定長配列をスライス引数へ渡す」
  - 「固定長配列は、スライス型（`T[]`）のパラメータへそのまま渡せます。」
  - 「渡す際に配列の内容がヒープ上のスライスへコピーされるため、呼び出し先での`push`や要素代入は呼び出し元の配列へは反映されません。」
  - 例: `int[3] fixed = [1, 2, 3];` を `int sum(int[] xs)` へ渡した `sum(fixed)` は `6` である
- `docs/tutorials/ja/advanced/slices.md` の「要素のアクセスと書き込み」と「スライス専用メソッド」
  - `xs[1] = 99;` は「書き込み」である
  - `.push(v)` は「末尾に要素を追加」する
- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」
  - 「固定長配列をスライス変種（`int[]`）へ格納すると自動でスライスへ実体化されます」
- `docs/design/CANONICAL_SPEC.md` の10.9節
  - 「リテラルだけから成る配列リテラル（`[1, 3000000000]`）は、他の実引数で決まった束縛を期待型として推論される」
- `docs/design/CANONICAL_SPEC.md` には、固定長の配列からスライスへの変換そのものを定めた節が無い

規則は次のとおりである。

1. 固定長の配列の値を、スライス型が期待される場所へ書くと、配列と同じ長さで、同じ要素を同じ順に持つスライスになる
2. 変換は要素の複製であり、変換の後の配列とスライスは、互いに影響しない
   - 変換の後で配列の要素を書き換えても、スライスの中身は変わらない
   - 変換の後でスライスの要素を書き換えたり、`push` したりしても、配列の中身は変わらない
3. スライスの要素への代入は、その位置の要素だけを置き換え、`push` は、末尾に要素を1つ足す

仕様に明記が無く、次のように決めた（人が確認する点）。

- 変換が起こる場所
  - チュートリアルが変換を書いているのは、宣言の初期化（`int[] zs = arr;`）、スライス型のパラメータ、ユニオンのスライスの変種への格納だけである
  - それ以外の場所（代入、`return`、構造体のフィールド、`push` の実引数など）で、コンパイラが固定長の配列を受理したときの結果は、規則1と規則2と同じとした
- 同じ配列を2回変換したときの2つのスライス
  - 変換のたびに要素が複製されるので、2つのスライスも互いに影響しないとした
- スライス型が期待される場所へ直接書いた配列リテラル
  - 「リテラルで初期化」と同じく、書いた要素を同じ順に持ち、長さが要素の数のスライスになるとした（要素の並びを配列とみなして、規則1を当てはめる）
- 要素の型
  - チュートリアルの例は `int` だけだが、「スライス型（`T[]`）」と書いているので、要素の型によらず同じ規則とした
- 変換の前に配列へ書いた値
  - 変換は、変換する時点の配列の中身を複製するとした（変換の前の書き換えは、スライスに現れる）
- 範囲の外の添字への代入、長さ0の配列、配列の配列からスライスのスライスへの変換は、規則を定めた文が無いので、扱わない
-/

namespace CmVerify.Spec.SliceCopy

/-- 固定長の配列を変換したスライスの中身（規則1。配列と同じ長さで、同じ要素を同じ順に持つ） -/
@[cm_spec] def convert (array : List α) : List α := array

/-- スライスの `len()` の値（要素の数） -/
@[cm_spec] def len (slice : List α) : Nat := slice.length

/-- 要素への代入 `xs[i] = v` の後の中身（添字が範囲の中のときだけに使う） -/
@[cm_spec] def write (xs : List α) (i : Nat) (v : α) : List α := xs.set i v

/-- `s.push(v)` の後の中身（末尾に1つ足す） -/
@[cm_spec] def push (slice : List α) (v : α) : List α := slice ++ [v]

/-- 並びの `k` 番目だけを `f` で置き換える（`k` が範囲の外なら何も変えない） -/
@[cm_spec] def onNth (k : Nat) (f : β → β) : List β → List β
  | [] => []
  | x :: xs =>
    match k with
    | 0 => f x :: xs
    | k + 1 => x :: onNth k f xs

/-- 配列1つと、その配列から変換して作ったスライスの並び -/
structure State (α : Type) where
  /-- 配列の中身 -/
  array : List α
  /-- 変換して作ったスライスの中身（作った順） -/
  slices : List (List α)
  deriving Repr, BEq, Inhabited

/-- 状態を変える操作 -/
inductive Step (α : Type) where
  /-- 配列をスライスへ変換して、新しいスライスを作る -/
  | convert
  /-- 配列の要素への代入 `a[i] = v` -/
  | writeArray (i : Nat) (v : α)
  /-- `k` 番目のスライスの要素への代入 `s[i] = v` -/
  | writeSlice (k i : Nat) (v : α)
  /-- `k` 番目のスライスへの `push(v)` -/
  | pushSlice (k : Nat) (v : α)
  deriving Repr, BEq, Inhabited

/--
操作を1つ行った後の状態（規則2）。

- 変換は、その時点の配列の中身を複製して、スライスを1つ足す
- 配列への代入は、配列だけを変える
- スライスへの代入と `push` は、そのスライスだけを変える
-/
@[cm_spec] def step (s : State α) : Step α → State α
  | .convert => { s with slices := s.slices ++ [convert s.array] }
  | .writeArray i v => { s with array := write s.array i v }
  | .writeSlice k i v => { s with slices := onNth k (write · i v) s.slices }
  | .pushSlice k v => { s with slices := onNth k (push · v) s.slices }

/-- 最初の状態（スライスは、まだ無い） -/
@[cm_spec] def start (array : List α) : State α := { array, slices := [] }

/-- 操作を順に行った後の状態 -/
@[cm_spec] def run (array : List α) (steps : List (Step α)) : State α := steps.foldl step (start array)

/-- 変換したスライスの長さは、配列の長さと同じである -/
theorem len_convert (array : List α) : len (convert array) = array.length := rfl

/-- 変換したスライスの各位置の要素は、配列の同じ位置の要素である -/
theorem get_convert (array : List α) (i : Nat) : (convert array)[i]? = array[i]? := rfl

/-- `push` は、長さを1つ増やす -/
theorem len_push (slice : List α) (v : α) : len (push slice v) = len slice + 1 := by
  simp [len, push]

/-- 要素への代入は、長さを変えない -/
theorem len_write (xs : List α) (i : Nat) (v : α) : len (write xs i v) = len xs := by
  simp [len, write]

/-- 配列への代入は、変換して作ったスライスを変えない -/
theorem writeArray_slices (s : State α) (i : Nat) (v : α) : (step s (.writeArray i v)).slices = s.slices := rfl

/-- スライスの要素への代入は、配列を変えない -/
theorem writeSlice_array (s : State α) (k i : Nat) (v : α) : (step s (.writeSlice k i v)).array = s.array := rfl

/-- スライスへの `push` は、配列を変えない -/
theorem pushSlice_array (s : State α) (k : Nat) (v : α) : (step s (.pushSlice k v)).array = s.array := rfl

/-- 変換は、配列を変えない -/
theorem convert_array (s : State α) : (step s .convert).array = s.array := rfl

/-- `k` 番目だけを置き換えても、他の位置の値は変わらない -/
theorem onNth_other (f : β → β) (xs : List β) (k j : Nat) (h : j ≠ k) : (onNth k f xs)[j]? = xs[j]? := by
  induction xs generalizing k j with
  | nil => simp [onNth]
  | cons x xs ih =>
    cases k with
    | zero =>
      cases j with
      | zero => exact absurd rfl h
      | succ j => rfl
    | succ k =>
      cases j with
      | zero => rfl
      | succ j =>
        have hne : j ≠ k := fun e => h (by rw [e])
        simpa [onNth] using ih k j hne

witness onNth_other (· + 1) [1, 2] 0 1 (by decide)

/-- スライスの要素への代入は、他のスライスを変えない -/
theorem writeSlice_other (s : State α) (k i j : Nat) (v : α) (h : j ≠ k) :
    (step s (.writeSlice k i v)).slices[j]? = s.slices[j]? :=
  onNth_other _ _ _ _ h

witness writeSlice_other ⟨[1], [[1], [2]]⟩ 0 0 1 5 (by decide)

/-- スライスへの `push` は、他のスライスを変えない -/
theorem pushSlice_other (s : State α) (k j : Nat) (v : α) (h : j ≠ k) :
    (step s (.pushSlice k v)).slices[j]? = s.slices[j]? :=
  onNth_other _ _ _ _ h

witness pushSlice_other ⟨[1], [[1], [2]]⟩ 0 1 5 (by decide)

end CmVerify.Spec.SliceCopy
