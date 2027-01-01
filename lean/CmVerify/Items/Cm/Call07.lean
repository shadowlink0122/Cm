import CmVerify.Items.Cm.Call07.Texts

/-!
# CM-CALL-07: 演算子のオーバーロード

構造体に定義した演算子が、演算子を使った式から呼ばれて、定義した本体の結果になることを確かめる。
自動で導かれる比較の演算子と、複合代入が、文書のとおりの値になることも確かめる。
意味論の定義は `CmVerify/Spec/Operator.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-07.md` にある。

方法は、実行の照合だけである（確かめるのは、呼び出しへの変換と、構造体の受け渡しなので、証明の対象にしない）。
検査の種類は、`Forms.lean`、`Places.lean`、`Extras.lean`、`Texts.lean` の先頭に書いてある。

今の `cm` で誤る形の検査は、正しく動く検査と別のまとまりにする。
コンパイルできない検査と、変数の領域の外へ書く検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-- 検査ごとに別のまとまりにする -/
def alone (cs : List ExecCase) : List Batch := cs.map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- 今の `cm` で、関係の無い場所へ書く検査かどうか（演算子の本体で、グローバルの配列の要素へ書く形） -/
def isGlobalElement (c : ExecCase) : Bool := c.name == "body_global_element_write"

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  let form (n : Nat) := (formKinds[n]?).map (fun (k, f) => formCasesOf k f) |>.getD []
  [ { name := "forms-small", cases := form 0 ++ form 1 },
    { name := "forms-large", cases := form 2 ++ form 3 },
    { name := "kinds-ints", cases := kindCases intKinds 0 },
    { name := "kinds-reals", cases := kindCases realKinds 9 },
    { name := "kinds-mixed", cases := kindCases mixedKinds 7 },
    { name := "rights", cases := rightCases.filter (!isLostRight ·) ++ [rightIntegerCase, rightRealCase] ++ widenCases },
    { name := "pairs", cases := pairCases },
    { name := "places-small", cases := placeCases small false 0 },
    { name := "places-large", cases := placeCases large true 5 },
    { name := "uses-small", cases := useCases small true 1 },
    { name := "uses-text", cases := useCases (mixedKinds[4]!) false 4 },
    { name := "counts", cases := countCases ++ deriveCases },
    { name := "bodies", cases := bodyCases ++ methodCases ++ localOkCases },
    { name := "bodies-global", cases := globalBodyCases.filter (!isGlobalElement ·) },
    { name := "method-compares", cases := selfCompareCases },
    { name := "method-locals", cases := localCases ++ localBodyCases },
    { name := "generics", cases := genericStructCases ++ genericFunctionCases ++ requireCases ++ [exampleGenericCase] },
    { name := "examples", cases := exampleCases },
    { name := "examples-interface", cases := [exampleInterfaceCase] },
    { name := "random", cases := (randomCases level seed).zipIdx.filterMap fun (c, n) => if n % 4 < 2 then some c else none },
    { name := "random-interface", cases := (randomCases level seed).zipIdx.filterMap fun (c, n) => if n % 4 < 2 then none else some c },
    { name := "rejects", cases := rejectCases } ] ++
  alone (rightCases.filter isLostRight ++ rightSmallCases ++ [rightArgumentCase] ++ globalBodyCases.filter isGlobalElement ++ selfArithCases ++ selfAssignCases ++ selfValueCases ++ resultCases ++ acceptedCases ++ genericSpecialCases ++ textCases ++ [textRejectCase])

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item := { id := "CM-CALL-07", minCases := 438, exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1
-- 1つのまとまりの中で、同じ名前の構造体は、同じ宣言である
#guard (batches .quick 1).all fun b => isReject b.cases.head! ||
  let structs := (dedup (b.cases.flatMap (·.decls))).filter (·.startsWith "struct ")
  (dedup (structs.map fun s => (s.splitOn " ")[1]!)).length == structs.length

end CmVerify.Items.Cm.Call07
