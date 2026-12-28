import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# 利用者が定義した演算子（演算子のオーバーロード）の意味論

次の文書に対応する。

- `docs/design/CANONICAL_SPEC.md` の3.2節 — 演算子は、`operator 戻り値型 演算子(引数)` として宣言し、`impl` で実装する
- `docs/design/CANONICAL_SPEC.md` の4.2節 — `!=` は `==` の実装で、`>`、`<=`、`>=` は `<` の実装で要求を満たす
- `docs/tutorials/ja/advanced/operators.md` — 定義できる演算子の表、比較の自動導出、複合代入
- `docs/tutorials/ja/advanced/with-keyword.md` の「Ord - 順序比較」 — 導出の式（`a > b` は `b < a`、`a <= b` は `!(b < a)`、`a >= b` は `!(a < b)`）
- `docs/releases/v0.16.2.md` — `operator <` を定義した `impl for Ord` からの導出も、`a <= b` は `!(b < a)`、`a >= b` は `!(a < b)` である
- `docs/architecture/codegen/operators/operator-overload.md` — 演算子の式は、定義した本体の呼び出しになり、`>` は引数を入れ替えた `<` の呼び出し、`!=` は `==` の結果の反転になる
- `docs/tutorials/ja/basics/operators.md` の「演算子の優先順位」と、`docs/design/cm_grammar.md` の式の生成規則（二項演算子は左から結び付く）

利用者が定義した演算子は、左の値と右の値から結果を決める関数で表す。
演算子の本体は、演算1回につき1回だけ呼ばれる。
部分式を評価する順序を定めた文書は無いので、順序は表さない。
-/

namespace CmVerify.Spec.Operator

open CmVerify.Spec (BinOp CmpOp)

/-- 1つの型に利用者が定義した演算子（定義していない演算子は `none`） -/
structure Defs (α : Type) where
  /-- 算術、ビット、シフトの演算子（右の値の型が左と同じもの） -/
  arith : BinOp → Option (α → α → α) := fun _ => none
  /-- `operator bool ==` -/
  eq : Option (α → α → Bool) := none
  /-- `operator bool <` -/
  lt : Option (α → α → Bool) := none

/-- 比較の式を、定義した演算子の呼び出しへ直す規則 -/
structure Derivation where
  /-- 呼び出す演算子が `==` か（偽なら `<`） -/
  usesEq : Bool
  /-- 左右の値を入れ替えて渡すか -/
  swap : Bool
  /-- 結果を反転するか -/
  negate : Bool
  deriving Repr, DecidableEq

/-- 比較の演算子の導出（`operators.md` の「比較演算子」の表と、`with-keyword.md` の「Ord - 順序比較」の式） -/
def derivation : CmpOp → Derivation
  | .eq => ⟨true, false, false⟩
  | .ne => ⟨true, false, true⟩
  | .lt => ⟨false, false, false⟩
  | .gt => ⟨false, true, false⟩
  | .le => ⟨false, true, true⟩
  | .ge => ⟨false, false, true⟩

/-- 比較の式の値（元になる演算子を定義していなければ `none`） -/
def compare (d : Defs α) (op : CmpOp) (a b : α) : Option Bool :=
  let r := derivation op
  (if r.usesEq then d.eq else d.lt).map fun f =>
    let v := if r.swap then f b a else f a b
    if r.negate then !v else v

/-- 複合代入 `v op= w` で `v` に入る値（`v = v op w` と同じ。`operators.md` の「複合代入演算子」） -/
def compound (op : α → β → α) (v : α) (w : β) : α := op v w

/-- 利用者の演算子を使う式の木（葉は、Cmの式と、その値） -/
inductive Expr (α : Type) where
  | leaf (text : String) (value : α)
  | bin (op : BinOp) (l r : Expr α)
  deriving Repr, Inhabited

/-- 演算子の強さ（大きいほど先に結び付く。`docs/tutorials/ja/basics/operators.md` の「演算子の優先順位」） -/
def strength : BinOp → Nat
  | .mul | .div | .mod => 10
  | .add | .sub => 9
  | .shl | .shr => 8
  | .band => 5
  | .bxor => 4
  | .bor => 3

/-- 比較の演算子の強さ -/
def cmpStrength : CmpOp → Nat
  | .lt | .le | .gt | .ge => 7
  | .eq | .ne => 6

namespace Expr

/-- 式の値（定義していない演算子を使えば `none`） -/
def eval (d : Defs α) : Expr α → Option α
  | .leaf _ v => some v
  | .bin op l r => do (← d.arith op) (← l.eval d) (← r.eval d)

/-- 式の中で、演算子の本体が呼ばれる回数 -/
def calls : Expr α → Nat
  | .leaf .. => 0
  | .bin _ l r => l.calls + r.calls + 1

/-- 要る括弧だけを付けたソースの式（`outer` より弱い演算子の式に括弧を付ける） -/
def sourceAt (outer : Nat) : Expr α → String
  | .leaf t _ => t
  | .bin op l r =>
    let p := strength op
    -- 左から結び付くので、右の被演算子は、同じ強さの演算子にも括弧が要る
    let s := s!"{l.sourceAt p} {op.symbol} {r.sourceAt (p + 1)}"
    if p < outer then s!"({s})" else s

/-- 要る括弧だけを付けたソースの式 -/
def source (e : Expr α) : String := e.sourceAt 0

end Expr

/-- 利用者の比較を使う条件の木 -/
inductive Cond (α : Type) where
  | cmp (op : CmpOp) (l r : Expr α)
  | and (l r : Cond α)
  | or (l r : Cond α)
  | not (c : Cond α)
  deriving Repr, Inhabited

namespace Cond

/-- 条件の値（`&&` と `||` は、左の値で決まれば右を評価しない） -/
def eval (d : Defs α) : Cond α → Option Bool
  | .cmp op l r => do compare d op (← l.eval d) (← r.eval d)
  | .and l r => do if ← l.eval d then r.eval d else some false
  | .or l r => do if ← l.eval d then some true else r.eval d
  | .not c => (c.eval d).map (!·)

/-- 条件の中で、演算子の本体が呼ばれる回数（導かれる比較も、元の演算子を1回だけ呼ぶ） -/
def calls (d : Defs α) : Cond α → Option Nat
  | .cmp _ l r => some (l.calls + r.calls + 1)
  | .and l r => do if ← l.eval d then return (← l.calls d) + (← r.calls d) else l.calls d
  | .or l r => do if ← l.eval d then l.calls d else return (← l.calls d) + (← r.calls d)
  | .not c => c.calls d

/-- 要る括弧だけを付けたソースの式（`&&` の強さは2、`||` の強さは1） -/
def sourceAt (outer : Nat) : Cond α → String
  | .cmp op l r => paren (cmpStrength op) s!"{l.sourceAt (cmpStrength op)} {op.symbol} {r.sourceAt (cmpStrength op + 1)}"
  | .and l r => paren 2 s!"{l.sourceAt 2} && {r.sourceAt 3}"
  | .or l r => paren 1 s!"{l.sourceAt 1} || {r.sourceAt 2}"
  | .not c => s!"!({c.sourceAt 0})"
where
  paren (p : Nat) (s : String) : String := if p < outer then s!"({s})" else s

/-- 要る括弧だけを付けたソースの式 -/
def source (c : Cond α) : String := c.sourceAt 0

end Cond

/-- 導出の式どうしの関係: `!=` は、いつも `==` の反対である -/
theorem ne_eq_not (d : Defs α) (a b : α) : compare d .ne a b = (compare d .eq a b).map (!·) := by
  simp only [compare, derivation]
  cases d.eq <;> simp

/-- `>` は、左右を入れ替えた `<` である -/
theorem gt_eq_swap (d : Defs α) (a b : α) : compare d .gt a b = compare d .lt b a := by
  simp [compare, derivation]

/-- `<=` は、`>` の反対である -/
theorem le_eq_not_gt (d : Defs α) (a b : α) : compare d .le a b = (compare d .gt a b).map (!·) := by
  simp only [compare, derivation]
  cases d.lt <;> simp

/-- `>=` は、`<` の反対である -/
theorem ge_eq_not_lt (d : Defs α) (a b : α) : compare d .ge a b = (compare d .lt a b).map (!·) := by
  simp only [compare, derivation]
  cases d.lt <;> simp

/--
`<` が全順序で、`==` と矛盾しないとき（どの2つの値も、`<`、`==`、逆向きの `<` のどれか1つだけが成り立つとき）は、`<=` を「`<` または `==`」と読んでも、同じ値になる。
導出の式の読み方で結果が変わるのは、この条件を満たさない `<` だけである。
-/
theorem le_eq_lt_or_eq (d : Defs α) (lt eq : α → α → Bool) (hl : d.lt = some lt)
    (a b : α) (total : lt b a = !(lt a b || eq a b)) :
    compare d .le a b = some (lt a b || eq a b) := by
  simp [compare, derivation, hl, total]

witness le_eq_lt_or_eq (α := Nat) { lt := some Nat.blt } Nat.blt Nat.beq rfl 1 2 rfl

end CmVerify.Spec.Operator
