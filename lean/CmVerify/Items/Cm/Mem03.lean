import CmVerify.Items.Cm.Mem03.Moves
import CmVerify.Items.Cm.Mem03.Arrays
import CmVerify.Items.Cm.Mem03.Slices
import CmVerify.Items.Cm.Mem03.Pointers
import CmVerify.Items.Cm.Mem03.Places
import CmVerify.Items.Cm.Mem03.Spots
import CmVerify.Items.Cm.Mem03.Loops
import CmVerify.Items.Cm.Mem03.Consts
import CmVerify.Items.Cm.Mem03.Grids
import CmVerify.Items.Cm.Mem03.Compound
import CmVerify.Items.Cm.Mem03.Far
import CmVerify.Items.Cm.Mem03.Examples
import CmVerify.Spec.Index.Test

/-!
# CM-MEM-03: 添字とポインタの加算に使う整数の型

配列とスライスとポインタの添字と、ポインタの加算と減算に、どの整数の型の値を使っても、値が要素の数として正しく扱われることを確かめる。
符号なしの型の大きい値は負の数にならず、符号付きの型の負の値は手前を指し、64ビットの値の上位のビットは捨てられない。
意味論の定義は `CmVerify/Spec/Index.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-03.md` にある。

方法は、証明と、実行の照合である。

- ポインタを動かして返す関数と、2つのポインタの差を返す関数を、全ての入力について証明し、同じ関数を、実行の照合でも動かす（`Mem03/Moves.lean`）
- 固定長配列の添字（`Mem03/Arrays.lean`）、多次元の固定長配列の添字（`Mem03/Grids.lean`）、スライスの添字と部分スライス（`Mem03/Slices.lean`）、ポインタの添字と加減算（`Mem03/Pointers.lean`）
- 添字の値を置く場所（`Mem03/Places.lean`）、ポインタを置く場所と入れ子のスライス（`Mem03/Spots.lean`）、場所ごとの大きい値（`Mem03/Far.lean`）
- ループの変数の添字と、届きにくい大きい値（`Mem03/Loops.lean`）、定数の添字とコンパイルエラー（`Mem03/Consts.lean`）、複合代入と増減の左辺（`Mem03/Compound.lean`）
- 文書の例と、報告された不具合の再現プログラム（`Mem03/Examples.lean`）

今の `cm` で失敗する形の検査は、同じプログラムの他の検査を巻き込まないように、別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec.Index (IndexTy)

/-- 検査の並びを、`n` 個のまとまりに分ける -/
def split (stem : String) (n : Nat) (cases : List ExecCase) : List Batch :=
  let size := (cases.length + n - 1) / n
  (List.range n).filterMap fun i =>
    let part := (cases.drop (i * size)).take size
    if part.isEmpty then none else some { name := s!"{stem}-{i + 1}", cases := part }

/-- 構造体の固定長配列の部分スライス（今の `cm` で失敗する） -/
def isStructPart (c : ExecCase) : Bool := ["part_array_tri_", "part_array_wide_"].any fun s => c.name.startsWith s

/-- 幾つかの検査をまとめて動かすまとまり -/
def sharedBatches : List Batch :=
  [ { name := "move-small", cases := [Elem.tiny, .short, .int].flatMap moveCases },
    { name := "move-large", cases := [Elem.long, .tri, .wide].flatMap moveCases },
    { name := "array-local", cases := arrayLocalCases },
    { name := "array-long", cases := arrayLongCases },
    { name := "array-place", cases := arrayPlaceCases ++ arrayParamCases },
    { name := "slice-local", cases := sliceLocalCases },
    { name := "ptr-rest", cases := ptrRestCases },
    { name := "kind-array", cases := arrayKindCases ++ ptrKindCases },
    { name := "kind-slice", cases := sliceKindCases },
    { name := "place-put", cases := placePutCases },
    { name := "place-rest", cases := placeRestCases },
    { name := "rows", cases := rowsCases },
    { name := "reach", cases := reachCases },
    { name := "const", cases := constCases },
    { name := "compound", cases := compoundCases ++ loopCases ++ gridLongCases },
    { name := "part-report", cases := (partCases.filter fun c => !isStructPart c) ++ partUnsignedCases ++ reportCases } ] ++
  split "array-spot" 2 arraySpotCases ++
  split "slice-spot" 3 sliceSpotCases ++
  split "ptr-get" 2 ptrGetCases ++
  split "ptr-put-local" 2 (ptrPutCases .local) ++
  split "ptr-put-param" 2 (ptrPutCases .param) ++
  split "place-get" 2 placeGetCases ++
  split "seat" 2 seatCases ++
  split "far" 3 farCases ++
  split "grid" 2 gridCases ++
  split "example" 2 exampleCases

/--
今の `cm` で失敗する形の検査のまとまり（コンパイルエラーを確かめる検査は、枠組みが、検査ごとに別のプログラムにする）。
異常終了する検査は、後の検査が動かなくなるので、1つずつ別のまとまりにする。
-/
def brokenBatches : List Batch :=
  [ { name := "part-struct", cases := partCases.filter isStructPart },
    { name := "call-put", cases := callPutCases },
    { name := "compound-step", cases := compoundStepCases },
    { name := "outside-value", cases := outsideValueCases } ] ++
  outsideCases.map fun c => { name := (c.name.replace "_" "-"), cases := [c] }

/-- コンパイルエラーを確かめる検査と、その対照の検査のまとまり -/
def refusalBatches : List Batch :=
  { name := "refusal-literal", cases := literalRefusalCases } :: split "refusal-const" 2 constRefusalCases

/-- 検査を動かす時間の目安（ソースの文字の数。単独のプログラムになる検査は、コンパイルとリンクの分を足す） -/
def weight (c : ExecCase) : Nat :=
  ((c.decls ++ c.body).map String.length).foldl (· + ·) 0 + (if c.alone then 12000 else 0)

/-- まとまりを動かす時間の目安 -/
def batchWeight (b : Batch) : Nat := (b.cases.map weight).foldl (· + ·) 0

/-- 実行の照合のまとまり（検査は、検査の量と種によらない。並べて動かすときに最後のまとまりを待つ時間を短くするために、時間のかかる順に並べる） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  (sharedBatches ++ brokenBatches ++ refusalBatches).mergeSort fun a b => batchWeight a ≥ batchWeight b

def item : Item :=
  { id := "CM-MEM-03"
    minCases := 3039
    proof := proofs
    exec := batches }

/-- 検査のソース（宣言と本体と、単独のプログラム）の全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body ++ c.whole.toList).flatMap (·.splitOn "\n")

/-- 期待する行の文字列 -/
def expectedText : Line → String
  | .exact s _ => s
  | _ => ""

/-- 宣言する型の名前が、大文字で始まるかどうか -/
def upperTypeName (decl : String) : Bool :=
  ["struct ", "enum ", "interface ", "typedef ", "impl "].all fun kw =>
    !decl.startsWith kw || ((decl.toList.drop kw.length).head?.map Char.isUpper).getD false

/-- コンパイルエラーを確かめる検査が、`error: ` と ` --> ` の両方を照合するかどうか -/
def strictRefusal (c : ExecCase) : Bool :=
  match c.ending with
  | .reject diags => diags.contains "error: " && diags.contains " --> "
  | _ => true

/-- 書いた全ての要素の値が、書く前と違うかどうか（書いた値の数と同じ数の行と、最後の行が出る） -/
def everyWriteShows (c : ExecCase) (values : List Int) : Bool := c.expect.length == values.length + 1

/-- 項目の作り方の確認（検査の並びを作るのに時間がかかるので、1回だけ作って、全てを調べる） -/
def conditions : List (String × Bool) :=
  let groups := batches .quick 1
  let cases := groups.flatMap (·.cases)
  let names := cases.map (·.name)
  let lines := cases.flatMap sourceLines
  let expected := cases.flatMap fun c => c.expect.map expectedText
  let apart := fun (c : ExecCase) => c.alone || (brokenBatches.any fun b => b.cases.any (·.name == c.name))
  [ ("組み合わせの数は、`minCases` と同じである", item.minCases == cases.length + proofs.length),
    ("空のまとまりは無い", groups.all fun b => !b.cases.isEmpty),
    ("まとまりの名前は重ならない", (dedup (groups.map (·.name))).length == groups.length),
    ("検査の名前は重ならない", (dedup names).length == names.length),
    ("検査の名前とソースは、`__` を含まない", (names ++ lines).all fun l => !hasText l "__"),
    ("期待する行は、どれも値が決まっていて、`#` で始まらない",
      expected.all fun s => !s.isEmpty && !s.startsWith "#" && !hasText s undefinedText),
    ("検査が宣言する型の名前は、大文字で始まる", cases.all fun c => c.decls.all upperTypeName),
    ("証明の対象の関数は、どれも実行の照合でも動かす", proofs.all fun p => names.contains p.name),
    ("コンパイルエラーを確かめる検査は、`error: ` と ` --> ` の両方を照合する", cases.all strictRefusal),
    ("今の `cm` で失敗する形の検査は、他の検査と別のプログラムになる",
      cases.all fun c => !(isStructPart c || (["spot_put_call_", "reject_const_", "compound_star_", "compound_arrow_", "outside_"].any
        fun s => c.name.startsWith s)) || apart c),
    ("スライスの範囲の外の要素への増減の検査は、1つずつ別のプログラムになる",
      outsideCases.all fun c => groups.any fun b => b.cases.map (·.name) == [c.name]),
    ("添字の値とポインタを置く全ての場所に、32ビットの符号付きの型に収まらない値の検査がある",
      farPlacePairs.length == Place.all.length * farTypes.length - 1 &&
      (farPlacePairs.all fun (l, t) => names.contains s!"far_place_{l.tag}_{t.name}") &&
      Seat.all.all fun s => farTypes.all fun t => names.contains s!"far_seat_{s.tag}_{t.name}"),
    ("値の変わる式、複合代入、フィールド、定数、ジェネリック関数、ループにも、32ビットの符号付きの型に収まらない値の検査がある",
      farTypes.all fun t =>
        ["self", "param", "step", "compound", "member", "const_local", "const_global", "generic", "loop"].all fun stem =>
          names.contains s!"far_{stem}_{t.name}"),
    ("全ての要素の大きさと整数の型の組に、固定長配列、スライス、ポインタの読み書きの検査がある",
      elemIndexPairs.all fun (e, t) =>
        ["array_get_local", "array_put_local", "slice_get_local", "slice_put_local", "ptr_get_local", "ptr_get_param",
         "ptr_put_index_local", "ptr_put_minus_param", "array_addr", "trip", "add", "sub"].all fun stem =>
          names.contains s!"{stem}_{e.tag}_{t.name}") ]

#guard conditions.all (·.2)

-- 書き込みの検査では、書いた全ての要素の値が、書く前と違う（値の種類の少ない `tiny` は、長い配列でも確かめる）
#guard elemIndexPairs.all fun (e, t) =>
  everyWriteShows (arrayPutCase .local e t) (indexes t (shortLen t)) &&
  Reach.all.all fun r => everyWriteShows (ptrPutCase r .local e t) (r.values t (shortLen t))
#guard [IndexTy.short, .ushort, .long].all fun t =>
  everyWriteShows (arrayPutCase .long .tiny t) (indexes t longLen) &&
  (ptrPutForms .param).all fun r => everyWriteShows (ptrPutCase r .param .tiny t) (r.values t longLen)

end CmVerify.Items.Cm.Mem03
