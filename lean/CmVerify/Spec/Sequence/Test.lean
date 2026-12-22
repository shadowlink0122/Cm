import CmVerify.Spec.Sequence

/-!
# `Spec/Sequence.lean` の定義の確認

`Spec/Sequence.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアルに書かれた例（`docs/tutorials/ja/advanced/slices.md` の「スライスの比較」、`docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」）
- 規則から手で決まる例（空の並び、1つの要素だけ違う並び、長さの違う並び、片方がもう片方の先頭と同じ並び）
- 短い並びの全ての組についての性質（自分自身と等しい、左右を入れ替えても同じ、`!=` は `==` の否定、並びが同じことと一致する）
- 浮動小数の値の種類の分け方と、Leanの `Float` と `Float32` の `==` との比較

Leanの `Float` と `Float32` は、定義の書き間違いを見つけるための道具で、期待値の根拠にはしない。
-/

namespace CmVerify.Spec.Sequence.Test

open CmVerify.Spec

/-- 結果が決まっていて、値が `b` である -/
def is (r : Res Bool) (b : Bool) : Bool := !r.panic && !r.unspec && r.val == b

/-- 結果を規定しない -/
def isOpen (r : Res Bool) : Bool := !r.panic && r.unspec

/-- `int` の要素の並びどうしの `==` と `!=` -/
def eqInt (xs ys : List Int) : Res Bool := eq (intElem 32) xs ys
def neInt (xs ys : List Int) : Res Bool := ne (intElem 32) xs ys

-- チュートリアルの「スライスの比較」: `a = [1, 2, 3]`、`b = [1, 2, 3]`、`c = [1, 2]` のとき、`a == b` は `true`、`a == c` は `false`、`a != c` は `true`
#guard is (eqInt [1, 2, 3] [1, 2, 3]) true
#guard is (eqInt [1, 2, 3] [1, 2]) false
#guard is (neInt [1, 2, 3] [1, 2]) true
-- チュートリアルの「スライスの比較」: 空のスライスどうしは等しい
#guard is (eqInt [] []) true
#guard is (neInt [] []) false
-- チュートリアルの「Eq - 等価比較」: `items` が `[1, 2, 3]` どうしなら等しく、片方へ `4` を足すと等しくない（長さが違う）
#guard is (eqInt [1, 2, 3] [1, 2, 3]) true && is (eqInt [1, 2, 3] [1, 2, 3, 4]) false
-- チュートリアルの「Eq - 等価比較」: `fixed` が `[7, 8, 9]` どうしなら等しい
#guard is (eqInt [7, 8, 9] [7, 8, 9]) true

-- 1つの要素だけが違う並び（先頭、中ほど、末尾）
#guard is (eqInt [1, 2, 3] [9, 2, 3]) false
#guard is (eqInt [1, 2, 3] [1, 9, 3]) false
#guard is (eqInt [1, 2, 3] [1, 2, 9]) false
-- 長さの違う並びと、片方がもう片方の先頭と同じ並び
#guard is (eqInt [1, 2] [1, 2, 3]) false && is (eqInt [1, 2, 3] [1, 2]) false
#guard is (eqInt [] [0]) false && is (eqInt [0] []) false
-- 同じ要素を、違う順に並べた並び
#guard is (eqInt [1, 2, 3] [3, 2, 1]) false && is (eqInt [1, 2] [2, 1]) false
-- 要素の数だけが違う、同じ値の並び
#guard is (eqInt [5, 5] [5, 5, 5]) false && is (eqInt [5, 5, 5] [5, 5, 5]) true

/-- `0` と `1` でできた、長さ3までの全ての並び -/
def small : List (List Int) :=
  let step := fun (ls : List (List Int)) => ls.flatMap fun l => [0 :: l, 1 :: l]
  let l0 : List (List Int) := [[]]
  let l1 := step l0
  let l2 := step l1
  let l3 := step l2
  l0 ++ l1 ++ l2 ++ l3

#guard small.length == 15

-- 並びの `==` は、並びが同じであることと一致する
#guard small.all fun xs => small.all fun ys => is (eqInt xs ys) (xs == ys)
-- `!=` は `==` の否定である
#guard small.all fun xs => small.all fun ys => is (neInt xs ys) (xs != ys)
-- 左右を入れ替えても、結果は同じである
#guard small.all fun xs => small.all fun ys => (eqInt xs ys).val == (eqInt ys xs).val
-- 自分自身と等しい
#guard small.all fun xs => is (eqInt xs xs) true

-- 整数の要素は、型の幅のビット列で比べる
#guard is (intElem 8 (-1) (-1)) true && is (intElem 8 127 (-128)) false
#guard is (intElem 64 9223372036854775807 (-9223372036854775808)) false
#guard is (intElem 64 (-9223372036854775808) (-9223372036854775808)) true
-- 上位のバイトだけが違う値は、等しくない
#guard is (intElem 32 1 16777217) false && is (intElem 64 1 72057594037927937) false
-- `bool` の要素
#guard is (boolElem true true) true && is (boolElem false false) true && is (boolElem true false) false

-- `string` の要素は、内容で比べる
#guard is (textElem "ab" "ab") true && is (textElem "ab" "abc") false && is (textElem "" "") true
#guard is (textElem "ab" ("a" ++ "b")) true
#guard is (textElem "ab" "aB") false && is (textElem "あい" "あい") true && is (textElem "あい" "あ") false
#guard is (eq textElem ["ab", "cd"] ["a" ++ "b", "c" ++ "d"]) true
#guard is (eq textElem ["ab", "cd"] ["ab", "ce"]) false
#guard is (eq textElem ["ab", ""] ["ab"]) false && is (eq textElem [""] [""]) true

-- 浮動小数の形式の幅
#guard binary32.width == 32 && binary64.width == 64

-- 浮動小数の値の種類（binary64）
#guard kind binary64 0x7FF8000000000000 == .nan
#guard kind binary64 0x7FF8000000000001 == .nan
#guard kind binary64 0xFFF8000000000000 == .nan
#guard kind binary64 0x7FF0000000000001 == .nan
#guard kind binary64 0x7FF0000000000000 == .other
#guard kind binary64 0xFFF0000000000000 == .other
#guard kind binary64 0 == .zero
#guard kind binary64 0x8000000000000000 == .zero
#guard kind binary64 1 == .other
#guard kind binary64 0x3FF8000000000000 == .other
#guard kind binary64 0x7FEFFFFFFFFFFFFF == .other
-- 浮動小数の値の種類（binary32）
#guard kind binary32 0x7FC00000 == .nan
#guard kind binary32 0x7F800001 == .nan
#guard kind binary32 0xFFC00000 == .nan
#guard kind binary32 0x7F800000 == .other
#guard kind binary32 0xFF800000 == .other
#guard kind binary32 0 == .zero
#guard kind binary32 0x80000000 == .zero
#guard kind binary32 1 == .other
#guard kind binary32 0x3FC00000 == .other

-- `NaN` どうしは、ビット列が同じでも違っても、結果を規定しない
#guard isOpen (floatElem binary64 0x7FF8000000000000 0x7FF8000000000000)
#guard isOpen (floatElem binary64 0x7FF8000000000000 0x7FF8000000000001)
#guard isOpen (floatElem binary32 0x7FC00000 0x7FC00000)
#guard isOpen (floatElem binary32 0x7FC00000 0xFFC00000)
-- `NaN` と、`NaN` でない値は、等しくない
#guard is (floatElem binary64 0x7FF8000000000000 0x3FF8000000000000) false
#guard is (floatElem binary64 0 0x7FF8000000000000) false
#guard is (floatElem binary64 0x7FF0000000000000 0x7FF8000000000000) false
#guard is (floatElem binary32 0x7FC00000 0x7F800000) false
-- 符号の同じ零どうしは等しく、`0.0` と `-0.0` は結果を規定しない
#guard is (floatElem binary64 0 0) true
#guard is (floatElem binary64 0x8000000000000000 0x8000000000000000) true
#guard isOpen (floatElem binary64 0 0x8000000000000000)
#guard isOpen (floatElem binary64 0x8000000000000000 0)
#guard isOpen (floatElem binary32 0 0x80000000)
-- それ以外の値は、ビット列が同じときに等しい
#guard is (floatElem binary64 0x3FF8000000000000 0x3FF8000000000000) true
#guard is (floatElem binary64 0x3FF8000000000000 0x3FF8000000000001) false
#guard is (floatElem binary64 0x3FF8000000000000 0xBFF8000000000000) false
#guard is (floatElem binary64 0x7FF0000000000000 0x7FF0000000000000) true
#guard is (floatElem binary64 0x7FF0000000000000 0xFFF0000000000000) false
#guard is (floatElem binary64 0 1) false
#guard is (floatElem binary32 0x3FC00000 0x3FC00000) true
#guard is (floatElem binary32 0x3FC00000 0x3FC00001) false

/-- 種類の違う値を集めたビット列（binary64） -/
def bits64 : List Nat := [
  0, 0x8000000000000000, 1, 0x8000000000000001, 0x000FFFFFFFFFFFFF, 0x0010000000000000,
  0x3FF0000000000000, 0x3FF8000000000000, 0x3FF8000000000001, 0xBFF8000000000000, 0x4004000000000000,
  0x7FEFFFFFFFFFFFFF, 0xFFEFFFFFFFFFFFFF, 0x7FF0000000000000, 0xFFF0000000000000,
  0x7FF8000000000000, 0x7FF8000000000001, 0xFFF8000000000000, 0x7FF0000000000001 ]

/-- 種類の違う値を集めたビット列（binary32） -/
def bits32 : List Nat := [
  0, 0x80000000, 1, 0x80000001, 0x007FFFFF, 0x00800000, 0x3F800000, 0x3FC00000, 0x3FC00001, 0xBFC00000,
  0x7F7FFFFF, 0xFF7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000, 0x7FC00001, 0xFFC00000, 0x7F800001 ]

-- 結果が決まる組では、Leanの `Float` の `==` と同じ結果になる
#guard bits64.all fun a => bits64.all fun b =>
  let r := floatElem binary64 a b
  r.unspec || r.val == (Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64)
-- 結果が決まる組では、Leanの `Float32` の `==` と同じ結果になる
#guard bits32.all fun a => bits32.all fun b =>
  let r := floatElem binary32 a b
  r.unspec || r.val == (Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32)
-- 結果を規定しない組は、値の一致とビット列の一致が食い違う組（同じビット列の `NaN` どうし、`0.0` と `-0.0`）と、ビット列の違う `NaN` どうしだけである
#guard bits64.all fun a => bits64.all fun b =>
  let r := floatElem binary64 a b
  let byValue := Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64
  let byBits := a == b
  r.unspec == (byValue != byBits || (kind binary64 a == .nan && kind binary64 b == .nan))
#guard bits32.all fun a => bits32.all fun b =>
  let r := floatElem binary32 a b
  let byValue := Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32
  let byBits := a == b
  r.unspec == (byValue != byBits || (kind binary32 a == .nan && kind binary32 b == .nan))
-- 種類の分け方は、Leanの `Float` の `isNaN` と、零との比較に一致する
#guard bits64.all fun a => (kind binary64 a == .nan) == (Float.ofBits a.toUInt64).isNaN
#guard bits64.all fun a => (kind binary64 a == .zero) == (Float.ofBits a.toUInt64 == 0.0)
#guard bits32.all fun a => (kind binary32 a == .nan) == (Float32.ofBits a.toUInt32).isNaN
#guard bits32.all fun a => (kind binary32 a == .zero) == (Float32.ofBits a.toUInt32 == 0.0)

/-- `double` の要素の並びどうしの `==` と `!=` -/
def eqF (xs ys : List Nat) : Res Bool := eq (floatElem binary64) xs ys
def neF (xs ys : List Nat) : Res Bool := ne (floatElem binary64) xs ys

/-- `1.5`、`NaN`、`0.0`、`-0.0` のビット列 -/
def one : Nat := 0x3FF8000000000000
def nan : Nat := 0x7FF8000000000000
def pz : Nat := 0
def nz : Nat := 0x8000000000000000

-- 規定しない組だけが残る並びは、結果を規定しない
#guard isOpen (eqF [nan, one] [nan, one]) && isOpen (neF [nan, one] [nan, one])
#guard isOpen (eqF [pz, one] [nz, one]) && isOpen (neF [pz, one] [nz, one])
#guard isOpen (eqF [pz, nan] [nz, nan])
-- 等しくない組が他にあれば、等しくない
#guard is (eqF [nan, one] [nan, pz]) false && is (neF [nan, one] [nan, pz]) true
#guard is (eqF [one, pz] [pz, nz]) false
-- 長さが違えば、等しくない
#guard is (eqF [nan] [nan, nan]) false && is (eqF [pz] []) false
-- `NaN` を含まず、零の符号も同じなら、結果が決まる
#guard is (eqF [one, pz, nz] [one, pz, nz]) true && is (neF [one, pz, nz] [one, pz, nz]) false

-- 構造体の要素は、全てのフィールドが等しいときに等しい
#guard is (recordElem 32 [1, 2] [1, 2]) true && is (recordElem 32 [1, 2] [1, 3]) false && is (recordElem 32 [1, 2] [9, 2]) false
#guard is (eq (recordElem 64) [[1, 2], [3, 4]] [[1, 2], [3, 4]]) true
#guard is (eq (recordElem 64) [[1, 2], [3, 4]] [[1, 2], [3, 5]]) false
#guard is (eq (recordElem 64) [[1, 2], [3, 4]] [[1, 2]]) false

end CmVerify.Spec.Sequence.Test
