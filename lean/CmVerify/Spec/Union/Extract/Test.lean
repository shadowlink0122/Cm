import CmVerify.Spec.Union.Extract

/-!
# `Spec/Union/Extract.lean` の定義の確認

`Spec/Union/Extract.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアルに書かれた例（`docs/tutorials/ja/types/typedef.md` の「実行時型判別: `is` 演算子とmatch型パターン」）
- 規則から手で決まる例（アームの順序、`_` のアーム、ガード、変種に無い型）
- 型パターンだけを全ての変種について並べた `match` は、アームの順序によらず、有効な変種のアームを選び、束縛に `as` で取り出した値が入ること
-/

namespace CmVerify.Spec.Union.ExtractTest

open CmVerify.Spec
open CmVerify.Spec.Union

/-- `typedef Value = int | string | bool;` -/
def value3 : UnionTy := { arms := [.int .int, .text, .bool] }

/-- `typedef Value = int | string;` -/
def intOrText : UnionTy := { arms := [.int .int, .text] }

/-- `int | null` -/
def intOrNull : UnionTy := { arms := [.int .int, .null] }

/-- 型パターンのアーム -/
def tyArm (t : Ty) : Arm := { pat := .ty t }

/-- `_` のアーム -/
def wildArm : Arm := { pat := .wild }

/-- チュートリアルの例のアーム（`int i`、`string s`、`bool b`、`_`） -/
def tutorialArms : List Arm := [tyArm (.int .int), tyArm .text, tyArm .bool, wildArm]

/-- ユニオンへ入れた値（入れられない値は、番号が変種の数と同じ値にして、どの変種でもない値にする） -/
def put (u : UnionTy) (v : Val) : Value := (wrap u v).getD { tag := u.arms.length, payload := v }

-- チュートリアルの「実行時型判別」: `Value v = 42;` は、`int i` のアームを選び、`i` は `42` になる（出力は `int: 42`）
#guard choose value3 (put value3 (.int .int 42)) tutorialArms == .arm 0 (some (.int .int 42))
-- 同じ `match` へ `string` と `bool` の値を渡すと、それぞれのアームを選ぶ
#guard choose value3 (put value3 (.text "hello")) tutorialArms == .arm 1 (some (.text "hello"))
#guard choose value3 (put value3 (.bool true)) tutorialArms == .arm 2 (some (.bool true))

-- アームを逆の順に書いても、選ばれるのは同じ型のアームである（番号だけが変わる）
#guard choose value3 (put value3 (.int .int 42)) [tyArm .bool, tyArm .text, tyArm (.int .int)] == .arm 2 (some (.int .int 42))
#guard choose value3 (put value3 (.bool false)) [tyArm .bool, tyArm .text, tyArm (.int .int)] == .arm 0 (some (.bool false))

-- アームに書いていない変種の値は、`_` のアームを選び、束縛を持たない
#guard choose value3 (put value3 (.text "x")) [tyArm (.int .int), wildArm] == .arm 1 none
#guard choose value3 (put value3 (.int .int 7)) [tyArm (.int .int), wildArm] == .arm 0 (some (.int .int 7))

-- `_` より後ろのアームには到達しない
#guard choose value3 (put value3 (.int .int 7)) [wildArm, tyArm (.int .int)] == .arm 0 none

-- 同じ型のアームを2つ書くと、先に書いた方を選ぶ
#guard choose value3 (put value3 (.int .int 7)) [tyArm (.int .int), tyArm (.int .int), wildArm] == .arm 0 (some (.int .int 7))

/-- 束縛に入る `int` の値が `n` より大きいときに真になるガード -/
def above (n : Int) : Option Val → Bool
  | some (.int _ v) => decide (v > n)
  | _ => false

-- ガードが偽のアームは選ばれず、次のアームへ進む（ガードは、束縛に入る値を参照できる）
#guard choose value3 (put value3 (.int .int 42))
    [{ pat := .ty (.int .int), guard := some (above 100) }, tyArm (.int .int), wildArm] == .arm 1 (some (.int .int 42))
#guard choose value3 (put value3 (.int .int 420))
    [{ pat := .ty (.int .int), guard := some (above 100) }, tyArm (.int .int), wildArm] == .arm 0 (some (.int .int 420))
-- パターンが一致しないアームのガードは、結果に関わらない
#guard choose value3 (put value3 (.text "x"))
    [{ pat := .ty (.int .int), guard := some fun _ => true }, tyArm .text] == .arm 1 (some (.text "x"))
-- ガード付きの `_` も、ガードが偽なら選ばれない
#guard choose value3 (put value3 (.text "x"))
    [{ pat := .wild, guard := some fun _ => false }, wildArm] == .arm 1 none

-- どのアームも選ばれないときは、動作を規定しない
#guard choose value3 (put value3 (.text "x")) [tyArm (.int .int)] == .unmatched
#guard choose value3 (put value3 (.int .int 5)) [{ pat := .ty (.int .int), guard := some (above 100) }, tyArm .text] == .unmatched
#guard choose value3 (put value3 (.int .int 5)) [] == .unmatched

-- 変種に無い型を書いた型パターンは、値によらずコンパイルエラーである
#guard choose intOrText (put intOrText (.int .int 5)) [tyArm (.int .int), tyArm .bool] == .rejected
#guard choose intOrText (put intOrText (.text "x")) [tyArm (.int .long), wildArm] == .rejected
#guard choose intOrNull (put intOrNull .null) [tyArm .text] == .rejected

-- `null` の変種は、型パターンに `null` を書いたアームを選び、束縛に入る値は `null` である
#guard choose intOrNull (put intOrNull .null) [tyArm (.int .int), tyArm .null] == .arm 1 (some .null)
#guard choose intOrNull (put intOrNull (.int .int 0)) [tyArm (.int .int), tyArm .null] == .arm 0 (some (.int .int 0))

-- 変種に無い型は、`is`、`as`、型パターンのどれでもコンパイルエラーである
#guard intOrText.lacks .bool && intOrText.lacks (.int .long) && intOrText.lacks .null && intOrText.lacks (.record "Pt")
#guard !intOrText.lacks (.int .int) && !intOrText.lacks .text && !intOrNull.lacks .null
-- 要素の型の違うスライスと、指す先の型の違うポインタは、別の型である
#guard ({ arms := [.slice (.int .int), .text] } : UnionTy).lacks (.slice .text)
#guard ({ arms := [.pointer (.int .int), .text] } : UnionTy).lacks (.pointer (.int .long))
-- 変種に無い型は、`is` がコンパイルエラーになる型と同じである
#guard [Ty.int .int, .text, .bool, .null, .int .long].all fun t =>
  intOrText.lacks t == (holds intOrText (put intOrText (.int .int 1)) t).isNone

/-- 確かめるユニオンの型 -/
def unions : List UnionTy :=
  [ value3, intOrText, intOrNull,
    { arms := IntTy.arith.map .int },
    { arms := [.bool, .int .char, .float .float, .float .double, .text] },
    { arms := [.record "Pt", .record "Trio", .slice (.int .int), .pointer (.int .int), .null] },
    { arms := [.slice (.int .int), .slice .text] },
    { arms := [.pointer (.int .int), .pointer (.int .long)] } ]

/-- 確かめる値 -/
def values : List Val :=
  [ .int .int 42, .int .int (-1), .int .long (-1), .int .uint 4294967295, .int .tiny (-128), .int .char 97,
    .bool true, .bool false, .text "", .text "hello", .null, .float .float 0x3FC00000, .float .double 0x3FB999999999999A,
    .record "Pt" [.int .int 3, .int .int 4], .record "Trio" [.int .long 1, .int .long 2, .int .long 3],
    .slice (.int .int) [], .slice (.int .int) [.int .int 7], .slice .text [.text "a"],
    .pointer (.int .int) 9, .pointer (.int .long) 9 ]

-- 全ての変種の型パターンを並べた `match` は、有効な変種のアームを選び、束縛に、入れた値が入る
#guard unions.all fun u => values.all fun v =>
  match u.find v.ty, wrap u v with
  | some i, some x => choose u x (u.arms.map tyArm) == .arm i (some v)
  | some _, none => false
  | none, _ => true

-- アームを逆の順に書いても、選ばれるアームの型と、束縛に入る値は変わらない
#guard unions.all fun u => values.all fun v =>
  match u.find v.ty, wrap u v with
  | some i, some x => choose u x (u.arms.reverse.map tyArm) == .arm (u.arms.length - 1 - i) (some v)
  | some _, none => false
  | none, _ => true

-- 型パターンのアームが選ばれるのは、`is` が真のときだけで、束縛に入る値は `as` で取り出した値と同じである
#guard unions.all fun u => values.all fun v =>
  match wrap u v with
  | some x => u.arms.all fun t =>
    match choose u x [tyArm t, wildArm] with
    | .arm 0 b => holds u x t == some true && (b.map Taken.value) == take u x t
    | .arm 1 none => holds u x t == some false && take u x t == some .panic
    | _ => false
  | none => true

-- 先頭に `_` を書いた `match` は、どの値でも `_` のアームを選ぶ
#guard unions.all fun u => values.all fun v =>
  match wrap u v with
  | some x => choose u x (wildArm :: u.arms.map tyArm) == .arm 0 none
  | none => true

end CmVerify.Spec.Union.ExtractTest
