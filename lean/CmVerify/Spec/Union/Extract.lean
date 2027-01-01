import CmVerify.Spec.Union

/-!
# ユニオンから変種を取り出す式と、`match` の型パターンの意味論

`CmVerify/Spec/Union.lean` の `holds`（`x is T`）と `take`（`x as T`）の上に、次の2つを足す。

- `match` のアームの並び（型パターンと `_`）から、選ばれるアームと、束縛に入る値を求める `choose`
- 取り出しと型パターンに書いた型が変種に無くて、コンパイルエラーになるかどうかを求める `UnionTy.lacks`

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/typedef.md` の「実行時型判別: `is` 演算子とmatch型パターン」
  - 「`is` 演算子で、ユニオン値のアクティブな変種を実行時に安全に判別できます。判別してから `as` で取り出せばパニックしません。」
  - 「matchの**型パターン**（`型名 束縛名`）を使うと、判別と取り出しを一度に書けます。」
  - 例: `typedef Value = int | string | bool;` の `Value v = 42;` を、`int i => println("int: {i}")`、`string s => println("str: {s}")`、`bool b => println("bool: {b}")`、`_ => println("other")` のアームを持つ `match` へ渡すと、`int: 42` が出力される
  - 「`is` の対象型はユニオンの変種のいずれかである必要があります（変種にない型はコンパイルエラー）。非ユニオン値への `is` もコンパイルエラーです。」
- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」
  - 「取り出し時はタグ検査が行われ、アクティブな変種と異なる型で取り出すと実行時パニックになります。」
- `docs/tutorials/ja/types/enums.md` の「ランタイムエラーと安全APIの対応表」
  - パニックする操作の `v as T`（ユニオンの変種不一致）は、「`v is T` で事前判別、またはmatch型パターン」で扱える
- `docs/design/CANONICAL_SPEC.md` の10.15節
  - 「`match`のアームは記述順に評価し、最初に一致したアームを選ぶ（文形式と式形式で共通）。」
  - 「ガード（`パターン if 条件`）付きのアームは、パターンが一致してもガードが偽なら選ばれず、次のアームへ進む」
  - 「無条件に一致するアーム（ガードの無い`_`と変数束縛）より後ろのアームには到達しない」
  - 「パターンの束縛（変数束縛・バリアントのペイロードの束縛・ユニオンの型パターンの束縛）は、ガードとアーム本体の両方から参照できる」
- `docs/architecture/types/union-types.md`（構成の文書。補助の根拠）
  - 型パターンは「アーム条件は`is`相当の`check_only`キャスト」「束縛変数は`as`キャストの`HirLet`」へ脱糖される
  - 「型検査側はscrutineeがユニオンであることとパターン型が変種であることを検査し、束縛変数をパターン型で定義する」
- `docs/releases/v0.17.0.md`（補助の根拠）
  - 「型検査の黙殺穴を封鎖: 未定義型の変数宣言・型不一致マクロ・スライスpush引数の型不一致・ユニオンの非変種`as`・ループ外break/continueが診断されるようになった。」

規則は次のとおりである。

1. 型パターン `T 名前` は、`x is T` が真のときに一致し、束縛には `x as T` の値が入る
2. `_` は、どの値にも一致し、束縛を持たない
3. アームは書いた順に調べ、パターンが一致し、ガードがあればガードも真になる最初のアームを選ぶ
4. ガードは、そのアームの束縛に入る値を参照できる
5. 変種に無い型を書いた型パターンと、変種に無い型への取り出し（`x as T`）は、コンパイルエラーになる

仕様に明記が無く、次のように決めた（人が確認する点）。

- どのアームも選ばれないときの動作は、規定しない（`Picked.unmatched`）
  - 10.15節は、網羅性にはガードの無いアームだけを数えると定めるが、ユニオンの型パターンの `match` が、全ての変種を覆っていないときの動作を定めた文は無い
- 型パターンの束縛に入る値は、`take` の結果と同じ値とした（「判別と取り出しを一度に書けます」から読んだ）
- 規則5のうち、型パターンは構成の文書から、取り出しはリリースノートから読んだ（チュートリアルが「コンパイルエラー」と書いているのは、`is` だけである）
  - `Spec/Union.lean` の `take` は、変種に無い型への取り出しを「規定しない」としている（値を定めた文が無いため）
  - この定義では、同じ形を、値を持たないコンパイルエラーとして扱う
-/

namespace CmVerify.Spec.Union

/-- `match` のアームのパターン -/
inductive Pat where
  /-- 型パターン（`型名 束縛名`） -/
  | ty (t : Ty)
  /-- ワイルドカード（`_`） -/
  | wild
  deriving Repr, BEq, Inhabited

namespace Pat

/-- パターンが値に一致するかどうか（変種に無い型を書いた型パターンは、コンパイルエラーで `none`） -/
@[cm_spec] def fits (u : UnionTy) (x : Value) : Pat → Option Bool
  | .ty t => holds u x t
  | .wild => some true

/-- パターンが一致したときに、束縛に入る値（`_` は束縛を持たない。一致しない型パターンも `none`） -/
@[cm_spec] def bound (u : UnionTy) (x : Value) : Pat → Option Val
  | .ty t =>
    match take u x t with
    | some (.value v) => some v
    | _ => none
  | .wild => none

end Pat

/-- `match` のアーム -/
structure Arm where
  /-- パターン -/
  pat : Pat
  /-- ガード（束縛に入る値から、真偽を決める。ガードの無いアームは `none`） -/
  guard : Option (Option Val → Bool) := none

/-- `match` で選ばれるアーム -/
inductive Picked where
  /-- 選ばれたアームの番号（書いた順に、0から数える）と、束縛に入る値 -/
  | arm (index : Nat) (bound : Option Val)
  /-- どのアームも選ばれない（動作を規定しない） -/
  | unmatched
  /-- コンパイルエラー（変種に無い型を書いた型パターンがある） -/
  | rejected
  deriving Repr, BEq, Inhabited

/-- アームを書いた順に調べて、パターンが一致し、ガードも真になる最初のアームを返す（`i` は、先頭のアームの番号） -/
@[cm_spec] def firstArm (u : UnionTy) (x : Value) (i : Nat) : List Arm → Picked
  | [] => .unmatched
  | a :: rest =>
    let b := a.pat.bound u x
    let guardOk :=
      match a.guard with
      | some g => g b
      | none => true
    if a.pat.fits u x == some true && guardOk then .arm i b else firstArm u x (i + 1) rest

/--
`match (x) { ... }` で選ばれるアーム。

1. 変種に無い型を書いた型パターンが1つでもあれば、コンパイルエラーである
2. 無ければ、書いた順に調べて、最初に選ばれるアームを返す
-/
@[cm_spec] def choose (u : UnionTy) (x : Value) (arms : List Arm) : Picked :=
  if arms.any fun a => (a.pat.fits u x).isNone then .rejected else firstArm u x 0 arms

/-- 型 `t` が、ユニオンの変種に無いかどうか（`x as T`、`x is T`、型パターン `T 名前` が、コンパイルエラーになる） -/
@[cm_spec] def UnionTy.lacks (u : UnionTy) (t : Ty) : Bool := (u.find t).isNone

end CmVerify.Spec.Union
