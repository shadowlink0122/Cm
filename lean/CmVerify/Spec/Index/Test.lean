import CmVerify.Spec.Index
import CmVerify.Witness

/-!
# 添字と、ポインタの加算と減算に使う整数の意味論の確認

`CmVerify/Spec/Index.lean` の定義について、次のことを確かめる。

- 文書の例と、規則から手で決まる例の値（`#guard`）
- 整数の型の値から求めた要素の数が、型の範囲に入ること
- 書いた値が同じ添字で読め、他の要素が変わらないこと
- ポインタの加算、減算、差が、互いに逆の計算になること
- 数（`Int`）で書いた要素の位置と、64ビットのアドレスの計算が合うこと（全ての幅の整数について）
-/

namespace CmVerify.Spec.Index.Test

open CmVerify.Spec
open CmVerify.Spec.Decay (Pointer)
open CmVerify.Spec.Index

/-! ## 文書の例 -/

/-- 「ポインタ演算」の例の配列 `long[4] a = [10, 20, 30, 40];` -/
def sample : List Int := [10, 20, 30, 40]
/-- `long* p = &a[0];` -/
def first : Pointer := Decay.elemAddr 0
/-- `long* last = &a[3];` -/
def last : Pointer := Decay.elemAddr 3

-- `ulong step = 2;` のときの `*(p + step)` と `p[step]` は `30` である
#guard load sample first (elems IndexTy.ulong.signed (2 : BitVec 64)) == some 30
-- `*(1 + p)` は `20` である
#guard load sample first (elems IndexTy.int.signed (1 : BitVec 32)) == some 20
-- `last - p` は `3` である（バイト数の `24` ではない）
#guard gap last first == 3
-- `at(p, 3)` は `40` である
#guard load sample first 3 == some 40
-- `utiny code = 200;` のときの `table[code]` は、200番目の要素である
#guard elems IndexTy.utiny.signed (200 : BitVec 8) == 200
#guard readArray ((List.range 256).map fun k => if k == 200 then 7 else 0) (elems false (200 : BitVec 8)) == some 7
-- 符号付きの型と取り違えると、56要素手前になり、値が決まらない
#guard elems true (200 : BitVec 8) == -56
#guard readArray (List.range 256) (elems true (200 : BitVec 8)) == none

/-- 「範囲外アクセスの既定挙動」の例の `Point[] ps`（要素が1つ） -/
def points : List (Int × Int) := [(1, 2)]
-- `Point p = ps[i];`（`i` は `5`）は、全てのフィールドがゼロ値になる
#guard readSlice (0, 0) points 5 == (0, 0)
-- 範囲の外への書き込みは何も起こさない
#guard writeSlice points 5 (9, 9) == points
-- 「要素のアクセスと書き込み」の例: `xs[1] = 99;` の後の `xs[1]` は `99` である
#guard readSlice 0 (writeSlice [1, 2, 3] 1 99) 1 == 99

/-- 「部分スライス」の例の `int[] zs = [1, 2, 3, 4, 5];` -/
def zs : List Int := [1, 2, 3, 4, 5]
#guard slicePart zs (some 3) none == some [4, 5]
#guard slicePart zs none none == some [1, 2, 3, 4, 5]
#guard slicePart zs (some (-2)) none == some [4, 5]
#guard slicePart zs (some 3) (some 99) == some [4, 5]
#guard slicePart zs (some 4) (some 2) == some []
-- 「作成と初期化」の例: `arr[1:4]`、`arr[:2]`、`arr[3:]`
#guard slicePart zs (some 1) (some 4) == some [2, 3, 4]
#guard slicePart zs none (some 2) == some [1, 2]

/-! ## 規則から手で決まる例 -/

-- 符号なしの型の、最上位のビットが立った値
#guard elems IndexTy.utiny.signed (0x80 : BitVec 8) == 128 && elems IndexTy.utiny.signed (0xFF : BitVec 8) == 255
#guard elems IndexTy.ushort.signed (0x8000 : BitVec 16) == 32768 && elems IndexTy.ushort.signed (0xFFFF : BitVec 16) == 65535
#guard elems IndexTy.uint.signed (0x80000000 : BitVec 32) == 2147483648
#guard elems IndexTy.ulong.signed (0x8000000000000000 : BitVec 64) == 9223372036854775808
#guard elems IndexTy.usize.signed (0xFFFFFFFFFFFFFFFF : BitVec 64) == 18446744073709551615
-- 符号付きの型の、負の値
#guard elems IndexTy.tiny.signed (0x80 : BitVec 8) == -128 && elems IndexTy.tiny.signed (0xFF : BitVec 8) == -1
#guard elems IndexTy.short.signed (0x8000 : BitVec 16) == -32768
#guard elems IndexTy.int.signed (0x80000000 : BitVec 32) == -2147483648
#guard elems IndexTy.isize.signed (0x8000000000000000 : BitVec 64) == -9223372036854775808
-- 64ビットの値の、上位のビットを捨てない
#guard elems IndexTy.long.signed (0x100000005 : BitVec 64) == 4294967301
#guard readSlice 0 [1, 2, 3, 4, 5, 6] (elems true (0x100000005 : BitVec 64)) == 0
-- 型の範囲
#guard IndexTy.all.map (fun t => (t.minVal, t.maxVal)) == [
  (-128, 127), (0, 255), (-32768, 32767), (0, 65535), (-2147483648, 2147483647), (0, 4294967295),
  (-9223372036854775808, 9223372036854775807), (0, 18446744073709551615),
  (-9223372036854775808, 9223372036854775807), (0, 18446744073709551615)]
#guard IndexTy.all.length == 10

-- 固定長配列の範囲の外と、負の添字の読み書きは、値を定めない
#guard readArray [1, 2, 3] 3 == none && readArray [1, 2, 3] (-1) == none
#guard writeArray [1, 2, 3] 3 9 == none && writeArray [1, 2, 3] (-1) 9 == none
#guard readArray [1, 2, 3] 0 == some 1 && readArray [1, 2, 3] 2 == some 3
#guard writeArray [1, 2, 3] 1 9 == some [1, 9, 3]
-- スライスの範囲の外と、負の添字は、読み出しがゼロ値で、書き込みは何もしない
#guard readSlice 0 [1, 2, 3] 3 == 0 && readSlice 0 [1, 2, 3] (-1) == 0 && readSlice 0 ([] : List Int) 0 == 0
#guard writeSlice [1, 2, 3] 3 9 == [1, 2, 3] && writeSlice [1, 2, 3] (-1) 9 == [1, 2, 3]
-- 2次元の配列（`int[2][3] m`）の、外側と内側の添字
#guard readRow [[1, 2], [3, 4], [5, 6]] 2 1 == some 6 && readRow [[1, 2], [3, 4], [5, 6]] 1 0 == some 3
#guard readRow [[1, 2], [3, 4], [5, 6]] 0 2 == none && readRow [[1, 2], [3, 4], [5, 6]] 3 0 == none
#guard writeRow [[1, 2], [3, 4], [5, 6]] 2 0 9 == some [[1, 2], [3, 4], [9, 6]]
#guard writeRow [[1, 2], [3, 4], [5, 6]] 0 2 9 == none

-- 入れ子のスライスの、外側と内側の添字（行の長さは、行ごとに違ってよい）
#guard readRows 0 [[1, 2], [3], []] 0 1 == 2 && readRows 0 [[1, 2], [3], []] 1 0 == 3
#guard [(1, 1), (2, 0), (3, 0), (-1, 0), (0, -1), (4294967296, 1), (0, 4294967297)].all fun (i, j) =>
  readRows 0 [[1, 2], [3], []] i j == 0 && writeRows [[1, 2], [3], []] i j 9 == [[1, 2], [3], []]
#guard writeRows [[1, 2], [3], []] 0 1 9 == [[1, 9], [3], []] && writeRows [[1, 2], [3], []] 1 0 9 == [[1, 2], [9], []]

-- 部分スライスの、範囲の切り詰めと、負の開始
#guard slicePart zs (some (-99)) (some 2) == some [1, 2] && slicePart zs (some 5) none == some []
#guard slicePart zs (some (-1)) none == some [5] && slicePart zs (some (-5)) (some 1) == some [1]
#guard slicePart zs (some 0) (some 4294967301) == some zs && slicePart zs (some 4294967296) none == some []
-- 負の終端は、値を定めない
#guard slicePart zs none (some (-1)) == none

-- ポインタの加算と減算（`p` は3番目の要素）
#guard plus (Decay.elemAddr 3) 2 == some (Decay.elemAddr 5) && plus (Decay.elemAddr 3) (-3) == some (Decay.elemAddr 0)
#guard minus (Decay.elemAddr 3) 2 == some (Decay.elemAddr 1) && minus (Decay.elemAddr 3) (-2) == some (Decay.elemAddr 5)
-- 配列の先頭より手前を指す位置は、値を定めない
#guard plus (Decay.elemAddr 3) (-4) == none && minus (Decay.elemAddr 3) 4 == none
#guard load sample (Decay.elemAddr 3) (-1) == some 30 && load sample (Decay.elemAddr 3) 1 == none
#guard store sample (Decay.elemAddr 3) (-2) 9 == some [10, 9, 30, 40] && store sample (Decay.elemAddr 3) 1 9 == none
#guard gap (Decay.elemAddr 0) (Decay.elemAddr 3) == -3

-- アドレスの計算（要素が8バイトの `p + n`）
#guard addressPlus 8 0x1000 false (200 : BitVec 8) == 0x1640
#guard addressPlus 8 0x1000 true (200 : BitVec 8) == 0x1000 - 0x1C0
#guard addressMinus 12 0x1000 true (-1 : BitVec 16) == 0x100C
-- 64ビットに収まらないアドレスは、値を規定しない
#guard plusEscapes 1 0xFFFFFFFFFFFFFFFF false (1 : BitVec 8) && !plusEscapes 1 0xFFFFFFFFFFFFFFFE false (1 : BitVec 8)
#guard plusEscapes 1 0 true (-1 : BitVec 8) && !plusEscapes 1 1 true (-1 : BitVec 8)
#guard minusEscapes 1 0 false (1 : BitVec 8) && !minusEscapes 1 1 false (1 : BitVec 8)
#guard minusEscapes 24 0 true (1 : BitVec 64) && !minusEscapes 24 24 true (1 : BitVec 64)
#guard plusEscapes 24 0 false (0xFFFFFFFFFFFFFFFF : BitVec 64)
#guard gapEscapes 8 0x1000000000000000 && !gapEscapes 8 0x0FFFFFFFFFFFFFFF

/-! ## 整数の型の値と、要素の数 -/

/-- 要素の数は、型の範囲に入る（符号なしの型では、負の数にならない） -/
theorem elems_holds (t : IndexTy) (n : BitVec t.width) : t.holds (elems t.signed n) = true := by
  have h := n.isLt
  have h1 := BitVec.two_mul_toInt_lt (x := n)
  have h2 := BitVec.le_two_mul_toInt (x := n)
  cases t <;>
    simp [IndexTy.holds, IndexTy.minVal, IndexTy.maxVal, IndexTy.signed, IndexTy.width, elems] at * <;> omega

/-- 型の範囲に入る値を、型の幅のビットの並びにしてから、要素の数にすると、元の値に戻る -/
theorem elems_ofInt (t : IndexTy) (v : Int) (h : t.holds v = true) : elems t.signed (BitVec.ofInt t.width v) = v := by
  cases t <;>
    simp [IndexTy.holds, IndexTy.minVal, IndexTy.maxVal, IndexTy.signed, IndexTy.width, elems, BitVec.toInt_ofInt,
      BitVec.toNat_ofInt, Int.bmod] at * <;> omega

witness elems_ofInt .int 5 rfl

/-! ## 読み書きと、ポインタの位置 -/

/-- 書いた値は、同じ添字で読める -/
theorem readArray_writeArray_same (array : List α) (i : Int) (v : α) (after : List α)
    (h : writeArray array i v = some after) : readArray after i = some v := by
  unfold writeArray position at h
  split at h
  · rename_i hi
    simp at h
    subst h
    have : i.toNat < array.length := by omega
    simp [readArray, position, hi, this]
  · simp at h

witness readArray_writeArray_same [1, 2] 0 5 _ rfl

/-- 書き込みは、他の添字の要素を変えない -/
theorem readArray_writeArray_other (array : List α) (i j : Int) (v : α) (after : List α)
    (h : writeArray array i v = some after) (hij : i ≠ j) : readArray after j = readArray array j := by
  unfold writeArray position at h
  split at h
  · rename_i hi
    simp at h
    subst h
    unfold readArray position
    by_cases hj : 0 ≤ j ∧ j < (array.length : Int)
    · have : i.toNat ≠ j.toNat := by omega
      simp [hj, List.getElem_set_ne this]
    · simp [hj]
  · simp at h

witness readArray_writeArray_other [1, 2] 0 1 5 _ rfl (by decide)

/-- スライスの負の添字の読み出しは、ゼロ値になる -/
theorem readSlice_negative (zero : α) (xs : List α) (i : Int) (h : i < 0) : readSlice zero xs i = zero := by
  have : ¬ (0 ≤ i ∧ i < (xs.length : Int)) := by omega
  simp [readSlice, readArray, position, this]

witness readSlice_negative 0 [1, 2] (-1) (by decide)

/-- スライスの長さ以上の添字の読み出しは、ゼロ値になる -/
theorem readSlice_beyond (zero : α) (xs : List α) (i : Int) (h : (xs.length : Int) ≤ i) :
    readSlice zero xs i = zero := by
  have : ¬ (0 ≤ i ∧ i < (xs.length : Int)) := by omega
  simp [readSlice, readArray, position, this]

witness readSlice_beyond 0 [1, 2] 2 (by decide)

/-- スライスの範囲の外への書き込みは、中身を変えない -/
theorem writeSlice_outside (xs : List α) (i : Int) (v : α) (h : i < 0 ∨ (xs.length : Int) ≤ i) :
    writeSlice xs i v = xs := by
  have : ¬ (0 ≤ i ∧ i < (xs.length : Int)) := by omega
  simp [writeSlice, writeArray, position, this]

witness writeSlice_outside [1, 2] (-1) 5 (by decide)

/-- スライスへの書き込みは、長さを変えない -/
theorem length_writeSlice (xs : List α) (i : Int) (v : α) : (writeSlice xs i v).length = xs.length := by
  unfold writeSlice writeArray
  cases position xs.length i <;> simp

/-- 両方の添字が範囲の中のときは、入れ子のスライスの読み出しは、2次元の配列と同じ要素を読む -/
theorem readRows_inside (zero : α) (rows : List (List α)) (i j : Int) (v : α) (h : readRow rows i j = some v) :
    readRows zero rows i j = v := by
  unfold readRow at h
  cases hi : readArray rows i with
  | none => simp [hi] at h
  | some row =>
    simp only [hi, Option.bind_some] at h
    simp [readRows, readSlice, hi, h]

witness readRows_inside 0 [[1, 2]] 0 1 2 rfl

/-- 外側の添字が範囲の外の、入れ子のスライスの読み出しは、ゼロ値になる -/
theorem readRows_outside (zero : α) (rows : List (List α)) (i j : Int) (h : i < 0 ∨ (rows.length : Int) ≤ i) :
    readRows zero rows i j = zero := by
  have : ¬ (0 ≤ i ∧ i < (rows.length : Int)) := by omega
  simp [readRows, readSlice, readArray, position, this]

witness readRows_outside 0 [[1, 2]] (-1) 0 (by decide)

/-- 外側の添字が範囲の外の、入れ子のスライスへの書き込みは、中身を変えない -/
theorem writeRows_outside (rows : List (List α)) (i j : Int) (v : α) (h : i < 0 ∨ (rows.length : Int) ≤ i) :
    writeRows rows i j v = rows := writeSlice_outside _ _ _ h

witness writeRows_outside [[1, 2]] (-1) 0 5 (by decide)

/-- 内側の添字が範囲の外の、入れ子のスライスへの書き込みは、中身を変えない -/
theorem writeRows_beyond (rows : List (List α)) (i j : Int) (v : α)
    (h : j < 0 ∨ ((readSlice [] rows i).length : Int) ≤ j) : writeRows rows i j v = rows := by
  rw [writeRows, writeSlice_outside _ _ _ h]
  by_cases hi : 0 ≤ i ∧ i < (rows.length : Int)
  · have hn : i.toNat < rows.length := by omega
    simp [writeSlice, writeArray, readSlice, readArray, position, hi, hn]
  · simp [writeSlice, writeArray, position, hi]

witness writeRows_beyond [[1, 2]] 0 2 5 (by decide)

/-- `p + n` が指す位置は、`p` の位置に `n` を足したものである -/
theorem offset_plus {p q : Pointer} {n : Int} (h : plus p n = some q) : (q.offset : Int) = (p.offset : Int) + n := by
  unfold plus at h
  split at h
  · cases h
    simp; omega
  · simp at h

witness offset_plus (p := ⟨1⟩) (n := 2) rfl

/-- `(p + n) - n` は、`p` に戻る -/
theorem minus_plus {p q : Pointer} {n : Int} (h : plus p n = some q) : minus q n = some p := by
  have hq := offset_plus h
  have hp : (0 : Int) ≤ (q.offset : Int) + -n := by omega
  simp only [minus, plus, hp, ite_true, Option.some.injEq]
  cases p
  simp at *
  omega

witness minus_plus (p := ⟨1⟩) (n := 2) rfl

/-- `(p + n) - p` は、`n` である -/
theorem gap_plus {p q : Pointer} {n : Int} (h : plus p n = some q) : gap q p = n := by
  have hq := offset_plus h
  simp only [gap]
  omega

witness gap_plus (p := ⟨1⟩) (n := 2) rfl

/-- `p + (q - p)` は、`q` である -/
theorem plus_gap (p q : Pointer) : plus p (gap q p) = some q := by
  have h : (0 : Int) ≤ (p.offset : Int) + gap q p := by simp only [gap]; omega
  simp only [plus, h, ite_true, Option.some.injEq]
  cases q
  simp [gap]
  omega

/-- `p[n]` は、`p` の位置に `n` を足した添字の、配列の要素である -/
theorem load_eq_readArray (array : List α) (p : Pointer) (n : Int) :
    load array p n = readArray array ((p.offset : Int) + n) := by
  unfold load plus readArray position
  by_cases h0 : 0 ≤ (p.offset : Int) + n
  · by_cases h1 : (p.offset : Int) + n < array.length
    · simp [h0, h1, Decay.deref]
    · have h2 : array.length ≤ ((p.offset : Int) + n).toNat := by omega
      simp [h0, h1, Decay.deref]
  · simp [h0]

/-- `p[n] = v` は、`p` の位置に `n` を足した添字の、配列の要素への代入と同じ結果になる -/
theorem store_eq_writeArray (array : List α) (p : Pointer) (n : Int) (v : α) :
    store array p n v = writeArray array ((p.offset : Int) + n) v := by
  unfold store plus writeArray position
  by_cases h0 : 0 ≤ (p.offset : Int) + n
  · by_cases h1 : (p.offset : Int) + n < array.length
    · have h2 : ((p.offset : Int) + n).toNat < array.length := by omega
      simp [h0, h1, h2, Decay.store, Decay.write]
    · have h2 : ¬ ((p.offset : Int) + n).toNat < array.length := by omega
      simp [h0, h1, h2]
  · simp [h0]

/-- `Decay.advance`（位置と量が自然数の加算）は、`plus` の、量が負でない場合である -/
theorem plus_natCast (p : Pointer) (n : Nat) : plus p (n : Int) = some (Decay.advance p n) := by
  have h : (0 : Int) ≤ (p.offset : Int) + (n : Int) := by omega
  simp only [plus, h, ite_true, Decay.advance, Option.some.injEq, Pointer.mk.injEq]
  omega

/-! ## 要素の位置と、64ビットのアドレスの計算 -/

/-- 64ビットへ広げた値は、要素の数を64ビットの値にしたものである（全ての幅の整数） -/
theorem ofInt_elems (s : Bool) (n : BitVec w) : BitVec.ofInt 64 (elems s n) = count s n := by
  cases s
  · simp [elems, count]
  · simp [elems, count, BitVec.signExtend]

/-- 72ビットへ広げた値も、同じである -/
theorem ofInt_elems72 (s : Bool) (n : BitVec w) : BitVec.ofInt 72 (elems s n) = count72 s n := by
  cases s
  · simp [elems, count72]
  · simp [elems, count72, BitVec.signExtend]

/-- `p + n` のアドレスは、`p` のアドレスに、要素の数と要素の大きさの積を足したものである -/
theorem addressPlus_eq (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) :
    addressPlus size p s n = BitVec.ofInt 64 ((p.toNat : Int) + elems s n * size) := by
  rw [BitVec.ofInt_add, BitVec.ofInt_mul, ofInt_elems]
  simp [addressPlus]

/-- `p - n` のアドレスは、`p` のアドレスから、要素の数と要素の大きさの積を引いたものである -/
theorem addressMinus_eq (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) :
    addressMinus size p s n = BitVec.ofInt 64 ((p.toNat : Int) - elems s n * size) := by
  rw [Int.sub_eq_add_neg, BitVec.ofInt_add, BitVec.ofInt_neg, BitVec.ofInt_mul, ofInt_elems]
  simp [addressMinus, BitVec.sub_eq_add_neg]

/-- 配列の要素のアドレスを、数で書いた形 -/
theorem address_eq (base : BitVec 64) (size : Nat) (p : Pointer) :
    address base size p = BitVec.ofInt 64 ((base.toNat : Int) + (p.offset : Int) * size) := by
  rw [BitVec.ofInt_add]
  simp only [address, BitVec.ofInt_natCast, BitVec.ofNat_toNat, BitVec.setWidth_eq]
  rw [← BitVec.ofInt_natCast]
  simp

/-- 位置で求めた `p + n` のアドレスは、アドレスで求めた `p + n` と同じである -/
theorem address_plus {p q : Pointer} (base : BitVec 64) (size : Nat) (s : Bool) (n : BitVec w)
    (h : plus p (elems s n) = some q) :
    addressPlus size (address base size p) s n = address base size q := by
  have hq := offset_plus h
  rw [address_eq base size q, hq, Int.add_mul, ← Int.add_assoc, BitVec.ofInt_add, ← address_eq, BitVec.ofInt_mul,
    ofInt_elems]
  simp [addressPlus]

witness address_plus (p := ⟨1⟩) 0#64 4 true 2#32 rfl

/-- 位置で求めた `p - n` のアドレスは、アドレスで求めた `p - n` と同じである -/
theorem address_minus {p q : Pointer} (base : BitVec 64) (size : Nat) (s : Bool) (n : BitVec w)
    (h : minus p (elems s n) = some q) :
    addressMinus size (address base size p) s n = address base size q := by
  have hq := offset_plus h
  rw [address_eq base size q, hq, Int.add_mul, ← Int.add_assoc, BitVec.ofInt_add, ← address_eq, BitVec.ofInt_mul,
    BitVec.ofInt_neg, ofInt_elems]
  simp [addressMinus, BitVec.sub_eq_add_neg, BitVec.neg_mul]

witness address_minus (p := ⟨3⟩) 0#64 4 true 2#32 rfl

/-! ## 値を規定しない条件 -/

/-- 64ビットまでの整数の、要素の数の範囲 -/
theorem elems_bounds (s : Bool) (n : BitVec w) (hw : w ≤ 64) :
    -(2 ^ 64 : Int) ≤ elems s n ∧ elems s n ≤ 2 ^ 64 := by
  have hp : (2 : Nat) ^ w ≤ 2 ^ 64 := Nat.pow_le_pow_right (by decide) hw
  cases s
  · have h := n.isLt
    simp only [elems, Bool.false_eq_true, ite_false]
    omega
  · have h1 := BitVec.two_mul_toInt_lt (x := n)
    have h2 := BitVec.le_two_mul_toInt (x := n)
    have hq : (2 : Int) ^ w ≤ 2 ^ 64 := by exact_mod_cast hp
    simp only [elems, ite_true]
    omega

witness elems_bounds true 2#32 (by decide)

/-- 要素の数と、64バイトまでの要素の大きさの積の範囲 -/
theorem scaled_bounds (s : Bool) (n : BitVec w) (size : Nat) (hw : w ≤ 64) (hs : size ≤ 64) :
    -(2 ^ 70 : Int) ≤ elems s n * size ∧ elems s n * size ≤ 2 ^ 70 := by
  obtain ⟨h1, h2⟩ := elems_bounds s n hw
  have hs' : (size : Int) ≤ 64 := by omega
  have h0 : (0 : Int) ≤ size := by omega
  constructor
  · have a : -(2 ^ 64 : Int) * size ≤ elems s n * size := Int.mul_le_mul_of_nonneg_right h1 h0
    have b : (2 ^ 64 : Int) * size ≤ 2 ^ 64 * 64 := Int.mul_le_mul_of_nonneg_left hs' (by decide)
    omega
  · have a : elems s n * size ≤ (2 ^ 64 : Int) * size := Int.mul_le_mul_of_nonneg_right h2 h0
    have b : (2 ^ 64 : Int) * size ≤ 2 ^ 64 * 64 := Int.mul_le_mul_of_nonneg_left hs' (by decide)
    omega

witness scaled_bounds true 2#32 4 (by decide) (by decide)

/-- 72ビットの値の上位8ビットが `0` になるのは、元の数が64ビットに収まるときだけである -/
theorem upper_zero (v : Int) (h1 : -(2 ^ 71 : Int) ≤ v) (h2 : v < 2 ^ 71) :
    ((BitVec.ofInt 72 v).extractLsb' 64 8 != 0#8) = false ↔ 0 ≤ v ∧ v < 2 ^ 64 := by
  simp only [bne_eq_false_iff_eq, ← BitVec.toNat_inj, BitVec.extractLsb'_toNat, BitVec.toNat_ofInt,
    BitVec.toNat_ofNat, Nat.shiftRight_eq_div_pow]
  omega

witness upper_zero 5 (by decide) (by decide)

/-- `plusEscapes` が偽になるのは、`p + n` のアドレスを数で求めた値が、64ビットに収まるときだけである -/
theorem plusEscapes_iff (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) (hw : w ≤ 64) (hs : size ≤ 64) :
    plusEscapes size p s n = false ↔
      0 ≤ (p.toNat : Int) + elems s n * size ∧ (p.toNat : Int) + elems s n * size < 2 ^ 64 := by
  obtain ⟨h1, h2⟩ := scaled_bounds s n size hw hs
  have hp := p.isLt
  have e : p.setWidth 72 + count72 s n * BitVec.ofNat 72 size =
      BitVec.ofInt 72 ((p.toNat : Int) + elems s n * size) := by
    rw [BitVec.ofInt_add, BitVec.ofInt_mul, ofInt_elems72]
    simp
  rw [plusEscapes, e]
  exact upper_zero _ (by omega) (by omega)

witness plusEscapes_iff 4 0#64 true 2#32 (by decide) (by decide)

/-- `minusEscapes` が偽になるのは、`p - n` のアドレスを数で求めた値が、64ビットに収まるときだけである -/
theorem minusEscapes_iff (size : Nat) (p : BitVec 64) (s : Bool) (n : BitVec w) (hw : w ≤ 64) (hs : size ≤ 64) :
    minusEscapes size p s n = false ↔
      0 ≤ (p.toNat : Int) - elems s n * size ∧ (p.toNat : Int) - elems s n * size < 2 ^ 64 := by
  obtain ⟨h1, h2⟩ := scaled_bounds s n size hw hs
  have hp := p.isLt
  have e : p.setWidth 72 - count72 s n * BitVec.ofNat 72 size =
      BitVec.ofInt 72 ((p.toNat : Int) - elems s n * size) := by
    rw [Int.sub_eq_add_neg, BitVec.ofInt_add, BitVec.ofInt_neg, BitVec.ofInt_mul, ofInt_elems72]
    simp [BitVec.sub_eq_add_neg]
  rw [minusEscapes, e]
  exact upper_zero _ (by omega) (by omega)

witness minusEscapes_iff 4 8#64 true 2#32 (by decide) (by decide)

/-- 64バイトまでの要素の大きさは、符号付き64ビットの値にしても変わらない -/
theorem size_toInt (size : Nat) (hs : size ≤ 64) : (BitVec.ofNat 64 size).toInt = (size : Int) := by
  have h : (BitVec.ofNat 64 size).toNat = size := by
    rw [BitVec.toNat_ofNat]
    omega
  rw [BitVec.toInt_eq_toNat_of_lt (by omega), h]

witness size_toInt 4 (by decide)

/-- `gapEscapes` が偽になるのは、差のバイト数が、符号付き64ビットに収まるときだけである -/
theorem gapEscapes_iff (size : Nat) (k : BitVec 64) (hs : size ≤ 64) :
    gapEscapes size k = false ↔ -(2 ^ 63 : Int) ≤ k.toInt * size ∧ k.toInt * size < 2 ^ 63 := by
  simp only [gapEscapes, BitVec.smulOverflow, size_toInt size hs, Bool.or_eq_false_iff, decide_eq_false_iff_not]
  omega

witness gapEscapes_iff 4 2#64 (by decide)

/-- 差のバイト数が収まるときは、2つのアドレスの差を要素の大きさで割ると、要素の数になる -/
theorem gap_address (size : Nat) (p k : BitVec 64) (h0 : 0 < size) (hs : size ≤ 64) (h : gapEscapes size k = false) :
    (addressPlus size p true k - p).sdiv (BitVec.ofNat 64 size) = k := by
  have hb := (gapEscapes_iff size k hs).mp h
  have e : addressPlus size p true k - p = BitVec.ofInt 64 (k.toInt * size) := by
    rw [BitVec.ofInt_mul]
    simp [addressPlus, count, BitVec.add_comm p, BitVec.add_sub_cancel]
  have hi : (BitVec.ofInt 64 (k.toInt * size)).toInt = k.toInt * size := by
    rw [BitVec.toInt_ofInt]
    simp only [Int.bmod]
    omega
  apply BitVec.eq_of_toInt_eq
  rw [e, BitVec.toInt_sdiv, hi, size_toInt size hs]
  have : (k.toInt * (size : Int)).tdiv size = k.toInt := Int.mul_tdiv_cancel _ (by omega)
  rw [this]
  exact BitVec.toInt_bmod_cancel k

witness gap_address 4 0#64 2#64 (by decide) (by decide) rfl

end CmVerify.Spec.Index.Test
