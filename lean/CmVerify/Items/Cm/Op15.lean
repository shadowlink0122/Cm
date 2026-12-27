import CmVerify.Items.Cm.Op15.Aliases
import CmVerify.Items.Cm.Op15.Constants
import CmVerify.Items.Cm.Op15.Examples
import CmVerify.Items.Cm.Op15.Fields
import CmVerify.Items.Cm.Op15.Functions
import CmVerify.Items.Cm.Op15.Interfaces
import CmVerify.Items.Cm.Op15.Pointers
import CmVerify.Items.Cm.Op15.Rejects
import CmVerify.Items.Cm.Op15.Unions
import CmVerify.Items.Cm.Op15.Unused
import CmVerify.Items.Cm.Op15.Values
import CmVerify.Spec.Variant.Test

/-!
# CM-OP-15: ユニオン、`null`、関数ポインタの `==`、`!=`

ユニオン（`typedef IU = int | string;` の形の型）の値どうし、ユニオンの値と変種の値、ポインタと `null`、関数ポインタどうしの、`==` と `!=` の結果を確かめる。
意味論の定義は `CmVerify/Spec/Variant.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-15.md` にある。

方法は、実行の照合だけである（ユニオンの比較は、変種ごとの分岐とランタイムの関数の呼び出しになるので、証明の対象にしない）。

- ユニオンの値どうしを、型ごとに、値の全ての組について確かめる（`Unions.lean`）
- 変種を型の別名で書いたユニオンの値どうしを確かめる（`Aliases.lean`）
- ユニオンの値と変種の値を確かめる（`Values.lean`）
  - 値の型が変種の型と完全に同じ場合
  - 拡大の変換で、ただ1つの変種の型に届く場合
  - `null` を変種に持つユニオンの値と、`null` のリテラル
- 使っていない領域（小さい変種が使わない領域）の内容に結果が左右されないことを確かめる（`Unused.lean`）
- 定数の経路（リテラル、`const`、グローバル、実引数）を確かめる（`Constants.lean`）
- 構造体のフィールドに置いたユニオンと、ゼロ値のユニオンを確かめる（`Fields.lean`）
- ポインタと `null`、ポインタどうしを確かめる（`Pointers.lean`）
- インターフェースへのポインタどうしを確かめる（`Interfaces.lean`）
- 関数ポインタどうしと、関数ポインタと `null` を確かめる（`Functions.lean`）
- チュートリアルの例を確かめる（`Examples.lean`）
- コンパイルエラーになる比較が拒否されることを確かめる（`Rejects.lean`）

まとまりは、ユニオンの型ごとと、対象の種類ごとに分ける。
チュートリアルの「Null ポインタ」の例は、単独のまとまりにする（今のnativeはコンパイルエラーにするので、同じプログラムの他の検査を巻き込まないようにする）。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- ユニオン `s` の、値どうし、変種の値、ゼロ値の検査 -/
def subjectCases (s : Subject) : List ExecCase := pairCasesOf s ++ valueCasesOf s ++ zeroCasesOf s

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch := [
  -- ユニオンの型ごと
  { name := "union-IS"
    cases := subjectCases isSubject ++ literalCases.filter (·.name.endsWith "_IS") ++
      widenCases.filter (hasPart ·.name "_IS_") ++ holderCases },
  { name := "union-Num", cases := subjectCases numSubject },
  { name := "union-Flag", cases := subjectCases flagSubject ++ literalCases.filter (·.name.endsWith "_Flag") },
  { name := "union-Fig", cases := subjectCases figSubject },
  { name := "union-Who", cases := subjectCases whoSubject },
  { name := "union-Mix", cases := subjectCases mixSubject ++ unusedCases },
  { name := "union-null", cases := nullSubjects.flatMap subjectCases ++ noneCases ++ timedCases },
  { name := "union-LS", cases := subjectCases lsSubject ++ widenCases.filter (hasPart ·.name "_LS_") },
  { name := "union-alias", cases := aliasCases },
  -- 定数の経路
  { name := "constants", cases := constCases },
  -- ポインタと関数ポインタ
  { name := "pointers", cases := ptrCases },
  { name := "pointer-example", cases := [nullPointerExample] },
  { name := "functions", cases := fnCases },
  { name := "interface-pointers", cases := interfacePtrCases },
  -- チュートリアルの例
  { name := "examples", cases := exampleCases },
  -- コンパイラが拒否する比較
  { name := "rejects", cases := rejectCases } ]

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-15"
    minCases := 301
    exec := batches }

/--
宣言の文字列が定義する名前（型、関数、グローバルの名前。`impl` は、その行の全体）。
同じまとまりの中で、同じ名前を違う形で宣言していないことを確かめるのに使う。
-/
def declKey (d : String) : String :=
  let line := (((d.splitOn "\n").filter (· != "#[derive(Eq)]")).headD "").replace fnTy "fnptr"
  let ws := (line.splitOn " ").filter (· != "")
  let lastWord := fun (s : String) => ((s.splitOn " ").filter (· != "")).getLast?.getD ""
  match ws with
  | "struct" :: n :: _ => (n.splitOn "<").headD n
  | "interface" :: n :: _ => n
  | "typedef" :: n :: _ => n
  | "impl" :: _ => line
  | _ =>
    let beforeParen := (line.splitOn "(").headD line
    let beforeEq := (line.splitOn "=").headD line
    lastWord (if beforeParen.length ≤ beforeEq.length then beforeParen else beforeEq)

#guard declKey "struct Pt with Eq { int x; int y; }" == "Pt"
#guard declKey "#[derive(Eq)]\nstruct Box<T> { T v; }" == "Box"
#guard declKey "typedef Fig = Pt | int | int[];" == "Fig"
#guard declKey "typedef Row = int[];" == "Row"
#guard declKey "interface Shape { int area(); }" == "Shape"
#guard declKey "Fig mk_Fig(int k) {\n    return v;\n}" == "mk_Fig"
#guard declKey "int | null lookup(int key) {" == "lookup"
#guard declKey "int*(int) pick_step(int k) {" == "pick_step"
#guard declKey "bool inline_none_eq(int | null n) { return n == null; }" == "inline_none_eq"
#guard declKey "bool eq_Box(Box<IS> x, Box<IS> y) { return x == y; }" == "eq_Box"
#guard declKey "const IS KC1_IS_int = 1 as IS;" == "KC1_IS_int"
#guard declKey "Flag gx_char = 'a' as Flag;" == "gx_char"
#guard declKey "int* g_none = null;" == "g_none"
#guard declKey "bool eq_fn(int*(int) f, int*(int) g) { return f == g; }" == "eq_fn"
#guard declKey "struct Handler { int*(int) f; int id; }" == "Handler"

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 20261223].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- まとまりの名前は重ならず、どのまとまりにも検査がある
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length && (batches .quick 1).all (!·.cases.isEmpty)
-- 用意した検査は、全て、どれかのまとまりに入っている
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (allSubjects.flatMap subjectCases ++ literalCases ++ widenCases ++ noneCases ++ holderCases ++ timedCases ++
    aliasCases ++ unusedCases ++ constCases ++ ptrCases ++ [nullPointerExample] ++ fnCases ++ interfacePtrCases ++ exampleCases ++
    rejectCases).all
    fun c => names.contains c.name
-- 1つのプログラムにまとめる検査は、同じ名前を違う形で宣言していない（単独のプログラムにする検査は除く）
#guard (batches .quick 1).all fun b =>
  let keys := (dedup ((b.cases.filter (!·.alone)).flatMap (·.decls))).map declKey
  (dedup keys).length == keys.length
-- 生成するCmの名前に、`__` は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => (c.decls ++ c.body).all (!hasPart · "__")
-- 検査の出力に、`#` で始まる行は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- 拒否されるはずの検査のほかは、どの検査も、期待する行を1行以上持つ
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.alone || !c.expect.isEmpty
-- 結果を規定しない行は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => !c.expect.any (·.isUnspec)
-- 単独のプログラムにして動かすのは、拒否されるはずの検査だけである
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.alone == (b.name == "rejects")
-- 単独のまとまりにした検査は、まとまりに1つである
#guard ((batches .quick 1).filter (·.name == "pointer-example")).all (·.cases.length == 1)
-- 出力の文字列の波括弧の中に、文字列リテラルを書いていない（今のnativeは、構文エラーにする）
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.body.all fun line =>
  !hasPart line "println(\"" || (((line.splitOn "println(\"").getD 1 "").splitOn "\"").length == 2

end CmVerify.Items.Cm.Op15
