import CmVerify.Items.Cm.Mem06.Literals
import CmVerify.Items.Cm.Mem06.Odd
import CmVerify.Str

/-!
# CM-MEM-06: 入れ子のスライス、配列のスライス、スライスの配列

期待する値は `Spec/Nested.lean`（要素が木の形の値の、読み書きと、個数の変化と、複製）から求める。
検査は次の7種類に分ける。

- 要素の型の全てについて、スライスのスライス、固定長配列のスライス、スライスの固定長配列の、要素と行の読み書き（`Script.lean`）
- 入れ子を置く場所ごとの読み書き（`Script.lean`）
- 3段の入れ子（`Script.lean`、`Extras.lean`）
- 複合代入、`++` と `--`、要素のフィールドとメソッド、添字の型、大きい個数（`Extras.lean`）
- 文書の例と、直っているはずの不具合の再現プログラム（`Extras.lean`）
- 入れ子のリテラルを書く場所（`Literals.lean`）
- 今の `cm` が誤る形（`Odd.lean`）
-/

namespace CmVerify.Items.Cm.Mem06

open CmVerify.Gen (dedup)
open CmVerify.Str (hasSub)

/-- 要素の型ごとの検査 -/
def kindBatches : List Batch := kinds.map fun k => { name := "kind-" ++ k.tag, cases := kindCases k }

/-- 入れ子を置く場所ごとの検査 -/
def spotBatches : List Batch := [long, mixed].map fun k => { name := "spot-" ++ k.tag, cases := spotCases k }

/-- 3段の入れ子の検査 -/
def deepBatches : List Batch := [{ name := "deep", cases := [tiny, int, long, text, mixed].flatMap deepCases }]

def batches : List Batch := kindBatches ++ spotBatches ++ deepBatches ++ extraBatches ++ literalBatches ++ oddBatches

def allCases : List ExecCase := batches.flatMap (·.cases)

def item : Item := { id := "CM-MEM-06", minCases := 516, exec := fun _ _ => batches }

#guard allCases.length == item.minCases
-- 検査の名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup (batches.map (·.name))).length == batches.length
-- 1つのまとまりの中で、名前の同じ宣言は、内容も同じ
#guard batches.all fun b =>
  let heads := (dedup (b.cases.flatMap (·.decls))).map fun d => ((d.splitOn "(").headD "").splitOn " {" |>.headD ""
  (dedup heads).length == heads.length
-- Cmの識別子に、連続したアンダースコアを使わない
#guard allCases.all fun c => (c.body ++ c.decls).all fun l => !hasSub l "__"
-- 操作の並びは、どれも値が定まっている（定まらないときは、期待する行が `@` になる）
#guard allCases.all fun c => c.expect.all fun l => !hasSub l.text "@"
-- 異常終了する形とコンパイルできない形は、1つのまとまりに1つだけ置く
#guard (oddBatches.drop 2).all (·.cases.length == 1)

end CmVerify.Items.Cm.Mem06
