import CmVerify.Items.Cm.Life01.Random
import CmVerify.Items.Cm.Life01.Sites
import CmVerify.Items.Cm.Life01.Special

/-!
# CM-LIFE-01 初期化子の無い宣言のゼロ値

初期化子を書かない宣言（変数、フィールド、要素）が、どの型でも、どの場所でも、型ごとのゼロ値で始まることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | 文書の例 | `Special.lean` |
| `local_*`、`partly_*`、`field_*`、`element_*`、`static_*`、`global_*`、`generic_*` | 全ての型と、宣言の場所の組み合わせ | `Sites.lean` |
| `sibling_*`、`arm_*`、`block_*`、`method_*`、`recursion_*`、`generic_method_*`、`generic_field_*`、`omitted_*`、`returned_*`、`lambda_*`、`nested_*`、`address_*` | 代表の型と、宣言の場所の組み合わせ | `Sites.lean` |
| `push_*`、`text_equal_*`、`text_use_*`、`function_*` | スライス、`string`、関数ポインタのゼロ値を使う | `Special.lean` |
| `use_*`、`large_*`、`inside_*`、`constructor_*`、`rest_*` | 表に入らないもの | `Special.lean` |
| `random_*` | 疑似乱数で作った型と、3つの場所 | `Random.lean` |

期待値は、`CmVerify/Spec/Zero.lean` の関数 `zero` が、型の形から求める。
-/

namespace CmVerify.Items.Cm.Life01

open CmVerify.Gen
open CmVerify.Gen.Zero

/-- 表に入らない検査 -/
def specials : List (String × List ExecCase) := [
  ("example", exampleCases), ("text-equal", textEqualCases), ("text-use", textUseCases), ("function", functionCases), ("use", useCases), ("large", largeCases),
  ("inside", insideCases), ("constructor", constructorCases), ("rest", restCases)]

def batches (level : Level) (seed : Nat) : List Batch :=
  (wideSites ++ mainSites).flatMap (fun s => grouped s.name 12 (s.kinds.map s.case)) ++
  -- 同じ名前の構造体の内容が、要素の型によって違うので、要素の型ごとに別のプログラムにする
  pushCases.map (fun (tag, cs) => { name := s!"push-{tag}", cases := cs }) ++
  specials.map (fun (name, cs) => { name, cases := cs }) ++ grouped "random" 6 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-01"
    minCases := 655
    exec := batches }

-- 全ての型を、ローカル変数、片方の枝だけで値を書く変数、フィールド、グローバル、ジェネリック関数の5つの場所で確かめる
#guard (wideSites.filter fun s => s.kinds.map (·.tag) == kinds.map (·.tag)).length == 5
-- 疑似乱数で作った型は、`quick` では12個で、どれも葉を2つ以上持つ
#guard (forms 20261226 12).length == 12 && (forms 20261226 12).all fun f => (f.leaves "v").length ≥ 2
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Life01
