import CmVerify.Items.Cm.Mem05.Extras
import CmVerify.Items.Cm.Mem05.Odd
import CmVerify.Str

/-!
# CM-MEM-05: スライスへの格納と取り出し（全ての要素の型）

スライスへ入れた値が、どの要素の型でも、同じ位置から同じ値で取り出せること（要素の幅が切り詰められない、隣の要素と重ならない）を確かめる。
意味論の定義は `CmVerify/Spec/Store.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-05.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 要素の型ごとの検査（`Script.lean`）: リテラル（`literal_`）、100個までの `push`（`push_`）、添字への代入（`write_`）、`pop`（`pop_`）、`for-in`（`each_`）、`first` と `last`（`ends_`）、仮引数と戻り値（`pass_`）、フィールド（`field_`）、グローバル変数（`global_`）
- 表に入らない検査（`Extras.lean`）: 書き込みの形、添字の型と大きい個数、並べて伸ばすスライス、初期化子の無い宣言、文書の例、直っているはずの不具合の再現プログラム、コンパイルエラーになる形
- 今の `cm` で誤る形の検査（`Odd.lean`）: 検査ごとに別のまとまり（別のプログラム）にする
-/

namespace CmVerify.Items.Cm.Mem05

open CmVerify.Gen

/-- 並びを、2つずつの組に分ける -/
def pairs : List α → List (List α)
  | [] => []
  | [a] => [[a]]
  | a :: b :: rest => [a, b] :: pairs rest

/-- 要素の型ごとの検査のまとまり（1つのプログラムに、2つの型を入れる） -/
def kindBatches : List Batch := (pairs kinds).map fun ks => { name := "-".intercalate (ks.map (·.tag)), cases := ks.flatMap kindCases }

/-- 全てのまとまり（検査の量と種によらない） -/
def batches : List Batch := kindBatches ++ extraBatches ++ oddBatches

/-- 検証項目 -/
def item : Item := { id := "CM-MEM-05", minCases := 400, exec := fun _ _ => batches }

/-- 全ての検査 -/
def allCases : List ExecCase := batches.flatMap (·.cases)

/-- 検査のソースの全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

-- 最低の組み合わせの数は、検査の数と同じである
#guard item.minCases == allCases.length
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup (batches.map (·.name))).length == batches.length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !Str.hasSub l "__"
-- 値を定めない操作の目印は、期待する行に無く、コンパイルエラーを期待する検査の他は、1行以上を出力する
#guard allCases.all fun c => (!c.expect.isEmpty || c.name.startsWith "reject_") && c.expect.all fun l => !Str.hasSub l.text "@" && !l.text.startsWith "#"
-- 全ての要素の型が、`first` と `last` を除く8つの形の検査を持つ
#guard kinds.all fun k => (kindCases k).length == if k.ends then 9 else 8
-- 今のコンパイラで誤る形の検査は、1つのまとまりに1つだけある
#guard oddBatches.all (·.cases.length == 1)

end CmVerify.Items.Cm.Mem05
