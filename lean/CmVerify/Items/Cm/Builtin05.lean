import CmVerify.Items.Cm.Builtin05.Examples
import CmVerify.Items.Cm.Builtin05.Random
import CmVerify.Items.Cm.Builtin05.Rejects

/-!
# CM-BUILTIN-05: 標準出力への出力（全ての型）

`println` と `print` へ直接渡した値が、値の型ごとに、文書の定める文字列になって、呼んだ順に、欠けずに出力されることを確かめる。
値を文字列にする規則は `CmVerify/Spec/Format.lean`、出力の列から書かれるバイトを求める規則は `CmVerify/Spec/Print.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-05.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 値の型と、値を渡す形の組（`Values.lean`）、引数に書く式と、呼び出しを置く場所（`Exprs.lean`）
- 書かれた全てのバイトと、標準エラー出力（`Bytes.lean`）
- 出力の順、回数、途中で終わるプログラムの出力（`Order.lean`）
- コンパイルエラーになる形（`Rejects.lean`）、ジェネリックの本体と文書の例（`Examples.lean`）、疑似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item :=
  { id := "CM-BUILTIN-05", minCases := 798
    exec := fun level seed => valueBatches ++ argBatches ++ byteBatches ++ orderBatches ++ rejectBatches ++ exampleBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length == item.minCases && (item.exec .quick 1).length ≤ 25
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まず、`#` で始まらない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127
-- NULを含む文字列リテラルは、番地で結果が変わらない検査と、グローバル変数の検査だけに書く
#guard (allCases.filter fun c => (c.decls ++ c.body).any fun l => Str.hasSub l "\\0" && !Str.hasSub l "'\\0'").map (·.name) == ["bytes_nul_literal", "bytes_nul_global"]

end CmVerify.Items.Cm.Builtin05
