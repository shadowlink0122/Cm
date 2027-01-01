import CmVerify.Items.Cm.Mem01.Extras
import CmVerify.Items.Cm.Mem01.Places
import CmVerify.Items.Cm.Mem01.Typeof
import CmVerify.Items.Cm.Mem01.Values

/-!
# CM-MEM-01: 型の大きさ、アライメント、フィールドの位置

`__sizeof__` と `__alignof__` が返す値と、実際のデータの配置（フィールドの位置、配列の要素の間隔）が、文書の規則から求めた値と一致し、互いに食い違わないことを確かめる。
意味論の定義は `CmVerify/Spec/Layout.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-01.md` にある。

方法は、証明と、実行の照合である。

- 証明: `__sizeof__(T)` か `__alignof__(T)` を返すだけの関数のIRが、`Spec.Layout.sizeOf` と `Spec.Layout.alignOf` に型を表す値を渡した式と同じ定数を返す
- 実行の照合
  - `__sizeof__(T)` と `__alignof__(T)` の値（`size_`、`align_`、`align_direct_`、`sizeof_`、`alignof_`、`alias_`、`const_`、`expr_`、`generic_`、`example_`）
  - フィールドの位置（`offset_`）、配列の要素の間隔（`stride_`）、ポインタの進む量（`advance_`）、アドレスがアライメントの倍数であること（`aligned_`）
  - フィールドと要素の値が重ならないこと（`store_`、`store_local_`、`nested_direct_`）
  - 大きさと実際の配置が食い違わないこと（`consistent_`）
  - `typeof(式)` を型として書いた宣言の、値と大きさ（`typeof_`）

次の検査は、検査ごとに別のまとまり（別のプログラム）にする。

- ジェネリック構造体の具体化をフィールドに持つ構造体の、入れ子のフィールドを読む検査（`store_local_` の一部と `nested_direct_`）: 今の `cm` は、読み出しで、読み出す先の変数の外へ書き込むことがある
- 型の値をどこでも作らない形の検査（`consistent_unused_`）: 同じ型のローカル変数が同じプログラムにあると、結果が変わる
- `__alignof__` に型をそのまま書く検査（`align_direct_`）と、`typeof` を書けない場所の検査（`typeof_` の一部）: 今の `cm` ではコンパイルエラーになり、同じプログラムの他の検査を動かせなくなる
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- 型の並びの、`__sizeof__` と `__alignof__` を式に直接書く検査 -/
def sizeAlignCases (ts : List CmTy) : List ExecCase := ts.filterMap sizeCase ++ ts.filterMap alignCase

/-- 型の並びに入っている型の検査だけを残す（`stem` は、検査の名前の先頭） -/
def casesOf (stem : String) (ts : List CmTy) (cases : List ExecCase) : List ExecCase :=
  cases.filter fun c => ts.any fun t => c.name == s!"{stem}_{t.tag}"

/-- 構造体でない型 -/
def plainTypes : List CmTy := prims ++ pointerLikes ++ slices ++ literals ++ arrays ++ enums

/-- 手で並びを決めた構造体（スライスとリテラル型のフィールドを持つものを含む） -/
def handRecords : List CmTy := records ++ sliceRecords ++ literalRecords

/-- 値を返すだけの関数を呼ぶ検査のうち、型の並びに入っている型のもの -/
def probeCasesOf (ts : List CmTy) : List ExecCase :=
  probeCases.filter fun c => ts.any fun t =>
    [probeSize, probeAlign, probeSize32, probeAlign32].any fun k => c.name == k.fnName t

/-- 検査ごとに別のまとまりにする検査 -/
def soloCases : List ExecCase :=
  casesOf "store_local" genericHolders storeLocalCases ++ nestedDirectCases ++ unusedCases ++ alignDirectCases ++ typeofCases.filter typeofAlone

/-- 幾つかの検査をまとめて動かすまとまり -/
def sharedBatches : List Batch :=
  [ -- `__sizeof__` と `__alignof__` を式に直接書く検査
    { name := "size-prims", cases := sizeAlignCases prims },
    { name := "size-pointers", cases := sizeAlignCases pointerLikes },
    { name := "size-slices", cases := sizeAlignCases (slices ++ sliceRecords) },
    { name := "size-literals", cases := sizeAlignCases (literals ++ literalRecords) },
    { name := "size-arrays", cases := sizeAlignCases arrays },
    { name := "size-enums", cases := sizeAlignCases enums },
    { name := "size-records", cases := sizeAlignCases records },
    { name := "size-perms", cases := sizeAlignCases permRecords },
    { name := "size-duos", cases := sizeAlignCases duoRecords },
    { name := "size-generics", cases := sizeAlignCases genericRecords },
    -- 値を返すだけの関数を呼ぶ検査（証明の対象と同じ関数）
    { name := "probe-plain", cases := probeCasesOf plainTypes },
    { name := "probe-records", cases := probeCasesOf records },
    { name := "probe-generics", cases := probeCasesOf genericRecords },
    -- 別名、定数の式、式を渡す形、ジェネリック関数、文書の例
    { name := "aliases", cases := aliasTypes.filterMap aliasCase },
    { name := "consts", cases := constCases },
    { name := "exprs", cases := exprCases },
    { name := "generic-functions", cases := genericCases },
    { name := "generic-broken", cases := genericBrokenCases },
    { name := "examples", cases := exampleCases },
    -- フィールドの位置
    { name := "offset-records", cases := casesOf "offset" handRecords offsetCases },
    { name := "offset-perms", cases := casesOf "offset" (permRecords ++ duoRecords) offsetCases },
    { name := "offset-generics", cases := casesOf "offset" genericRecords offsetCases },
    -- 配列の要素の間隔
    { name := "stride-plain", cases := casesOf "stride" plainTypes strideCases },
    { name := "stride-records", cases := casesOf "stride" handRecords strideCases },
    { name := "stride-perms", cases := casesOf "stride" (permRecords ++ duoRecords) strideCases },
    { name := "stride-generics", cases := casesOf "stride" genericRecords strideCases },
    -- ポインタの進む量
    { name := "advance-plain", cases := casesOf "advance" plainTypes advanceCases },
    { name := "advance-records", cases := casesOf "advance" allRecords advanceCases },
    -- アドレスがアライメントの倍数であること
    { name := "aligned-plain", cases := casesOf "aligned" plainTypes alignedCases },
    { name := "aligned-records", cases := casesOf "aligned" handRecords alignedCases },
    { name := "aligned-perms", cases := casesOf "aligned" (permRecords ++ duoRecords) alignedCases },
    { name := "aligned-generics", cases := casesOf "aligned" genericRecords alignedCases },
    { name := "aligned-globals", cases := globalAlignedCases },
    -- フィールドと要素の値が重ならないこと
    { name := "store-records", cases := casesOf "store" records storeCases },
    { name := "store-perms", cases := casesOf "store" permRecords storeCases },
    { name := "store-duos", cases := casesOf "store" duoRecords storeCases },
    { name := "store-generics", cases := casesOf "store" genericInstances storeCases },
    { name := "store-local-records", cases := casesOf "store_local" records storeLocalCases },
    { name := "store-local-generics", cases := casesOf "store_local" genericInstances storeLocalCases },
    -- 大きさと実際の配置が食い違わないこと
    { name := "consistent", cases := consistentCases },
    -- `typeof(式)` を型として書いた宣言
    { name := "typeof", cases := typeofCases.filter (!typeofAlone ·) } ]

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  sharedBatches ++ soloCases.map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- `quick` の組み合わせの数（証明と、実行の照合） -/
def quickCount : Nat := proofCases.length + allCases.length

def item : Item :=
  { id := "CM-MEM-01"
    minCases := 1841
    proof := proofCases
    exec := batches }

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 組み込みのキーワードを除いた行 -/
def withoutKeywords (l : String) : String :=
  (l.replace "__sizeof__" "sizeof").replace "__alignof__" "alignof"

-- 組み合わせの数は、`minCases` と同じである
#guard item.minCases == quickCount
-- 証明と実行の照合の、両方がある
#guard proofCases.length > 0 && allCases.length > 0
-- 空のまとまりは無い
#guard (batches .quick 1).all fun b => !b.cases.isEmpty
-- まとまりの名前は重ならない
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 検査の名前は重ならない（証明の対象は、同じ関数を呼ぶ実行の検査と同じ名前にする）
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup (proofCases.map (·.name))).length == proofCases.length
#guard proofCases.all fun p => allCases.any fun c => c.name == p.name
-- 作った検査は、全てどれかのまとまりに入っている
#guard (probeCases ++ offsetCases ++ strideCases ++ advanceCases ++ alignedCases ++ storeCases ++ storeLocalCases).all
  fun c => allCases.any fun d => d.name == c.name
-- 全ての型に、`__sizeof__` と `__alignof__` の検査がある
#guard allTypes.all fun t =>
  allCases.any (·.name == s!"size_{t.tag}") && allCases.any (·.name == s!"align_{t.tag}")
-- 検査のソースは、組み込みのキーワードのほかに、`__` を含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText (withoutKeywords l) "__"
#guard proofCases.all fun p => (p.decls ++ [p.call]).all fun l => !hasText (withoutKeywords l) "__"
-- 検査の名前は、`__` を含まない
#guard allCases.all fun c => !hasText c.name "__"
-- 検査の出力に、`#` で始まる行は無い
#guard allCases.all fun c => c.expect.all fun l =>
  match l with
  | .exact s _ => !s.startsWith "#"
  | _ => true
-- 検査が宣言する型の名前は、大文字で始まる
#guard allCases.all fun c => c.decls.all fun d =>
  ["struct ", "enum ", "interface ", "typedef "].all fun kw =>
    !d.startsWith kw || ((d.toList.drop kw.length).head?.map Char.isUpper).getD false
-- 入れ子のフィールドを読む検査、型の値を作らない検査、`__alignof__` に型をそのまま書く検査、今はコンパイルできない場所の `typeof` は、検査ごとに別のまとまりである
#guard (batches .quick 1).all fun b =>
  b.cases.length == 1 || b.cases.all fun c =>
    !c.name.startsWith "nested_direct_" && !c.name.startsWith "consistent_unused_" &&
    !c.name.startsWith "align_direct_" && !typeofAlone c &&
    !genericHolders.any fun t => c.name == s!"store_local_{t.tag}"
#guard soloCases.length == 5 + 5 + 4 + 4 + 24

end CmVerify.Items.Cm.Mem01
