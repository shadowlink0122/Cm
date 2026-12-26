import CmVerify.Items.Cm.Builtin06.Conds
import CmVerify.Items.Cm.Builtin06.Examples
import CmVerify.Items.Cm.Builtin06.Random
import CmVerify.Items.Cm.Builtin06.Rejects
import CmVerify.Str

/-!
# CM-BUILTIN-06: `assert` と `panic` の終了コード

`std::debug` の `assert`、`assert_eq`、`assert_ne`、`panic` が、条件のとおりにプログラムを止め、文書の定める終了コードと文面で終わることを確かめる。
動作の並びから終わり方を求める規則は `CmVerify/Spec/Assert.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-06.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 条件の式と、メッセージ（`Conds.lean`）
- 止まる場所と、`main` に直接書いたプログラム（`Places.lean`）
- `assert_eq` と `assert_ne` で比べる値の型、`Result` と `Option` のメソッド（`Equals.lean`）
- コンパイルエラーになる形（`Rejects.lean`）、文書の例と取り込み方（`Examples.lean`）、疑似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item :=
  { id := "CM-BUILTIN-06", minCases := 404
    exec := fun level seed => condBatches ++ placeBatches ++ equalBatches ++ exampleBatches ++ rejectBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数と、単独のプログラムになる検査の数の上限
#guard allCases.length == item.minCases && (allCases.filter (·.alone)).length ≤ 280
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body ++ c.whole.toList).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まず、`#` で始まらない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127
-- 疑似乱数の検査は、3通りの終わり方を全て含む
#guard ["normal", "stop", "abort"].all fun kind => (randomBatches .quick 1).any fun b => b.cases.any fun c => (match c.ending with | .normal => "normal" | .stop _ _ => "stop" | .abort _ => "abort" | .reject _ => "reject") == kind

end CmVerify.Items.Cm.Builtin06
