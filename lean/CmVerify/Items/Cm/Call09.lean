import CmVerify.Items.Cm.Call09.Aliases
import CmVerify.Items.Cm.Call09.Defaults
import CmVerify.Items.Cm.Call09.Enums
import CmVerify.Items.Cm.Call09.Extras
import CmVerify.Items.Cm.Call09.Names

/-!
# CM-CALL-09: 名前空間とネストした型

名前空間の中の宣言と、構造体やenumの中に宣言した型が、書いた名前のとおりに解決されて、トップレベルに宣言した場合と同じ動作をすることを確かめる。
意味論の定義は `CmVerify/Spec/Scope.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-09.md` にある。

方法は、実行の照合だけである（確かめるのは名前の解決なので、証明の対象にしない）。
検査の種類は、`Structs.lean`、`Enums.lean`、`Names.lean`、`Defaults.lean`、`Extras.lean`、`Aliases.lean` の先頭に書いてある。

今の `cm` でコンパイルできない検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-- 今の `cm` でコンパイルできない検査の名前 -/
def brokenNames : List String := [
  "enum_switch_space_in", "enum_method_space_in", "partial_in_space", "partial_enum_in_space", "generic_function_inside", "generic_function_explicit", "generic_struct_inside", "generic_struct_literal",
  "generic_struct_method", "generic_enum_outside", "alias_in_space_outside", "same_as_top_inside", "same_as_top_result", "function_c_name", "default_space_method_call"]

/-- 今の `cm` でコンパイルできない検査かどうか -/
def broken (c : ExecCase) : Bool :=
  let starts (ps : List String) := ps.any (c.name.startsWith ·)
  let ends (ss : List String) := ss.any (c.name.endsWith ·)
  brokenNames.contains c.name || starts ["struct_local_array", "struct_local_pointer", "struct_for_in"] || ends ["_both_in"] || starts ["member_"] && ends ["_both"] ||
    starts ["member_interface", "member_equal", "member_clone"] && ends ["_space", "_space_in"] || starts ["enum_"] && ends ["_space", "_both"] || starts ["enum_payload"] && ends ["_struct", "_twice"]

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  let sound := fun (cs : List ExecCase) => cs.filter (!broken ·)
  grouped "structs" 40 (sound structCases) ++ grouped "members" 40 (sound memberCases) ++ grouped "enums" 40 (sound (enumCases ++ slotCases)) ++
  [ { name := "names", cases := sound (nameCases ++ variableCases ++ functionCases) },
    { name := "defaults", cases := sound defaultCases },
    { name := "types", cases := sound (sameCases ++ partialCases ++ singleCases) },
    { name := "generics", cases := sound (genericCases ++ aliasCases ++ exampleCases) } ] ++
  grouped "random" 12 (randomCases level seed) ++ [{ name := "rejects", cases := rejectCases }] ++ (moduleCases ++ moduleAliasCases).map (fun c => { name := c.name.replace "_" "-", cases := [c] }) ++
  ((structCases ++ memberCases ++ enumCases ++ slotCases ++ nameCases ++ variableCases ++ functionCases ++ defaultCases ++ sameCases ++ partialCases ++ singleCases ++ genericCases ++ aliasCases ++ exampleCases).filter broken).map
    fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item := { id := "CM-CALL-09", minCases := 427, exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない（大きさの演算子と、匿名の型の合成した名前を除く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => ((((l.replace "__sizeof__" "").replace "__alignof__" "").replace "__anon_" "").splitOn "__").length == 1

end CmVerify.Items.Cm.Call09
