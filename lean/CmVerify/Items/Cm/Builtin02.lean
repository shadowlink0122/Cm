import CmVerify.Items.Cm.Builtin02.Initial
import CmVerify.Items.Cm.Builtin02.Odd
import CmVerify.Items.Cm.Builtin02.Random
import CmVerify.Str

/-!
# CM-BUILTIN-02: 高階メソッド（名前付き関数、ラムダ、キャプチャ付きのラムダ × 要素の型）

スライスと固定長配列の、関数を受け取る9個の組み込みメソッドの結果が、コールバックの書き方と要素の型によらず、文書の定めるとおりになることを確かめる。
意味論の定義は `CmVerify/Spec/HigherOrder.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-builtin-02.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- メソッド、コールバックの書き方、要素の型の組（`Script.lean`。値の表は `Gen/Elements.lean` にある）
- キャプチャする変数の型と置き場所、コールバックを入れておく場所（`Captures.lean`）
- `reduce` の初期値に書いたリテラル（`Initial.lean`）
- レシーバの形、連鎖、要素の数、呼ばれる順序、アキュムレータの型など（`Extras.lean`）
- 今の `cm` で誤る形（`Odd.lean`）と、疑似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements

/-- 空の並びと、結果の独立を確かめる書き方（ラムダの仮引数に書けない型では、名前つきの関数だけにする） -/
def edgeCases (k : Kind) : List ExecCase :=
  if k.ty == "ufloat" || k.ty == "udouble" then [emptyCase k .named, freshCase k .named]
  else [emptyCase k .expr, emptyCase k .capture, freshCase k .block, freshCase k .capture]

/-- 要素の型ごとのまとまり -/
def kindBatches : List Batch := kinds.map fun k => { name := k.tag, cases := kindCases k ++ edgeCases k }

def extraBatches : List Batch := [
  { name := "capture", cases := captures.map captureCase },
  { name := "source", cases := sourceCases },
  { name := "self", cases := selfCases },
  { name := "held", cases := heldCases ++ nestedCases },
  { name := "receiver", cases := receiverCases },
  { name := "chain", cases := chainCases },
  { name := "example", cases := exampleCases },
  { name := "count", cases := emptyTests :: countCases ++ orderCases },
  { name := "accumulator", cases := accCases },
  { name := "enum", cases := enumCases },
  { name := "wrong", cases := wrongCases }] ++
  [rejectCases, aloneCases].flatMap fun cs => cs.map fun c => { name := c.name.map fun x => if x == '_' then '-' else x, cases := [c] }

def randomBatches (level : Level) (seed : Nat) : List Batch :=
  let cs := (List.range (randomCount level)).map (randomCase seed)
  (List.range ((cs.length + 23) / 24)).map fun i => { name := s!"random-{i}", cases := (cs.drop (i * 24)).take 24 }

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "CM-BUILTIN-02", minCases := 657, exec := fun level seed => kindBatches ++ extraBatches ++ initialBatches ++ randomBatches level seed }

/-- 全ての検査（疑似乱数の検査は、`quick` の、種が `1` のもの） -/
def allCases : List ExecCase := (item.exec .quick 1).flatMap (·.cases)

-- 件数とプログラムの数の上限
#guard allCases.length == item.minCases && (item.exec .quick 1).length ≤ 70
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((item.exec .quick 1).map (·.name))).length == (item.exec .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- コンパイルエラーを期待する検査の他は、1行以上を出力する（疑似乱数の検査は、別の種でも確かめる）
#guard ((item.exec .quick 1 ++ randomBatches .full 2).flatMap (·.cases)).all fun c => (!c.expect.isEmpty || c.name.startsWith "reject_") && c.expect.all fun l => !l.text.startsWith "#"
-- `sortBy` に渡す比べる関数は、同じ値の組だけを `0` にするので、結果の並びは1つに決まる（`bool` は、番号が違っても同じ値があるので除く）
#guard (kinds.filter (·.tag != "bool")).all fun k => Spec.HigherOrder.settled (Kind.compare k 1) (sliceItems ++ arrayItems)
-- 表の組は、検査にするか、今の `cm` で動かない組として外している
#guard (kinds.map fun k => (kindCases k).length).sum + (kinds.map fun k => (styles.flatMap fun s => methods.filter (broken k s)).length).sum == kinds.length * styles.length * methods.length

end CmVerify.Items.Cm.Builtin02
