import CmVerify.Items.Cm.Builtin03.Odd
import CmVerify.Items.Cm.Builtin03.Positions
import CmVerify.Items.Cm.Builtin03.Random
import CmVerify.Items.Cm.Builtin03.Rejects
import CmVerify.Str

/-!
# CM-BUILTIN-03: 文字列の組み込みメソッド（ASCIIと非ASCII、範囲外の位置）

文字列の組み込みメソッド、部分文字列 `s[a:b]`、文字列のfor-inの結果が、ASCIIと非ASCIIのどちらの文字列でも、範囲の外の位置を含めて、文書の定めるとおりになることを確かめる。
意味論の定義は `CmVerify/Spec/StringOps.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-03.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 文字列の表とメソッドの組を、関数の仮引数で受け取る経路と、リテラルの経路で確かめる（`Script.lean`）
- 位置と回数の整数の型（`Positions.lean`）
- レシーバの式の形、戻り値の使い方、元の文字列に戻す計算、文書の例（`Forms.lean`）
- 今の `cm` で誤る形（`Odd.lean`）、コンパイルエラーになる形（`Rejects.lean`）、疑似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec

/-- 検査を1つずつ、別のプログラムにする -/
def alone (cs : List ExecCase) : List Batch := cs.map fun c => { name := c.name.map fun x => if x == '_' then '-' else x, cases := [c] }

def randomBatches (level : Level) (seed : Nat) : List Batch :=
  let cs := (List.range (randomCount level)).map (randomCase seed)
  (List.range ((cs.length + 23) / 24)).map fun i => { name := s!"random-{i}", cases := (cs.drop (i * 24)).take 24 }

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item :=
  { id := "CM-BUILTIN-03", minCases := 541
    exec := fun level seed => groupBatches ++ positionBatches ++ formBatches ++ [{ name := "wrong", cases := wrongCases }, { name := "reject", cases := rejectCases }] ++ alone aliasCases ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length == item.minCases && (item.exec .quick 1).length ≤ 45
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まない
#guard allCases.all fun c => c.expect.all fun l => l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

end CmVerify.Items.Cm.Builtin03
