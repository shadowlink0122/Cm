import CmVerify.Items.Cm.Conv11.Extras
import CmVerify.Spec.Union.Extract.Test

/-!
# CM-CONV-11: ユニオンから変種を取り出す `as` と `is`

ユニオンの値（`typedef Value = string | int | bool;` の形の型と、型の位置へ直接書いた `int | null` の形の型の値）について、次のことを確かめる。

- `is` が、有効な変種の型だけで真になる
- `as` が、有効な変種の値を、入れたときと同じ値で取り出す
- 有効でない変種を `as` で取り出すと、実行時パニックで止まる
- `match` の型パターンが、有効な変種のアームを選び、束縛が、その変種の値になる

意味論の定義は `CmVerify/Spec/Union.lean`（`holds` と `take`）と `CmVerify/Spec/Union/Extract.lean`（`choose` と `lacks`）にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-11.md` にある。

方法は、実行の照合だけである。
ユニオンへ入れる値は、変種と型が完全に一致する変数を、`as` を書いてユニオンへ変換して作る（値からユニオンへの変換そのものは、`CM-CONV-10` が確かめる）。

- 表の検査（`Conv11/Tables.lean`）: ユニオンの型と値の組の全てについての、`is` の結果と、取り出した値
- 式の位置の検査（`Conv11/Uses.lean`）: `is` の式と、取り出す式を書く位置
- 型パターンの検査（`Conv11/Arms.lean`）
- 場所の検査（`Conv11/Places.lean`）: ユニオンの値を置く場所
- 実行時パニックの検査（`Conv11/Stops.lean`）
- コンパイルエラーの検査（`Conv11/Rejects.lean`）
- チュートリアルの例と、表の形にならない検査（`Conv11/Extras.lean`）

今のコンパイラで誤った結果になる形の検査は、検査ごとに別のまとまりにする（コンパイルの失敗や異常終了に、他の検査を巻き込まない）。
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  tableBatches ++
  [ { name := "is-uses", cases := isUseCases ++ chainCases },
    { name := "as-uses", cases := asUseCases } ] ++
  armBatches ++ placeBatches ++
  [ { name := "panic", cases := stopCases },
    { name := "reject", cases := rejectCases },
    { name := "document", cases := documentCases },
    { name := "indep", cases := indepCases },
    { name := "alias-target", cases := aliasTargetCases } ] ++
  oddBatches

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-11"
    minCases := 1596
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String :=
  match c.whole with
  | some src => src.splitOn "\n"
  | none => (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 本体の文が宣言する変数の名前（`型 名前 = 式;` の形の文だけを見る。型に空白を含む宣言は見ない） -/
def declared (line : String) : Option String :=
  match (line.trimAscii.toString.splitOn " = ").head? with
  | some lhs =>
    let words := lhs.splitOn " "
    if words.length == 2 && (line.splitOn " = ").length > 1 && !hasPart lhs "." && !hasPart lhs "(" && !hasPart lhs "*p" then
      words.getLast?
    else none
  | none => none

#guard declared "int s = 5;" == some "s" && declared "u = s as Tri;" == none && declared "x.x = 100;" == none
#guard declared "Tri[2] arr = [a, b];" == some "arr" && declared "h.held = s;" == none

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 65537].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
-- まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
-- 空のまとまりは無い
#guard (batches .quick 1).all fun b => !b.cases.isEmpty
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasPart l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを確かめる検査のほかは、どの検査も1行以上を出力する
#guard allCases.all fun c => c.name.startsWith "reject_" || !c.expect.isEmpty
-- 検査の作り方の誤りの目印は、ソースにも、出力されるはずの行にも無い
#guard allCases.all fun c => (sourceLines c).all (fun l => !hasPart l "@") && c.expect.all fun l => !hasPart l.text "@"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体）
#guard allCases.all fun c =>
  let names := c.body.filterMap declared
  (dedup names).length == names.length
-- 今のコンパイラで誤った結果になる形の検査は、1つのまとまりに1つだけある
#guard ((batches .quick 1).filter fun b => b.name.startsWith "odd-").all (·.cases.length == 1)
-- 途中で止まる検査は、実行時パニックの検査だけで、どれも、取り出しの前の行と、実行時パニックの行を期待する
#guard allCases.all fun c =>
  match c.ending with
  | .abort errs => errs.isEmpty && c.expect.length == 2 && (c.expect.head?.map (·.text)) == some "before"
  | .stop _ _ => false
  | _ => true
-- ユニオンの値を、出力や文字列の補間へ直接渡さない（補間に書くのは、`is` の式、取り出す式、取り出した値、補助の関数の結果である）
#guard allCases.all fun c => c.whole.isSome || c.body.all fun l =>
  !hasPart l "{u}" && !hasPart l "(u);" || hasPart l "cv_" || hasPart l ".flags()"
/-- 検査の宣言の `typedef` のユニオンが、構造体 `n` を変種に持つかどうか -/
def hasRecordArm (c : ExecCase) (n : String) : Bool :=
  c.decls.any fun d =>
    hasPart d "typedef" && (hasPart d ("= " ++ n ++ " |") || hasPart d ("| " ++ n ++ " |") || hasPart d ("| " ++ n ++ ";"))

-- 構造体の変種を持つユニオンの検査は、構造体の値を作る文を持つ（値を作らない構造体の検査を除く）
#guard allCases.all fun c =>
  c.whole.isSome || c.name.startsWith "lone_" ||
    ["Pt", "Trio"].all fun n => !hasRecordArm c n || c.body.any fun l => hasPart l (n ++ " keep")
#guard hasRecordArm (isLocalCase uAgg sNull) "Pt" && hasRecordArm (isLocalCase uAgg sNull) "Trio" &&
  !hasRecordArm (isLocalCase uTri (sInt .int 42)) "Pt"

end CmVerify.Items.Cm.Conv11
