import CmVerify.Items.Cm.Gen05.Calls
import CmVerify.Items.Cm.Gen05.Operators
import CmVerify.Items.Cm.Gen05.Prims
import CmVerify.Items.Cm.Gen05.Extras
import CmVerify.Items.Cm.Gen05.Random
import CmVerify.Items.Cm.Gen05.Rejects
import CmVerify.Items.Cm.Gen05.Methods
import CmVerify.Spec.Bound.Test

/-!
# CM-GEN-05: インターフェースの境界を通した呼び出し

境界を持つジェネリック関数の本体から、型パラメータの値のメソッドや演算子を使うと、型引数の型の実装が呼ばれることを確かめる。
意味論の定義は `CmVerify/Spec/Bound.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-05.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Calls.lean`、`Operators.lean`、`Prims.lean`、`Extras.lean`、`Random.lean`、`Rejects.lean`、`Methods.lean` の先頭に書いてある。

今の `cm` で失敗する検査は、同じ原因のものの代表だけを残し、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic

private def pick (names : List String) (cs : List ExecCase) : List ExecCase := cs.filter fun c => names.contains c.name

/-- 値だけのenumとペイロード付きenum（今の `cm` では、境界を通して使えない） -/
def enumOwners : List Owner := ownersOf ["tone", "shape"]

/-- 1つのプログラムに置く、ジェネリック構造体の特殊化と、`duo_` で組にする2つの型。

今の `cm` は、同じジェネリック構造体の2つの特殊化に、同じ名前のメソッドを実装すると、先に書いた実装を両方で使うので、`Box` と `Pair` の特殊化を1つずつにする（2つの特殊化は、`special_two` と `duo_box_int_box_long` で確かめる）。 -/
def specializations : List (List String × String × String) :=
  [(["box_int", "pair_tl"], "box_int", "pair_tl"), (["box_long", "pair_lt"], "pair_lt", "box_long"), (["box_text", "pair_it"], "box_text", "pair_it"), (["box_li"], "box_li", "l3"), (["box_box"], "mix", "box_box")]

private def duoOf (a b : String) : List ExecCase := ((ownersOf [a]).zip (ownersOf [b])).map fun (x, y) => duoCase x y

/-- 今の `cm` で失敗する検査の代表 -/
def broken : List ExecCase :=
  pick ["tell_tone", "given_tone", "tell_shape", "given_shape"] (enumOwners.flatMap callCases) ++ duoOf "box_int" "box_long" ++ (ownersOf ["long", "string", "box_int", "pair_lt", "shape"]).map dynamicCase ++ (ownersOf ["uint", "ulong", "bool"]).map selfCase ++
    pick ["compare_order_string", "compare_all_string"] primCases ++ changeCases ++
    pick ["or_first", "or_second", "where_one", "where_and", "where_two", "clone_int", "clone_string", "special_two", "special_generic", "special_order", "special_equal", "special_add", "special_core", "named_given", "named_space_inside", "form_self", "form_array_total", "form_array_best"] extraCases ++
    pick ["reject_body_method", "reject_body_undeclared", "reject_decl_unknown", "reject_decl_field"] rejectCases

/-- まとまりの名前と、1つのプログラムに入れる検査の数と、検査。

`long` の値を返す関数と、ポインタを返す同じ形の関数が同じプログラムにあると、今の `cm` の `-O3` は、1つにまとめて戻り値を壊す（`CM-CALL-03` で確かめている）ので、ポインタが現れる型は、別のプログラムにする。 -/
def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) :=
  let split := fun (name : String) (n : Nat) (os : List Owner) (cases : Owner → List ExecCase) =>
    let (address, value) := os.partition (holdsAddress ·.kind.layout)
    [(name, n, value.flatMap cases), (name ++ "-address", n, address.flatMap cases)]
  let first := fun (names : List String) (cs : List ExecCase) => cs.filter fun c => names.any (c.name.startsWith ·)
  let ordered := ["order_eq_", "order_lt_"]
  let operators := rows.flatMap rowCases
  let count := match level with | .quick => 40 | .full => 200
  split "call" 20 (structOwners ++ scalarOwners) callCases ++ [("duo", 16, (neighbours (structOwners ++ scalarOwners)).map fun (a, b) => duoCase a b)] ++
    specializations.zipIdx.map (fun ((tags, a, b), i) => (s!"special-{i + 1}", 40, (ownersOf tags).flatMap callCases ++ duoOf a b)) ++ split "dynamic" 13 structOwners (fun o => [dynamicCase o]) ++ [("self", 5, (ownersOf ["int", "long", "char", "float", "double"]).map selfCase)] ++
    ordered.map (fun p => (p.replace "_" "-" ++ "group", 6, first [p] operators)) ++ [("operator", 33, operators.filter fun c => !ordered.any (c.name.startsWith ·)), ("prim", 25, primCases), ("clamp", 1, [clampExample]), ("extra", 1, extraCases), ("random", 10, Random.cases seed count), ("accept", 3, acceptCases), ("reject", 1, rejectCases)]

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  let failing := broken.map (·.name)
  (groups level seed).flatMap (fun (name, n, cs) => grouped name n (cs.filter fun c => !failing.contains c.name)) ++ broken.map (fun (c : ExecCase) => { name := "one-" ++ c.name.replace "_" "-", cases := [c] }) ++
    [{ name := "methods", cases := methodRejects ++ methodAccepts }]

def item : Item := { id := "CM-GEN-05", minCases := 907, exec := batches }

/-- `quick` の全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- 件数の下限は、生成する検査の数と同じである
#guard allCases.length == item.minCases
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 失敗する検査として挙げた名前は、全て実在する（5つの置き場所の `change_` を含む）
#guard broken.length == 42
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Gen05
