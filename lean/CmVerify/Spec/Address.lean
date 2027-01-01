import CmVerify.Attr
import CmVerify.Witness

/-!
# アドレスの取得の意味論

記憶域を「名前の付いた場所の並び」で表し、場所を番号で指す。
場所には、値か、別の場所を指すポインタが入る。
`&x` は「場所 `x` を指すポインタ」であり、ポインタ越しの読み書きは、指す場所への直接の読み書きと同じである。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/pointers.md` の「アドレス演算子」
  - 「`&`演算子で変数のアドレスを取得します。」
  - 「`&x` は仮引数 `x` 自身の場所を指し、そのポインタを通した書き込みは `x` を書き換えます（呼び出し側の変数は変わりません）。」
- 同じ文書の「デリファレンス」（`*p` で読むと `x` の値になり、`*p = 20;` の後の `x` は `20` になる）
- 同じ文書の「ポインタへのポインタ」と「実装状況」（フィールドのポインタ `&p.x`、二重のポインタ `int**`）
- `docs/tutorials/ja/types/lifetimes.md` の「ローカル変数のアドレスのreturn」（グローバル変数、`static` 変数、`self` のフィールド、ポインタ経由の場所のアドレスは、関数の外にある記憶域を指す）
- `docs/tutorials/ja/types/ownership.md` の「借用の制限」（ポインタで参照中の変数への代入は禁止）
- `docs/design/CANONICAL_SPEC.md` の10.19節（グローバル変数、要素、フィールドのアドレスを書いた、グローバル変数の初期化子）

規則は次のとおりである。

1. `&x` は場所 `x` を指す（場所の値を複製しない）
2. ポインタ越しに読むと、場所の今の値が読める（場所へ直接書いた値も読める）
3. ポインタ越しに書くと、その場所の値だけが変わる
4. 2つのポインタは、同じ場所を指すときだけ等しい（`CmVerify/Spec/Variant.lean` の規則5と同じ）

構造体と配列は、アドレスを取るフィールドと要素を、それぞれ1つの場所として並べる。
全体のアドレスを取るときは、全体を1つの場所として並べる。

次の場合は、この定義では値を定めない（結果を `none` にする）。

- 記憶域に無い場所と、ポインタでない場所のデリファレンス
- 寿命の切れた場所（この定義の記憶域は、場所が増えも減りもしない）
- アドレスそのものの値と、ポインタの大小
-/

namespace CmVerify.Spec.Address

/-- 場所に入っているもの -/
inductive Cell (α : Type) where
  | value (v : α)
  /-- 場所の番号を指すポインタ -/
  | ref (x : Nat)
  deriving Repr, BEq, Inhabited

/-- 記憶域（場所の並び） -/
abbrev Memory (α : Type) := List (Cell α)

/-- 1つの読み書き（`x`、`y`、`p`、`q` は場所の番号で、`depth` は `*` の数） -/
inductive Step (α : Type) where
  /-- 直接読む（`x`） -/
  | read (x : Nat)
  /-- 直接書く（`x = v;`） -/
  | write (x : Nat) (v : α)
  /-- `depth` 個の `*` を付けたポインタの先へ、アドレスを入れる（`depth` が `0` なら `p = &x;`、`1` なら `*p = &x;`） -/
  | point (p depth x : Nat)
  /-- ポインタ越しに読む（`*p`、`**p`） -/
  | load (p depth : Nat)
  /-- ポインタ越しに書く（`*p = v;`、`**p = v;`） -/
  | store (p depth : Nat) (v : α)
  /-- 2つのポインタを比べる（`p == q`） -/
  | same (p q : Nat)
  deriving Repr, BEq, Inhabited

/-- 読んだもの -/
inductive Seen (α : Type) where
  | value (v : α)
  | equal (b : Bool)
  deriving Repr, BEq, Inhabited

/-- 場所 `x` から、ポインタを `depth` 回たどった先の場所 -/
def follow (m : Memory α) (x : Nat) : Nat → Option Nat
  | 0 => if x < m.length then some x else none
  | d + 1 =>
    match m[x]? with
    | some (.ref y) => follow m y d
    | _ => none

/-- 場所の値を読む -/
def readAt (m : Memory α) (x : Nat) : Option (Seen α) :=
  match m[x]? with
  | some (.value v) => some (.value v)
  | _ => none

/-- 1つの読み書きを行った後の記憶域と、読んだもの -/
def step (m : Memory α) : Step α → Option (Memory α × List (Seen α))
  | .read x => (readAt m x).map fun s => (m, [s])
  | .write x v => if x < m.length then some (m.set x (.value v), []) else none
  | .point p d x => if x < m.length then (follow m p d).map fun t => (m.set t (.ref x), []) else none
  | .load p d => ((follow m p d).bind (readAt m)).map fun s => (m, [s])
  | .store p d v => (follow m p d).map fun t => (m.set t (.value v), [])
  | .same p q =>
    match m[p]?, m[q]? with
    | some (.ref x), some (.ref y) => some (m, [.equal (x == y)])
    | _, _ => none

/-- 読み書きの列を行った後の記憶域と、途中で読んだものの並び -/
def run (m : Memory α) : List (Step α) → Option (Memory α × List (Seen α))
  | [] => some (m, [])
  | s :: rest => do
    let (m1, a) ← step m s
    let (m2, b) ← run m1 rest
    pure (m2, a ++ b)

/--
借用の規則に合う列かどうか。
`whole x` が真の場所（変数の全体）へは、そのアドレスを取った後で、直接書けない。
フィールドと要素のアドレスの取得は、借用として扱わない（`ownership.md` の規則は、変数についての規則である）。
-/
def permitted (whole : Nat → Bool) : List (Step α) → Bool
  | [] => true
  | .point _ _ x :: rest => !(whole x && rest.any fun | .write y _ => y == x | _ => false) && permitted whole rest
  | _ :: rest => permitted whole rest

/-- `p` が `x` を指すとき、ポインタ越しに読んだ値は、`x` を直接読んだ値と同じである -/
theorem load_eq_read (m : Memory α) (p x : Nat) (hp : m[p]? = some (.ref x)) (hx : x < m.length) :
    step m (.load p 1) = step m (.read x) := by
  simp [step, follow, hp, hx]

witness load_eq_read [.ref 1, .value (7 : Nat)] 0 1 rfl (by decide)

/-- `p` が `x` を指すとき、ポインタ越しに書いた後の記憶域は、`x` へ直接書いた後の記憶域と同じである -/
theorem store_eq_write (m : Memory α) (p x : Nat) (v : α) (hp : m[p]? = some (.ref x)) (hx : x < m.length) :
    step m (.store p 1 v) = step m (.write x v) := by
  simp [step, follow, hp, hx]

witness store_eq_write [.ref 1, .value (7 : Nat)] 0 1 9 rfl (by decide)

/-- 場所 `x` への書き込みは、別の場所の値を変えない -/
theorem write_other (m m' : Memory α) (x y : Nat) (v : α) (s : List (Seen α)) (h : step m (.write x v) = some (m', s)) (hy : x ≠ y) :
    m'[y]? = m[y]? := by
  simp only [step] at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at h
    rw [← h.1, List.getElem?_set_ne hy]
  · exact absurd h (by simp)

witness write_other [.value (7 : Nat), .value 8] [.value 9, .value 8] 0 1 9 [] rfl (by decide)

end CmVerify.Spec.Address
