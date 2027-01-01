import CmVerify.Items.Cm.Gen04.Bodies
import CmVerify.Items.Cm.Gen04.Members
import CmVerify.Items.Cm.Gen04.Pointers
import CmVerify.Items.Cm.Gen04.Signatures
import CmVerify.Items.Cm.Gen04.Random
import CmVerify.Items.Cm.Gen04.Rejects
import CmVerify.Spec.GenericClosure.Test

/-!
# CM-GEN-04: ジェネリックの本体の中のラムダと、関数ポインタの型引数

ジェネリック関数とジェネリック構造体のメソッドの本体の中のラムダが、型引数の型で動くことと、関数ポインタを型引数にした特殊化が、渡した関数を保つことを確かめる。
意味論の定義は `CmVerify/Spec/GenericClosure.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-04.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Bodies.lean`、`Members.lean`、`Pointers.lean`、`Signatures.lean`、`Random.lean`、`Rejects.lean` の先頭に書いてある。

今の `cm` は、本体の中のラムダを型引数ごとに作らず、型パラメータのままの1つの関数にする。
値の大きさと本体の形によっては正しい値になるので、決まった形の検査は、正しい値になる型引数（`steady`）で多く行い、擬似乱数の検査は、本体の形によらず正しい型引数（`fitting`）で行う。
失敗する型引数は、代表だけを検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 名前で選んだ型引数 -/
def named (tags : List String) : List Kind := allKinds.filter fun k => tags.contains k.tag

/-- 本体のラムダが、どちらの最適化レベルでも正しい値になる型引数 -/
def steady : List Kind :=
  named ["int", "uint", "long", "ulong", "isize", "usize", "float", "double", "ufloat", "udouble", "i2", "li", "f2", "ptr", "tone", "shape", "either", "box_int", "box_long", "box_text", "box_li", "pair_lt", "box_box"]

/-- 今のラムダの中での扱い（12バイトの値）と、値の大きさが合う型引数（本体の形によらず、値も、隣の変数も壊れない） -/
def fitting : List Kind := named ["li", "ptr", "either", "shape", "box_li", "pair_lt"]

/-- 関数ポインタの仮引数へ、値で渡せる型引数（構造体、ペイロード付きenum、ユニオンは、今の `cm` ではコンパイルできない） -/
def passed : List Kind := scalars ++ [ref, recordRef, tone]

/-- 名前で選んだものを除いた型引数 -/
def without (tags : List String) (ks : List Kind) : List Kind := ks.filter fun k => !tags.contains k.tag

/-- 値を出力する式が、関数やグローバル変数の名前を使わない型引数（使うと、ラムダのキャプチャになり、関数ポインタとして渡せない） -/
def closed : List Kind := without ["float", "double", "ufloat", "udouble", "record_ref", "isize", "usize"] passed

/-! ## 今の `cm` で失敗する検査の代表 -/

/-- ペイロード付きenumの値を、番号を選んで、ラムダに通す（番号 `8` のペイロードは、24バイトの構造体） -/
def echoed (name : String) (numbers : List Nat) : ExecCase := callCase name ((shapes.find? (·.name == "echo")).getD default) (numbers.map fun n => ⟨[n], [], []⟩) [shape]

/-- 本体の形と型引数の組 -/
def brokenBodies : List ExecCase :=
  (shapes.filter (·.name != "given")).flatMap (fun s => (named ["string", "l3"]).map (shapeCase s)) ++
    (shapes.filter (·.name == "echo")).flatMap (fun s => (named ["tiny", "ushort", "char", "t1", "ref", "func", "ints", "arr_int3", "pair_it", "nest", "mix"]).map (shapeCase s)) ++
    (shapes.filter (·.name == "given")).flatMap (fun s => (named ["int", "string"]).map (shapeCase s)) ++ [echoed "echo_boxed" [8]]

private def pick (names : List String) (cs : List ExecCase) : List ExecCase := cs.filter fun c => names.contains c.name

def brokenMembers : List ExecCase := pick ["method_echo_string", "method_echo_l3", "method_field_int", "method_field_string", "method_store_l3", "method_tag_int", "static_echo_string"] (allKinds.flatMap memberCases) ++
  pick ["handed_int", "handed_li", "made_int", "made_li", "row_long", "row_string", "point_int", "point_tiny", "wrap_int", "wrap_li", "size_int", "size_l3"] (allKinds.flatMap bodyCases)

def brokenPointers : List ExecCase := pick ["member_int_int", "member_string_string", "member_void_ref", "row_int_int", "row_string_string"] (pointerKinds.flatMap pointerCases) ++
  pick ["slot_id_int_int", "slot_id_string_string", "entry_key_int_int", "entry_key_double_two", "entry_out_int_int"] (pointerKinds.flatMap entryCases)

def brokenSignatures : List ExecCase :=
  pick ["call_named_li", "map_l3", "fold_shape", "relay_either", "compose_li", "repeat_l3", "one_of_box_long", "step_li", "give_map_ints"] (allKinds.flatMap fun k => inputCases k ++ outputCases k ++ bothCases k)

/-! ## まとまり -/

/-- まとまりの名前と、1つのプログラムに入れる検査の数と、検査 -/
def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) :=
  let first := fun (names : List String) (cs : List ExecCase) => cs.filter fun c => names.any fun n => c.name.startsWith (n ++ "_")
  let unlisted := without ["record_ref"]
  let count := match level with | .quick => 40 | .full => 200
  [("body", 23, (shapes.filter (·.name != "given")).flatMap (fun s => steady.map (shapeCase s)) ++ [echoed "echo_payloads" [7, 9, 5]]),
    ("member", 23, first ["method_echo", "method_store"] (steady.flatMap memberCases) ++ first ["static_echo"] ((without ["ufloat", "udouble"] steady).flatMap memberCases)),
    ("plain", 23, first ["plain"] (steady.flatMap bodyCases)),
    ("pointer", 7, (pointerKinds.flatMap pointerCases).filter fun c => !["member_", "row_"].any (c.name.startsWith ·) && c.name != "twin_record_int"),
    ("mixed", 7, mixedCases),
    ("entry", 14, first ["slot_ref", "slot_out"] (pointerKinds.flatMap entryCases)),
    ("input", 20, first ["call_named", "call_held", "relay"] (passed.flatMap inputCases) ++ first ["call_given"] ((without ["ufloat", "udouble", "ref", "record_ref"] passed).flatMap inputCases) ++
      first ["map", "fold"] ((unlisted passed).flatMap inputCases) ++ first ["call_lambda"] ((without ["ref"] closed).flatMap inputCases)),
    ("output", 20, first ["give_named"] (allKinds.flatMap outputCases) ++ first ["give_lambda"] ((without ["ref", "record_ref", "func", "ptr"] allKinds).flatMap outputCases) ++
      first ["give_map"] ((without (["func", "record_ref", "box_box"] ++ slices.map (·.tag)) allKinds).flatMap outputCases)),
    ("both", 20, first ["compose", "repeat", "one_of"] (passed.flatMap bothCases) ++ first ["step"] ((without ["isize", "usize", "ufloat", "udouble"] passed).flatMap bothCases)),
    ("example", 4, exampleCases),
    ("random", 10, Random.cases fitting seed count),
    ("accept", 5, acceptCases)]

def broken : List ExecCase := brokenBodies ++ brokenMembers ++ brokenPointers ++ brokenSignatures ++ sliceMethodCases

/-- 実行の照合のまとまり（失敗する検査は、検査ごとに別のまとまりにする） -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (groups level seed).flatMap (fun (name, n, cs) => grouped name n cs) ++ broken.map (fun (c : ExecCase) => { name := "one-" ++ c.name.replace "_" "-", cases := [c] }) ++ grouped "reject" 40 rejectCases

def item : Item := { id := "CM-GEN-04", minCases := 845, exec := batches }

/-- `quick` の全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 件数の下限は、生成する検査の数と同じである
#guard allCases.length == item.minCases
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない（`__sizeof__` を除く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => ((l.replace "__sizeof__" "").splitOn "__").length == 1

end CmVerify.Items.Cm.Gen04
