import CmVerify.Spec.Constant
import CmVerify.Witness

/-!
# `macro` の定数と関数の意味論

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/macros.md`
  - 「C言語の`#define`に似ていますが、型安全です」、「型チェック ✅ 型付き」
  - 定数マクロの例（`macro int VERSION = 13;` の `{VERSION}` は `13`）と、関数マクロの例（`add(3, 5)` は `8`、`add(mul(2, 3), 4)` は `10`）
  - 「マクロはグローバルスコープでのみ定義可能」、「循環参照は許可されない」
- `docs/architecture/macro/expansion.md`
  - 「Cmのマクロは字句レベルのテキスト置換ではなく」、宣言する型を持ち、「通常の宣言と同じ型検査を通ってから」定数になる
  - 定数マクロは、グローバルスコープの `const` の変数として登録され、「マクロ名は配列サイズ等の定数文脈でも通常のconstと同様に使える」
  - 使用箇所をリテラルに置き換えなかった参照も「同じ値に解決されるため、意味は変わらない」
  - 関数マクロは通常の関数の宣言へ変換され、「以降は通常の関数と完全に同一の経路」をたどる
- `docs/design/CANONICAL_SPEC.md`
  - 10.14節: グローバル変数と同じ名前の宣言は、その有効範囲の中だけで、グローバル変数を隠す
  - 10.21節: `macro` の定数を、グローバル変数の1つに挙げている

規則は次のとおりである。

1. 定数マクロの値は、宣言の型の値である（初期化子の値を宣言の型へ変換したもので、`const` と同じになる）
2. 初期化子の中の名前は、マクロを宣言した場所の名前を指す（使う場所の同じ名前の変数は、値に関わらない）
3. 式の中の参照は、宣言の型の値として計算する。同じ型の同じ値のリテラルに置き換えても、値は変わらない
4. 同じ名前の仮引数、ローカル変数、束縛があれば、その有効範囲の中の参照は、それを指す
5. 関数マクロの呼び出しは、実引数の値を仮引数の型へ変換して渡す、通常の関数の呼び出しである

仕様に明記が無く、次のように決めた（人が確認する点）。

- `int`、`string`、`bool` の外の型の定数マクロも、同じ規則に従うとした（チュートリアルの「サポートされる型」の表には、この3つだけがあるが、ほかの型も診断なしに受理される）
- 補間を含む文字列の値も、規則2に従うとした（字句の置き換えではないという説明から決めた）
-/

namespace CmVerify.Spec.Macro

open CmVerify.Spec.Constant

/-- 式に現れる名前 -/
@[cm_spec] def names : Expr → List String
  | .num _ _ | .bool _ | .flt _ _ => []
  | .ref n => [n]
  | .un _ a | .lnot a | .cast _ a => names a
  | .bin _ a b | .cmp _ a b | .land a b | .lor a b => names a ++ names b
  | .cond c x y => names c ++ names x ++ names y

/-- 式の中の名前 `n` の参照を、全て式 `e` に置き換える -/
@[cm_spec] def replace (n : String) (e : Expr) : Expr → Expr
  | .ref m => if m = n then e else .ref m
  | .un op a => .un op (replace n e a)
  | .lnot a => .lnot (replace n e a)
  | .cast to a => .cast to (replace n e a)
  | .bin op a b => .bin op (replace n e a) (replace n e b)
  | .cmp op a b => .cmp op (replace n e a) (replace n e b)
  | .land a b => .land (replace n e a) (replace n e b)
  | .lor a b => .lor (replace n e a) (replace n e b)
  | .cond c x y => .cond (replace n e c) (replace n e x) (replace n e y)
  | other => other

/-- 関数マクロ（本体は、仮引数とグローバルの名前を使う式） -/
structure Func where
  params : List (String × Ty)
  result : Ty
  body : Expr
  deriving Repr, BEq, Inhabited

/-- 実引数の値を仮引数の型へ変換して、仮引数の名前を付ける（個数が違うか、変換できなければ `none`） -/
@[cm_spec] def bindArgs : List (String × Ty) → List Val → Option Env
  | [], [] => some []
  | (n, t) :: ps, v :: vs =>
    match store t v with
    | .val w => (bindArgs ps vs).map ((n, w) :: ·)
    | _ => none
  | _, _ => none

/-- 関数マクロの呼び出しの値（規則5。仮引数は、同じ名前のグローバルを隠す） -/
@[cm_spec] def call (globals : Env) (f : Func) (args : List Val) : Out :=
  match bindArgs f.params args with
  | some env => (eval (env ++ globals) f.body).bind (store f.result)
  | none => .invalid

/-! ## 定義の性質 -/

/-- 内側で宣言した名前の参照は、内側の値になる（規則4） -/
theorem eval_inner (env : Env) (n : String) (v : Val) : eval ((n, v) :: env) (.ref n) = .val v := by
  simp [eval, List.lookup]

/-- 式に現れない名前を内側で宣言しても、式の値は変わらない（規則4） -/
theorem eval_unused (env : Env) (n : String) (v : Val) (e : Expr) (h : n ∉ names e) : eval ((n, v) :: env) e = eval env e := by
  induction e with
  | num | bool | flt => rfl
  | ref m =>
    have hm : (m == n) = false := by
      simp only [names, List.mem_singleton] at h
      simpa using fun he : m = n => h he.symm
    simp [eval, List.lookup, hm]
  | un op a ih => simp only [names] at h; simp [eval, ih h]
  | lnot a ih => simp only [names] at h; simp [eval, ih h]
  | cast to a ih => simp only [names] at h; simp [eval, ih h]
  | bin op a b iha ihb => simp only [names, List.mem_append, not_or] at h; simp [eval, iha h.1, ihb h.2]
  | cmp op a b iha ihb => simp only [names, List.mem_append, not_or] at h; simp [eval, iha h.1, ihb h.2]
  | land a b iha ihb => simp only [names, List.mem_append, not_or] at h; simp [eval, iha h.1, ihb h.2]
  | lor a b iha ihb => simp only [names, List.mem_append, not_or] at h; simp [eval, iha h.1, ihb h.2]
  | cond c x y ihc ihx ihy => simp only [names, List.mem_append, not_or] at h; simp [eval, ihc h.1.1, ihx h.1.2, ihy h.2]

witness eval_unused [] "x" (.bool true) (.ref "y") (by decide)

/-- 名前の参照を、同じ型の同じ値の式に置き換えても、式の値は変わらない（規則3） -/
theorem eval_replace (env : Env) (n : String) (v : Val) (e body : Expr) (h : eval env e = .val v) :
    eval env (replace n e body) = eval ((n, v) :: env) body := by
  induction body with
  | num | bool | flt => rfl
  | ref m =>
    by_cases hm : m = n
    · subst hm; simp [replace, eval, List.lookup, h]
    · have hb : (m == n) = false := by simpa using hm
      simp [replace, eval, List.lookup, hm, hb]
  | un op a ih => simp [replace, eval, ih]
  | lnot a ih => simp [replace, eval, ih]
  | cast to a ih => simp [replace, eval, ih]
  | bin op a b iha ihb => simp [replace, eval, iha, ihb]
  | cmp op a b iha ihb => simp [replace, eval, iha, ihb]
  | land a b iha ihb => simp [replace, eval, iha, ihb]
  | lor a b iha ihb => simp [replace, eval, iha, ihb]
  | cond c x y ihc ihx ihy => simp [replace, eval, ihc, ihx, ihy]

witness eval_replace [] "x" (.bool true) (.bool true) (.lnot (.ref "x")) rfl

/-- 仮引数が1つの関数マクロの呼び出しは、仮引数を、同じ型の実引数の式に置き換えた本体の値になる（規則5） -/
theorem call_replace (globals : Env) (p : String) (t result : Ty) (e body : Expr) (v : Val) (h : eval globals e = .val v) (hs : store t v = .val v) :
    call globals ⟨[(p, t)], result, body⟩ [v] = (eval globals (replace p e body)).bind (store result) := by
  simp [call, bindArgs, hs, eval_replace globals p v e body h]

witness call_replace [] "x" .bool .bool (.bool true) (.lnot (.ref "x")) (.bool true) rfl rfl

end CmVerify.Spec.Macro
