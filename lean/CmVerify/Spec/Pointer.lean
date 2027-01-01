import CmVerify.Attr
import CmVerify.Witness

/-!
# ポインタの加減算と添字の意味論

要素が並んだ記憶域（配列、グローバル変数の配列、確保した領域など）を、要素の並び（Leanの `List`）で表す。
ポインタは、どの並びの、何番目の要素を指すかの組で表す（アドレスそのものと、バイトの数は表さない）。
要素の型は型の引数 `α` で持つので、どの規則も、指す型と、その大きさによらない。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/pointers.md` の「ポインタ演算」
  - 「ポインタの加減算は、整数の型によらず要素単位で進みます。」
  - 「整数を左に書いた `n + p` は `p + n` と同じアドレスになる」
  - 「ポインタどうしの差 `q - p` は、バイト数ではなく要素数の差を `long` で返す」
  - 「関数の仮引数で受け取ったポインタも同じで、`long*` の `p[i]` は8バイトずつ進んで `i` 番目の要素を指す」
  - 例の `p++;` に「ポインタのインクリメント」の注釈があり、その後の `*p` は `2` である
  - 例の `for (int* iter = arr; iter != end; iter++)` は、`end` を `arr + 5` として、全ての要素を順に出力する
- `docs/tutorials/ja/basics/pointers.md` の「ポインタへのポインタ」
  - 「`T**` の加減算と添字は、ポインタの大きさ（64bitのターゲットで8バイト、wasmなどの32bitのターゲットで4バイト）を刻みにして `i` 番目のポインタを指します。」
  - `int* second = pp[1];` に「&b（*(pp + 1) と同じ）」の注釈がある
- `docs/tutorials/ja/basics/pointers.md` の「デリファレンス」（`*p` の読み取りと、`*p = 20;` の後の `x` が `20` になること）と「ポインタと配列の等価性」（`arr[2]`、`p[2]`、`*(p + 2)`、`*(arr + 2)` が全て同じ）
- `docs/design/v0.18.0/pointer-arithmetic-and-param-address.md` の「ポインタ演算の型と値」
  - 「`p[i]` は `*(p + i)` と同じ位置を指し、`p` がローカル変数か仮引数かによらない」
  - 「`T**` の `pp[i]` は `*(pp + i)` と同じく `i` 番目のポインタで、`pp[i][j]` はそのポインタの `j` 番目の要素になる」
  - 「`(*pp)[i]` は `*pp` が指す先の `i` 番目の要素になり、読み書きのどちらも同じ場所を指す」
- `docs/design/CANONICAL_SPEC.md` には、ポインタの加減算を定めた節が無い

規則は次のとおりである。

1. `p + n`、`n + p` は `n` 個先の要素を、`p - n` は `n` 個前の要素を指す（`n` が負の数なら、向きが逆になる）
2. `p[n]` は `*(p + n)` と同じ要素であり、読み出しはその要素の値、書き込みはその要素だけの置き換えである
3. 同じ並びを指す `q - p` は、位置の差であり、`q == p` は、位置が同じときに真である
4. `p++` と `++p` は `p` を1つ先へ、`p--` と `--p` は1つ前へ進める
5. ポインタへのポインタは、ポインタを要素とする並びを指すポインタであり、規則1から4がそのまま当てはまる

次の場合は、この定義では値を定めない（結果を `none` にする）。

- 並びの範囲の外を指すポインタを通した読み書き
- 違う並びを指す2つのポインタの差と比較
-/

namespace CmVerify.Spec.Pointer

/-- ポインタ（指す並びの番号と、その並びの中の要素の位置） -/
structure Ptr where
  block : Nat
  at' : Int
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 記憶域（要素の並びを、番号の順に並べたもの） -/
abbrev Memory (α : Type) := List (List α)

/-- `p + n` と `n + p`（規則1） -/
@[cm_spec] def add (p : Ptr) (n : Int) : Ptr := { p with at' := p.at' + n }

/-- `p - n`（規則1） -/
@[cm_spec] def sub (p : Ptr) (n : Int) : Ptr := { p with at' := p.at' - n }

/-- `p++` と `++p` の後の `p`（規則4） -/
@[cm_spec] def next (p : Ptr) : Ptr := add p 1

/-- `p--` と `--p` の後の `p`（規則4） -/
@[cm_spec] def prev (p : Ptr) : Ptr := sub p 1

/-- `q - p`（規則3。違う並びを指すときは、値を定めない） -/
@[cm_spec] def diff (q p : Ptr) : Option Int := if q.block = p.block then some (q.at' - p.at') else none

/-- `q == p`（規則3。違う並びを指すときは、値を定めない） -/
@[cm_spec] def same (q p : Ptr) : Option Bool := if q.block = p.block then some (q.at' == p.at') else none

/-- `*p` の読み出し（範囲の外は、値を定めない） -/
@[cm_spec] def load (m : Memory α) (p : Ptr) : Option α :=
  if 0 ≤ p.at' then (m[p.block]?).bind fun row => row[p.at'.toNat]? else none

/-- `*p = v` の後の記憶域（範囲の外は、値を定めない） -/
@[cm_spec] def store (m : Memory α) (p : Ptr) (v : α) : Option (Memory α) :=
  (load m p).map fun _ => m.modify p.block fun row => row.set p.at'.toNat v

/-- `p[n]` の読み出し（規則2） -/
@[cm_spec] def index (m : Memory α) (p : Ptr) (n : Int) : Option α := load m (add p n)

/-- `p[n] = v` の後の記憶域（規則2） -/
@[cm_spec] def storeAt (m : Memory α) (p : Ptr) (n : Int) (v : α) : Option (Memory α) := store m (add p n) v

/-- `pp[i][j]` の読み出し（規則5。`table` は、ポインタを要素とする記憶域） -/
@[cm_spec] def index2 (table : Memory Ptr) (m : Memory α) (pp : Ptr) (i j : Int) : Option α :=
  (index table pp i).bind fun p => index m p j

/-- `pp[i][j] = v` の後の、要素の記憶域（規則5。ポインタの並びは変わらない） -/
@[cm_spec] def storeAt2 (table : Memory Ptr) (m : Memory α) (pp : Ptr) (i j : Int) (v : α) : Option (Memory α) :=
  (index table pp i).bind fun p => storeAt m p j v

/-- `for (T* it = p; it != end; it = it + step)` の本体が見るポインタの並び（`fuel` 回までに終わらないときは、値を定めない） -/
@[cm_spec] def walk (stop : Ptr) (step : Int) : Nat → Ptr → Option (List Ptr)
  | 0, _ => none
  | fuel + 1, p => (same p stop).bind fun done => if done then some [] else (walk stop step fuel (add p step)).map (p :: ·)

/-! ## 性質 -/

/-- 進めてから同じ数だけ戻すと、元のポインタになる -/
theorem sub_add (p : Ptr) (n : Int) : sub (add p n) n = p := by
  cases p; simp [sub, add]

/-- 2回進めるのと、和だけ1回進めるのは同じ -/
theorem add_add (p : Ptr) (a b : Int) : add (add p a) b = add p (a + b) := by
  simp [add, Int.add_assoc]

/-- 負の数を足すのと、正の数を引くのは同じ -/
theorem add_neg (p : Ptr) (n : Int) : add p (-n) = sub p n := by
  simp [add, sub, Int.sub_eq_add_neg]

/-- 進めたポインタと元のポインタの差は、進めた数である -/
theorem diff_add (p : Ptr) (n : Int) : diff (add p n) p = some n := by
  have h : p.at' + n - p.at' = n := by omega
  simp [diff, add, h]

/-- `p[0]` は `*p` である -/
theorem index_zero (m : Memory α) (p : Ptr) : index m p 0 = load m p := by
  simp [index, add]

/-- 書いた値は、同じポインタから読める -/
theorem load_store_same (m m' : Memory α) (p : Ptr) (v : α) (h : store m p v = some m') : load m' p = some v := by
  unfold store load at *
  split at h
  · rename_i hp
    simp only [hp, ite_true]
    cases hb : m[p.block]? with
    | none => simp [hb] at h
    | some row =>
      cases hr : row[p.at'.toNat]? with
      | none => simp [hb, hr] at h
      | some old =>
        have hlen : p.at'.toNat < row.length := (List.getElem?_eq_some_iff.mp hr).1
        simp [hb, hr] at h
        subst h
        simp [hb, hlen]
  · simp at h

witness load_store_same [[1, 2]] _ ⟨0, 0⟩ 5 rfl

/-- 書き込みは、同じ並びの他の位置の値を変えない -/
theorem load_store_other (m m' : Memory α) (p q : Ptr) (v : α) (hne : p.at' ≠ q.at') (hq : 0 ≤ q.at')
    (h : store m p v = some m') : load m' q = load m q := by
  unfold store at h
  cases hl : load m p with
  | none => simp [hl] at h
  | some old =>
    simp [hl] at h
    subst h
    have hp : 0 ≤ p.at' := by
      unfold load at hl
      split at hl
      · assumption
      · simp at hl
    have hn : p.at'.toNat ≠ q.at'.toNat := by omega
    unfold load
    simp only [hq, ite_true, List.getElem?_modify]
    by_cases hb : p.block = q.block
    · simp only [hb, ite_true]
      cases hm : m[q.block]? <;> simp [hn]
    · simp [hb]

witness load_store_other [[1, 2]] _ ⟨0, 0⟩ ⟨0, 1⟩ 5 (by decide) (by decide) rfl

end CmVerify.Spec.Pointer
