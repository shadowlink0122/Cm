import CmVerify.Items.Cm.Op07.Integer
import CmVerify.Items.Cm.Op07.Floating
import CmVerify.Spec.Mixed.Test

/-!
# CM-OP-07 型の異なる数値どうしの二項演算

左右の型が違う数値の二項演算を、全ての型の組について確かめる。
意味論は `CmVerify/Spec/Mixed.lean` にあり、`docs/design/CANONICAL_SPEC.md` の10.1節、10.2節、10.3節、10.8節、10.10節から書き起こしている。

- 整数どうしの組（`CmVerify/Items/Cm/Op07/Integer.lean`）
  - `tiny` から `ulong` までの8つの型と `isize`、`usize` の、左右の型が違う全ての組について、算術、ビット演算、シフト、比較を確かめる
  - `char` と整数の型の組は、比較だけを確かめる
  - 演算1つだけの関数を、全ての入力についての証明と、実行の照合の両方で確かめる
- 浮動小数を含む組（`CmVerify/Items/Cm/Op07/Floating.lean`）
  - 整数と浮動小数の組（両方の向き）と、型の違う浮動小数どうしの組について、四則と比較を実行の照合で確かめる
  - 浮動小数のIRは証明の仕組みが扱えないので、証明の対象にしない

検査は、左の型ごとに1つのプログラムにまとめる。
-/

namespace CmVerify.Items.Cm.Op07

open CmVerify.Gen
open CmVerify.Spec

/-- 左の型ごとのまとまりと、リテラルを式に直接書く検査のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  ((IntTy.all ++ IntTy.sized).map fun a =>
    ({ name := a.name, cases := intCases a level seed ++ floatCases (.int a) level seed } : Batch)) ++
  (Mixed.FloatTy.all.map fun f =>
    ({ name := f.name, cases := floatCases (.flt f) level seed } : Batch)) ++
  [{ name := "literal", cases := [floatLiteralCase, intLiteralCase] }]

/--
件数の下限は、証明する関数1560個と、実行で照合する検査2850個の合計である。

- 証明: 整数どうしの組90組 × 演算16種と、`char` を含む組20組 × 比較6種
- 実行（整数どうし）: 証明と同じ関数1560個、ゼロ除算90個、リテラルの検査110個、続けて演算する検査76個
- 実行（浮動小数を含む組）: 92組 × 演算10種と、リテラルの検査92個、リテラルを式に直接書く検査2個
-/
def item : Item :=
  { id := "CM-OP-07"
    minCases := 4410
    proof := intProofs
    exec := batches }

end CmVerify.Items.Cm.Op07
