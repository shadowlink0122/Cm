import CmVerify.Items.Cm.Call06.Places
import CmVerify.Items.Cm.Call06.Slots
import CmVerify.Items.Cm.Call06.Signatures
import CmVerify.Items.Cm.Call06.Types
import CmVerify.Items.Cm.Call06.Nested
import CmVerify.Items.Cm.Call06.Random
import CmVerify.Items.Cm.Call06.Rejects
import CmVerify.Str

/-!
# CM-CALL-06: インターフェースの動的な呼び出し（値、ポインタ、グローバル変数、ペイロード付きenum）

インターフェース値と、インターフェースへのポインタを通したメソッドの呼び出しで、実行のときの型の実装が選ばれ、引数と戻り値が正しく届くことを確かめる。
意味論の定義は `CmVerify/Spec/Dispatch.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-06.md` にある。

方法は、実行の照合だけである。

- 置き場所ごとの検査は、`Call06/Places.lean` にある
- メソッドの数と順番の検査は、`Call06/Slots.lean` にある
- 引数、戻り値、フィールドの型と、引数の並びの検査は、`Call06/Kinds.lean` と `Call06/Signatures.lean` にある
- 実装する型の検査は、`Call06/Types.lean` にある
- 値の取り出し方と、宣言の初期化子の検査は、`Call06/Forms.lean` にある
- 呼び出しの組み合わせ、インターフェース値の変数を指すポインタ、実引数の変換の検査は、`Call06/Nested.lean` にある
- 擬似乱数で作る操作の並びは、`Call06/Random.lean` にある
- コンパイルエラーになる書き方、文書の例、宣言の並びの検査は、`Call06/Rejects.lean` にある
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen

/-- 今のコンパイラで、コンパイルできないか、異常終了する検査（ほかの検査を巻き込まないように、1つずつ別のプログラムにする） -/
def alone : List String := [
  "pointer_slice_element", "pointer_slice_field", "pointer_field_slice", "pointer_global", "pointer_global_field", "pointer_static",
  "arg_badge", "arg_badge_ref", "arg_byte", "arg_single", "arg_pair", "arg_floats", "arg_holder", "arg_three_ints", "arg_either", "ret_triple", "ret_mix", "field_triple", "field_mix", "field_large",
  "named_generic", "enum_value", "enum_pointer", "enum_param", "payload_option_pointer", "init_global_pointer", "init_static_pointer", "param_array", "arity_default",
  "ref_use_field", "ref_use_element", "ref_use_slice", "ref_follow_field", "ref_follow_element", "ref_follow_slice", "ref_store_local", "ref_store_field", "ref_store_element", "ref_store_slice", "ref_store_global",
  "ref_param", "ref_swap", "ref_vector", "order_impl_first", "convert_int_long", "convert_int_double", "convert_float_double", "convert_array_slice", "convert_struct_iface", "generic_iface_int", "generic_iface_long"]

/-- 検査を、まとまりに分ける -/
def split (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  grouped name n (cs.filter fun c => !alone.contains c.name) ++ grouped (name ++ "-alone") 1 (cs.filter fun c => alone.contains c.name)

def forCases : List ExecCase := [
  forValues "for_array" "" [s!"Meter[3] xs = [{threeMade}];"],
  forValues "for_slice" "" (["Meter[] xs;"] ++ three.map fun o => s!"xs.push({(Source.made o).expr});"), forPointers, loopReassign]

def formCases : List ExecCase := forCases ++ payloadCases ++ [unionCase] ++ choiceCases ++ lambdaCases ++ genericCases ++ castCases ++ [constCase] ++ initCases ++ paramCases

def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) := [
  ("place", 12, valueCases ++ pointerCases), ("slots", 24, slotCases), ("arg", 12, argCases), ("ret", 12, retCases), ("field", 12, fieldCases), ("arity", 10, arityCases),
  ("type", 12, layoutCases ++ namedCases ++ ringCases), ("form", 14, formCases), ("nested", 14, nestedCases ++ chainCases ++ treeCases ++ [mutualCase] ++ nameCases), ("ref", 14, refCases), ("convert", 14, convertCases), ("generic", 14, genericIfaceCases),
  ("example", 14, exampleCases ++ [callAccept]), ("order", 1, orderCases), ("conform", 1, conformCases), ("reject", 14, callRejects), ("random", 4, randomCases level seed)]

def batches (level : Level) (seed : Nat) : List Batch := (groups level seed).flatMap fun (name, n, cs) => split name n cs

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item := { id := "CM-CALL-06", minCases := 337, exec := batches }

/-- 検査のソースの全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

-- 最低の組み合わせの数は、検査の数と同じである
#guard item.minCases == allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 単独のプログラムにする検査の名前は、全て実際の検査の名前である
#guard (dedup alone).length == alone.length && alone.all (allCases.map (·.name)).contains
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !Str.hasSub l "__"
-- 1つのまとまりの中で、違う内容の宣言は、違う名前を持つ（同じ内容の宣言は、1つにまとめられる）
#guard (batches .quick 1).all fun b =>
  let decls := dedup (b.cases.flatMap (·.decls))
  let head := fun (d : String) => (((d.splitOn "{").headD "").splitOn "(").headD "" |>.splitOn "=" |>.headD ""
  (dedup (decls.map head)).length == decls.length
-- 出力されるはずの行は、検査の区切りの目印と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを期待する検査は、名前が `reject_` で始まり、照合する診断を持つ。ほかの検査は、1行以上を出力する
#guard allCases.all fun c =>
  match c.ending with
  | .reject diags => c.name.startsWith "reject_" && !diags.isEmpty && c.expect.isEmpty
  | _ => !c.name.startsWith "reject_" && !c.expect.isEmpty

end CmVerify.Items.Cm.Call06
