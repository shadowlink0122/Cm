import CmVerify.Witness

/-!
# スライスと配列の範囲の検査

スライスと固定長配列を要素の並び（`List`）で表し、範囲の中と外の両方の添字について、読み出し、書き込み、要素の削除、`get` の結果を定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/slices.md` の「範囲外アクセスの既定挙動」
  - 「範囲外・負添字の読み出しは `0` を黙って返します」
  - 「範囲外への書き込みは無害なno-opで、長さ・既存要素は変わりません」
  - 「空スライスの `pop()`/`first()`/`last()` は `0` を返し、長さは変わりません」
  - 「`remove(i)`/`delete(i)` に範囲外・負の添字を渡しても何も起こりません」
  - 「構造体・ユニオン・ペイロード付きenum・固定長配列を要素とするスライスも同じ規約に従い、範囲外・負添字の読み出しは要素型のゼロ値を返します。」と、それに続く要素の型ごとの説明
  - 規約の対象外の2つ（`string` の要素の範囲の外の値と、範囲の外の添字に続けた二重の添字の読み出し）
- `docs/architecture/slices/bounds-checking.md` の「概要」（要素の種類ごとの規約。ポインタの要素は `NULL`）と「トラップの実装」（`--sanitize=bounds` の文面と終了コード）
- `docs/design/CANONICAL_SPEC.md` の10.6節（型ごとのゼロ値）
- `docs/tutorials/ja/types/enums.md` の「ランタイムエラーと安全APIの対応表」（`arr[i]` の範囲の外に対する `arr.get(i)` は `Option<T>` を返す）

値を定めない場合は、`none` を返す。
-/

namespace CmVerify.Spec.Bounds

/-- 要素の型の形（ゼロ値を決めるのに要る区別だけを持つ） -/
inductive Ty where
  /-- 整数と `char` -/
  | num
  | bool
  /-- 浮動小数 -/
  | float
  /-- `string` -/
  | text
  | pointer
  /-- 値を持たない（enumの、ペイロードの無いバリアント） -/
  | unit
  | struct (fields : List Ty)
  /-- 変種の型の並び（宣言の順） -/
  | union (variants : List Ty)
  /-- バリアントのペイロードの型の並び（宣言の順） -/
  | enum (variants : List Ty)
  /-- 固定長配列 -/
  | array (n : Nat) (elem : Ty)
  | slice (elem : Ty)
  deriving Repr, Inhabited

/-- 要素の値 -/
inductive Value where
  | num (n : Int)
  | bool (b : Bool)
  /-- 浮動小数のビット列 -/
  | bits (n : Nat)
  | text (s : String)
  | null
  /-- ポインタの指す先の値 -/
  | pointsTo (n : Int)
  | unit
  | struct (fields : List Value)
  /-- ユニオンとenumの値（変種の番号と、中身） -/
  | variant (tag : Nat) (payload : Value)
  /-- 固定長配列とスライス -/
  | seq (elems : List Value)
  deriving Repr, BEq, Inhabited

mutual

/--
型のゼロ値（10.6節と、「範囲外アクセスの既定挙動」の要素の型ごとの説明）。

- 構造体は、全てのフィールドがゼロ値になる
- ユニオンとペイロード付きenumは、宣言の先頭の変種で、ペイロードがゼロ値になる
- 固定長配列は、全ての要素がゼロ値になる
- スライスは、空になる
-/
def zero : Ty → Value
  | .num => .num 0
  | .bool => .bool false
  | .float => .bits 0
  | .text => .text ""
  | .pointer => .null
  | .unit => .unit
  | .struct fs => .struct (zeros fs)
  | .union vs => .variant 0 (zeroHead vs)
  | .enum vs => .variant 0 (zeroHead vs)
  | .array n t => .seq (List.replicate n (zero t))
  | .slice _ => .seq []

/-- 型の並びの、それぞれのゼロ値 -/
def zeros : List Ty → List Value
  | [] => []
  | t :: ts => zero t :: zeros ts

/-- 先頭の型のゼロ値 -/
def zeroHead : List Ty → Value
  | [] => .unit
  | t :: _ => zero t

end

/--
範囲の外の読み出しと、空のスライスの `pop()`、`first()`、`last()` が返す値。
`string` の要素は、文書が規約の対象外としているので、値を定めない。
-/
def missing : Ty → Option Value
  | .text => none
  | t => some (zero t)

/-- 添字が範囲の中にある（`0` 以上で、長さより小さい） -/
def inRange (xs : List α) (i : Int) : Bool := 0 ≤ i && i < xs.length

/-- 範囲を確かめる読み出し `xs.get(i)`（範囲の外では `Option::None`） -/
def get (xs : List α) (i : Int) : Option α :=
  if inRange xs i then xs[i.toNat]? else none

/-- 添字による読み出し `xs[i]` -/
def read (t : Ty) (xs : List Value) (i : Int) : Option Value :=
  match get xs i with
  | some v => some v
  | none => missing t

/-- 要素の書き換え（`xs[i] = v`、`xs[i] += v`、`xs[i]++`、`xs[i].x = v`、`xs[i]` をレシーバにしたメソッド）の後のスライス -/
def update (xs : List α) (i : Int) (f : α → α) : List α :=
  if inRange xs i then xs.modify i.toNat f else xs

/-- 添字による書き込み `xs[i] = v` の後のスライス -/
def write (xs : List α) (i : Int) (v : α) : List α := update xs i fun _ => v

/-- `xs.remove(i)` と `xs.delete(i)` の後のスライス -/
def remove (xs : List α) (i : Int) : List α :=
  if inRange xs i then xs.eraseIdx i.toNat else xs

/-- `xs.pop()` の値と、その後のスライス -/
def pop (t : Ty) (xs : List Value) : Option Value × List Value :=
  match xs.getLast? with
  | some v => (some v, xs.dropLast)
  | none => (missing t, [])

/-- `xs.first()` の値 -/
def first (t : Ty) (xs : List Value) : Option Value := read t xs 0

/-- `xs.last()` の値 -/
def last (t : Ty) (xs : List Value) : Option Value := read t xs (xs.length - 1)

/--
`--sanitize=bounds` を付けたときの、スライスの添字の検査。
範囲の外なら、標準出力に出す文面を返す（終了コードは `trapCode`）。
-/
def trap (len : Nat) (i : Int) : Option String :=
  if 0 ≤ i && i < len then none
  else some s!"error: index out of bounds: index {i}, length {len}"

/-- `--sanitize=bounds` がスライスの範囲の外で止まるときの終了コード -/
def trapCode : Nat := 1

/-- 範囲の外への書き込みは、スライスを変えない -/
theorem update_out (xs : List α) (i : Int) (f : α → α) (h : inRange xs i = false) : update xs i f = xs := by
  simp [update, h]

witness update_out [1, 2] 5 (· + 1) (by decide)

/-- 範囲の外の削除は、スライスを変えない -/
theorem remove_out (xs : List α) (i : Int) (h : inRange xs i = false) : remove xs i = xs := by
  simp [remove, h]

witness remove_out [1, 2] 5 (by decide)

/-- 要素の書き換えは、長さを変えない -/
theorem length_update (xs : List α) (i : Int) (f : α → α) : (update xs i f).length = xs.length := by
  unfold update; split <;> simp

/-- `get` が値を返すのは、添字が範囲の中にあるときだけである -/
theorem get_isSome (xs : List α) (i : Int) : (get xs i).isSome = inRange xs i := by
  unfold get
  split
  · next h =>
    have h' := h
    simp only [inRange, Bool.and_eq_true, decide_eq_true_eq] at h'
    have : i.toNat < xs.length := by omega
    rw [h]
    simp [this]
  · next h => simp_all

end CmVerify.Spec.Bounds
