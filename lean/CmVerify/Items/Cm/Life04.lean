import CmVerify.Items.Cm.Life04.Defects
import CmVerify.Items.Cm.Life04.Generic
import CmVerify.Items.Cm.Life04.Random

/-!
# CM-LIFE-04 メソッドの中での `self` の更新がレシーバに届く

メソッドを呼び出した後に、レシーバの置き場所と、その隣の場所を読み、`self` への更新がレシーバだけに届いていることを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `local_*`、`field_*`、`element_*`、`slice_*`、`arrow_*`、`pointer_*`、`self_*` など | 型ごとに、レシーバの置き場所を変えた呼び出し | `Places.lean` |
| `form_*` | 更新の書き方を変えたメソッドの呼び出し | `Subjects.lean`、`Places.lean` |
| `copy_*` | 値を複製した変数に対する呼び出し | `Places.lean` |
| `*_cell_*`、`*_duo` | 型引数の型を変えたジェネリック構造体 | `Generic.lean` |
| `static_*`、`chain_*`、`loop_*`、`retarget_*`、`iface_*` など | `static` 変数、戻り値、ループ、指す先の変わるポインタ、インターフェース値 | `Extras.lean` |
| `if_*`、`index_*`、`defer_*`、`alias_*`、`kept_pointer_*`、`example_*` など | 呼び出しを書く位置、同じ場所の別名、`self` のアドレス、文書の例 | `Context.lean` |
| `arrow_own_argument_*`、`generic_*`、`assign_*`、`copy_self` など | 今の `cm` で誤る形 | `Defects.lean` |
| `random_*` | 疑似乱数で作った型とメソッド | `Random.lean` |

期待値は、`CmVerify/Spec/Receiver.lean` の定義から求める。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (grouped)

def batches (level : Level) (seed : Nat) : List Batch :=
  grouped "place" 24 (subjects.flatMap placedCases) ++ grouped "form" 24 (subjects.flatMap formCases) ++ grouped "copy" 24 (subjects.flatMap copyCases)
    ++ grouped "extra" 24 (subjects.flatMap subjectCases) ++ grouped "cells" 24 cellCases ++ grouped "context" 27 (contextCases ++ [genericControl])
    ++ grouped "pointer" 9 arrowCases ++ grouped "generic" 5 genericCases ++ grouped "whole" 3 wholeCases ++ grouped "primitive" 1 [primitiveCase]
    ++ grouped "const" 3 constCases ++ grouped "random" 3 (randomCases level seed)

def item : Item :=
  { id := "CM-LIFE-04"
    minCases := 1366
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
/-- 宣言の書き出し（`impl` のブロックは、1つの型に何個でも書ける） -/
def heads (ds : List String) : List String :=
  (ds.filter fun d => !d.startsWith "impl").map fun d => ["(", "{", "="].foldl (fun h sep => (h.splitOn sep).headD "") d
-- 同じプログラムに入る検査の、関数、型、グローバル変数の名前は重ならない
#guard (batches .quick 1).all fun b => let names := heads (dedup (b.cases.flatMap (·.decls))); (dedup names).length == names.length

end CmVerify.Items.Cm.Life04
