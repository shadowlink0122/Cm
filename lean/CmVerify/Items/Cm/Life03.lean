import CmVerify.Items.Cm.Life03.Extras
import CmVerify.Items.Cm.Life03.Overlap
import CmVerify.Items.Cm.Life03.Random

/-!
# CM-LIFE-03 複製の独立性

代入、実引数、戻り値、要素への格納などで値を複製した後に、複製と元の片方を書き換えて、もう片方が、文書の定めるとおりの値であることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `init_*`、`assign_*`、`field_*`、`array_*`、`slice_*`、`pointer_*`、`global_*`、`static_*` など | 変数、フィールド、要素への初期化と代入 | `Places.lean` |
| `return_*`、`method_*`、`constructor_*`、`generic_*`、`function_pointer_*`、`lambda_*`、`capture_*`、`interface_*` | 関数、メソッド、ラムダを通した複製 | `Places.lean` |
| `payload_*`、`variant_*`、`option_*` | enumのペイロードとユニオンの変種 | `Places.lean` |
| `param_*`、`for_in_*` | 呼び出された側とループの中で読み書きする、仮引数とループ変数 | `Places.lean` |
| `clone_*`、`generic_param_*`、`generic_replace_*`、`generic_swap_*`、`string_*`、`compound_*`、`example_*` | `clone()`、ジェネリック関数の中の書き換え、文字列、複合代入、文書の例 | `Extras.lean` |
| `literal_*`、`call_*`、`swap_*`、`shift_*` など | 右辺が、書き込む先の古い値を読む形 | `Overlap.lean` |
| `random_*` | 疑似乱数で作った型と操作の列 | `Random.lean` |

期待値は、`CmVerify/Spec/Copy.lean` の定義から求める。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (grouped)

/-- 場所と型の組の検査 -/
def placed (ps : List Place) (ss : List Subject) : List ExecCase := ps.flatMap fun p => (ss.filter fun s => p.allow s.kind).map p.case

/-- 呼び出された側で読み書きする場所と、型の組の検査 -/
def called (ps : List Callee) (ss : List Subject) : List ExecCase := ps.flatMap fun p => (ss.filter fun s => p.allow s.kind).map p.case

/-- 全ての型を使う場所（ほかの場所では、代表の型を使う） -/
def broad : List String := ["init", "assign", "field_literal", "array_literal", "slice_push", "return_param"]

def batches (level : Level) (seed : Nat) : List Batch :=
  let wide := places.filter fun p => broad.contains p.name
  let narrow := places.filter fun p => !broad.contains p.name
  grouped "wide" 24 (placed wide (subjects ++ sharers)) ++ grouped "narrow" 24 (placed narrow (mainSubjects ++ sharers))
    ++ grouped "callee" 24 (called callees (subjects ++ sharers)) ++ grouped "clone" 19 (placed clones cloners) ++ grouped "extra" 24 extraCases
    ++ grouped "overlap" 24 overlapCases ++ grouped "random" 3 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-03"
    minCases := 1482
    exec := batches }

-- 全ての型を使う場所は、どれも一覧にある
#guard broad.all fun n => places.any (·.name == n)
-- スライスを持たない型の値は、独立の定理（`write_independent`）の前提を満たす
#guard subjects.all fun s => Spec.Copy.plain s.first
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Life03
