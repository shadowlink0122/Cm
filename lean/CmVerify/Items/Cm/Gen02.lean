import CmVerify.Items.Cm.Gen02.Aliases
import CmVerify.Items.Cm.Gen02.Extras
import CmVerify.Items.Cm.Gen02.Random
import CmVerify.Items.Cm.Gen02.Rejects
import CmVerify.Items.Cm.Gen02.Variants

/-!
# CM-GEN-02: ジェネリック構造体とメソッド（型の別名を型引数にするものを含む）

ジェネリック構造体のフィールドとメソッドが、型パラメータを型引数に置き換えた、ジェネリックでない構造体と同じ結果になることを確かめる。
意味論の定義は `CmVerify/Spec/GenericStruct.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-02.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Fields.lean`、`Methods.lean`、`Aliases.lean`、`Extras.lean`、`Random.lean`、`Rejects.lean`、`Variants.lean` の先頭に書いてある。

今の `cm` でコンパイルできない検査、異常終了する検査、ほかの変数を壊す検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 型引数にすると正しく動かない形がある型の、代表の検査 -/
def heldCases : List ExecCase :=
  let ints := plain (slice "ints" int)
  let row := plain (array "arr_int3" int 3)
  [explicitCase ints, explicitCase row, staticCase ints, staticCase row, listCase ints, rowsCase ints]

/-- 今の `cm` で、同じプログラムの他の検査を巻き込む検査の名前 -/
def breaking : List String :=
  let each (shape : String) (tags : List String) (after : String := "") := tags.map fun t => s!"{shape}_{t}{after}"
  let narrow := ["ushort", "ulong", "bool", "ref", "li", "l3", "ints", "arr_int3", "box_long"]
  heldCases.map (·.name) ++ variantBreaking ++ each "pass" ["either"] ++ each "place" ["field_either", "array_either", "slice_either", "pointer_either"] ++ ["from_either", "listed_ufloat"]
    ++ each "static" ["ref", "ufloat", "udouble"] ++ each "refer" ["isize", "usize", "ufloat", "udouble"]
    ++ each "field" narrow "_alias1" ++ each "method" (narrow ++ ["string", "tone", "either"]) "_alias1" ++ each "method" ["long", "string"] "_alias2" ++ each "same" (narrow ++ ["either"])
    ++ each "inside" ["scalar", "text", "field", "slice", "back_argument", "spot_field", "static"] ++ each "param_like" ["alias", "enum", "payload", "generic"]
    ++ each "nested" ["long", "string", "l3"] ++ each "own" ["double", "string", "long", "plain"] ++ each "element" ["whole", "field", "row"]
    ++ ["text_println_double", "text_joined_double", "label_letters", "convert_push_double", "convert_row_double", "convert_pointer_long", "items_pointer_len", "items_pointer_push", "items_rows", "match_field", "special_static"]

def alone (c : ExecCase) : Bool := breaking.contains c.name

/-- 検査の種類ごとの、まとまりの大きさと検査。

`long` の値を返す関数と、ポインタを返す同じ形の関数が同じプログラムにあると、今の `cm` の `-O3` は、1つにまとめて戻り値を壊す（`CM-CALL-03` で確かめている）ので、`fields` と `methods` は、ポインタが現れる型を別のプログラムにする。
`whole-name` は1つの型の検査が7件なので、型ごとに分かれる。 -/
def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) :=
  let (address, value) := kinds.partition (holdsAddress ·.layout)
  let split := fun (name : String) (n : Nat) (cases : Arg → List ExecCase) =>
    [(name, n, value.flatMap fun k => cases (plain k)), (name ++ "-address", n, address.flatMap fun k => cases (plain k))]
  split "fields" 40 fieldCases ++ split "methods" 36 methodCases ++ [("trio", 16, trioCases), ("held", 6, heldCases),
  ("alias", 36, aliasCases), ("same", 20, aliased.map sameCase), ("whole-name", 7, wholeNameCases), ("inside", 10, insideCases),
  ("example", 1, exampleCases), ("extra", 28, extraCases), ("variant", 25, variantCases), ("reject", 51, rejectCases), ("accept", 11, acceptCases),
  ("random", 10, Random.cases seed (match level with | .quick => 40 | .full => 200)) ]

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (groups level seed).flatMap fun (name, n, cs) => grouped name n (cs.filter (!alone ·)) ++ (cs.filter alone).map fun c => { name := "one-" ++ c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-GEN-02", minCases := 1746, exec := batches }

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
-- 巻き込む検査として挙げた名前は、全て実在する
#guard breaking.all fun n => allCases.any (·.name == n)
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない（大きさの演算子を除く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => ((l.replace "__sizeof__" "").splitOn "__").length == 1

end CmVerify.Items.Cm.Gen02
