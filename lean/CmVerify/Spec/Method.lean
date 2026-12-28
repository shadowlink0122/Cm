import CmVerify.Attr
import CmVerify.Witness

/-!
# インスタンスメソッドと静的メソッドの意味論

- インスタンスメソッドは、`self` の値と引数から、戻り値と、終わったときの `self` の値を決める関数（`Method`）で表す
- 静的メソッドは、引数から戻り値を決める関数（`Static`）で表す
- 呼び出しの後のレシーバの値は、レシーバの型の種類で決まる（`passing`、`call`）

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/structs.md` の「直接実装」
  - 「`self` は構造体へのポインタとして扱われるため、フィールドの値を変更できます。」
- `docs/tutorials/ja/types/interfaces.md` の「self の扱い」
  - `impl 型 for インターフェース` のメソッドの `self` も、構造体へのポインタとして扱われる
- `docs/tutorials/ja/basics/functions.md` の「メソッド呼び出し」
  - 「内部的には第1引数として `self` ポインタを受け取ります。」
- `docs/design/CANONICAL_SPEC.md` の10.20節
  - 「プリミティブ型へのimplのメソッド（`impl long for I` など）の `self` はプリミティブ型の値なので、値を渡す（`+r` で書き込んだ値は `self` に残り、呼び出し元の変数は変わらない）」
- `docs/tutorials/ja/types/enums.md` の「Enumのメソッド」
  - 「値enumの `self` は値渡し（int表現）のため、メソッド内で `self` を再代入してもコピーに閉じ、呼び出し元へは伝わりません。」
- `docs/architecture/codegen/functions/method-calls.md`
  - `return self` は、`self` の指す構造体の現在の値を、戻り値として返す
  - メソッドの連鎖は、前の段の戻り値を、次の段のレシーバにする
- `docs/tutorials/ja/basics/functions.md` の「デフォルト引数」
  - 「呼び出し時に省略された場合、その値が使われます。」
- `docs/design/CANONICAL_SPEC.md` の4.1節と、`docs/tutorials/ja/types/interfaces.md` の「private メソッド」
  - `private` のメソッドは、`impl` の外から呼べない。同じ構造体の別の `impl` ブロックからは呼べる（チュートリアル）

ペイロード付きenumの `self` へ書き込んだ値が、レシーバへ届くかどうかを定めた文は無いので、規定しない（`none`）。
-/

namespace CmVerify.Spec.Method

/-- インスタンスメソッド（`self` の値と引数から、戻り値と、終わったときの `self` の値を決める） -/
abbrev Method (σ α β : Type) := σ → α → β × σ

/-- 静的メソッド（引数から戻り値を決める） -/
abbrev Static (α β : Type) := α → β

/-- `self` を書き換えないメソッド -/
def reads (f : σ → α → β) : Method σ α β := fun s a => (f s a, s)

/-- レシーバの型の種類 -/
inductive Receiver where
  /-- 構造体（ジェネリック構造体とネストした型を含む） -/
  | record
  /-- プリミティブ型 -/
  | primitive
  /-- ペイロードの無いバリアントだけのenum -/
  | plainEnum
  /-- ペイロード付きのenum -/
  | payloadEnum
  deriving Repr, DecidableEq, BEq

/-- `self` の渡し方 -/
inductive Passing where
  | pointer
  | value
  deriving Repr, DecidableEq, BEq

/-- レシーバの型の種類ごとの、`self` の渡し方（定めた文が無いものは `none`） -/
def passing : Receiver → Option Passing
  | .record => some .pointer
  | .primitive => some .value
  | .plainEnum => some .value
  | .payloadEnum => none

/--
メソッドの呼び出しの戻り値と、呼び出しの後のレシーバの値。
`self` の渡し方が決まっていない型では、メソッドが `self` を書き換えなければレシーバは変わらず、書き換えたときの値は規定しない（`none`）。
-/
def call [BEq σ] (t : Receiver) (m : Method σ α β) (receiver : σ) (args : α) : β × Option σ :=
  let (value, self) := m receiver args
  (value, match passing t with
    | some .pointer => some self
    | some .value => some receiver
    | none => if self == receiver then some receiver else none)

/-- 同じレシーバへの呼び出しを順に行った、戻り値の並びと、最後のレシーバの値 -/
def run [BEq σ] (t : Receiver) (receiver : σ) : List (Method σ α β × α) → Option (List β × σ)
  | [] => some ([], receiver)
  | (m, a) :: rest =>
    match call t m receiver a with
    | (_, none) => none
    | (v, some next) => (run t next rest).map fun (vs, last) => (v :: vs, last)

/-- 連鎖 `r.f(a).g(b)` の値（前の段の戻り値を、次の段のレシーバにする） -/
def chain (receiver : σ) (steps : List (Method σ α σ × α)) : σ :=
  steps.foldl (fun r (m, a) => (m r a).1) receiver

/-- デフォルト引数を補った実引数の並び（既定の値の無い仮引数が残るか、実引数が余れば `none`） -/
def fill : List (Option α) → List α → Option (List α)
  | [], [] => some []
  | [], _ :: _ => none
  | _ :: ps, a :: as => (fill ps as).map (a :: ·)
  | some d :: ps, [] => (fill ps []).map (d :: ·)
  | none :: _, [] => none

/-- 型の名前とメソッドの名前から選ばれる実装（レシーバの型で決まる。同じ型に同じ名前が2つあるときと、無いときは `none`） -/
def select (impls : List (String × String × β)) (ty name : String) : Option β :=
  match impls.filter fun (t, n, _) => t == ty && n == name with
  | [(_, _, body)] => some body
  | _ => none

/-- 呼び出せるかどうか（`site` は、呼び出しを書いた `impl` の型。自由関数の中は `none`） -/
def callable (hidden : Bool) (owner : String) (site : Option String) : Bool := !hidden || site == some owner

/-! ## 性質 -/

/-- `self` が値である型では、呼び出しの後もレシーバは変わらない -/
theorem call_value [BEq σ] (t : Receiver) (h : passing t = some .value) (m : Method σ α β) (r : σ) (a : α) :
    (call t m r a).2 = some r := by
  simp [call, h]

witness call_value (σ := Nat) (α := Nat) (β := Nat) .primitive rfl (fun s a => (s + a, s)) 1 2

/-- 構造体では、終わったときの `self` の値が、レシーバの値になる -/
theorem call_record [BEq σ] (m : Method σ α β) (r : σ) (a : α) : (call .record m r a).2 = some (m r a).2 := rfl

/-- 戻り値は、`self` の渡し方によらない -/
theorem call_return [BEq σ] (t u : Receiver) (m : Method σ α β) (r : σ) (a : α) : (call t m r a).1 = (call u m r a).1 := rfl

/-- 全ての実引数を書けば、デフォルト引数は使われない -/
theorem fill_all (ps : List (Option α)) (as : List α) (h : ps.length = as.length) : fill ps as = some as := by
  induction ps generalizing as with
  | nil => cases as <;> simp_all [fill]
  | cons p ps ih => cases as with
    | nil => simp at h
    | cons a as => simp [fill, ih as (by simpa using h)]

witness fill_all [none, some 1] [2, 3] rfl

end CmVerify.Spec.Method
