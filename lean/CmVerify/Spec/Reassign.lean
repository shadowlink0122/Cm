import CmVerify.Attr
import CmVerify.Spec.SliceCopy
import CmVerify.Witness

/-!
# スライスの変数への再代入の意味論

スライスの変数の中身を、要素の並び（Leanの `List`）で表し、再代入（`xs = [1, 2];`、`xs = other;`、`xs = f();`、`xs = [];`）と、`push`、`pop`、`clear`、`remove`、要素への代入の列を行った後の、それぞれの変数の中身と長さを定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/variables.md` の「const vs 可変変数」
  - `const` でない変数は「再代入可能」である（例の `counter = 20;`）
- `docs/tutorials/ja/advanced/slices.md` の「スライスの作成」
  - 空のスライス `[]`、「リテラルで初期化」、「固定長配列から変換（要素はコピーされる）」、部分スライス `arr[1:4]` を、それぞれスライスの値の作り方として挙げている
- `docs/tutorials/ja/advanced/slices.md` の「部分スライス」
  - 「添字 `a` から `b` の手前までの要素を持つスライスを返します」
  - 「開始を省略すると先頭から、終端を省略すると末尾までになります」
  - 「負の開始は末尾からの位置です」
  - 「範囲はスライスの長さに合わせて切り詰められ、空の範囲は空スライスになります」
- `docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」
  - `.push(v)` は「末尾に要素を追加」、`.pop()` は「末尾の要素を取り出して削除」、`.remove(i)` は「位置iの要素を削除」、`.clear()` は「全要素を削除」である
- `docs/tutorials/ja/basics/arrays.md` の「メソッド一覧」
  - `.len()` は「要素数」で、`.map(fn)`、`.filter(fn)`、`.sort()`、`.reverse()` は「新しいスライス」を返す
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 初期化子の無いスライスは「空スライス（長さ0）になる」

規則は次のとおりである。

1. 再代入の後の変数の中身と長さは、右辺の値の中身と長さになる（前の中身も、前の長さも残らない）
2. 再代入の後の `push`、`pop`、`clear`、`remove`、要素への代入は、新しい中身に対して働く
3. 右辺を求めることと、再代入そのものは、右辺に書いた別の変数の中身を変えない
4. 高階メソッドと並べ替えの結果、固定長配列から変換したスライス、リテラルは、他の変数と独立している

次の場合は、この定義では値を定めない（中身を `none` にする）。

- データを共有しているかもしれない変数の、片方を変えた後の、もう片方の中身
  - `xs = other;` と `xs = other[a:b];` の後で、2つの変数がデータを共有するかどうかを定めた文書は無い
  - 片方への再代入が、もう片方に届くかどうかを直接定めた文も無いので、再代入の後も、もう片方の中身を定めない
- 空のスライスの `pop` と、範囲の外の添字（文書に規則はあるが、別の検証項目が扱う）
-/

namespace CmVerify.Spec.Reassign

/-- 部分スライス `xs[a:b]` の中身（`b` が `none` なら末尾まで。負の `a` は末尾からの位置） -/
@[cm_spec] def part (xs : List α) (a : Int) (b : Option Nat) : List α :=
  (xs.take (b.getD xs.length)).drop (if a < 0 then (xs.length + a).toNat else a.toNat)

/-- 再代入の右辺（変数は番号で指す） -/
inductive Rhs (α : Type) where
  /-- 他の変数と独立した値（リテラル、固定長配列からの変換、関数が新しく作って返したスライス） -/
  | fresh (vs : List α)
  /-- 別の変数の名前 -/
  | var (y : Nat)
  /-- 変数の部分スライス -/
  | part (y : Nat) (a : Int) (b : Option Nat)
  /-- 変数の中身から、新しいスライスを作るメソッド -/
  | made (f : List α → List α) (y : Nat)
  deriving Inhabited

/-- 1つの変数の状態（中身と、データを共有しているかもしれない変数の組の番号） -/
structure Cell (α : Type) where
  /-- 中身（定めない場合は `none`） -/
  val : Option (List α)
  /-- 組の番号（同じ番号の変数は、データを共有しているかもしれない） -/
  group : Nat
  deriving Repr, BEq, Inhabited

/-- 全ての変数の状態 -/
abbrev State (α : Type) := List (Cell α)

/-- 互いに独立した変数の並びの、始めの状態 -/
def start (vs : List (List α)) : State α := vs.zipIdx.map fun (v, i) => { val := some v, group := i }

/-- 変数の中身（番号の変数が無いときも `none`） -/
@[cm_spec] def value (s : State α) (x : Nat) : Option (List α) := s[x]?.bind (·.val)

/-- 変数の組の番号 -/
def groupOf (s : State α) (x : Nat) : Nat := (s[x]?.map (·.group)).getD 0

/-- まだ使っていない組の番号 -/
def newGroup (s : State α) : Nat := s.foldl (fun m c => max m (c.group + 1)) 0

/-- `x` を変えたときに、データを共有しているかもしれない変数の中身を、定めないものにする（`x` の中身は、続けて `put` で入れる） -/
def blur (s : State α) (x : Nat) : State α :=
  s.map fun c => if c.group == groupOf s x then { c with val := none } else c

/-- 変数 `x` に、中身と組の番号を入れる -/
def put (s : State α) (x : Nat) (vs : List α) (g : Nat) : State α := (blur s x).set x { val := some vs, group := g }

/-- 右辺の値と、データを共有しているかもしれない変数の番号（独立しているときは `none`） -/
@[cm_spec] def eval (s : State α) : Rhs α → Option (List α × Option Nat)
  | .fresh vs => some (vs, none)
  | .var y => (value s y).map fun vs => (vs, some y)
  | .part y a b => (value s y).map fun vs => (part vs a b, some y)
  | .made f y => (value s y).map fun vs => (f vs, none)

/-- 再代入 `x = 右辺;` の後の状態（規則1と規則3） -/
@[cm_spec] def assign (s : State α) (x : Nat) (r : Rhs α) : Option (State α) :=
  (eval s r).map fun (vs, y) => put s x vs ((y.map (groupOf s)).getD (newGroup s))

/-- 中身を変える操作 -/
inductive Change (α : Type) where
  | push (v : α)
  | pop
  | clear
  | remove (i : Nat)
  | write (i : Nat) (v : α)
  deriving Repr, BEq, Inhabited

/-- 操作の後の中身（空のスライスの `pop` と、範囲の外の添字は `none`。`push` と要素への代入は、変換したスライスと同じ定義を使う） -/
@[cm_spec] def changed (xs : List α) : Change α → Option (List α)
  | .push v => some (SliceCopy.push xs v)
  | .pop => if xs.isEmpty then none else some xs.dropLast
  | .clear => some []
  | .remove i => if i < xs.length then some (xs.eraseIdx i) else none
  | .write i v => if i < xs.length then some (SliceCopy.write xs i v) else none

/-- 変数 `x` の中身を変えた後の状態（規則2） -/
@[cm_spec] def change (s : State α) (x : Nat) (c : Change α) : Option (State α) :=
  ((value s x).bind (changed · c)).map fun vs => put s x vs (groupOf s x)

/-! ## 性質 -/

/-- 中身を入れた変数を読むと、入れた中身になる -/
theorem value_put (s : State α) (x : Nat) (vs : List α) (g : Nat) (h : x < s.length) : value (put s x vs g) x = some vs := by
  simp [value, put, blur, h]

witness value_put [⟨some [1], 0⟩] 0 [5] 0 (by decide)

/-- 再代入の後の中身は、右辺の値の中身である（前の中身と、前の長さによらない） -/
theorem value_assign (s t : State α) (x : Nat) (r : Rhs α) (vs : List α) (y : Option Nat) (h : x < s.length)
    (hr : eval s r = some (vs, y)) (ht : assign s x r = some t) : value t x = some vs := by
  simp only [assign, hr, Option.map_some, Option.some.injEq] at ht
  rw [← ht]
  exact value_put s x vs _ h

witness value_assign [⟨some [1], 0⟩] _ 0 (.fresh [5]) _ _ (by decide) rfl rfl

/-- 再代入の後の長さは、右辺の値の長さである -/
theorem length_assign (s t : State α) (x : Nat) (r : Rhs α) (vs : List α) (y : Option Nat) (h : x < s.length)
    (hr : eval s r = some (vs, y)) (ht : assign s x r = some t) : (value t x).map List.length = some vs.length := by
  rw [value_assign s t x r vs y h hr ht]; rfl

witness length_assign [⟨some [1], 0⟩] _ 0 (.fresh [5]) _ _ (by decide) rfl rfl

/-- 組の違う変数は、中身を入れても変わらない -/
theorem value_put_other (s : State α) (x z : Nat) (vs : List α) (g : Nat) (hne : x ≠ z) (hz : z < s.length)
    (hg : groupOf s z ≠ groupOf s x) : value (put s x vs g) z = value s z := by
  have hc : s[z].group ≠ groupOf s x := by simpa [groupOf, hz] using hg
  simp [value, put, blur, hne, hz, hc]

witness value_put_other [⟨some [1], 0⟩, ⟨some [2], 1⟩] 0 1 [5] 0 (by decide) (by decide) (by decide)

/-- リテラルの再代入は、組の違う変数を変えない -/
theorem assign_other (s t : State α) (x z : Nat) (vs : List α) (hne : x ≠ z) (hz : z < s.length)
    (hg : groupOf s z ≠ groupOf s x) (ht : assign s x (.fresh vs) = some t) : value t z = value s z := by
  simp only [assign, eval, Option.map_some, Option.some.injEq] at ht
  rw [← ht]
  exact value_put_other s x z vs _ hne hz hg

witness assign_other [⟨some [1], 0⟩, ⟨some [2], 1⟩] _ 0 1 [5] (by decide) (by decide) (by decide) rfl

/-- 再代入の直後の `push` は、右辺の値の末尾に足す（前の長さの位置ではない） -/
theorem push_assign (s t u : State α) (x : Nat) (vs : List α) (v : α) (h : x < s.length)
    (ht : assign s x (.fresh vs) = some t) (hu : change t x (.push v) = some u) : value u x = some (vs ++ [v]) := by
  have hv := value_assign s t x (.fresh vs) vs none h rfl ht
  have hl : x < t.length := by
    simp only [assign, eval, Option.map_some, Option.some.injEq] at ht
    rw [← ht]; simp [put, blur, h]
  simp only [change, hv, changed, SliceCopy.push, Option.bind_some, Option.map_some, Option.some.injEq] at hu
  rw [← hu]
  exact value_put t x _ _ hl

witness push_assign [⟨some [1], 0⟩] _ _ 0 [5] 6 (by decide) rfl rfl

end CmVerify.Spec.Reassign
