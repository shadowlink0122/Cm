import CmVerify.Items.Cm.Mem01.Types

/-!
# CM-MEM-01 の、実際の配置の検査

変数、フィールド、配列の要素のアドレスから、実際の配置が、規則から求めた値と一致することを確かめる。
アドレスそのものは出力せず、差と、アライメントで割った余りだけを出力する。

- フィールドの位置（`offset_`）: `(&v.f) as long - (&v) as long` が、規則から求めた位置である（入れ子の構造体のフィールドと、固定長配列のフィールドの要素を含む）
- 配列の要素の間隔（`stride_`）: 隣り合う要素のアドレスの差が、型の大きさである
- ポインタの進む量（`advance_`）: ポインタに1を足すと、型の大きさだけ進む
- アドレスの倍数（`aligned_`）: 変数、配列の要素、フィールドのアドレスが、アライメントの倍数である

ポインタと整数の変換は、`docs/tutorials/ja/basics/pointers.md` の実装状況の表（「`void*` / ポインタ⇔整数キャスト」）と、`docs/architecture/codegen/operators/cast-is.md` の「ポインタと整数」にある。
ポインタの加算が要素の大きさで進むことは、`docs/tutorials/ja/basics/pointers.md` の「ポインタの加減算は、整数の型によらず要素単位で進みます」にある。
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- 位置の差を求める式（`(&a) as long - (&b) as long`） -/
def distance (a b : String) : String := s!"(&{a}) as long - (&{b}) as long"

/-- 構造体のフィールドの位置の検査 -/
def offsetCase (t : CmTy) : Option ExecCase :=
  let paths := t.placeablePaths
  if !t.isRecord || paths.isEmpty then none
  else
    (paths.mapM t.offsetOf).map fun offs =>
      { name := s!"offset_{t.tag}"
        decls := t.decls
        body := t.prelude ++ [s!"{t.varSrc} v;", printAll (paths.map fun p => distance s!"v{p.access}" "v")]
        expect := [Line.exact (numbers offs)
          s!"{t.src} の {", ".intercalate (paths.map (·.access))} の位置"] }

/-- 配列の要素の間隔の検査 -/
def strideCase (t : CmTy) : Option ExecCase :=
  if !t.placeable then none
  else
    t.size.map fun n =>
      { name := s!"stride_{t.tag}"
        decls := t.decls
        body := t.prelude ++ [s!"{t.varSrc}[3] arr;", printAll [distance "arr[1]" "arr[0]", distance "arr[2]" "arr[0]"]]
        expect := [Line.exact (numbers [n, 2 * n]) s!"{t.src} の配列の、要素の間隔と、2つ先の要素までの距離"] }

/-- ポインタの進む量の検査 -/
def advanceCase (t : CmTy) : Option ExecCase :=
  if !t.pointable then none
  else
    t.size.map fun n =>
      { name := s!"advance_{t.tag}"
        decls := t.decls
        body := t.prelude ++
          [s!"{t.varSrc}[3] arr;", s!"{t.varSrc}* p = &arr[0];", s!"{t.varSrc}* q = p + 1;",
           printAll ["q as long - p as long", "(p + 2) as long - p as long", "q as long - (&arr[1]) as long"]]
        expect := [Line.exact (numbers [n, 2 * n, 0]) s!"{t.src}* に1と2を足して進む量と、次の要素までの距離"] }

/-- アドレスをアライメントで割った余りを求める式 -/
def remainder (place : String) (align : Nat) : String := s!"(&{place}) as long % {align}"

/-- アドレスが、アライメントの倍数であることの検査（アライメントが1の型は、確かめることが無いので作らない） -/
def alignedCase (t : CmTy) : Option ExecCase :=
  match t.align with
  | none => none
  | some a =>
    if !t.placeable || a < 2 then none
    else
      -- フィールドは、そのフィールドの型のアライメントの倍数の位置にある
      let fields := (if t.isRecord then t.placeablePaths else []).filterMap fun p =>
        match Layout.alignOf p.ty with
        | some fa => if fa < 2 then none else some (remainder s!"v{p.access}" fa)
        | none => none
      let exprs := [remainder "v" a, remainder "arr[1]" a, remainder "arr[2]" a] ++ fields
      some { name := s!"aligned_{t.tag}"
             decls := t.decls
             body := t.prelude ++ ["tiny shift = 1 as tiny;", s!"{t.varSrc} v;", s!"{t.varSrc}[3] arr;",
                                   printAll exprs, printAll ["shift"]]
             expect := [Line.exact (numbers (exprs.map fun _ => 0)) s!"{t.src} の変数、要素、フィールドのアドレスを、アライメントで割った余り",
                        Line.exact "1" "手前に置いた tiny の変数"] }

/-- グローバル変数のアドレスの検査に使う型と、初期化子 -/
def globalInits : List (CmTy × String) :=
  [ (short, "0 as short"), (int, "0"), (long, "0 as long"), (double, "0.0"),
    (mixed, "Mixed{a: 0 as tiny, b: 0, c: 0 as tiny}"),
    (inner, "Inner{t: 0 as tiny, l: 0 as long}"),
    (outer, "Outer{h: 0 as tiny, i: Inner{t: 0 as tiny, l: 0 as long}, s: 0 as short}") ]

/-- グローバル変数のアドレスが、アライメントの倍数であることの検査 -/
def globalAlignedCases : List ExecCase :=
  globalInits.filterMap fun (t, init) =>
    t.align.map fun a =>
      let name := s!"g_aligned_{t.tag}"
      let paths := if t.isRecord then t.placeablePaths else []
      -- フィールドのアドレスの余り（アライメントが1のフィールドは、確かめることが無いので除く）
      let rems := paths.filterMap fun p =>
        match Layout.alignOf p.ty with
        | some fa => if fa < 2 then none else some (remainder s!"{name}{p.access}" fa)
        | none => none
      -- フィールドの位置
      let offs := paths.filterMap fun p =>
        (t.offsetOf p).map fun off => (distance s!"{name}{p.access}" name, off)
      { name := s!"aligned_global_{t.tag}"
        decls := t.decls ++ ["tiny g_aligned_shift = 1 as tiny;", s!"{t.varSrc} {name} = {init};"]
        body := [printAll (remainder name a :: rems), printAll ("g_aligned_shift" :: offs.map (·.1))]
        expect := [Line.exact (numbers (0 :: rems.map fun _ => 0)) s!"グローバルの {t.src} の変数とフィールドのアドレスを、アライメントで割った余り",
                   Line.exact (numbers (1 :: offs.map (·.2))) "手前に置いた tiny の変数と、フィールドの位置"] }

/-- フィールドの位置を確かめる型 -/
def offsetTypes : List CmTy := allRecords

/-- 要素の間隔を確かめる型 -/
def strideTypes : List CmTy := allTypes.filter (·.placeable)

/-- ポインタの進む量を確かめる型 -/
def advanceTypes : List CmTy := allTypes.filter (·.pointable)

def offsetCases : List ExecCase := offsetTypes.filterMap offsetCase
def strideCases : List ExecCase := strideTypes.filterMap strideCase
def advanceCases : List ExecCase := advanceTypes.filterMap advanceCase
def alignedCases : List ExecCase := (allTypes.filterMap alignedCase) ++ globalAlignedCases

-- 全ての構造体に、フィールドの位置の検査がある
#guard offsetCases.length == allRecords.length
-- 位置を取れる全ての型に、要素の間隔の検査がある
#guard strideCases.length == strideTypes.length
#guard advanceCases.length == advanceTypes.length

end CmVerify.Items.Cm.Mem01
