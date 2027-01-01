import CmVerify.Items.Cm.Mem07.Refs
import CmVerify.Items.Cm.Mem07.Places
import CmVerify.Items.Cm.Mem07.Odd
import CmVerify.Items.Cm.Mem07.Declarations
import CmVerify.Str

/-!
# CM-MEM-07 ポインタの加減算と添字（要素の型ごと、ポインタへのポインタ）

`p + n`、`p - n`、`p[n]`、`q - p`、`==`、`!=` が、要素を単位として動くことを、実行した出力で確かめる。
期待する行は、`Spec/Pointer.lean` の定義（ポインタを、並びの中の要素の番号で表す）から求める。

- `Kinds.lean` — 指す型と、番号から決まる値の表
- `Checks.lean` — 指す型ごとの5つの検査（読み出し、仮引数、書き込み、ループ、差と比較）
- `Refs.lean` — ポインタへのポインタ
- `Places.lean` — ポインタの出どころ
- `Shapes.lean` — 更新、フィールド、行を指すポインタ、ジェネリクス、位置の型、文書の例
- `Odd.lean` — 今の `cm` で誤る形
- `Declarations.lean` — 利用者が定義した型へのポインタの並びと、ポインタへのポインタの宣言
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen

/-- まとまりを2つずつ合わせて、プログラムの数を減らす -/
def paired (tag : String) (bs : List Batch) : List Batch :=
  (List.range ((bs.length + 1) / 2)).map fun i =>
    let two := (bs.drop (2 * i)).take 2
    { name := s!"{tag}-{i}", cases := two.flatMap (·.cases) }

/-- 指す型ごとの検査のまとまり -/
def kindBatches : List Batch := paired "kind" (kinds.map fun k => { name := k.tag, cases := kindCases k })

/-- 全てのまとまり -/
def batches : List Batch := kindBatches ++ paired "ref" refBatches ++ paired "place" placeBatches ++ shapeBatches ++ oddBatches ++ declarationBatches

/-- 検査の全て -/
def cases : List ExecCase := batches.flatMap (·.cases)

/-- 検証項目 -/
def item : Item := { id := "CM-MEM-07", minCases := 386, exec := fun _ _ => batches }

#guard cases.length == item.minCases && batches.length ≤ 75
-- 検査の名前は重ならない
#guard (dedup (cases.map (·.name))).length == cases.length
-- 仕様が値を定めない目印は、期待する行に残らない
#guard cases.all fun c => c.expect.all fun l => !Str.hasSub l.text "@"
-- 生成する名前に `__` を含めない
#guard cases.all fun c => (c.decls ++ c.body).all fun s => !Str.hasSub s "__"

end CmVerify.Items.Cm.Mem07
