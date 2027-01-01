import CmVerify.Witness

/-!
# 型ごとのゼロ値

値を与えていない場所が持つ値を、型から決める。

根拠にした文書は、次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.6節: 整数は `0`、浮動小数は `0.0`、`bool` は `false`、`char` は `'\0'`、`string` は `""`、ポインタと関数ポインタは `null`、構造体、ユニオン、固定長配列は再帰的にゼロ、スライスは空（長さ `0`）
- `docs/tutorials/ja/advanced/slices.md` の「範囲外アクセスの既定挙動」: ユニオンとペイロード付きenumの、要素の型のゼロ値は、「宣言の先頭の変種で、ペイロードがゼロ値の値」である
- `docs/design/CANONICAL_SPEC.md` の10.13節: `return` を実行せずに関数の末尾へ到達したときの戻り値は、10.6節と同じ、型ごとのゼロ値である
-/

namespace CmVerify.Spec.Zero

/-- 型の形（ゼロ値を決めるのに要る区別だけを持つ） -/
inductive Ty where
  /-- 整数と `char` -/
  | num
  | bool
  /-- 浮動小数 -/
  | float
  | text
  /-- ポインタと関数ポインタ -/
  | pointer
  | struct (fields : List Ty)
  /-- 変種の型の並び（宣言の順） -/
  | union (variants : List Ty)
  /-- バリアントのペイロードの型の並び（宣言の順。ペイロードの無いバリアントは `none`） -/
  | enum (payloads : List (Option Ty))
  | array (n : Nat) (elem : Ty)
  | slice
  deriving Repr, Inhabited

/-- 値 -/
inductive Value where
  | num (n : Int)
  | bool (b : Bool)
  /-- 浮動小数のビット列 -/
  | bits (n : Nat)
  | text (s : String)
  | null
  /-- ポインタの指す先の値（関数ポインタでは、決まった実引数で呼び出した結果） -/
  | target (n : Int)
  | struct (fields : List Value)
  /-- ユニオンとenumの値（変種の番号と、中身） -/
  | variant (tag : Nat) (payload : Option Value)
  /-- 固定長配列とスライス -/
  | seq (elems : List Value)
  deriving Repr, BEq, Inhabited

mutual

/-- 型のゼロ値 -/
def zero : Ty → Value
  | .num => .num 0
  | .bool => .bool false
  | .float => .bits 0
  | .text => .text ""
  | .pointer => .null
  | .struct fs => .struct (zeros fs)
  | .union vs => .variant 0 (firstOf vs)
  | .enum ps => .variant 0 (payloadOf ps)
  | .array n t => .seq (List.replicate n (zero t))
  | .slice => .seq []

/-- 型の並びの、それぞれのゼロ値 -/
def zeros : List Ty → List Value
  | [] => []
  | t :: ts => zero t :: zeros ts

/-- 先頭の変種のゼロ値 -/
def firstOf : List Ty → Option Value
  | [] => none
  | t :: _ => some (zero t)

/-- 先頭のバリアントのペイロードのゼロ値 -/
def payloadOf : List (Option Ty) → Option Value
  | some t :: _ => some (zero t)
  | _ => none

end

theorem zeros_eq_map (ts : List Ty) : zeros ts = ts.map zero := by
  induction ts with
  | nil => simp [zeros]
  | cons t ts ih => simp [zeros, ih]

/-- 構造体のゼロ値は、フィールドごとのゼロ値を並べたものである -/
theorem zero_struct (fs : List Ty) : zero (.struct fs) = .struct (fs.map zero) := by
  simp [zero, zeros_eq_map]

/-- 固定長配列のゼロ値は、全ての要素がゼロ値である -/
theorem zero_array (n : Nat) (t : Ty) : ∀ v ∈ List.replicate n (zero t), v = zero t := by
  intro v h
  exact (List.mem_replicate.mp h).2

witness zero_array 2 .num (.num 0) (.head _)

end CmVerify.Spec.Zero
