import CmVerify.Gen.Imp.Random
import CmVerify.Items.Cm.Prog01.Found
import CmVerify.Items.Cm.Prog01.Written

/-!
# CM-PROG-01: いろいろな構文を組み合わせたプログラム

疑似乱数で作った、50行から400行ほどのプログラムを実行し、出力を、小さい言語の評価器（`lean/CmVerify/Spec/Imp.lean`）で求めた値と比べる。
ほかの項目は構文を1つずつ確かめるので、構文の組み合わせでだけ起きる不具合を、この項目で見つける。

- `written_`: 文書の規則を1つずつ使う短いプログラム（期待する出力を手で書き、評価器も同じ出力になることを、ビルドのときに確かめる）
- `plain_`: 疑似乱数で作ったプログラム
- `unroll_`: 疑似乱数で作ったプログラムを、`--funroll-loops=16` を付けてコンパイルする（展開する反復の数を絞り、展開した後が長くなりすぎるプログラムは作り直して、コンパイルの時間を抑える）
- `found_`: 疑似乱数のプログラムで見つけた不具合を、必要な構文だけに短くしたプログラム
-/

namespace CmVerify.Items.Cm.Prog01

/-- 1つのプログラムを、1つの実行ファイルにする（値を持つジェネリックenumの大きさは、同じファイルのほかの型引数で変わるため） -/
def rolled (level : Gen.Level) (seed : Nat) : List Batch :=
  (List.range (match level with | .quick => 200 | .full => 2000)).map fun i =>
    let number := seed * 100000 + i
    let unroll := i % 5 == 4
    let name := s!"{if unroll then "unroll" else "plain"}_{number}"
    { name, cases := [Gen.Imp.rollCase name s!"_{number}" number (if unroll then 16 else 0) 200], flags := if unroll then ["--funroll-loops=16"] else [] }

def batches (level : Gen.Level) (seed : Nat) : List Batch := { name := "written", cases := writtenCases } :: foundBatches ++ rolled level seed

def item : Item := { id := "CM-PROG-01", minCases := 292, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length
-- どのプログラムも、作るのに失敗していない
#guard all.all fun c => !c.decls.isEmpty || !c.body.isEmpty

end CmVerify.Items.Cm.Prog01
