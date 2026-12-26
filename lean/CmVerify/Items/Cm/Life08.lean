import CmVerify.Items.Cm.Life08.Inits
import CmVerify.Items.Cm.Life08.Odd

/-!
# CM-LIFE-08: `static` 変数の値が呼び出しの間で保たれる

関数の中の `static` 変数が、最初の1回だけ初期化され、その後は、呼び出しの間で値を保つことを確かめる。
意味論の定義は `CmVerify/Spec/Static.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-life-08.md` にある。

方法は、実行の照合だけである（確かめるのは、呼び出しをまたいで残る値で、1つの関数の入力と出力の関係ではないので、証明の対象にしない）。

- 変数の型ごとの、定数の初期化子（`keep_`）、関数の呼び出しの初期化子（`dyn_`）、初期化子なし（`zero_`）
- 書き込みの形（`update_`、`slots_`）
- 関数の種類（`fn_`）、呼び出しの形（`call_`）、宣言の場所（`place_`）
- 初期化子の式（`init_`、`once_`）
- チュートリアルの例（`example_`）と、使い方の例（`use_`）
- 今の `cm` で誤る形（`plain_`、`assign_`、`push_`、`old_value_`、`drop_`、`sibling_`、`joined_`）と、コンパイルエラー（`reject_`）
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen

/-- 型の表の検査のまとまり（64ビットの整数の配列と、`string` の配列は、同じプログラムに置かない） -/
def kindBatches : List Batch := [
  { name := "kinds-ints", cases := (scalars.take 10).flatMap kindCases },
  { name := "kinds-scalars", cases := (scalars.drop 10).flatMap kindCases },
  { name := "kinds-structs", cases := structs.flatMap kindCases },
  { name := "kinds-arrays", cases := (arrays.filter (·.tag != "arrstr")).flatMap kindCases },
  { name := "kinds-text-arrays", cases := (arrays.filter (·.tag == "arrstr")).flatMap kindCases },
  { name := "kinds-objects", cases := objects.flatMap kindCases },
  { name := "kinds-slices", cases := slices.flatMap kindCases } ]

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  kindBatches ++ [
    { name := "updates", cases := updateCases },
    { name := "functions", cases := functionCases },
    { name := "calls", cases := callCases },
    { name := "places", cases := placeCases },
    { name := "inits", cases := initCases },
    { name := "usages", cases := usageCases },
    { name := "rejects", cases := rejectCases } ] ++
  oddCases.map fun c => { name := "odd-" ++ c.name.replace "_" "-", cases := [c] }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item :=
  { id := "CM-LIFE-08"
    minCases := 229
    exec := batches }

-- 最低の組み合わせの数は、検査の数と同じである
#guard item.minCases == allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを期待する検査のほかは、2行以上を出力する（2回目の呼び出しの結果を確かめる）
#guard allCases.all fun c => c.name.startsWith "reject_" || c.expect.length ≥ 2
-- どの検査のソースにも `static` の宣言がある
#guard allCases.all fun c => c.decls.any fun d => (d.splitOn "static ").length > 1

end CmVerify.Items.Cm.Life08
