import CmVerify.Attr
import CmVerify.Spec.Int

/-!
# 関数の呼び出しの意味論

実引数が仮引数へ届くこと、値渡しとポインタ渡しで呼び出し元に残る値、省いた引数に使われる値、再帰の関数の値を定める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の1節
  - 関数は、`戻り値の型 関数名(型 名前, ...) { ... }` の形で定義する（仮引数は、左から順に並ぶ）
- `docs/design/CANONICAL_SPEC.md` の3.0節
  - 「同名で異なるシグネチャの自由関数を定義するとコンパイルエラーになる」
  - 「同名の関数を本体付きで2回定義すると、シグネチャが同じ場合もコンパイルエラーになる」
- `docs/tutorials/ja/basics/functions.md`
  - 「値渡し」: 「Cmではデフォルトで値渡しが行われます。」（呼び出し先は「コピーを変更（元の値には影響なし）」）
  - 「ポインタ渡し」: 「元の値を変更するにはポインタを使用します。」
  - 「固定長配列の引数」: 「固定長配列（`int[3]` など）の引数も値渡しで、配列全体がコピーされます。」
  - 「デフォルト引数」: 「呼び出し時に省略された場合、その値が使われます。」
  - 「問題1: 階乗関数」: 再帰の関数の例
- `docs/tutorials/ja/types/structs.md` の「値渡し」と「ポインタ渡し」（構造体も、同じ規則である）

次の場合は、この定義では値を定めない（結果を `none` にする）。

- 実引数の個数か型が、仮引数と合わない呼び出し（この定義は、型を揃えた呼び出しだけを扱う）
- 再帰の関数の値が、型の範囲に収まらない引数（整数の `+`、`-`、`*` のあふれは、規則を定めた文書が無い）
-/

namespace CmVerify.Spec.Call

/-! ## 値渡しとポインタ渡し -/

/-- 仮引数の渡し方 -/
inductive Pass where
  /-- 仮引数の型が、実引数の型と同じ（`void f(T v)` を `f(a)` と呼ぶ） -/
  | value
  /-- 仮引数が、実引数を指すポインタ（`void f(T* p)` を `f(&a)` と呼ぶ） -/
  | pointer
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 呼び出しが終わったときの、呼び出し先と呼び出し元から見た値 -/
structure Outcome (α : Type) where
  /-- 呼び出し先が、書き換えた後に仮引数（かポインタの指す先）から読む値 -/
  callee : α
  /-- 呼び出し元が、呼び出しの後に、実引数に書いた変数から読む値 -/
  caller : α
  deriving Repr, BEq, Inhabited

/--
変数 `arg` を渡して呼び出し、呼び出し先が `body` のとおりに書き換えた結果。

- 値渡しの仮引数は、実引数の複製で始まるので、書き換えは呼び出し元の変数へ届かない
- ポインタの仮引数を通した書き換えは、呼び出し元の変数へ届く
-/
@[cm_spec] def call (pass : Pass) (arg : α) (body : α → α) : Outcome α :=
  { callee := body arg
    caller := match pass with
      | .value => arg
      | .pointer => body arg }

/-- 値渡しでは、呼び出し先が何をしても、呼び出し元の変数は変わらない -/
theorem value_keeps_caller (arg : α) (body : α → α) : (call .value arg body).caller = arg := rfl

/-- ポインタ渡しでは、呼び出し先と呼び出し元が同じ値を読む -/
theorem pointer_shares (arg : α) (body : α → α) :
    (call .pointer arg body).caller = (call .pointer arg body).callee := rfl

/-! ## 実引数と仮引数の対応 -/

/-- 実引数（型の名前と、値の表記） -/
structure Arg where
  ty : String
  shown : String
  deriving Repr, BEq, Inhabited

/--
仮引数の値の並び。
`i` 番目の仮引数は、`i` 番目の実引数の値になる。
個数か型が合わない呼び出しは、`none` にする。
-/
@[cm_spec] def bind : List String → List Arg → Option (List String)
  | [], [] => some []
  | t :: ts, a :: as => if t == a.ty then (bind ts as).map (a.shown :: ·) else none
  | _, _ => none

/-- 仮引数を、左から順に1行ずつ `a<番号>=<値>` の形で出力したときの行の並び -/
def arrival (params : List String) (args : List Arg) : Option (List String) :=
  (bind params args).map fun vs => vs.zipIdx.map fun (v, i) => s!"a{i}={v}"

/--
デフォルト引数を補った、実引数の並び。
`params` は、仮引数ごとの既定の値（無ければ `none`）、`given` は、呼び出しに書いた実引数である。
書いた実引数は左から順に使い、残りの仮引数には、既定の値を使う。
既定の値の無い仮引数が残る呼び出しと、実引数が余る呼び出しは、`none` にする。
-/
@[cm_spec] def complete : List (Option α) → List α → Option (List α)
  | [], [] => some []
  | [], _ :: _ => none
  | _ :: ps, a :: as => (complete ps as).map (a :: ·)
  | some d :: ps, [] => (complete ps []).map (d :: ·)
  | none :: _, [] => none

/-! ## 同じ名前の関数の定義 -/

/-- 自由関数のシグネチャ（戻り値の型と、仮引数の型の並び） -/
structure Sig where
  ret : String
  params : List String
  deriving Repr, BEq, Inhabited

/-- 同じ名前で本体を持つ2つの自由関数の定義が、コンパイルエラーになる理由 -/
inductive Clash where
  /-- シグネチャが違う（自由関数のオーバーロードは未対応） -/
  | overload
  /-- シグネチャが同じ（重複した定義） -/
  | duplicate
  deriving Repr, BEq, Inhabited

/-- 同じ名前の2つの定義は、シグネチャが同じでも違っても、コンパイルエラーになる -/
@[cm_spec] def clash (a b : Sig) : Clash := if a == b then .duplicate else .overload

/-! ## 再帰の関数の値 -/

/-- 値が型の範囲に収まるときだけ、その値にする -/
def fits (t : IntTy) (v : Int) : Option Int := if t.minVal ≤ v ∧ v ≤ t.maxVal then some v else none

/-- 階乗 -/
def factorial : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * factorial n

/-- フィボナッチ数の、続いた2つの値 -/
def fibPair : Nat → Nat × Nat
  | 0 => (0, 1)
  | n + 1 => let (a, b) := fibPair n; (b, a + b)

/-- フィボナッチ数（`0`、`1`、`1`、`2`、…） -/
def fibonacci (n : Nat) : Nat := (fibPair n).1

/-- 最大公約数（ユークリッドの互除法） -/
def euclid (a b : Nat) : Nat := if _h : b = 0 then a else euclid b (a % b)
termination_by b
decreasing_by exact Nat.mod_lt _ (Nat.pos_of_ne_zero ‹_›)

/-- 累乗（指数は `0` 以上） -/
def power (base : Int) : Nat → Int
  | 0 => 1
  | n + 1 => base * power base n

/-- `1` から `n` までの和 -/
def sumTo : Nat → Nat
  | 0 => 0
  | n + 1 => (n + 1) + sumTo n

/-- アッカーマン関数 -/
def ackermann : Nat → Nat → Nat
  | 0, n => n + 1
  | m + 1, 0 => ackermann m 1
  | m + 1, n + 1 => ackermann m (ackermann (m + 1) n)
termination_by m n => (m, n)

mutual
/-- 偶数かどうか（`isOdd` と互いに呼び合う） -/
def isEven : Nat → Bool
  | 0 => true
  | n + 1 => isOdd n
/-- 奇数かどうか（`isEven` と互いに呼び合う） -/
def isOdd : Nat → Bool
  | 0 => false
  | n + 1 => isEven n
end

mutual
/-- 3つの関数の輪の1つ目（呼ぶたびに自分の文字を足し、`0` で小文字を足して終わる） -/
def ringA : Nat → String
  | 0 => "a"
  | n + 1 => "A" ++ ringB n
/-- 3つの関数の輪の2つ目 -/
def ringB : Nat → String
  | 0 => "b"
  | n + 1 => "B" ++ ringC n
/-- 3つの関数の輪の3つ目 -/
def ringC : Nat → String
  | 0 => "c"
  | n + 1 => "C" ++ ringA n
end

/-- 昇順の並びの中の、値の位置（無ければ `-1`） -/
def position (xs : List Int) (key : Int) : Int :=
  match xs.findIdx? (· == key) with
  | some i => i
  | none => -1

/-- ハノイの塔の手順（円盤の番号、元の棒、先の棒） -/
def hanoi : Nat → String → String → String → List (Nat × String × String)
  | 0, _, _, _ => []
  | n + 1, src, dst, tmp => hanoi n src tmp dst ++ [(n + 1, src, dst)] ++ hanoi n tmp dst src

end CmVerify.Spec.Call
