import CmVerify.Items.Cm.Builtin04.Examples
import CmVerify.Items.Cm.Builtin04.Paths
import CmVerify.Items.Cm.Builtin04.Places
import CmVerify.Items.Cm.Builtin04.Random
import CmVerify.Items.Cm.Builtin04.Rejects

/-!
# CM-BUILTIN-04: 文字列の補間と書式の指定（全ての型）

文字列リテラルのプレースホルダに書いた式の値が、値の型と書式の指定ごとに、文書の定める文字列になって埋め込まれることを確かめる。
値を文字列にする規則は `CmVerify/Spec/Format.lean`、リテラルの読み方は `CmVerify/Spec/Interp.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-04.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 値の型と書式の指定の組（`Script.lean`）、値の型と値の取り出し方の組（`Paths.lean`）
- プレースホルダに書ける式の形、評価の回数、個数（`Exprs.lean`）と、補間が働く場所（`Places.lean`）
- エスケープ、raw文字列、グローバルの初期化子、埋め込む値（`Literals.lean`）
- コンパイルエラーになる形（`Rejects.lean`）、文書の例（`Examples.lean`）、疑似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item :=
  { id := "CM-BUILTIN-04", minCases := 1371
    exec := fun level seed => exampleBatches ++ kindBatches ++ pathBatches ++ exprBatches ++ placeBatches ++ literalBatches ++ rejectBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length == item.minCases && (item.exec .quick 1).length ≤ 35
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まず、`#` で始まらない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127
-- 期待する行に、値の決まらなかった印の `?` だけの行は無い
#guard allCases.all fun c => c.expect.all fun l => l.text != "?" && l.text != "[?]"

end CmVerify.Items.Cm.Builtin04
