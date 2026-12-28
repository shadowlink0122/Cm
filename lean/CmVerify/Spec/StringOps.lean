import CmVerify.Spec.Text
import CmVerify.Witness

/-!
# 文字列の組み込みメソッドの意味論

文字列の値は、`CmVerify/Spec/Text.lean` と同じく、コードポイントの並びとしてLeanの `String` で表し、メソッドの戻り値を定める。
添字と範囲の計算は、要素の並び（Leanの `List`）の上の関数で書き、文字列に当てはめる。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.4節（文字列のAPIの添字の単位）
  - コードポイントの系統: `len()`、`codepoint_at(i)`（範囲の外は `0`）、`charAt(i)` と `at(i)`（ASCIIだけ値を返し、非ASCIIと範囲の外は `'\0'`）、`first()` と `last()`（`charAt(0)` と `charAt(len() - 1)` と同じ値）、`chars()`、`substring(a, b)` と `slice(a, b)`、`indexOf(t)`
  - バイトの系統: `byte_len()`、`byte_at(i)`（`0` から `255`。範囲の外は `0`）、文字列のfor-in（バイトごと）
  - `trim()` が取り除くのは、スペースと、0x09から0x0Dまでの、6種類の空白である
- `docs/tutorials/ja/stdlib/strings/length.md` の「注意事項」
  - `s[i]` は `charAt(i)` と同じ値、`indexOf()` は見つからなければ `-1`、`substring()` と `slice()` の負の添字は、末尾からの位置である
- `docs/tutorials/ja/advanced/strings.md` の「文字列メソッド」「文字列スライス」（メソッドの一覧と、`s[a:b]` の例）
- `docs/architecture/strings/utf8.md`
  - 負の添字は「Python風（末尾からの位置）に解決される」
  - 末尾を越える添字は、末尾に丸められる
  - `indexOf()` の戻り値は、そのまま `substring()` に渡せる

仕様に明記が無く、次のように決めた（人が確認する点）。

- 部分文字列の、負の値にしても先頭より前になる開始は `0` に丸め、開始が終端以上の範囲は、空の文字列にする
- `toUpperCase()` と `toLowerCase()` は、ASCIIの英字だけを変え、ほかの文字は変えない（`std::strings::chars` の `to_upper` と `to_lower` と同じ対象）
- `replace(a, b)` は、`a` の出現が1つなら、それを `b` に置き換え、無ければ変えない

次の場合の値は、定めない（`none`）。

- `repeat` の負の回数
- 空の文字列を探すか置き換えるとき（`indexOf`、`contains`、`startsWith`、`endsWith`、`replace`）
- `replace` で、置き換える文字列が2つ以上あるとき（最初の1つだけか、全てかを、文書が書いていない）
-/

namespace CmVerify.Spec.StringOps

open CmVerify.Spec.Text

/-! ## 並びの上の計算 -/

/-- 範囲の端の位置（負の値は、末尾からの位置。並びの中に丸める） -/
def bound (n : Nat) (i : Int) : Nat := if i < 0 then (n + i).toNat else min i.toNat n

/-- 位置 `a` から `b` の手前までの部分 -/
def sub (xs : List α) (a b : Int) : List α := (xs.take (bound xs.length b)).drop (bound xs.length a)

/-- `t` が始まる最初の位置 -/
def findAt [BEq α] (t : List α) : List α → Option Nat
  | [] => if t.isEmpty then some 0 else none
  | x :: xs => if t.isPrefixOf (x :: xs) then some 0 else (findAt t xs).map (· + 1)

/-- `t` が始まる位置の数（重なるものも数える） -/
def count [BEq α] (t : List α) : List α → Nat
  | [] => if t.isEmpty then 1 else 0
  | x :: xs => (if t.isPrefixOf (x :: xs) then 1 else 0) + count t xs

/-- 両端から、`p` を満たす要素を取り除いた部分 -/
def strip (p : α → Bool) (xs : List α) : List α := ((xs.dropWhile p).reverse.dropWhile p).reverse

/-! ## メソッド -/

/-- `codepoint_at(i)` の値（範囲の外は `0`） -/
def codepointAt (s : String) (i : Int) : Nat := if i < 0 then 0 else (codepoints s).getD i.toNat 0

/-- `charAt(i)`、`at(i)`、`s[i]` の値（ASCIIだけ値を返し、非ASCIIと範囲の外は `0`） -/
def charAt (s : String) (i : Int) : Nat := let c := codepointAt s i; if c < 128 then c else 0

/-- `first()` の値 -/
def first (s : String) : Nat := charAt s 0

/-- `last()` の値 -/
def last (s : String) : Nat := charAt s ((len s : Int) - 1)

/-- `byte_at(i)` の値（範囲の外は `0`） -/
def byteAt (s : String) (i : Int) : Nat := if i < 0 then 0 else (utf8 s).getD i.toNat 0

/-- `substring(a, b)`、`slice(a, b)`、`s[a:b]` の値 -/
def substring (s : String) (a b : Int) : String := String.ofList (sub s.toList a b)

/-- `s[a:]` の値 -/
def drop (s : String) (a : Int) : String := substring s a (len s)

/-- `indexOf(t)` の値（見つからなければ `-1`） -/
def indexOf (s t : String) : Option Int :=
  if t.isEmpty then none else some (match findAt t.toList s.toList with | some i => i | none => -1)

/-- `contains(t)` と `includes(t)` の値 -/
def contains (s t : String) : Option Bool := if t.isEmpty then none else some (findAt t.toList s.toList).isSome

/-- `startsWith(t)` の値 -/
def startsWith (s t : String) : Option Bool := if t.isEmpty then none else some (t.toList.isPrefixOf s.toList)

/-- `endsWith(t)` の値 -/
def endsWith (s t : String) : Option Bool := if t.isEmpty then none else some (t.toList.isSuffixOf s.toList)

/-- `trim()` が取り除く空白（スペースと、0x09から0x0Dまで） -/
def isSpace (c : Char) : Bool := c.toNat == 0x20 || (0x09 ≤ c.toNat && c.toNat ≤ 0x0D)

/-- `trim()` の値 -/
def trim (s : String) : String := String.ofList (strip isSpace s.toList)

/-- `toUpperCase()` の値（ASCIIの英字だけを変える） -/
def upper (s : String) : String := s.map fun c => if 'a' ≤ c && c ≤ 'z' then Char.ofNat (c.toNat - 32) else c

/-- `toLowerCase()` の値（ASCIIの英字だけを変える） -/
def lower (s : String) : String := s.map fun c => if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c

/-- `repeat(n)` の値 -/
def repeated (s : String) (n : Int) : Option String :=
  if n < 0 then none else some (String.join (List.replicate n.toNat s))

/-- `replace(a, b)` の値 -/
def replace (s a b : String) : Option String :=
  if a.isEmpty || count a.toList s.toList > 1 then none
  else some (match findAt a.toList s.toList with
    | some i => String.ofList (s.toList.take i ++ b.toList ++ s.toList.drop (i + a.toList.length))
    | none => s)

/-! ## メソッドの間の関係 -/

theorem bound_le (n : Nat) (i : Int) : bound n i ≤ n := by unfold bound; split <;> omega

theorem bound_of_nat {n k : Nat} (h : k ≤ n) : bound n (k : Int) = k := by unfold bound; split <;> omega

witness bound_of_nat (n := 3) (k := 2) (by decide)

/-- 先頭から末尾までの部分は、元の並びである -/
theorem sub_whole (xs : List α) : sub xs 0 xs.length = xs := by
  have h0 : bound xs.length 0 = 0 := by unfold bound; simp
  simp [sub, h0, bound_of_nat (Nat.le_refl xs.length)]

/-- 位置 `k` で2つに分けた部分をつなぐと、元の並びに戻る -/
theorem sub_append (xs : List α) (k : Nat) (h : k ≤ xs.length) : sub xs 0 k ++ sub xs k xs.length = xs := by
  have h0 : bound xs.length 0 = 0 := by unfold bound; simp
  simp [sub, h0, bound_of_nat h, bound_of_nat (Nat.le_refl xs.length)]

witness sub_append [1, 2, 3] 1 (by decide)

/-- 部分の長さは、終端と開始の差である -/
theorem length_sub (xs : List α) (a b : Int) : (sub xs a b).length = bound xs.length b - bound xs.length a := by
  have := bound_le xs.length b
  simp [sub, List.length_drop, List.length_take]; omega

/-- 見つかった位置は、`t` で始まる -/
theorem findAt_prefix [BEq α] [LawfulBEq α] (t xs : List α) (i : Nat) (h : findAt t xs = some i) : t <+: xs.drop i := by
  induction xs generalizing i with
  | nil => simp only [findAt] at h; split at h <;> simp_all
  | cons x xs ih =>
    simp only [findAt] at h
    split at h
    · rename_i hp; cases h; simpa using List.isPrefixOf_iff_prefix.mp hp
    · cases hf : findAt t xs with
      | none => simp [hf] at h
      | some j => simp only [hf, Option.map_some, Option.some.injEq] at h; subst h; simpa using ih j hf

witness findAt_prefix [2] [1, 2, 3] 1 rfl

/-- `indexOf` の戻り値から、探した長さだけを取り出すと、探した並びになる -/
theorem sub_findAt [BEq α] [LawfulBEq α] (t xs : List α) (i : Nat) (h : findAt t xs = some i) :
    sub xs i ((i + t.length : Nat) : Int) = t := by
  have hp := findAt_prefix t xs i h
  have hl := hp.length_le
  simp only [List.length_drop] at hl
  obtain ⟨r, hr⟩ := hp
  by_cases hi : i ≤ xs.length
  · have hb : i + t.length ≤ xs.length := by omega
    simp only [sub, bound_of_nat hi, bound_of_nat hb, List.drop_take]
    rw [← hr]; simp
  · have : t = [] := by
      have : t.length = 0 := by omega
      exact List.eq_nil_of_length_eq_zero this
    subst this
    have hb : bound xs.length (i : Int) = xs.length := by unfold bound; split <;> omega
    simp [sub, hb]

witness sub_findAt [2] [1, 2, 3] 1 rfl

/-- 見つからないことは、`t` が始まる位置が無いことと同じである -/
theorem findAt_none [BEq α] (t xs : List α) : findAt t xs = none ↔ count t xs = 0 := by
  induction xs with
  | nil => simp only [findAt, count]; split <;> simp
  | cons x xs ih =>
    simp only [findAt, count]
    split
    · simp
    · simp [ih]

/-- `t` で始まることは、最初の位置が `0` であることと同じである -/
theorem findAt_zero [BEq α] (t xs : List α) : findAt t xs = some 0 ↔ t.isPrefixOf xs = true := by
  cases xs with
  | nil => cases t <;> simp [findAt]
  | cons x xs => simp only [findAt]; split <;> simp_all

/-- 両端を取り除いた部分は、先頭の側だけを取り除いた部分の、先頭の部分である -/
theorem strip_prefix (p : α → Bool) (xs : List α) : strip p xs <+: xs.dropWhile p := by
  have := List.reverse_prefix.mpr (List.dropWhile_suffix p (l := (xs.dropWhile p).reverse))
  simpa [strip] using this

/-- 両端を取り除いた部分は、元の並びの、連続した部分である -/
theorem strip_infix (p : α → Bool) (xs : List α) : strip p xs <:+: xs :=
  (strip_prefix p xs).isInfix.trans (List.dropWhile_suffix p).isInfix

/-- 両端を取り除いた部分の先頭は、`p` を満たさない -/
theorem strip_first (p : α → Bool) (xs : List α) (x : α) (h : (strip p xs).head? = some x) : p x = false := by
  obtain ⟨r, hr⟩ := strip_prefix p xs
  have := List.head?_dropWhile_not p xs
  rw [← hr, List.head?_append, h] at this
  simpa using this

witness strip_first (· == 0) [0, 1, 0] 1 rfl

/-- 両端を取り除いた部分の末尾は、`p` を満たさない -/
theorem strip_last (p : α → Bool) (xs : List α) (x : α) (h : (strip p xs).getLast? = some x) : p x = false := by
  simp only [strip, List.getLast?_reverse] at h
  have := List.head?_dropWhile_not p (xs.dropWhile p).reverse
  rw [h] at this
  simpa using this

witness strip_last (· == 0) [0, 1, 0] 1 rfl

end CmVerify.Spec.StringOps
