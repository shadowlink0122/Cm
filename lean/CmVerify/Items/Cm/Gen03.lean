import CmVerify.Items.Cm.Gen03.Values
import CmVerify.Items.Cm.Gen03.Derived
import CmVerify.Items.Cm.Gen03.Payloads
import CmVerify.Items.Cm.Gen03.Extras
import CmVerify.Items.Cm.Gen03.Slots
import CmVerify.Items.Cm.Gen03.Random
import CmVerify.Items.Cm.Gen03.Rejects

/-!
# CM-GEN-03: ジェネリックな型の入れ子（フィールド、型引数、ペイロード）

ジェネリック構造体とジェネリックなenumを、互いに型引数、フィールド、ペイロードにした型の値が、書いたとおりに読めることを確かめる。
意味論の定義は `CmVerify/Spec/GenericNest.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-03.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Values.lean`、`Derived.lean`、`Payloads.lean`、`Extras.lean`、`Slots.lean`、`Random.lean`、`Rejects.lean` の先頭に書いてある。

今の `cm` で、同じ原因で失敗する検査が多いもの（`represented` を付けたもの）は、代表だけを残す。
コンパイルできない検査、異常終了する検査、ほかの変数を壊す検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 同じ原因で失敗する検査（`fails` で始まる名前のもの）を、代表（`kept`）だけにする -/
def represented (fails kept : List String) (cs : List ExecCase) : List ExecCase :=
  cs.filter fun c => kept.contains c.name || !fails.any (c.name.startsWith ·)

private def each (shape : String) (tags : List String) : List String := tags.map fun t => s!"{shape}_{t}"

/-- 型引数を付けたリテラルは、型引数の中にスライスか固定長配列があると、コンパイルできない -/
def givenKept : List String := ["given_cc_arr_int3_int", "given_cb_ints_long"]
def givenFails : List String := (forms.map (·.1)).flatMap fun f => each s!"given_{f}" ["arr_int3", "ints"]

/-- 静的メソッドの呼び出しは、型引数の中に固定長配列かポインタがあるとコンパイルできず、スライスがあると値が壊れる -/
def staticKept : List String := ["static_cc_arr_int3_int", "static_cb_ref_short", "static_cb_ints_long"]
def staticFails : List String := (forms.map (·.1)).flatMap (fun f => each s!"static_{f}" ["arr_int3", "ref"]) ++ each "static" ["cb_ints", "bbb_ints", "mix_ints"]

/-- 型パラメータの配列とスライスのフィールドは、型引数がスライスかジェネリックなenumのとき、要素が壊れる。

`U` がスライスの `U[2]` は、要素を2段の添字で読めないので、`rows_of_slices_` で確かめる。 -/
def insideKept : List String := ["inside_rows_r_int_string", "inside_bag_ints", "inside_bag_o_int"]
def elementFails (shape : String) : List String := each shape ["rows_ints", "rows_o_int", "rows_r_int_string", "bag_ints", "bag_o_int", "bag_r_int_string"]

/-- 型パラメータを使った型のフィールドを、外から読む形は、値が壊れる -/
def readOutKept : List String := ["read_out_seg_long", "read_out_knot_string", "read_out_deep_int", "read_out_rows_o_int"]
def partOutKept : List String := ["part_out_seg_long", "part_out_knot_string", "part_out_deep_int"]
def builtKept : List String := ["built_seg_long", "built_knot_string", "built_deep_int", "built_rows_long"]

/-- 特殊化を、フィールドの型としてだけ使う形は、全て失敗する -/
def onlyKept : List String := ["only_cc_int_string", "only_cb_tiny_long", "only_mix_double_bool"]

/-- ジェネリックなenumのスライスは、ペイロードが8バイトを超えると要素が壊れ、要素への代入は、いつも次の要素を壊す -/
def sliceKept : List String := ["at_slice_o_l3", "at_slice_r_li_short", "at_slice_o_o_string"]
def sliceFails : List String := each "at_slice" [
  "o_l3", "r_li_short", "o_cell", "o_both", "r_both", "r_cell", "r_tiny_cells", "r_int_cell", "m_cell", "m_both", "m_o_long", "c_cell", "c_m", "o_o_string", "o_o_li", "o_o_o", "o_o_cell", "r_r_long", "r_o_both"]
def setKept : List String := ["at_set_o_int", "at_set_r_int_string", "at_set_m_long"]

/-- ジェネリック関数の中での、型パラメータが2つの構造体のメソッドの呼び出しは、型引数がペイロード付きenumのとき、リンクできない -/
def besideKept : List String := ["beside_in_shape", "beside_in_o_int"]

/-- ユニオンを内側に持つ型は、ポインタの先への代入と、配列とスライスの要素で、12バイトに切り詰められる -/
def unionKept : List String := ["pass_cc_either_int", "place_slice_cb_either_int"]
def unionFails : List String := each "pass" ["cc_either", "cb_either"] ++ each "place" ["array_cc_either", "array_cb_either", "slice_cc_either", "slice_cb_either"]

/-- enumのフィールドを直接使う形のうち、失敗する場所と使い方 -/
def slotFails : List String :=
  let on := fun (spots uses : List String) => spots.flatMap fun p => each s!"slot_{p}" (uses.map (· ++ "_"))
  on ["self", "open", "plain", "arrow", "item"] ["ask", "take", "other", "expect", "choose"] ++ on ["plain", "arrow", "item"] ["leave", "whole"] ++ on ["arrow"] ["fill", "clear"]

/-- その代表（全ての場所と使い方の `Option<int>` と、ほかの型を1つずつ） -/
def slotKept : List String := slotFails.map (· ++ "option_int") ++
  each "slot_self" ["ask_result_string", "take_fixed_int", "other_result_tiny", "expect_option_double", "choose_maybe_string"] ++
  each "slot_plain" ["ask_fixed_int", "take_result_double", "other_option_string", "expect_result_tiny", "choose_maybe_double", "leave_result_string", "whole_result_int"]

/-- 値の置き場所の検査（形、葉の型の組、場所の番号の和が偶数のものだけ） -/
def placeCases (t : Nested) : List ExecCase :=
  let i := (nests.findIdx? (·.tag == t.tag)).getD 0
  ((places t).zipIdx.filter fun (_, j) => (i / pairs.length + i % pairs.length + j) % 2 == 0).map fun (p, _) => placeCase t p

/-- 今の `cm` で、同じプログラムの他の検査を巻き込む検査の名前（値だけを間違えるものも、原因を分けるために含む） -/
def breaking : List String := givenKept ++ staticKept ++ insideKept ++ readOutKept ++ partOutKept ++ builtKept ++ onlyKept ++ sliceKept ++ setKept ++ besideKept ++ unionKept ++ slotKept
  ++ ["cells_in_arr_int3", "beside_in_arr_int3", "suffix_slice", "suffix_array", "suffix_pointer", "suffix_comma", "wide_o_li", "wide_r_li_string", "alias_pointer", "alias_argument", "spot_cells", "spot_both", "wrap_arr_int3", "wrap_o_cell_int", "wrap_o_both_tiny_long", "direct_cell_bare", "direct_cell_given", "direct_both_given",
    "inline_option_option", "inline_result_option", "inline_option_result", "inline_maybe_maybe"]

def alone (c : ExecCase) : Bool := breaking.contains c.name

/-- 検査の種類ごとの、まとまりの大きさと検査。

`long` の値を返す関数と、ポインタを返す同じ形の関数が同じプログラムにあると、今の `cm` の `-O3` は、1つにまとめて戻り値を壊す（`CM-CALL-03` で確かめている）ので、ポインタが現れる型は、別のプログラムにする。 -/
def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) :=
  let split := fun (name : String) (n : Nat) (ts : List Nested) (cases : Nested → List ExecCase) =>
    let (address, value) := ts.partition fun t => t.leaves.any (holdsAddress ·.2.layout)
    [(name, n, value.flatMap cases), (name ++ "-address", n, address.flatMap cases)]
  let kinds := fun (name : String) (n : Nat) (ks : List Kind) (cases : Kind → List ExecCase) =>
    let (address, value) := ks.partition (holdsAddress ·.layout)
    [(name, n, value.flatMap cases), (name ++ "-address", n, address.flatMap cases)]
  let count := match level with | .quick => 20 | .full => 100
  split "value" 40 nests (fun t => [writeCase t, literalCase .bare "literal" t, literalCase .anon "anon" t, innerCase t, passCase t, methodCase t] ++ represented givenFails givenKept [literalCase .given "given" t]
      ++ represented staticFails staticKept [staticCase t])
    ++ split "place" 40 nests placeCases ++ split "holder" 40 nests (fun t => [holderCase t] ++ represented ["only_"] onlyKept [onlyCase t])
    ++ split "derived" 30 derivedNests (fun t => represented (elementFails "inside") insideKept [insideCase t] ++ represented (elementFails "write_out") [] [writeOutCase t]
      ++ represented (each "read_out" ["seg", "knot", "deep", "rows_ints", "rows_o_int", "rows_r_int_string", "bag_ints"]) readOutKept [readOutCase t]
      ++ represented ["part_out_"] partOutKept [partOutCase t] ++ represented (each "built" ["seg", "knot", "deep", "rows"]) builtKept [builtCase t])
    ++ kinds "payload" 30 payloads (fun k => [enumCase k] ++ (if opens k then [openCase k, tryCase k] else []) ++ represented (sliceFails ++ ["at_set_"]) (sliceKept ++ setKept) (atCases k))
    ++ kinds "wrap" 14 wrapped (fun k => [wrapCase k]) ++ kinds "built-in" 34 leafKinds (fun k => represented (each "beside_in" ["shape", "o_int", "r_int_string"]) besideKept (builtInCases k))
    ++ [("slot", 40, represented slotFails slotKept slotCases), ("spot", 2, spotCases), ("direct", 9, directCases), ("inline", 4, inlineCases), ("example", 1, exampleCases), ("suffix", 8, suffixCases), ("wide", 2, wideCases), ("rows", 3, rowsOfSlicesCases),
      ("alias", 1, aliasCases), ("union", 12, represented unionFails unionKept unionCases), ("distinct", 1, distinctCases), ("random-value", 20, Random.cases Random.values "value" seed count), ("random-address", 20, Random.cases Random.addresses "address" (seed + 1) count),
      ("reject", 40, rejectCases), ("accept", 7, acceptCases)]

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (groups level seed).flatMap fun (name, n, cs) => grouped name n (cs.filter (!alone ·)) ++ (cs.filter alone).map fun c => { name := "one-" ++ c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-GEN-03", minCases := 2113, exec := batches }

/-- `quick` の全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 件数の下限は、生成する検査の数と同じである
#guard allCases.length == item.minCases
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 巻き込む検査として挙げた名前は、全て実在する
#guard breaking.all fun n => allCases.any (·.name == n)
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Gen03
