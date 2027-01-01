import CmVerify.Spec.Union

/-!
# `Spec/Union.lean` の定義の確認

`Spec/Union.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアルに書かれた例（`docs/tutorials/ja/types/typedef.md` の「ユニオン型」「実行時型判別」「インラインユニオン型」、`docs/tutorials/ja/types/enums.md` の「ユニオン型配列によるタプル風パターン」）
- 規則から手で決まる例（幅と符号だけが違う整数の変種、同じ名前の構造体、固定長の配列とスライスの変種、数値の拡大）
- 規定しない組が `none` になること
- `wrap` の結果が、ユニオンの型に合っていて、入れた値の型の変種を `is` で調べると真になり、`as` で取り出すと入れた値に戻ること
-/

namespace CmVerify.Spec.Union.Test

open CmVerify.Spec
open CmVerify.Spec.Union

/-- `typedef Value = string | int | bool;` -/
def value3 : UnionTy := { arms := [.text, .int .int, .bool] }

/-- `typedef Value = int | string;` -/
def intOrText : UnionTy := { arms := [.int .int, .text] }

/-- `int | null` -/
def intOrNull : UnionTy := { arms := [.int .int, .null] }

/-- `typedef Value = int | long;` -/
def intOrLong : UnionTy := { arms := [.int .int, .int .long] }

/-- `long | string`、`string | long`、`double | string`、`float | double`、`tiny | long` -/
def longOrText : UnionTy := { arms := [.int .long, .text] }
def textOrLong : UnionTy := { arms := [.text, .int .long] }
def doubleOrText : UnionTy := { arms := [.float .double, .text] }
def floatOrDouble : UnionTy := { arms := [.float .float, .float .double] }
def tinyOrLong : UnionTy := { arms := [.int .tiny, .int .long] }

-- チュートリアルの「ユニオン型」: `"hello" as Value`、`42 as Value`、`true as Value` は、順に `string`、`int`、`bool` の変種になる
#guard wrap value3 (.text "hello") == some { tag := 0, payload := .text "hello" }
#guard wrap value3 (.int .int 42) == some { tag := 1, payload := .int .int 42 }
#guard wrap value3 (.bool true) == some { tag := 2, payload := .bool true }

-- 同じ例: `v1 as string` は `hello`、`v2 as int` は `42`、`v3 as bool` は `true`
#guard (wrap value3 (.text "hello")).bind (take value3 · .text) == some (.value (.text "hello"))
#guard (wrap value3 (.int .int 42)).bind (take value3 · (.int .int)) == some (.value (.int .int 42))
#guard (wrap value3 (.bool true)).bind (take value3 · .bool) == some (.value (.bool true))

-- 「アクティブな変種と異なる型で取り出すと実行時パニックになります」
#guard (wrap value3 (.text "hello")).bind (take value3 · (.int .int)) == some .panic
#guard (wrap value3 (.int .int 42)).bind (take value3 · .bool) == some .panic

-- チュートリアルの「実行時型判別」: `Value v = 42;` は `v is int` が真で、`v = "hello";` の後は `v is string` が真になる
#guard (wrap intOrText (.int .int 42)).bind (holds intOrText · (.int .int)) == some true
#guard (wrap intOrText (.int .int 42)).bind (holds intOrText · .text) == some false
#guard (wrap intOrText (.text "hello")).bind (holds intOrText · .text) == some true
#guard (wrap intOrText (.text "hello")).bind (holds intOrText · (.int .int)) == some false

-- 「`is` の対象型はユニオンの変種のいずれかである必要があります（変種にない型はコンパイルエラー）」
#guard (wrap intOrText (.int .int 42)).bind (holds intOrText · .bool) == none
#guard (wrap intOrText (.int .int 42)).bind (take intOrText · .bool) == none

-- 「`null` を変種に持つユニオン（`int | null`）は `null as NU` で構築し `n is null` で判別できます」
#guard wrap intOrNull .null == some { tag := 1, payload := .null }
#guard (wrap intOrNull .null).bind (holds intOrNull · .null) == some true
#guard (wrap intOrNull (.int .int 42)).bind (holds intOrNull · .null) == some false

-- 「固定長配列をスライス変種（`int[]`）へ格納すると自動でスライスへ実体化されます」
#guard wrap { arms := [.slice (.int .int), .text] } (.array (.int .int) [.int .int 1, .int .int 2]) ==
  some { tag := 0, payload := .slice (.int .int) [.int .int 1, .int .int 2] }
-- 固定長の配列の変種があれば、その変種へそのまま入る（規則1が先）
#guard wrap { arms := [.slice (.int .int), .array (.int .int) 2] } (.array (.int .int) [.int .int 1, .int .int 2]) ==
  some { tag := 1, payload := .array (.int .int) [.int .int 1, .int .int 2] }
-- 要素の型が違うスライスの変種へは、入らない
#guard wrap { arms := [.slice (.int .long), .text] } (.array (.int .int) [.int .int 1]) == none

-- チュートリアルの「タプル風パターン」: `typedef Value = int | long;` の `10 as Value` は、`as int` で取り出せる
#guard wrap intOrLong (.int .int 10) == some { tag := 0, payload := .int .int 10 }
#guard wrap intOrLong (.int .long 10) == some { tag := 1, payload := .int .long 10 }

-- 幅と符号だけが違う整数の変種は、値の型と同じ型の変種が選ばれる
#guard
  let u : UnionTy := { arms := IntTy.arith.map .int }
  (IntTy.arith.zipIdx.all fun (t, i) => wrap u (.int t 5) == some { tag := i, payload := .int t 5 })
-- `char` と `utiny`、`bool` と整数は、別の変種である
#guard
  let u : UnionTy := { arms := [.int .char, .bool, .int .int, .int .utiny] }
  wrap u (.int .char 97) == some { tag := 0, payload := .int .char 97 } &&
  wrap u (.bool true) == some { tag := 1, payload := .bool true } &&
  wrap u (.int .int 97) == some { tag := 2, payload := .int .int 97 } &&
  wrap u (.int .utiny 97) == some { tag := 3, payload := .int .utiny 97 }
-- 構造体は、名前が同じ変種へ入る
#guard
  let u : UnionTy := { arms := [.record "Pt", .record "Qt"] }
  wrap u (.record "Qt" [.int .int 1]) == some { tag := 1, payload := .record "Qt" [.int .int 1] } &&
  wrap u (.record "Rt" [.int .int 1]) == none

-- 10.3節の拡大: `long | string` へ入れた `int` の `-7` は、`long` の `-7` になる（変種の位置によらない）
#guard wrap longOrText (.int .int (-7)) == some { tag := 0, payload := .int .long (-7) }
#guard wrap textOrLong (.int .int (-7)) == some { tag := 1, payload := .int .long (-7) }
-- `int | string` へ入れた `tiny` の `-3` は、`int` の `-3` になる
#guard wrap intOrText (.int .tiny (-3)) == some { tag := 0, payload := .int .int (-3) }
-- 符号なしの型からの拡大は、ゼロ拡張である（`uint→long`）
#guard wrap longOrText (.int .uint 4294967295) == some { tag := 0, payload := .int .long 4294967295 }
#guard wrap intOrText (.int .utiny 200) == some { tag := 0, payload := .int .int 200 }
-- `int→double` と `float→double` は、値を保つ（`-7.0` は `0xC01C000000000000`、`1.5` は `0x3FF8000000000000`）
#guard wrap doubleOrText (.int .int (-7)) == some { tag := 0, payload := .float .double 0xC01C000000000000 }
#guard wrap doubleOrText (.float .float 0x3FC00000) == some { tag := 0, payload := .float .double 0x3FF8000000000000 }
-- `int→float` は、最も近い値へ丸める（`16777217` は `16777216.0`）
#guard wrap { arms := [.float .float, .text] } (.int .int 16777217) ==
  some { tag := 0, payload := .float .float 0x4B800000 }

-- 規定しない組: 数値の変種が2つ以上あり、どれとも型が一致しない値
#guard wrap floatOrDouble (.int .int (-7)) == none
#guard wrap tinyOrLong (.int .int 1000) == none
-- 規定しない組: 縮小と、符号解釈の変化
#guard wrap intOrText (.int .long 5000000000) == none
#guard wrap intOrText (.float .double 0x4004000000000000) == none
#guard wrap { arms := [.int .ulong, .text] } (.int .int 5) == none
#guard wrap { arms := [.int .uint, .text] } (.int .int 5) == none
-- 規定しない組: 意味の変わる変換（`int↔bool`、`int↔char`、`数値↔string`）
#guard wrap intOrText (.bool true) == none
#guard wrap intOrText (.int .char 97) == none
#guard wrap { arms := [.bool, .text] } (.int .int 5) == none
#guard wrap { arms := [.int .char, .text] } (.int .int 65) == none
-- 規定しない組: `null` の変種が無いユニオンへ入れた `null`、変種に無い構造体
#guard wrap intOrText .null == none
#guard wrap intOrText (.record "Pt" [.int .int 1]) == none
-- 規定しない組: ユニオンを変種に持つユニオンと、インターフェースを変種に持つユニオンへ、内側の値を直接入れる形
#guard wrap { arms := [.face "Named", .int .int] } (.record "Dog" [.int .int 1]) == none
-- インターフェース値は、インターフェースの変種へ入る（10.18節）
#guard wrap { arms := [.face "Named", .int .int] } (.face "Named" (.record "Dog" [.int .int 1])) ==
  some { tag := 0, payload := .face "Named" (.record "Dog" [.int .int 1]) }

-- 拡大に当たる組と、当たらない組（10.3節の表の例）
#guard Ty.widens (.int .int) (.int .long) && Ty.widens (.int .short) (.int .int) && Ty.widens (.int .uint) (.int .long)
#guard Ty.widens (.int .int) (.float .float) && Ty.widens (.int .int) (.float .double) && Ty.widens (.float .float) (.float .double)
#guard !Ty.widens (.int .long) (.int .int) && !Ty.widens (.int .int) (.int .short) && !Ty.widens (.float .double) (.float .float)
#guard !Ty.widens (.float .double) (.int .int) && !Ty.widens (.int .int) (.int .uint) && !Ty.widens (.int .int) (.int .ulong)
#guard !Ty.widens (.int .uint) (.int .int) && !Ty.widens (.int .int) (.int .int) && !Ty.widens (.int .char) (.int .int)
#guard !Ty.widens (.int .int) (.int .char) && !Ty.widens .bool (.int .int) && !Ty.widens (.int .int) .text

/-- 確かめるユニオンの型 -/
def unions : List UnionTy :=
  [ value3, intOrText, intOrNull, intOrLong, longOrText, textOrLong, doubleOrText, floatOrDouble, tinyOrLong,
    { arms := IntTy.arith.map .int },
    { arms := [.record "Pt", .record "Trio", .slice (.int .int), .pointer (.int .int), .null] } ]

/-- 確かめる値 -/
def values : List Val :=
  [ .text "hello", .text "", .int .int 42, .int .int (-7), .int .tiny (-3), .int .utiny 200, .int .short (-300),
    .int .ushort 60000, .int .uint 4294967295, .int .long (-5000000000), .int .ulong 18446744073709551615,
    .int .char 97, .bool true, .bool false, .null, .float .float 0x3FC00000, .float .double 0x4002000000000000,
    .record "Pt" [.int .int 3, .int .int 4], .record "Trio" [.int .long 1, .int .long 2, .int .long 3],
    .slice (.int .int) [.int .int 7], .array (.int .int) [.int .int 7, .int .int 8], .pointer (.int .int) 1 ]

-- `wrap` の結果は、ユニオンの型に合っている
#guard unions.all fun u => values.all fun v =>
  match wrap u v with
  | some x => fits u x
  | none => true

-- 値の型と同じ型の変種へ入れた値は、その型を `is` で調べると真になり、`as` で取り出すと、入れた値に戻る
#guard unions.all fun u => values.all fun v =>
  match u.find v.ty, wrap u v with
  | some _, some x => holds u x v.ty == some true && take u x v.ty == some (.value v)
  | some _, none => false
  | none, _ => true

-- `wrap` の結果は、有効な変種の型だけが `is` で真になる（ほかの変種の型は、偽になる）
#guard unions.all fun u => values.all fun v =>
  match wrap u v with
  | some x => u.arms.zipIdx.all fun (t, i) => holds u x t == some (i == x.tag) || u.find t != some i
  | none => true

-- 有効でない変種を取り出すと、実行時パニックになる
#guard unions.all fun u => values.all fun v =>
  match wrap u v with
  | some x => u.arms.zipIdx.all fun (t, i) => i == x.tag || u.find t != some i || take u x t == some .panic
  | none => true

-- 拡大で入れた値は、入れる前の値と、数として同じである（整数から整数）
#guard [(-7 : Int), 0, 5, -2147483648, 2147483647].all fun n =>
  wrap longOrText (.int .int n) == some { tag := 0, payload := .int .long n }
#guard [(-128 : Int), -1, 0, 127].all fun n =>
  wrap intOrText (.int .tiny n) == some { tag := 0, payload := .int .int n } &&
  wrap longOrText (.int .tiny n) == some { tag := 0, payload := .int .long n }
#guard [(0 : Int), 1, 65535].all fun n =>
  wrap intOrText (.int .ushort n) == some { tag := 0, payload := .int .int n }

-- `as` を書かない格納が型エラーになる組（構成の文書の `null` の規則と、10.3節の「意味変化」）
#guard refuses intOrText .null && refuses intOrLong .null && !refuses intOrNull .null
#guard refuses intOrLong .text && refuses floatOrDouble .text
#guard refuses { arms := [.text, .bool] } (.int .int) && refuses { arms := [.int .char, .text] } (.int .int)
-- 値の型と同じ型の変種があれば、型エラーにならない
#guard !refuses intOrText (.int .int) && !refuses intOrText .text && !refuses value3 .bool
-- 「意味変化」に当たらない変換が1つでもあれば、型エラーになるとは決めない（`bool` から `string`、`char` から `string`、数値から数値）
#guard !refuses intOrText .bool && !refuses intOrText (.int .char) && !refuses intOrText (.int .long)
#guard !refuses longOrText (.int .int) && !refuses intOrText (.record "Pt")
-- 10.3節の「意味変化」の表
#guard Ty.changesMeaning (.int .int) (.int .char) && Ty.changesMeaning (.int .char) (.int .int)
#guard Ty.changesMeaning (.int .int) .bool && Ty.changesMeaning .bool (.int .int)
#guard Ty.changesMeaning (.int .int) .text && Ty.changesMeaning .text (.float .double)
#guard !Ty.changesMeaning (.int .int) (.int .long) && !Ty.changesMeaning .bool .text && !Ty.changesMeaning (.int .char) .text
#guard !Ty.changesMeaning (.int .char) (.int .char) && !Ty.changesMeaning (.int .char) .bool
-- 型エラーになる組は、入る値を規定しない
#guard unions.all fun u => values.all fun v => !refuses u v.ty || wrap u v == none

end CmVerify.Spec.Union.Test
