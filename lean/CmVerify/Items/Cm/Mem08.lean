import CmVerify.Items.Cm.Mem08.Odd
import CmVerify.Items.Cm.Mem08.Escapes
import CmVerify.Str

/-!
# CM-MEM-08: アドレスの取得（ローカル変数、仮引数、グローバル変数、`static` 変数、フィールド、要素、ポインタ変数）

`&` で取ったアドレスが、どの場所についても、その場所そのものを指すこと（ポインタ越しの読み書きと、直接の読み書きが、同じ値を見る）を確かめる。
意味論の定義は `CmVerify/Spec/Address.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-08.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 場所ごとの検査（`Places.lean`）: 8つの場所と、全ての場所の型の組み合わせと、入れ子の場所
- 表に入らない検査（`Extras.lean`）: 文書の例、仮引数の位置と関数の種類、式の形、最適化で古い値になりやすい形、複合代入、初期化子、コンパイルエラーになる形
- 今の `cm` で誤る形の検査（`Odd.lean`）: 検査ごとに別のまとまり（別のプログラム）にする
- ローカル変数のアドレスを、その変数より長く生きる場所へ持ち出す形の検査（`Escapes.lean`）
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen

/-- 並びを、`n` 個ずつの組に分ける -/
def chunks (n : Nat) (xs : List α) : List (List α) := (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/-- 場所の型ごとのまとまり（1つのプログラムに、3つの型を入れる） -/
def kindBatches : List Batch :=
  (chunks 3 kinds).map fun ks => { name := "-".intercalate (ks.map (·.tag)), cases := ks.flatMap kindCases }

/-- 入れ子の場所のまとまり -/
def nestBatches : List Batch := nestKinds.map fun k => { name := s!"nest-{k.tag}", cases := nestCases k }

/-- 指定した名前の型 -/
def kindsOf (tags : List String) : List Kind := kinds.filter fun k => tags.contains k.tag

/-- 表に入らない検査のまとまり -/
def extraBatches : List Batch := [
  { name := "documents", cases := docCases },
  { name := "parameters", cases := paramCases },
  { name := "generics", cases := (kindsOf ["tiny", "long", "double", "string", "pt", "big"]).map genericCase ++
      (kindsOf ["tiny", "string"]).map genericFieldCase },
  { name := "shapes", cases := shapeCases },
  { name := "flow", cases := flowCases },
  { name := "compound", cases := ["local", "global", "field", "element"].flatMap fun p => (kindsOf ["tiny", "ulong"]).map (compoundCase p) },
  { name := "global-init", cases := globalInitCases },
  { name := "rejects", cases := rejectCases },
  { name := "escapes", cases := escapeCases }]

/-- 今のコンパイラで誤る形の検査（1つのプログラムに1つ） -/
def oddBatches : List Batch := oddCases.map fun c => { name := c.name.map fun ch => if ch == '_' then '-' else ch, cases := [c] }

/-- 全てのまとまり（検査の量と種によらない） -/
def batches : List Batch := kindBatches ++ nestBatches ++ extraBatches ++ oddBatches

/-- 検証項目 -/
def item : Item := { id := "CM-MEM-08", minCases := 498, exec := fun _ _ => batches }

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
-- 今のコンパイラで誤る形の検査は、1つのまとまりに1つだけある
#guard oddBatches.all (·.cases.length == 1)

end CmVerify.Items.Cm.Mem08
