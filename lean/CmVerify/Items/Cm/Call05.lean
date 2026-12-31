import CmVerify.Items.Cm.Call05.Kinds
import CmVerify.Items.Cm.Call05.Script
import CmVerify.Items.Cm.Call05.Rejects
import CmVerify.Items.Cm.Call05.Globals

/-!
# CM-CALL-05 ラムダとキャプチャ

ラムダが、宣言した仮引数と、キャプチャした変数の値を正しく受け取り、正しい値を返すことを、実行して確かめる。

- キャプチャした値は、呼び出すたびに、その時点の外側の変数から写した複製である
- 型、変数の場所、使う位置、入れ子の深さ、書き方によって、この規則は変わらない
- 仕様書とチュートリアルがコンパイルエラーになると書いている形は、診断が出て、実行ファイルが作られない

検査の中身は、`Call05/` の下のファイルに分けている。

- `Kinds.lean`: 値の型ごとの検査
- `Script.lean`: `CmVerify/Spec/Closure.lean` の規則から期待値を求める検査
- `Shapes.lean`: 書き方と、使う位置ごとの検査
- `Rejects.lean`: コンパイルエラーになる形の検査
- `Globals.lean`: グローバル変数と、型の名前を使うラムダの検査

仕様に無い点と、対象から外したものは、`docs/design/v0.18.0/lean-items/cm-call-05.md` に書いている。
-/

namespace CmVerify.Items.Cm.Call05

open CmVerify.Gen

/-- 検査ごとに別のプログラムにするまとまり（コンパイルできない検査が、ほかの検査を巻き込まないようにする） -/
def apart (cs : List ExecCase) : List Batch := cs.map fun c => { name := c.name, cases := [c] }

/-- コンパイルエラーを期待する検査 -/
def rejectCases : List ExecCase := badRules.map (·.rejectCase) ++ assignRejects ++ escapeRejects ++ leakRejects

/-- 今の `cm` で期待どおりにならない形を含む検査 -/
def separateCases : List ExecCase := functionCases ++ moduleCases ++ constructorCases ++ primitiveSelfCases ++ firstParamCases ++ pointerIndexCases

def batches (level : Level) (seed : Nat) : List Batch :=
  [ { name := "capture-scalars", cases := Kind.scalars.flatMap placeCases },
    { name := "capture-objects", cases := Kind.objects.flatMap placeCases },
    { name := "arguments", cases := Kind.all.map argumentCase },
    { name := "nested", cases := Kind.all.map nestedCase },
    { name := "rules", cases := ruleCases },
    { name := "random", cases := randomCases level seed },
    { name := "forms", cases := formCases ++ callCases ++ copyCases ++ selfCases },
    { name := "uses", cases := useCases ++ variableCases ++ pointerCases },
    { name := "accepts", cases := acceptCases ++ exampleCases },
    { name := "uncaptured", cases := uncapturedCases },
    { name := "globals", cases := globalCases },
    { name := "rejects", cases := rejectCases } ]
  ++ apart separateCases

def item : Item := { id := "CM-CALL-05", minCases := 383, exec := batches }

/-- `quick` の検査の全て -/
private def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
private def isReject (c : ExecCase) : Bool :=
  match c.ending with
  | .reject _ => true
  | _ => false

-- 最低の組み合わせの数は、`quick` の検査の数と同じで、種によらない
#guard item.minCases == allCases.length
#guard [2, 3, 65537].all fun seed => ((batches .quick seed).map (·.cases.length)).sum == item.minCases
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを期待する検査の名前だけが `reject_` で始まり、ほかの検査は1行以上を出力する
#guard allCases.all fun c => isReject c == c.name.startsWith "reject_" && isReject c == c.expect.isEmpty
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Call05
