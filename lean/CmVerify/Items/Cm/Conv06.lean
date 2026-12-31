import CmVerify.Items.Cm.Conv06.Cases
import CmVerify.Items.Cm.Conv06.Enums
import CmVerify.Items.Cm.Conv06.Literals
import CmVerify.Items.Cm.Conv06.Proofs
import CmVerify.Items.Cm.Conv06.Rejects
import CmVerify.Spec.Implicit.Test

/-!
# CM-CONV-06 数値の暗黙の変換 × 全ての使う場所

`as` を書かずに、数値の値を別の数値の型が期待される位置へ書いたときの値を、証明と実行の照合で確かめる。
意味論は `CmVerify/Spec/Implicit.lean` にあり、`docs/design/CANONICAL_SPEC.md` の10.2節、10.3節、10.9節、10.16節、10.19節と、チュートリアルの「暗黙的な型変換」から書き起こしている。
受理された暗黙の変換の後の値は、同じ値に `as <期待される型>` を書いたときの値と同じである。

- 型
  - 整数の8つの型（`tiny` から `ulong` まで）と、浮動小数の4つの型（`float`、`double`、`ufloat`、`udouble`）
  - `isize` と `usize`（代表の組だけで確かめる）
  - `char` と `bool` との間の変換は、`as` が必須で、型エラーになることを確かめる（`CmVerify/Items/Cm/Conv06/Rejects.lean`）
- 使う場所（`CmVerify/Items/Cm/Conv06/Places.lean`）
  - 宣言の初期化、関数の実引数、`return` は、型の全ての組（12 × 12）で確かめる
  - 他の場所は、分類ごとに選んだ代表の組（20組）で確かめる
- 経路
  - 実行時の値（仮引数。値の配列をループで回して渡す）
  - 定数（型の決まった定数の式を、変換する位置へ直接書く）
  - `const` の名前（宣言の初期化だけ）
- ジェネリック関数の実引数に書いたリテラル（`CmVerify/Items/Cm/Conv06/Literals.lean`）
- 値enumの値を、`int` 以外の数値の型の位置に書く形（`CmVerify/Items/Cm/Conv06/Enums.lean`）
- 証明は、整数どうしの変換を対象にする（`CmVerify/Items/Cm/Conv06/Proofs.lean`）
- 警告が出るかどうかは、`cm` の診断の話で、nativeの出力ではないので、確かめない
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Gen

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  matrixBatches level seed ++ placeBatches level seed ++ sizedBatches level seed ++
  [{ name := "generic-literal", cases := literalCases }, { name := "enum", cases := enumCases },
    { name := "reject", cases := rejectCases }]

/--
件数の下限は、次の合計である（`quick` のとき。1つの最適化レベルで3818件）。

- 証明: 型の違う整数の組71個（15個は `isize` か `usize` を含む） × 形4つで284件
- 実行の照合: 3534件
  - 型の全ての組（144組）で確かめる形が1008件（宣言の初期化432件、実引数288件、`return` 288件）
  - 代表の組で確かめる形が2000件、複合代入が8件、続けて変換する形が14件
  - `isize` か `usize` を含む代表の組で確かめる形が445件
  - ジェネリック関数の実引数に書いたリテラルの検査が13件
  - 値enumの検査が30件、型エラーの検査が16件
-/
def item : Item :=
  { id := "CM-CONV-06"
    minCases := 3818
    proof := proofs
    exec := batches }

end CmVerify.Items.Cm.Conv06
