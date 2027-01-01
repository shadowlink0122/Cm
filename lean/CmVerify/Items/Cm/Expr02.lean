import Std.Data.HashSet
import CmVerify.Items.Cm.Expr02.Scalars

/-!
# CM-EXPR-02: 式の形と、書く場所

同じ値になる、違う書き方の式（変数、要素、フィールド、呼び出し、三項演算子など）を、値を使う場所（初期化、代入、実引数、演算の左右、条件など）の全てに書いて、結果が同じになることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/cm-expr-02.md` にある。

| ファイル | 値の型 |
|---|---|
| `Basic.lean` | 式の形と場所から、検査を組み立てる定義 |
| `Int.lean` | `int` |
| `Text.lean` | `string` |
| `Pair.lean` | 構造体 |
| `Rows.lean` | スライスと固定長の配列 |
| `Truth.lean` | `bool` |
| `Wrapped.lean` | `Option<int>`、`Result<int, string>`、利用者の enum |
| `Pointers.lean` | ポインタと関数ポインタ |
| `Scalars.lean` | `long`、`uint`、`double`、`char`、ユニオン |
-/

namespace CmVerify.Items.Cm.Expr02

/-- 値の型ごとの検査（値の型が違うと、同じ名前の型の中身が違うので、1つのプログラムに入れない） -/
def groups : List (String × List ExecCase) :=
  intGroups ++ textGroups ++ pairGroups ++ rowGroups ++ truthGroups ++ wrappedGroups ++ pointerGroups ++ scalarGroups

/-- 1つのプログラムに入れる検査の数（コンパイルの時間の合計が、いちばん短くなる大きさ） -/
def batchSize : Nat := 120

def batches (_ : Gen.Level) (_ : Nat) : List Batch := groups.flatMap fun (k, cs) =>
  (List.range ((cs.length + batchSize - 1) / batchSize)).map fun i => { name := s!"{k}-{i + 1}", cases := (cs.drop (i * batchSize)).take batchSize }

def item : Item := { id := "CM-EXPR-02", minCases := 23014, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

-- 最低の組み合わせの数は、検査の数と同じである
#guard all.length == item.minCases
-- 全ての検査が、まとまりに入っている
#guard (groups.map (·.2.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard (all.foldl (fun (m : Std.HashSet String) c => m.insert c.name) {}).size == item.minCases

end CmVerify.Items.Cm.Expr02
