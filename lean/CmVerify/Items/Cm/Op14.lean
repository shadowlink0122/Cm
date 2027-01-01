import CmVerify.Items.Cm.Op14.Constants
import CmVerify.Items.Cm.Op14.Custom
import CmVerify.Items.Cm.Op14.Enums
import CmVerify.Items.Cm.Op14.Examples
import CmVerify.Items.Cm.Op14.Floats
import CmVerify.Items.Cm.Op14.Generics
import CmVerify.Items.Cm.Op14.Numbers
import CmVerify.Items.Cm.Op14.Padding
import CmVerify.Items.Cm.Op14.Rejects
import CmVerify.Items.Cm.Op14.Sequences
import CmVerify.Items.Cm.Op14.Undecided
import CmVerify.Items.Cm.Op14.ValueEnums
import CmVerify.Items.Cm.Op14.Zero
import CmVerify.Spec.Equal.Test

/-!
# CM-OP-14: 構造体とenumの `==`、`!=`（派生した実装と利用者定義の実装）

構造体どうしと、enumどうしの `==` と `!=` の結果を確かめる。
意味論の定義は `CmVerify/Spec/Equal.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-14.md` にある。

方法は、実行の照合だけである（比較は、生成された関数とランタイムの関数の呼び出しになるので、証明の対象にしない）。

- 派生した `==` と `!=`（`with Eq` と `#[derive(Eq)]`）を、フィールドの型ごとに確かめる（`Derived.lean`）
- 利用者が書いた `operator ==` を、鍵のフィールドだけを比べる実装で確かめる（`Custom.lean`）
- ペイロード付きのenumを、ペイロードの型ごとに確かめる（`Enums.lean`）
- 値だけのenumを確かめる（`ValueEnums.lean`）
- 使っていない領域（詰め物と、小さいバリアントが使わない領域）の内容に結果が左右されないことを確かめる（`Padding.lean`）
- `Eq` を実装していない入れ子の構造体の中の、浮動小数の特別な値を確かめる（`Floats.lean`）
- `Eq` を実装していない入れ子の構造体の中の、配列とスライスを確かめる（`Sequences.lean`）
- ゼロ値の構造体を確かめる（`Zero.lean`）
- 定数の経路（リテラル、`const`、グローバル）を確かめる（`Constants.lean`）
- ジェネリックな構造体とenumを、文書に例のある範囲で確かめる（`Generics.lean`）
- チュートリアルと仕様書の例を確かめる（`Examples.lean`）
- コンパイルエラーになる比較が拒否されることを確かめる（`Rejects.lean`、構造体と数値の比較は `Numbers.lean`）
- ペイロード付きのenumの順序の比較を確かめる（`Undecided.lean`。拒否しても、受理して `==` と矛盾しない結果になってもよい）

まとまりは、対象の種類ごとに分ける。
組み込みのジェネリックenumの値と `Option::Some` の比較と、グローバルに置いたペイロード付きのenumどうしの比較は、検査ごとに別のまとまりにする（今のnativeは、前者をコンパイルエラーにし、後者で `-O1` 以上のコンパイラが異常終了するので、同じプログラムの他の検査を巻き込まないようにする）。
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch := [
  -- 派生した実装（フィールドの型ごと）
  { name := "derived-ints", cases := intFieldKinds.flatMap derivedCases },
  { name := "derived-floats", cases := floatFieldKinds.flatMap derivedCases },
  { name := "derived-special", cases := specialFieldKinds.flatMap derivedSpecialCases },
  { name := "derived-text", cases := textFieldKinds.flatMap derivedCases },
  { name := "derived-nested", cases := nestedFieldKinds.flatMap derivedCases ++ mixedCases },
  { name := "derived-seq", cases := seqFieldKinds.flatMap derivedCases },
  -- ペイロード付きのenum（ペイロードの型ごと）
  { name := "enum-ints", cases := intPayloadKinds.flatMap enumCases },
  { name := "enum-floats", cases := floatPayloadKinds.flatMap enumCases },
  { name := "enum-special", cases := specialPayloadKinds.flatMap enumSpecialCases },
  { name := "enum-text", cases := textPayloadKinds.flatMap enumCases },
  { name := "enum-nested", cases := nestedPayloadKinds.flatMap enumCases ++ [intKind .int, textKind].flatMap enumFlippedCases },
  -- 利用者が書いた実装と、値だけのenum
  { name := "custom", cases := customCases ++ customNestedCases },
  { name := "value-enums", cases := valueEnumCases },
  -- 使っていない領域、入れ子の構造体の中の浮動小数の特別な値と並び、ゼロ値、定数の経路
  { name := "unused", cases := unusedCases },
  { name := "floats-plain", cases := plainFloatCases },
  { name := "plain-seqs", cases := plainSeqCases ++ plainSeqSameCases },
  { name := "zero", cases := zeroCases },
  { name := "constants", cases := constCases ++ literalPayloadCases },
  -- ジェネリックな構造体とenum
  { name := "generics", cases := genericStructCases ++ genericEnumCases },
  { name := "generics-tag-eq", cases := genericTagCases.take 1 },
  { name := "generics-tag-ne", cases := genericTagCases.drop 1 },
  -- グローバルに置いたペイロード付きのenumどうしの比較
  { name := "globals-enum-const", cases := globalEnumCases.take 1 },
  { name := "globals-enum-var", cases := globalEnumCases.drop 1 },
  -- チュートリアルと仕様書の例
  { name := "examples", cases := exampleCases },
  { name := "examples-other", cases := exampleOtherCases },
  -- コンパイラが拒否する比較と、受理されるバリアントの名前との比較
  { name := "rejects", cases := rejectCases ++ acceptCases },
  -- 構造体と数値の比較
  { name := "numbers", cases := numberCases ++ [numberAccepted] },
  -- 順序の比較
  { name := "undecided", cases := undecidedCases } ]

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-14"
    minCases := 486
    exec := batches }

/--
宣言の文字列が定義する名前（型、関数、グローバルの名前。`impl` は、その行の全体）。
同じまとまりの中で、同じ名前を違う形で宣言していないことを確かめるのに使う。
-/
def declKey (d : String) : String :=
  let line := ((d.splitOn "\n").filter (· != "#[derive(Eq)]")).headD ""
  let ws := (line.splitOn " ").filter (· != "")
  let lastWord := fun (s : String) => ((s.splitOn " ").filter (· != "")).getLast?.getD ""
  match ws with
  | "struct" :: n :: _ => (n.splitOn "<").headD n
  | "enum" :: n :: _ => n
  | "interface" :: n :: _ => n
  | "typedef" :: n :: _ => n
  | "impl" :: _ => line
  | _ =>
    let beforeParen := (line.splitOn "(").headD line
    let beforeEq := (line.splitOn "=").headD line
    lastWord (if beforeParen.length ≤ beforeEq.length then beforeParen else beforeEq)

#guard declKey "struct W3_int with Eq { int a; int b; int c; }" == "W3_int"
#guard declKey "#[derive(Eq)]\nstruct Pair<T, U> { T first; U second; }" == "Pair"
#guard declKey "enum E_int { U, A(int), V, B(int) }" == "E_int"
#guard declKey "typedef IntList = int[];" == "IntList"
#guard declKey "Option<int> make_OptionInt(int n) {\n    return r;\n}" == "make_OptionInt"
#guard declKey "Pair<int, string> make_PairIntText(int n) {" == "make_PairIntText"
#guard declKey "bool eq_Keyed(Keyed x, Keyed y) { return x == y; }" == "eq_Keyed"
#guard declKey "const CRec KC1_CRec = CRec{x: 1, y: 5000000000, s: \"ab\"};" == "KC1_CRec"
#guard declKey "Opt gv0_Opt = Opt::Some(5);" == "gv0_Opt"
#guard declKey "const int N = 3;" == "N"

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
-- 1つのプログラムにまとめる検査は、同じ名前を違う形で宣言していない（単独のプログラムにする検査は除く）
#guard (batches .quick 1).all fun b =>
  let keys := (dedup ((b.cases.filter (!·.alone)).flatMap (·.decls))).map declKey
  (dedup keys).length == keys.length
-- 生成するCmの名前に、`__` は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c =>
  (c.decls ++ c.body).all fun s => (s.splitOn "__").length == 1
-- 検査の出力に、`#` で始まる行は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- 拒否されるはずの検査のほかは、どの検査も、期待する行を1行以上持つ
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.alone || !c.expect.isEmpty
-- 結果を規定しない行を持つのは、浮動小数の特別な値をペイロードに持つenumの、値どうしの比較だけである
#guard (batches .quick 1).all fun b => b.cases.all fun c =>
  !c.expect.any (·.isUnspec) || (b.name == "enum-special" && !c.name.startsWith "enum_tag_")
-- 単独のまとまりにした検査は、まとまりごとに1つである
#guard ((batches .quick 1).filter fun b => b.name.startsWith "generics-tag-" || b.name.startsWith "globals-enum-").all
  (·.cases.length == 1)

end CmVerify.Items.Cm.Op14
