import CmVerify.Spec.Equal

/-!
# `Spec/Equal.lean` の定義の確認

`Spec/Equal.lean` の定義を、ビルドのときに次の方法で確かめる。

- 仕様書とチュートリアルに書かれた例（10.7節、10.16節、`with-keyword.md` の「Eq - 等価比較」と「ジェネリック構造体」、`operators.md` の「ジェネリック構造体の比較演算子impl」、`enums.md` の「等値比較（==）」）
- 規則から手で決まる例（1つのフィールドだけが違う構造体、鍵のフィールドだけを比べる実装、タグだけが違うenum、入れ子の値）
- 小さな値の全ての組についての性質（自分自身と等しい、左右を入れ替えても同じ、`!=` は `==` の否定）
- 浮動小数の値の種類の分け方と、Leanの `Float` と `Float32` の `==` との比較

Leanの `Float` と `Float32` は、定義の書き間違いを見つけるための道具で、期待値の根拠にはしない。
-/

namespace CmVerify.Spec.Equal.Test

open CmVerify.Spec

/-- 結果が決まっていて、値が `b` である -/
def is (r : Res Bool) (b : Bool) : Bool := !r.panic && !r.unspec && r.val == b

/-- 結果を規定しない -/
def isOpen (r : Res Bool) : Bool := !r.panic && r.unspec

/-- `int` の値 -/
def i32 (v : Int) : Value := .int 32 v

/-- `double` の値（ビット列） -/
def f64 (bits : Nat) : Value := .float binary64 bits

/-- `int` のフィールドを並べた、派生した実装の構造体 -/
def point (vs : List Int) : Value := .record .derived (vs.map i32)

/-- `int` の要素の並び -/
def ints (vs : List Int) : Value := .seq (vs.map i32)

-- `with-keyword.md` の「Eq - 等価比較」: `a` と `b` の `x` が `1`、`y` が `2` のとき、`a == b` は `true`、`a != b` は `false`
#guard is (eq (point [1, 2]) (point [1, 2])) true
#guard is (ne (point [1, 2]) (point [1, 2])) false
-- `with-keyword.md` の `Bag` の例: `items` が `[1, 2, 3]`、`fixed` が `[7, 8, 9]` どうしなら `true`、片方の `items` へ `4` を足すと `false`
#guard is (eq (.record .derived [ints [1, 2, 3], ints [7, 8, 9]]) (.record .derived [ints [1, 2, 3], ints [7, 8, 9]])) true
#guard is (eq (.record .derived [ints [1, 2, 3], ints [7, 8, 9]]) (.record .derived [ints [1, 2, 3, 4], ints [7, 8, 9]])) false
-- `with-keyword.md` の「ジェネリック構造体」: `first` が `1`、`second` が `"one"` どうしは等しい
#guard is (eq (.record .derived [i32 1, .text "one"]) (.record .derived [i32 1, .text "one"])) true
-- `with-keyword.md` の `Box<int[]>` の例: `v` が `[1, 2, 3]` どうしは `true`
#guard is (eq (.record .derived [ints [1, 2, 3]]) (.record .derived [ints [1, 2, 3]])) true
-- `operators.md` の `Vec2<int>` の例: `a` が `(1, 2)`、`b` が `(1, 3)` のとき、`a == b` は `false`（本体は `x` と `y` の両方を比べる）
#guard is (eq (.record (.custom [0, 1]) [i32 1, i32 2]) (.record (.custom [0, 1]) [i32 1, i32 3])) false
-- 10.7節: `Opt::Some(5) == Opt::Some(6)` は `false`
#guard is (eq (.variant 1 (some (i32 5))) (.variant 1 (some (i32 6)))) false
-- 10.7節: `S::Txt("abc")` と、連結で作った同じ内容の `S::Txt(a + b)` は等しい
#guard is (eq (.variant 0 (some (.text "abc"))) (.variant 0 (some (.text ("ab" ++ "c"))))) true
-- `enums.md` の「等値比較（==）」: `enum Opt { None, Some(int) }` の `a = Opt::Some(5)` は、`a == Opt::Some` が `true`
#guard is (tagIs (.variant 1 (some (i32 5))) 1) true
-- `enums.md` の `Msg` の例: `a == b` は `true`、`a != b` は `false`
#guard is (eq (.variant 1 (some (.text "abc"))) (.variant 1 (some (.text ("ab" ++ "c"))))) true
#guard is (ne (.variant 1 (some (.text "abc"))) (.variant 1 (some (.text ("ab" ++ "c"))))) false
-- `enums.md` の「ユニットバリアントを値として書く」: `auto n = Opt::None;` の `n == Opt::None` は `true`
#guard is (tagIs (.variant 0 none) 0) true && is (eq (.variant 0 none) (.variant 0 none)) true
-- 10.16節: `enum Opt { Some(int), None }` の `s = Opt::Some(2)` は、`s == Opt::Some` が `true`
#guard is (tagIs (.variant 0 (some (i32 2))) 0) true

-- 1つのフィールドだけが違う構造体（先頭、中ほど、末尾）
#guard is (eq (point [1, 2, 3]) (point [9, 2, 3])) false
#guard is (eq (point [1, 2, 3]) (point [1, 9, 3])) false
#guard is (eq (point [1, 2, 3]) (point [1, 2, 9])) false
#guard is (ne (point [1, 2, 3]) (point [1, 2, 9])) true
-- 整数のフィールドは、型の幅のビット列で比べる
#guard is (eq (.record .derived [.int 8 (-1)]) (.record .derived [.int 8 (-1)])) true
#guard is (eq (.record .derived [.int 8 127]) (.record .derived [.int 8 (-128)])) false
#guard is (eq (.record .derived [.int 64 1]) (.record .derived [.int 64 72057594037927937])) false
-- `bool` のフィールド
#guard is (eq (.record .derived [.bool true]) (.record .derived [.bool true])) true
#guard is (eq (.record .derived [.bool true]) (.record .derived [.bool false])) false
-- `string` のフィールドは、内容で比べる
#guard is (eq (.record .derived [.text "ab"]) (.record .derived [.text ("a" ++ "b")])) true
#guard is (eq (.record .derived [.text "ab"]) (.record .derived [.text "aB"])) false
#guard is (eq (.record .derived [.text ""]) (.record .derived [.text ""])) true
-- 値だけのenumのフィールドは、同じバリアントのときに等しい
#guard is (eq (.record .derived [.variant 2 none]) (.record .derived [.variant 2 none])) true
#guard is (eq (.record .derived [.variant 2 none]) (.record .derived [.variant 1 none])) false

-- 入れ子の構造体（`Eq` を実装したものと、実装していないもの）は、中のフィールドまで比べる
#guard is (eq (.record .derived [point [1, 2], i32 3]) (.record .derived [point [1, 2], i32 3])) true
#guard is (eq (.record .derived [point [1, 2], i32 3]) (.record .derived [point [1, 9], i32 3])) false
#guard is (eq (.record .derived [.record .plain [i32 1, .text "ab"], i32 3]) (.record .derived [.record .plain [i32 1, .text ("a" ++ "b")], i32 3])) true
#guard is (eq (.record .derived [.record .plain [i32 1, .text "ab"], i32 3]) (.record .derived [.record .plain [i32 1, .text "ac"], i32 3])) false
-- `Eq` を実装していない構造体どうしの `==` は、値を持たない（コンパイルエラーになる）
#guard isOpen (eq (.record .plain [i32 1]) (.record .plain [i32 1]))
#guard isOpen (ne (.record .plain [i32 1]) (.record .plain [i32 2]))

/-- 鍵（先頭のフィールド）だけを比べる実装の構造体 -/
def keyed (key note : Int) : Value := .record (.custom [0]) [i32 key, i32 note]

-- 鍵のフィールドだけを比べる実装は、他のフィールドが違っても等しく、鍵が違えば等しくない
#guard is (eq (keyed 1 10) (keyed 1 99)) true && is (ne (keyed 1 10) (keyed 1 99)) false
#guard is (eq (keyed 1 10) (keyed 2 10)) false && is (ne (keyed 1 10) (keyed 2 10)) true
-- 派生した実装は、フィールドの型が `Eq` を実装していれば、その `==` を使う（10.7節）
#guard is (eq (.record .derived [keyed 1 10, i32 5]) (.record .derived [keyed 1 99, i32 5])) true
#guard is (eq (.record .derived [keyed 1 10, i32 5]) (.record .derived [keyed 2 10, i32 5])) false
#guard is (eq (.record .derived [keyed 1 10, i32 5]) (.record .derived [keyed 1 10, i32 6])) false
-- 配列とスライスのフィールドの要素も、要素の型の `==` で比べる
#guard is (eq (.record .derived [.seq [keyed 1 10, keyed 2 20]]) (.record .derived [.seq [keyed 1 11, keyed 2 21]])) true
-- 利用者が `==` を定義した構造体が、enumのペイロードの中か、`Eq` を実装していない構造体の中にあるときは、結果を規定しない
#guard isOpen (eq (.variant 0 (some (keyed 1 10))) (.variant 0 (some (keyed 1 99))))
#guard isOpen (eq (.record .derived [.record .plain [keyed 1 10]]) (.record .derived [.record .plain [keyed 1 99]]))
-- タグが違えば、ペイロードを見ずに、等しくない
#guard is (eq (.variant 0 (some (keyed 1 10))) (.variant 1 (some (keyed 1 10)))) false

-- 配列とスライスのフィールド
#guard is (eq (.record .derived [ints [1, 2, 3]]) (.record .derived [ints [1, 2, 4]])) false
#guard is (eq (.record .derived [ints [1, 2, 3]]) (.record .derived [ints [1, 2]])) false
#guard is (eq (.record .derived [ints []]) (.record .derived [ints []])) true
#guard is (eq (.record .derived [.seq [.text "ab", .text "c"]]) (.record .derived [.seq [.text ("a" ++ "b"), .text "c"]])) true
#guard is (eq (.record .derived [.seq [.text "ab", .text "c"]]) (.record .derived [.seq [.text "ab", .text "d"]])) false

-- enumどうしの比較（同じタグで同じペイロード、同じタグで違うペイロード、違うタグ、ペイロードの無いバリアントどうし）
#guard is (eq (.variant 1 (some (i32 5))) (.variant 1 (some (i32 5)))) true
#guard is (ne (.variant 1 (some (i32 5))) (.variant 1 (some (i32 6)))) true
#guard is (eq (.variant 1 (some (i32 5))) (.variant 3 (some (i32 5)))) false
#guard is (eq (.variant 1 (some (i32 5))) (.variant 0 none)) false
#guard is (eq (.variant 0 none) (.variant 0 none)) true && is (eq (.variant 0 none) (.variant 2 none)) false
#guard is (ne (.variant 0 none) (.variant 0 none)) false && is (ne (.variant 0 none) (.variant 2 none)) true
-- 構造体のペイロードは、フィールドごとに比べる
#guard is (eq (.variant 1 (some (.record .plain [i32 1, i32 2]))) (.variant 1 (some (.record .plain [i32 1, i32 2])))) true
#guard is (eq (.variant 1 (some (.record .plain [i32 1, i32 2]))) (.variant 1 (some (.record .plain [i32 1, i32 3])))) false
#guard is (eq (.variant 1 (some (.record .plain [.text "ab", i32 2]))) (.variant 1 (some (.record .plain [.text ("a" ++ "b"), i32 2])))) true
-- 入れ子のenumのペイロードは、内側のenumも同じ規則で比べる
#guard is (eq (.variant 0 (some (.variant 1 (some (i32 5))))) (.variant 0 (some (.variant 1 (some (i32 5)))))) true
#guard is (eq (.variant 0 (some (.variant 1 (some (i32 5))))) (.variant 0 (some (.variant 1 (some (i32 6)))))) false
#guard is (eq (.variant 0 (some (.variant 1 (some (i32 5))))) (.variant 0 (some (.variant 0 none)))) false
-- 数値を要素とするスライスのペイロードは、長さと要素で比べる
#guard is (eq (.variant 0 (some (ints [1, 2, 3]))) (.variant 0 (some (ints [1, 2, 3])))) true
#guard is (eq (.variant 0 (some (ints [1, 2, 3]))) (.variant 0 (some (ints [1, 2])))) false
#guard is (eq (.variant 0 (some (ints [1, 2, 3]))) (.variant 0 (some (ints [1, 2, 4])))) false
-- `string` を要素とするスライスのペイロードは、タグが同じなら、長さや内容によらず規定しない
#guard isOpen (eq (.variant 0 (some (.seq [.text "a"]))) (.variant 0 (some (.seq [.text "a"]))))
#guard isOpen (eq (.variant 0 (some (.seq [.text "a"]))) (.variant 0 (some (.seq [.text "b"]))))
#guard isOpen (eq (.variant 0 (some (.seq [.text "a"]))) (.variant 0 (some (.seq [.text "a", .text "a"]))))
#guard isOpen (eq (.variant 0 (some (.record .plain [.seq [.text "a"]]))) (.variant 0 (some (.record .plain [.seq [.text "a"]]))))
#guard is (eq (.variant 0 (some (.seq [.text "a"]))) (.variant 1 (some (.seq [.text "a"])))) false
-- 派生した実装のフィールドでは、`string` を要素とするスライスも、長さと内容で比べる
#guard is (eq (.record .derived [.seq [.text "a"]]) (.record .derived [.seq [.text ("" ++ "a")]])) true
#guard is (eq (.record .derived [.seq [.text "a"]]) (.record .derived [.seq [.text "a", .text "a"]])) false
-- `Eq` を実装していない入れ子の構造体の中の配列とスライスも、同じ規則で比べる（この定義で決めた点）
#guard is (eq (.record .derived [.record .plain [ints [1, 2, 3], i32 1]]) (.record .derived [.record .plain [ints [1, 2, 3], i32 1]])) true
#guard is (eq (.record .derived [.record .plain [ints [1, 2, 3], i32 1]]) (.record .derived [.record .plain [ints [1, 2], i32 1]])) false
#guard is (eq (.record .derived [.record .plain [ints [1, 2, 3], i32 1]]) (.record .derived [.record .plain [ints [1, 2, 4], i32 1]])) false
#guard is (eq (.record .derived [.record .plain [.seq [.text "ab", .text "c"]]]) (.record .derived [.record .plain [.seq [.text ("a" ++ "b"), .text "c"]]])) true
#guard is (eq (.record .derived [.record .plain [.seq [.text "ab", .text "c"]]]) (.record .derived [.record .plain [.seq [.text "ab", .text "d"]]])) false
#guard is (eq (.record .derived [.record .plain [.seq [.text "ab"]]]) (.record .derived [.record .plain [.seq [.text "ab", .text "ab"]]])) false
#guard is (eq (.record .derived [.record .plain [.seq []]]) (.record .derived [.record .plain [.seq []]])) true

-- バリアントの名前との比較は、タグだけを比べる
#guard is (tagIs (.variant 1 (some (i32 5))) 1) true && is (tagIs (.variant 1 (some (i32 6))) 1) true
#guard is (tagIs (.variant 1 (some (i32 5))) 0) false && is (tagIs (.variant 0 none) 1) false
#guard is (tagIsNot (.variant 1 (some (i32 5))) 1) false && is (tagIsNot (.variant 0 none) 1) true
#guard isOpen (tagIs (i32 1) 1)

-- 形の違う値どうしは、規定しない
#guard isOpen (eq (i32 1) (.bool true)) && isOpen (eq (.int 32 1) (.int 64 1))
#guard isOpen (eq (point [1, 2]) (point [1, 2, 3])) && isOpen (eq (point [1]) (keyed 1 2))
#guard isOpen (eq (.variant 0 none) (.variant 0 (some (i32 1))))

/-- 小さな値の集まり（構造体、鍵だけを比べる構造体、enum、入れ子の値） -/
def small : List Value := [
  point [0, 0], point [0, 1], point [1, 0],
  keyed 0 0, keyed 0 1, keyed 1 0,
  .variant 0 none, .variant 1 (some (i32 0)), .variant 1 (some (i32 1)), .variant 2 (some (i32 0)),
  .record .derived [point [0, 1], .text "a"], .record .derived [point [0, 1], .text "b"],
  .record .derived [.record .plain [i32 0, .text "a"]], .record .derived [.record .plain [i32 1, .text "a"]],
  .variant 0 (some (.record .plain [i32 0, i32 1])), .variant 0 (some (.record .plain [i32 0, i32 2])) ]

#guard small.length == 16
-- 自分自身と等しい
#guard small.all fun x => is (eq x x) true
-- 左右を入れ替えても、結果は同じである
#guard small.all fun x => small.all fun y => (eq x y).unspec == (eq y x).unspec && (eq x y).val == (eq y x).val
-- `!=` は `==` の否定である
#guard small.all fun x => small.all fun y => (ne x y).unspec == (eq x y).unspec && (ne x y).val == !(eq x y).val
-- 鍵だけを比べる構造体を除けば、結果が決まる組の `==` は、値の木が同じであることと一致する
#guard small.all fun x => small.all fun y =>
  let r := eq x y
  let isKeyed := fun (v : Value) => match v with
    | .record (.custom _) _ => true
    | _ => false
  r.unspec || isKeyed x || isKeyed y || r.val == (x == y)

-- 浮動小数の形式の幅
#guard binary32.width == 32 && binary64.width == 64

-- 浮動小数の値の種類（binary64）
#guard floatKind binary64 0x7FF8000000000000 == .nan
#guard floatKind binary64 0x7FF8000000000001 == .nan
#guard floatKind binary64 0xFFF8000000000000 == .nan
#guard floatKind binary64 0x7FF0000000000001 == .nan
#guard floatKind binary64 0x7FF0000000000000 == .other
#guard floatKind binary64 0xFFF0000000000000 == .other
#guard floatKind binary64 0 == .zero
#guard floatKind binary64 0x8000000000000000 == .zero
#guard floatKind binary64 1 == .other
#guard floatKind binary64 0x3FF8000000000000 == .other
-- 浮動小数の値の種類（binary32）
#guard floatKind binary32 0x7FC00000 == .nan
#guard floatKind binary32 0x7F800001 == .nan
#guard floatKind binary32 0xFFC00000 == .nan
#guard floatKind binary32 0x7F800000 == .other
#guard floatKind binary32 0 == .zero
#guard floatKind binary32 0x80000000 == .zero
#guard floatKind binary32 0x3FC00000 == .other

/-- `1.5`、`NaN`、別のビット列の `NaN`、`0.0`、`-0.0`、正の無限大のビット列（binary64） -/
def one : Nat := 0x3FF8000000000000
def nan : Nat := 0x7FF8000000000000
def nan2 : Nat := 0x7FF8000000000001
def pz : Nat := 0
def nz : Nat := 0x8000000000000000
def inf : Nat := 0x7FF0000000000000

/-- `double` のフィールドと `int` のフィールドを持つ、派生した実装の構造体 -/
def withFloat (bits : Nat) : Value := .record .derived [f64 bits, i32 1]

/-- `Eq` を実装していない構造体（`double` のフィールド1つ）をフィールドに持つ、派生した実装の構造体 -/
def nestedFloat (bits : Nat) : Value := .record .derived [.record .plain [f64 bits], i32 1]

/-- `double` のペイロードを持つenum -/
def floatPayload (bits : Nat) : Value := .variant 0 (some (f64 bits))

-- 派生した実装の浮動小数のフィールドは、スカラーの `==` と同じ規則で比べる
#guard is (eq (withFloat one) (withFloat one)) true && is (ne (withFloat one) (withFloat one)) false
#guard is (eq (withFloat nan) (withFloat nan)) false && is (ne (withFloat nan) (withFloat nan)) true
#guard is (eq (withFloat nan) (withFloat nan2)) false && is (eq (withFloat nan) (withFloat one)) false
#guard is (eq (withFloat pz) (withFloat nz)) true && is (ne (withFloat pz) (withFloat nz)) false
#guard is (eq (withFloat inf) (withFloat inf)) true && is (eq (withFloat inf) (withFloat one)) false
-- `Eq` を実装していない入れ子の構造体の中の浮動小数も、同じ規則で比べる（この定義で決めた点）
#guard is (eq (nestedFloat one) (nestedFloat one)) true
#guard is (eq (nestedFloat nan) (nestedFloat nan)) false && is (ne (nestedFloat nan) (nestedFloat nan)) true
#guard is (eq (nestedFloat pz) (nestedFloat nz)) true && is (ne (nestedFloat pz) (nestedFloat nz)) false
-- 配列とスライスのフィールドの中の浮動小数の要素も、同じ規則で比べる
#guard is (eq (.record .derived [.seq [f64 nan, f64 one]]) (.record .derived [.seq [f64 nan, f64 one]])) false
#guard is (eq (.record .derived [.seq [f64 pz, f64 one]]) (.record .derived [.seq [f64 nz, f64 one]])) true
-- 浮動小数のペイロードの、`NaN` どうしと、`0.0` と `-0.0` は、結果を規定しない（10.7節）
#guard isOpen (eq (floatPayload nan) (floatPayload nan)) && isOpen (ne (floatPayload nan) (floatPayload nan))
#guard isOpen (eq (floatPayload nan) (floatPayload nan2))
#guard isOpen (eq (floatPayload pz) (floatPayload nz)) && isOpen (eq (floatPayload nz) (floatPayload pz))
-- それ以外のペイロードは、結果が決まる
#guard is (eq (floatPayload one) (floatPayload one)) true && is (eq (floatPayload one) (floatPayload inf)) false
#guard is (eq (floatPayload nan) (floatPayload one)) false && is (eq (floatPayload pz) (floatPayload pz)) true
#guard is (eq (floatPayload nz) (floatPayload nz)) true && is (eq (floatPayload pz) (floatPayload one)) false
-- ペイロードの構造体の中の浮動小数も、ペイロードの中として扱う
#guard isOpen (eq (.variant 0 (some (.record .plain [f64 nan]))) (.variant 0 (some (.record .plain [f64 nan]))))
#guard is (eq (.variant 0 (some (.record .plain [f64 one]))) (.variant 0 (some (.record .plain [f64 one])))) true
-- タグが違えば、ペイロードが `NaN` でも、等しくない
#guard is (eq (.variant 0 (some (f64 nan))) (.variant 1 (some (f64 nan)))) false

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

-- 構造体のフィールドとしての比較は、全ての組で結果が決まり、Leanの `Float` と `Float32` の `==` と同じ結果になる
#guard bits64.all fun a => bits64.all fun b =>
  is (floatEq .field binary64 a b) (Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64)
#guard bits32.all fun a => bits32.all fun b =>
  is (floatEq .field binary32 a b) (Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32)
#guard bits64.all fun a => bits64.all fun b =>
  is (floatEq .inner binary64 a b) (Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64)
-- ペイロードとしての比較は、結果が決まる組では、Leanの `Float` と `Float32` の `==` と同じ結果になる
#guard bits64.all fun a => bits64.all fun b =>
  let r := floatEq .payload binary64 a b
  r.unspec || r.val == (Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64)
#guard bits32.all fun a => bits32.all fun b =>
  let r := floatEq .payload binary32 a b
  r.unspec || r.val == (Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32)
-- ペイロードとしての比較で結果を規定しない組は、値の一致とビット列の一致が食い違う組（同じビット列の `NaN` どうし、`0.0` と `-0.0`）と、ビット列の違う `NaN` どうしだけである
#guard bits64.all fun a => bits64.all fun b =>
  let r := floatEq .payload binary64 a b
  let byValue := Float.ofBits a.toUInt64 == Float.ofBits b.toUInt64
  let byBits := a == b
  r.unspec == (byValue != byBits || (floatKind binary64 a == .nan && floatKind binary64 b == .nan))
#guard bits32.all fun a => bits32.all fun b =>
  let r := floatEq .payload binary32 a b
  let byValue := Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32
  let byBits := a == b
  r.unspec == (byValue != byBits || (floatKind binary32 a == .nan && floatKind binary32 b == .nan))
-- 種類の分け方は、Leanの `Float` の `isNaN` と、零との比較に一致する
#guard bits64.all fun a => (floatKind binary64 a == .nan) == (Float.ofBits a.toUInt64).isNaN
#guard bits64.all fun a => (floatKind binary64 a == .zero) == (Float.ofBits a.toUInt64 == 0.0)
#guard bits32.all fun a => (floatKind binary32 a == .nan) == (Float32.ofBits a.toUInt32).isNaN
#guard bits32.all fun a => (floatKind binary32 a == .zero) == (Float32.ofBits a.toUInt32 == 0.0)

end CmVerify.Spec.Equal.Test
