import CmVerify.Items.Cm.Gen06.Copies
import CmVerify.Items.Cm.Gen06.Examples
import CmVerify.Items.Cm.Gen06.Fields
import CmVerify.Items.Cm.Gen06.Nested
import CmVerify.Items.Cm.Gen06.Places
import CmVerify.Items.Cm.Gen06.Random
import CmVerify.Items.Cm.Gen06.Rejects
import CmVerify.Spec.Derive.Laws
import CmVerify.Spec.Derive.Test

/-!
# CM-GEN-06: 自動実装（`Eq`、`Ord`、`Clone`、`Hash`、`Debug`、`Display`）

`with` と `#[derive(...)]` で作られる実装が、フィールドの型ごとに、文書の定める結果になることを確かめる。
意味論の定義は `CmVerify/Spec/Derive.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-06.md` にある。

方法は、実行の照合だけである。
検査の種類は、`Fields.lean`、`Copies.lean`、`Places.lean`、`Nested.lean`、`Rejects.lean`、`Examples.lean`、`Random.lean` の先頭に書いてある。

今の `cm` で失敗する検査は、同じ原因のものの代表だけを残し、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Derive (Trait FieldTy)

/-- 構造体1つについての、インターフェースごとの検査 -/
def traitCases (t : Trait) (h : Host) : List ExecCase :=
  match t with
  | .eq => [compareCase .eq h, compareCase .ne h]
  | .ord => [CmpOp.lt, .le, .gt, .ge].map (compareCase · h)
  | .hash => [hashCase h]
  | .debug => [if h.field.row == .real then realDebugCase h else debugCase h]
  | .display => [if h.field.row == .real then realDisplayCase h else displayCase h]
  | .clone => []

/-- 今の `cm` で失敗する組み合わせ。

- `Eq`: 構造体か値だけのenumを要素とする配列とスライスは、宣言が拒否される。固定長配列の型引数では、コンパイラが異常終了する
- `Ord`: ジェネリック構造体の中で、別の特殊化のフィールドを比べると、値と関係の無い結果になる
- `Hash`、`Debug`、`Display`: ジェネリック構造体の中で、`tiny` などのフィールドのメソッドが、値でないものを読む。値だけのenum、配列、`ufloat`、`udouble` では、リンクに失敗する -/
def failing (inGeneric : Bool) (t : Trait) (f : Field) : Bool :=
  let has := fun (tags : List String) => tags.contains f.tag
  let couples := ["couple_tl", "couple_lt", "couple_st"]
  let narrow := ["tiny", "utiny", "short", "ushort", "isize", "usize", "char", "level"]
  match t with
  | .eq => has ["levels", "inners", "slice_level", "slice_inner"] || inGeneric && has ["ints", "shorts", "bools", "chars", "longs", "doubles", "texts"]
  | .ord => if inGeneric then combined.any (·.tag == f.tag) else has ["cell_cell"]
  | .hash => has couples || inGeneric && has (narrow ++ ["ints", "shorts", "bools", "chars", "longs"])
  | .debug | .display => has couples || inGeneric && has (narrow ++ ["bool", "uint", "ulong", "ufloat", "udouble"])
  | .clone => false

/-- フィールドの型の表の検査（`broken` は、失敗する組み合わせだけにするかどうか） -/
def tableCases (inGeneric broken : Bool) (t : Trait) (fs : List Field) : List ExecCase :=
  (fs.filter fun f => f.supports t && failing inGeneric t f == broken).flatMap fun f => traitCases t (if inGeneric then generic t f else direct f)

private def pick (names : List String) (cs : List ExecCase) : List ExecCase := cs.filter fun c => names.contains c.name

/-- 今の `cm` で失敗する検査の代表 -/
def broken : List ExecCase :=
  let tables := [false, true].flatMap fun g => Trait.all.flatMap fun t => tableCases g true t fields
  pick ["eq_levels", "eq_inners", "eq_slice_level", "eq_slice_inner", "eq_generic_inners", "eq_generic_slice_level",
      "eq_generic_ints", "ne_generic_texts", "eq_generic_bools",
      "lt_generic_cell_int", "le_generic_cell_inner", "gt_generic_couple_lt", "lt_cell_cell",
      "hash_generic_tiny", "hash_generic_short", "hash_generic_usize", "debug_generic_bool", "debug_generic_char", "debug_generic_short", "display_generic_uint", "display_generic_ulong", "display_generic_utiny", "debug_couple_tl",
      "hash_generic_level", "hash_generic_ints", "debug_generic_level", "display_generic_level",
      "debug_generic_ufloat", "display_generic_udouble"] tables ++
    pick ["clone_mixed_before", "clone_mixed_after", "clone_named", "clone_alias_slice", "clone_generic_slice", "clone_generic_named", "clone_nested_slice"] sliceCases ++
    aliasMethodCases ++ boundGenericCases ++ spaceCases ++ pick ["self_equal"] otherCases ++ pick ["reject_ord_alias_union"] rejectCases

/-- まとまりの名前と、1つのプログラムに入れる検査の数と、検査。

- 同じ名前のジェネリック構造体を、違う宣言（`Hash` の有無）で使う型は、別のプログラムにする
- `long` の値を返す関数と、ポインタを返す同じ形の関数が同じプログラムにあると、今の `cm` の `-O3` は、1つにまとめて戻り値を壊す（`CM-CALL-03` で確かめている）ので、`clone()` の検査は、ポインタが現れる型を別のプログラムにする -/
def groups (level : Level) (seed : Nat) : List (String × Nat × List ExecCase) :=
  let (common, texts) := fields.partition (·.hashable)
  let table := fun (name : String) (g : Bool) (ts : List Trait) => [(name, 40, ts.flatMap fun t => tableCases g false t common), (name ++ "-text", 40, ts.flatMap fun t => tableCases g false t texts)]
  let (address, value) := copyKinds.partition (holdsAddress ·.layout)
  let count := match level with | .quick => 60 | .full => 400
  table "direct" false Trait.all ++ (Trait.all.filter (· != .clone)).flatMap (fun t => table s!"generic-{t.name.toLower}" true [t]) ++
  [ ("clone", 30, value.map plainCopy), ("clone-address", 30, address.map plainCopy), ("clone-generic", 30, value.map genericCopy), ("clone-generic-address", 30, address.map genericCopy), ("clone-rows", 13, elements.map rowsCase), ("clone-slice", 1, sliceCases),
    ("form", 60, formCases), ("alone", 6, aloneCases), ("place", 40, placeCases ++ arrowCases), ("custom", 15, customCases), ("bare", 4, bareCases), ("alias", 48, aliasCases), ("bound", 30, boundCases), ("wide", 9, wideCases),
    ("quiet", 7, quietCases), ("other", 30, otherCases), ("plain", 1, plainCases), ("example", 9, exampleCases), ("accept", 16, acceptCases), ("random", 10, Random.cases count seed), ("reject", 1, rejectCases) ]

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  let failing := broken.map (·.name)
  (groups level seed).flatMap (fun (name, n, cs) => grouped name n (cs.filter fun c => !failing.contains c.name)) ++ broken.map fun (c : ExecCase) => { name := "one-" ++ c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-GEN-06", minCases := 1074, exec := batches }

/-- `quick` の全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool := match c.ending with | .reject _ => true | _ => false

-- `quick` の件数は、`Item` に書いた最小の件数と同じ
#guard allCases.length == item.minCases
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard let names := (batches .quick 1).map (·.name); (dedup names).length == names.length
-- 失敗する検査として挙げた名前は、全て実在する
#guard broken.length == 48
-- 出力されるはずの行は空でなく、検査の区切りの目印と紛れない
#guard allCases.all fun c => isReject c || (!c.expect.isEmpty && c.expect.all fun l => !l.text.isEmpty && !l.text.startsWith "#")
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Gen06
