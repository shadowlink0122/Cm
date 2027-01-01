import CmVerify.Items.Cm.Gen01.Names
import CmVerify.Items.Cm.Gen01.Random
import CmVerify.Items.Cm.Gen01.Rejects
import CmVerify.Items.Cm.Gen01.Uses

/-!
# CM-GEN-01: ジェネリック関数と型引数（明示と推論）

ジェネリック関数の呼び出しが、明示した型引数か、推論した型引数で特殊化されて、型パラメータをその型に置き換えた関数と同じ結果になることを確かめる。
意味論の定義は `CmVerify/Spec/Generic.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-01.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Shapes.lean`、`Infer.lean`、`Rejects.lean`、`Uses.lean`、`Names.lean`、`Random.lean` の先頭に書いてある。

今の `cm` でコンパイルできない検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 今の `cm` でコンパイルできない検査か、同じプログラムの他の検査の結果を変える宣言を持つ検査かどうか -/
def alone (c : ExecCase) : Bool :=
  let starts (ps : List String) := ps.any (c.name.startsWith ·)
  let ends (ss : List String) := ss.any (c.name.endsWith ·)
  starts ["given_"] && ends ["_ref", "_ints", "_longs", "_texts", "_pairs", "_func", "_ufloat", "_udouble"] || starts ["given_arr_", "param_like_", "special_pointer_", "target_"] ||
    ["given_grid", "duo_box_box", "convert_ufloat", "convert_udouble", "from_generic_literal", "context_wide_ints", "context_reals", "context_ints_for_value", "bytes_compare", "import_wildcard_explicit"].contains c.name

/-- 検査の並びを、`n` 件ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 検査の種類ごとの、まとまりの大きさと検査 -/
def groups (seed : Nat) : List (String × Nat × List ExecCase) := [
  ("scalar", 20, scalars.flatMap shapeCases), ("plain", 16, (plainKinds.drop scalars.length).flatMap shapeCases), ("arrays", 6, arrays.flatMap shapeCases),
  ("place", 21, placeCases), ("bind", 7, bindCases), ("convert", 7, convertCases), ("literal", 25, literalCases), ("context", 9, contextCases), ("target", 9, targetCases), ("only", 13, onlyCases),
  ("reject", 50, rejectCases), ("accept", 24, acceptCases), ("from", 24, fromCases), ("method", 4, methodCases), ("into", 16, intoCases), ("print", 9, printCases), ("bytes", 14, bytesCases), ("order", 5, orderCases),
  ("name", 30, nameCases), ("rename", 7, renameCases), ("special", 7, specialCases), ("import", 1, importCases), ("example", 6, exampleCases), ("random", 10, Random.cases seed 40) ]

/-- 実行の照合のまとまり -/
def batches (_ : Level) (seed : Nat) : List Batch :=
  (groups seed).flatMap fun (name, n, cs) => grouped name n (cs.filter (!alone ·)) ++ (cs.filter alone).map fun c => { name := c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-GEN-01", minCases := 982, exec := batches }

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 件数の下限は、生成する検査の数と同じである
#guard quickCount == item.minCases
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない（大きさの演算子を除く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => ((l.replace "__sizeof__" "").splitOn "__").length == 1

end CmVerify.Items.Cm.Gen01
