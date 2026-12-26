import CmVerify.Items.Cm.Call02.Choices
import CmVerify.Items.Cm.Call02.Extras
import CmVerify.Items.Cm.Call02.Limits
import CmVerify.Spec.Overload.Test

/-!
# `CM-CALL-02`: コンストラクタのオーバーロードの選択

1つの構造体に書いた幾つものコンストラクタから、実引数の個数に合う定義が選ばれることと、書けない定義がコンパイルエラーになることを確かめる。
期待値は `CmVerify/Spec/Overload.lean` の定義から求める。

- `Choices.lean`: 書いてよい定義の集まりからの選択
- `Extras.lean`: ネストした型、ジェネリック構造体、デフォルト引数などとの組み合わせと、文書の例
- `Limits.lean`: 書けない定義
-/

namespace CmVerify.Items.Cm.Call02

open CmVerify.Gen
open CmVerify.Spec.Overload

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "example", cases := exampleCases ++ [exampleReject] }] ++ grouped "order" 16 orderCases ++ [{ name := "block", cases := blockCases }, { name := "wide", cases := wideCases }] ++ grouped "type" 12 typeCases ++
  [{ name := "many", cases := manyCases ++ nestedCases }, { name := "body", cases := bodyCases ++ staticCases }] ++ grouped "random" 10 (randomCases level seed) ++
  [{ name := "omit", cases := omitCases }, { name := "pair", cases := pairCases }, { name := "repeat", cases := repeatCases }, { name := "mark", cases := markCases }, { name := "method", cases := methodCases }]

def item : Item :=
  { id := "CM-CALL-02"
    minCases := 245
    exec := batches }

/-! ## 検査の作り方の確認 -/

/-- コンパイルエラーを期待する検査かどうか -/
def rejects (c : ExecCase) : Bool := match c.ending with
  | .reject _ => true
  | _ => false

-- 検査の数
#guard ((batches .quick 1).map (·.cases.length)).sum == item.minCases
#guard ((batches .full 1).map (·.cases.length)).sum == item.minCases + 260
-- 出力を期待する検査は、必ず1行以上を期待する（書いてよい集まりでないときと、個数に合う定義が無いときは、期待する行が空になる）
#guard (batches .full 7).all fun b => b.cases.all fun c => rejects c || !c.expect.isEmpty
-- 書けない定義の検査は、意味論でも書けない集まりである
#guard pairCases.all fun c => match c.ending with | .reject d => d == ["error:"] | _ => false
#guard (repeatCases ++ markCases).all fun c => match c.ending with | .reject d => d == ["error:"] | _ => false
-- 個数が同じ組は、`sameCount` だけに反する
#guard pairs.all fun (a, b) => faults [⟨false, []⟩, ⟨true, [(kind a).ty]⟩, ⟨true, [(kind b).ty]⟩] == [.sameCount]
-- 型の表の、全ての型を使う
#guard typeCases.length == everyKind.length && everyKind.length == 35
#guard pairs.all fun (a, b) => everyKind.any (·.tag == a) && everyKind.any (·.tag == b)
-- 個数の全ての並び
#guard orderCases.length == 64 && (dedup (orderCases.map (·.name))).length == 64
-- 検査の名前は重ならない
#guard let names := (batches .full 1).flatMap (·.cases.map (·.name)); names.length == names.eraseDups.length

end CmVerify.Items.Cm.Call02
