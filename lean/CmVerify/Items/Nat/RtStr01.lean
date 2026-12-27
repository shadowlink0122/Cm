import CmVerify.Items.Nat.RtStr01.Extras
import CmVerify.Items.Nat.RtStr01.Random

/-!
# NAT-RT-STR-01: 文字列のランタイムの関数

文字列のランタイムの関数が、文字列の作り方、置き場所、埋め込みのNUL、値を入れていない `string` のどれに対しても、文書の定める結果になることを確かめる。
文字列の値の規則は `CmVerify/Spec/StringOps.lean` と `CmVerify/Spec/Text.lean`、Cの側から見える内容の規則は `CmVerify/Spec/CString.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/nat-rt-str-01.md` にある。

方法は、実行の照合だけである。

- 置き場所と操作の組（`Values.lean`、`Ops.lean`、`Grid.lean`）
- 多数の文字列、大きな文字列、Cの標準ライブラリの関数（`Extras.lean`）
- 擬似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen

/-- 1つのまとまり（どのプログラムにも、Cの関数をリンクする） -/
def batch (name : String) (cases : List ExecCase) : Batch := { name := name.replace "_" "-", cases, cSources }

def batches (level : Level) (seed : Nat) : List Batch :=
  let rs := randomCases level seed
  grid.map (fun (n, cs) => batch s!"place-{n}" cs) ++ [batch "extra" extraCases] ++
  (List.range ((rs.length + 29) / 30)).map fun i => batch s!"random-{i}" ((rs.drop (i * 30)).take 30)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-RT-STR-01", minCases := 1642, exec := batches }

/-- 検査の名前と数を確かめるための一覧（擬似乱数の検査は、種が `1` のもの） -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

-- 件数と、プログラムの数
#guard allCases.length == item.minCases && (batches .quick 1).length ≤ 32
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない（書式の指定の `_` は、1つだけ書く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まず、`#` で始まらない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

end CmVerify.Items.Nat.RtStr01
