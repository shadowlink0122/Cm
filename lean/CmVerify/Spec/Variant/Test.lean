import CmVerify.Spec.Variant

/-!
# `Spec/Variant.lean` の定義の確認

`Spec/Variant.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアルに書かれた例（`docs/tutorials/ja/types/typedef.md` の「ユニオンの等値比較」、`docs/tutorials/ja/advanced/with-keyword.md` の「ユニオン・動的スライスの型引数」、`docs/tutorials/ja/basics/pointers.md` の「Null ポインタ」）
- 規則から手で決まる例（ビットの並びが同じで変種の違う値、`null` の変種、構造体とスライスの中身、拡大の変換で届く値）
- 値の集まりの全ての組についての性質（自分自身と等しい、左右を入れ替えても同じ、`!=` は `==` の否定、値が同じことと一致する）
-/

namespace CmVerify.Spec.Variant.Test

open CmVerify.Spec

/-- 結果が決まっていて、値が `b` である -/
def is (r : Res Bool) (b : Bool) : Bool := !r.panic && !r.unspec && r.val == b

/-- 結果を規定しない -/
def isOpen (r : Res Bool) : Bool := !r.panic && r.unspec

/-- `int` の中身 -/
def i32 (v : Int) : Payload := .int 32 v

-- チュートリアルの「ユニオンの等値比較」: `typedef IU = int | string;` の `a = 1`、`b = 1`、`c = 2`、`s = "hello"`
def a : Value := { tag := 0, payload := i32 1 }
def b : Value := { tag := 0, payload := i32 1 }
def c : Value := { tag := 0, payload := i32 2 }
def s : Value := { tag := 1, payload := .text "hello" }

-- `a == b` は `true`（同変種・同値）
#guard is (eq a b) true
-- `a == c` は `false`（同変種・値不一致）
#guard is (eq a c) false
-- `a == s` は `false`（変種違い）
#guard is (eq a s) false
-- `a == 1` は `true`（変種値との直接比較）
#guard is (eqWith a 0 (i32 1)) true
-- `a != c` は `true`
#guard is (ne a c) true
-- 文字列の変種は内容で比べる（作り方の違う同じ内容の文字列は等しい）
#guard is (eq s { tag := 1, payload := .text ("hel" ++ "lo") }) true
#guard is (eq s { tag := 1, payload := .text "hellp" }) false
#guard is (eqWith s 1 (.text "hello")) true && is (eqWith s 1 (.text "")) false
-- 変種の違う値との直接比較は、等しくない（`s == 1`、`a == "hello"`）
#guard is (eqWith s 0 (i32 1)) false && is (eqWith a 1 (.text "hello")) false

-- チュートリアルの「ユニオン・動的スライスの型引数」: `Box<IU>` の `a = { v: 1 }`、`b = { v: 1 }`、`s = { v: "x" }` は、フィールドのユニオンの値どうしの比較で決まる
#guard is (eq { tag := 0, payload := i32 1 } { tag := 0, payload := i32 1 }) true
#guard is (eq { tag := 0, payload := i32 1 } { tag := 1, payload := .text "x" }) false

-- 変種が違えば、中身のビットの並びが同じでも等しくない
-- `int` の `1` と `bool` の `true`
#guard is (eq { tag := 0, payload := i32 1 } { tag := 1, payload := .bool true }) false
-- `char` の `'a'` と `int` の `97`
#guard is (eq { tag := 1, payload := .int 8 97 } { tag := 2, payload := i32 97 }) false
-- `tiny` の `-1` と `utiny` の `255`
#guard is (eq { tag := 0, payload := .int 8 (-1) } { tag := 1, payload := .int 8 255 }) false
-- `int` の `5` と `long` の `5`
#guard is (eq { tag := 0, payload := i32 5 } { tag := 1, payload := .int 64 5 }) false
-- `int` の `0` と `null`
#guard is (eq { tag := 0, payload := i32 0 } { tag := 1, payload := .none }) false

-- 整数の中身は、型の幅のビット列で比べる
#guard is (payloadEq (.int 8 (-1)) (.int 8 (-1))) true && is (payloadEq (.int 8 (-1)) (.int 8 127)) false
#guard is (payloadEq (.int 64 4294967297) (.int 64 1)) false && is (payloadEq (.int 64 (-1)) (.int 64 (-1))) true
#guard is (payloadEq (.bool true) (.bool true)) true && is (payloadEq (.bool true) (.bool false)) false

-- `null` の変種は中身を持たないので、タグが同じなら等しい
#guard is (eq { tag := 1, payload := .none } { tag := 1, payload := .none }) true
#guard is (ne { tag := 1, payload := .none } { tag := 1, payload := .none }) false
-- `null` を持つ値と `null` のリテラルの `==` は真で、他の変種を持つ値との `==` は偽である
#guard is (eqWith { tag := 1, payload := .none } 1 .none) true
#guard is (neWith { tag := 1, payload := .none } 1 .none) false
#guard is (eqWith { tag := 0, payload := i32 0 } 1 .none) false
#guard is (neWith { tag := 0, payload := i32 0 } 1 .none) true

-- `Eq` を導出した構造体の変種は、全てのフィールドが等しいときに等しい
#guard is (payloadEq (.record [i32 1, i32 2]) (.record [i32 1, i32 2])) true
#guard is (payloadEq (.record [i32 1, i32 2]) (.record [i32 1, i32 3])) false
#guard is (payloadEq (.record [.text "a", i32 1]) (.record [.text "a", i32 1])) true
#guard is (payloadEq (.record [.text "a", i32 1]) (.record [.text "b", i32 1])) false
#guard is (payloadEq (.record []) (.record [])) true

-- スライスの変種は、長さと要素で比べる（空のスライスどうしは等しい）
#guard is (payloadEq (.seq [i32 1, i32 2]) (.seq [i32 1, i32 2])) true
#guard is (payloadEq (.seq [i32 1, i32 2]) (.seq [i32 1, i32 3])) false
#guard is (payloadEq (.seq [i32 1, i32 2]) (.seq [i32 1, i32 2, i32 3])) false
#guard is (payloadEq (.seq []) (.seq [])) true && is (payloadEq (.seq []) (.seq [i32 0])) false

-- 拡大の変換で届く値: `long | string` の値と `int` の `5`、`-1`（`long` の変種の値に変換してから比べる。値は変わらない）
#guard is (eqWith { tag := 0, payload := .int 64 5 } 0 (.int 64 5)) true
#guard is (eqWith { tag := 0, payload := .int 64 (-1) } 0 (.int 64 (-1))) true
#guard is (eqWith { tag := 0, payload := .int 64 5 } 0 (.int 64 6)) false
#guard is (eqWith { tag := 1, payload := .text "5" } 0 (.int 64 5)) false
#guard is (neWith { tag := 0, payload := .int 64 5 } 0 (.int 64 5)) false

-- 形の違う中身どうしは、規定しない
#guard isOpen (payloadEq (i32 1) (.text "1")) && isOpen (payloadEq (.int 8 1) (.int 32 1))
#guard isOpen (payloadEq (.record [i32 1]) (.record [i32 1, i32 2])) && isOpen (payloadEq .none (i32 0))
#guard isOpen (eq { tag := 0, payload := i32 1 } { tag := 0, payload := .bool true })
-- 等しくない組があれば、規定しない組があっても等しくない
#guard is (payloadEq (.record [i32 1, i32 2]) (.record [.text "x", i32 3])) false
#guard isOpen (payloadEq (.record [i32 1, i32 2]) (.record [.text "x", i32 2]))

/-- 性質を確かめる値の集まり（変種の番号と中身の形がそろった、`tiny | long | string | bool | null | 構造体 | スライス` の値） -/
def pool : List Value := [
  { tag := 0, payload := .int 8 1 },
  { tag := 0, payload := .int 8 (-1) },
  { tag := 1, payload := .int 64 1 },
  { tag := 1, payload := .int 64 (-1) },
  { tag := 2, payload := .text "" },
  { tag := 2, payload := .text "1" },
  { tag := 2, payload := .text "あ" },
  { tag := 3, payload := .bool true },
  { tag := 3, payload := .bool false },
  { tag := 4, payload := .none },
  { tag := 5, payload := .record [i32 1, .text "a"] },
  { tag := 5, payload := .record [i32 1, .text "b"] },
  { tag := 6, payload := .seq [] },
  { tag := 6, payload := .seq [i32 1] },
  { tag := 6, payload := .seq [i32 1, i32 1] } ]

-- どの組の結果も決まる
#guard pool.all fun x => pool.all fun y => !(eq x y).unspec && !(eq x y).panic
-- 自分自身と等しい
#guard pool.all fun x => is (eq x x) true && is (ne x x) false
-- 左右を入れ替えても同じ
#guard pool.all fun x => pool.all fun y => (eq x y).val == (eq y x).val && (ne x y).val == (ne y x).val
-- `!=` は `==` の否定である
#guard pool.all fun x => pool.all fun y => (ne x y).val == !(eq x y).val && !(ne x y).unspec
-- 値が同じことと一致する（集まりの値は、どれも互いに違う）
#guard pool.all fun x => pool.all fun y => (eq x y).val == (x == y)
#guard (pool.zipIdx.all fun (x, i) => pool.zipIdx.all fun (y, j) => (x == y) == (i == j))
-- 変種の値との比較は、包んだ値との比較と同じである
#guard pool.all fun x => pool.all fun y =>
  (eqWith x y.tag y.payload).val == (eq x y).val && (neWith x y.tag y.payload).val == (ne x y).val

-- チュートリアルの「Null ポインタ」: `int* p = null;` の `p == null` は真である
#guard is (refEq .null .null) true && is (refNe .null .null) false
-- 何かを指すポインタは、`null` と等しくない
#guard is (refEq (.to 0) .null) false && is (refNe (.to 0) .null) true
#guard is (refEq .null (.to 0)) false && is (refNe .null (.to 0)) true
-- 同じ先を指す値どうしは等しく、違う先を指す値どうしは等しくない
#guard is (refEq (.to 1) (.to 1)) true && is (refNe (.to 1) (.to 1)) false
#guard is (refEq (.to 1) (.to 2)) false && is (refNe (.to 1) (.to 2)) true

/-- 性質を確かめる、ポインタと関数ポインタの値の集まり -/
def refs : List Ref := [.null, .to 0, .to 1, .to 2]

-- 自分自身と等しく、左右を入れ替えても同じで、`!=` は `==` の否定である
#guard refs.all fun p => is (refEq p p) true
#guard refs.all fun p => refs.all fun q => (refEq p q).val == (refEq q p).val
#guard refs.all fun p => refs.all fun q => (refNe p q).val == !(refEq p q).val && !(refNe p q).unspec && !(refEq p q).unspec

end CmVerify.Spec.Variant.Test
