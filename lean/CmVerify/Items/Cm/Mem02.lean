import CmVerify.Items.Cm.Mem02.Branches
import CmVerify.Items.Cm.Mem02.Elements
import CmVerify.Items.Cm.Mem02.Extras
import CmVerify.Items.Cm.Mem02.Runtime
import CmVerify.Items.Cm.Mem02.Unresolved

/-!
# CM-MEM-02: 固定長配列の読み書き

固定長配列の要素の読み書きが、1次元から3次元まで、次元ごとに大きさの違う配列でも、書いた位置の要素だけを変え、同じ添字で読むと書いた値が読めることを確かめる。
意味論の定義は `CmVerify/Spec/Grid.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-mem-02.md` にある。

方法は、実行の照合だけである（証明の対象は無い）。

- 全ての要素へ、位置から決まる違う値を書いて、全てを読む（`fill_`）
- 1つの要素へ書いて、書く前後の配列の全体と、前後に置いた変数を読む（`poke_`）
- 書いた直後に、同じ添字で読む（`reread_`）
- 初期化子の無い宣言（`zero_`）、全ての要素を書いたリテラル（`literal_`）、要素の数の少ないリテラル（`partial_`）
- 長さと次元数（`len_`、`len_partial_global_`）
- 低い次元の部分配列の取り出し（`sub_`）
- 値渡しの仮引数と戻り値（`param_`、`return_local_`、`return_echo_`、`return_global_`、`at_`、`put_`）
- 大きさの書き方を変えた仮引数、戻り値の型、グローバル変数（`sized_param_`、`sized_return_`、`sized_global_take_`）
- 続けて宣言した2つの配列（`twin_`）、呼び出しをまたぐ `static` 変数（`keep_static_`）、関数から読み書きするグローバル変数（`via_global_`）、構造体の配列の全ての要素のフィールド（`member_all_`）
- 範囲の外の定数の添字と、要素の数の合わない取り出しがコンパイルエラーになること（`reject_index_`、`reject_sub_`）と、その対照（`control_index_`、`control_sub_`）
- 大きさに書いた未定義の名前と、長さの違う配列の引数がコンパイルエラーになること（`reject_size_`）と、その対照（`accept_size_`）、値で受け渡す同じ形の関数の組（`paired_`）（`Mem02/Unresolved.lean`）
- 大きさに実行時の値を書いた形（`reject_size_`、`accept_size_`）（`Mem02/Runtime.lean`）
- 配列リテラルの要素の型（`reject_element_`、`accept_element_`）（`Mem02/Elements.lean`）
- 三項演算子と式形式の `match` の枝に書いた配列リテラル（`branch_`、`undecided_branch_`）（`Mem02/Branches.lean`）
- チュートリアルの例（`example_`）

配列を値で受け渡す関数を持つ検査（`sub_` の一部と、`param_` から `put_`）は、要素の型の組ごとに別のまとまり（別のプログラム）にする。
今の `cm` で、誤った値になるか、コンパイルできない形の検査（`soloCases`）は、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 形の並びを、大きさを数字で書いた形にする -/
def plains (nss : List (List Nat)) : List Shape := nss.map Shape.plain

/-- 多くの検査で使う形（1次元、正方でない2次元、正方でない3次元） -/
def coreShapes : List Shape := plains [[5], [4, 3], [2, 3, 5]]

/-- 1次元の形（長さ1、2、数個、数十、数百） -/
def lineShapes : List Shape := plains [[1], [2], [5], [37], [300]]

/-- 2次元の形 -/
def planeShapes : List Shape := plains [[4, 3], [3, 4], [1, 5], [5, 1], [7, 6]]

/-- 3次元の形 -/
def solidShapes : List Shape := plains [[2, 3, 5], [5, 3, 2], [3, 3, 3], [4, 1, 2]]

/-- 全ての形 -/
def allShapes : List Shape := lineShapes ++ planeShapes ++ solidShapes

/-- 多くの検査で使う形のほかの形 -/
def otherShapes : List Shape := allShapes.filter fun sh => !coreShapes.contains sh

/-- 2つの並びの全ての組 -/
def pairs (xs : List α) (ys : List β) : List (α × β) := xs.flatMap fun x => ys.map fun y => (x, y)

/-- ゼロ値が文書に書かれている要素の型（enumを除く） -/
def zeroElems : List Elem := Elem.all.filter (· != .tone)

/-- 場所ごとの検査に使う、ローカル変数のほかの場所 -/
def otherSpots : List Spot := [.static, .global, .field, .member]

/--
要素の型の組。
配列を値で受け渡す関数を持つ検査は、この組ごとに別のまとまり（別のプログラム）にする。
今の `cm` は、同じ長さの配列を受け渡す同じ形の関数が、64ビットの整数の要素のものと、ポインタで表される要素のもので並ぶと、`-O2` 以上でコンパイルできないので、`string` とポインタを、他の型と分ける。
-/
def elemGroups : List (String × List Elem) :=
  [ ("small", [.tiny, .utiny, .short, .ushort, .bool, .char]),
    ("word", [.int, .uint, .float, .ufloat, .tone]),
    ("wide", [.long, .ulong, .double, .udouble, .record]),
    ("pointer", [.text, .ref]) ]

/-- 検査ごとに別のまとまりにする -/
def solo (cases : List ExecCase) : List Batch := cases.map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- 要素の型の組ごとに別のまとまりにする -/
def byGroup (stem : String) (f : Elem → List ExecCase) : List Batch :=
  elemGroups.filterMap fun (g, es) =>
    let cases := es.flatMap f
    if cases.isEmpty then none else some { name := s!"{stem}-{g}", cases }

/-- 検査の並びを、`n` 個のまとまりに分ける -/
def split (stem : String) (n : Nat) (cases : List ExecCase) : List Batch :=
  let size := (cases.length + n - 1) / n
  (List.range n).filterMap fun i =>
    let part := (cases.drop (i * size)).take size
    if part.isEmpty then none else some { name := s!"{stem}-{i + 1}", cases := part }

/-- 名前が同じ検査を、最初の1つだけにする -/
def uniqueCases (cases : List ExecCase) : List ExecCase :=
  cases.foldl (fun acc c => if acc.any (·.name == c.name) then acc else acc ++ [c]) []

/-- ローカル変数の、全ての要素へ書いて読む検査（ループの変数の添字） -/
def fillLocalLoop : List ExecCase :=
  (pairs Elem.all coreShapes).map (fun (e, sh) => fillCase .local .loop e sh) ++
  (otherShapes.map fun sh => fillCase .local .loop .int sh) ++
  (pairs [Elem.tiny, .short, .long, .record] (plains [[3, 4], [5, 3, 2], [3, 3, 3], [37]])).map (fun (e, sh) => fillCase .local .loop e sh) ++
  ([Elem.tiny, .long, .double, .text].map fun e => fillCase .local .loop e (Shape.plain [300]))

/-- ローカル変数の、全ての要素へ書いて読む検査（定数の添字） -/
def fillLocalConst : List ExecCase :=
  (pairs Elem.all coreShapes).map fun (e, sh) => fillCase .local .const e sh

/-- ローカル変数の、全ての要素へ書いて読む検査（式の添字） -/
def fillLocalExpr : List ExecCase :=
  (pairs Elem.all coreShapes).map fun (e, sh) => fillCase .local .expr e sh

/-- ローカル変数の、全ての要素へ書いて読む検査（書く添字と読む添字の書き方が違うもの） -/
def fillLocalMixed : List ExecCase :=
  (pairs Elem.widths coreShapes).flatMap fun (e, sh) => [fillCase .local .loopConst e sh, fillCase .local .constLoop e sh]

/-- ローカル変数のほかの場所の、全ての要素へ書いて読む検査 -/
def fillSpot (spot : Spot) : List ExecCase :=
  (pairs Elem.all coreShapes).map (fun (e, sh) => fillCase spot .loop e sh) ++
  (pairs Elem.widths coreShapes).map (fun (e, sh) => fillCase spot .const e sh)

/-- ローカル変数の、1つの要素へ書く検査 -/
def pokeLocal : List ExecCase :=
  uniqueCases (
    (pairs Elem.all coreShapes).map (fun (e, sh) => pokeCase .local .var e sh (midIndex sh)) ++
    (pairs Elem.widths coreShapes).flatMap (fun (e, sh) => [firstIndex sh, lastIndex sh].map fun idx => pokeCase .local .lit e sh idx) ++
    (otherShapes.map fun sh => pokeCase .local .var .int sh (lastIndex sh)) ++
    -- 正方でない2次元の配列の、全ての要素
    ((Grid.indices (Shape.plain [4, 3]).sizes).flatMap fun idx =>
      [pokeCase .local .lit .int (Shape.plain [4, 3]) idx, pokeCase .local .var .long (Shape.plain [4, 3]) idx]))

/-- ローカル変数のほかの場所の、1つの要素へ書く検査 -/
def pokeSpot (spot : Spot) : List ExecCase :=
  (pairs Elem.widths coreShapes).map (fun (e, sh) => pokeCase spot .var e sh (midIndex sh)) ++
  (pairs [Elem.int, .long, .record] coreShapes).map (fun (e, sh) => pokeCase spot .lit e sh (lastIndex sh))

/-- ローカル変数の、書いた直後に読む検査 -/
def rereadLocal : List ExecCase :=
  (pairs Elem.all coreShapes).map (fun (e, sh) => rereadCase .local .var e sh (lastIndex sh)) ++
  (pairs Elem.widths coreShapes).map (fun (e, sh) => rereadCase .local .lit e sh (firstIndex sh))

/-- ローカル変数のほかの場所の、書いた直後に読む検査 -/
def rereadSpots : List ExecCase :=
  otherSpots.flatMap fun spot =>
    (pairs Elem.widths coreShapes).map fun (e, sh) => rereadCase spot .var e sh (midIndex sh)

/-- ローカル変数の、初期化子の無い宣言の検査 -/
def zeroLocal : List ExecCase :=
  (pairs zeroElems coreShapes).map (fun (e, sh) => zeroCase .local e sh) ++
  (otherShapes.map fun sh => zeroCase .local .int sh)

/-- `static` 変数とフィールドの、初期化子の無い宣言の検査 -/
def zeroSpot (spot : Spot) : List ExecCase :=
  (pairs zeroElems coreShapes).map fun (e, sh) => zeroCase spot e sh

/-- 長さと次元数の検査 -/
def lenCases : List ExecCase :=
  (pairs Spot.all (pairs [Elem.int, .long, .record, .text] coreShapes)).map (fun (spot, e, sh) => lenCase spot e sh) ++
  (otherShapes.map fun sh => lenCase .local .int sh) ++
  ((Elem.all.filter fun e => ![Elem.int, .long, .record, .text].contains e).map fun e => lenCase .local e (Shape.plain [4, 3]))

/-- 全ての要素を書いたリテラルで初期化する検査 -/
def literalSpot (spot : Spot) : List ExecCase :=
  (pairs Elem.all coreShapes).map (fun (e, sh) => literalCase spot e sh) ++
  ((otherShapes.filter fun sh => sh.count ≤ 42).map fun sh => literalCase spot .int sh)

/-- 形ごとの、リテラルの省き方 -/
def cutsOf (sh : Shape) : List Cut :=
  match sh.nums with
  | [n] => [.outer (n / 2), .outer 1, .empty]
  | [inner, outer] => [.outer (outer - 1), .outer 1, .inner (inner - 1), .inner 1, .empty]
  | [inner, _, outer] => [.outer (outer - 2), .inner (inner - 1), .empty]
  | _ => []

/-- 部分的な初期化に使う要素の型 -/
def partialElems : List Elem := [.tiny, .int, .long, .double, .bool, .text, .record, .ref]

/-- 要素の数の少ないリテラルで初期化する検査 -/
def partialSpot (spot : Spot) : List ExecCase :=
  (pairs partialElems coreShapes).flatMap fun (e, sh) => (cutsOf sh).map fun cut => partialCase spot cut e sh

/-- 部分配列を、型を書いた宣言で取り出す検査（ローカル変数） -/
def subTypedLocal : List ExecCase :=
  Elem.all.flatMap fun e => [
    subCase .typed .local e (Shape.plain [4, 3]) [1],
    subCase .typed .local e (Shape.plain [2, 3, 5]) [3],
    subCase .typed .local e (Shape.plain [2, 3, 5]) [3, 1] ]

/-- 部分配列を、型を書いた宣言で取り出す検査（ローカル変数のほかの場所） -/
def subTypedSpots : List ExecCase :=
  otherSpots.flatMap fun spot => [Elem.int, .long, .record].flatMap fun e => [
    subCase .typed spot e (Shape.plain [4, 3]) [2],
    subCase .typed spot e (Shape.plain [2, 3, 5]) [4, 2] ]

/-- 部分配列を、関数を通して取り出す検査に使う要素の型 -/
def subElems : List Elem := [.tiny, .short, .int, .long, .bool, .double, .text, .record, .ref]

/-- 部分配列を、`auto` の宣言、実引数、戻り値で取り出す検査（要素の型ごと） -/
def subOther (e : Elem) : List ExecCase :=
  if !subElems.contains e then []
  else [Take.auto, .arg, .ret].flatMap fun take => [
    subCase take .local e (Shape.plain [4, 3]) [1],
    subCase take .local e (Shape.plain [2, 3, 5]) [3],
    subCase take .local e (Shape.plain [2, 3, 5]) [3, 1] ]

/-- 配列を値で受け渡す検査（要素の型ごと） -/
def passCases (e : Elem) : List ExecCase :=
  let shapes := if Elem.widths.contains e || e == .text then coreShapes else [Shape.plain [4, 3]]
  shapes.flatMap fun sh => [
    paramCase e sh, returnLocalCase e sh, returnEchoCase e sh, returnGlobalCase e sh, atCase e sh, putCase e sh ]

/-- 名前で引いた、書き方を変えた形の並び -/
def shapesOf (tags : List String) : List Shape := tags.map spelledShape

/-- 大きさの書き方を変えた形の、ローカル変数、`static` 変数、フィールドの検査（要素は、プリミティブ型） -/
def sizedLocal : List ExecCase :=
  (spelledShapes.flatMap fun sh =>
    [Elem.int, .long].flatMap (fun e => [lenCase .local e sh, fillCase .local .loop e sh]) ++
    [Spot.static, .field, .member].flatMap (fun spot => [lenCase spot .int sh, fillCase spot .loop .int sh])) ++
  ((pairs [Elem.tiny, .double, .bool, .text] (shapesOf ["named_4", "named_4x3", "sum_4"])).map fun (e, sh) =>
    fillCase .local .loop e sh) ++
  ((shapesOf ["named_4x3", "sum_4", "sizeof_4x3", "named_2x3x5"]).flatMap fun sh => [
    zeroCase .local .long sh, pokeCase .local .var .int sh (midIndex sh) ]) ++
  [ subCase .typed .local .int (spelledShape "named_4x3") [1],
    subCase .typed .local .long (spelledShape "named_2x3x5") [3],
    subCase .typed .local .long (spelledShape "named_2x3x5") [3, 1] ]

/-- 大きさの書き方を変えた形の、`static` 変数とフィールド（要素は、構造体、enum、ポインタの別名） -/
def sizedUser : List ExecCase :=
  (pairs [Spot.static, .field, .member] (pairs [Elem.record, .tone, .ref] (shapesOf ["named_4", "named_4x3", "sum_4"]))).map
    fun (spot, e, sh) => fillCase spot .loop e sh

/-- 大きさの書き方を変えた形の、ローカル変数（要素は、構造体、enum、ポインタの別名） -/
def sizedUserLocal : List ExecCase :=
  ((shapesOf ["named_4", "plus_3", "sizeof_int_4", "named_4x3"]).map (fillCase .local .loop .record)) ++
  [fillCase .local .loop .tone (spelledShape "named_4"), fillCase .local .loop .ref (spelledShape "named_4")]

/-- 仮引数の大きさの書き方のうち、今の `cm` で、同じ大きさの配列を渡しても誤る形（多次元で、内側の大きさを数字で書いていないもの） -/
def paramBrokenTags : List String := ["named_4x3", "inner_named_4x3", "named_2x3x5", "sum_4x3", "sizeof_4x3"]

/-- 大きさの書き方を変えた形の、仮引数の検査（今の `cm` で一致するもの） -/
def sizedParam : List ExecCase :=
  ((spelledShapes.filter fun sh => !paramBrokenTags.contains sh.tag).map (sizedParamCase .int)) ++
  [sizedParamCase .tiny (spelledShape "named_4"), sizedParamCase .long (spelledShape "sum_4"),
   sizedParamCase .record (spelledShape "named_4")]

/-- 大きさの書き方を変えた形の、仮引数の検査（今の `cm` で誤るもの） -/
def sizedParamBroken : List ExecCase := (shapesOf paramBrokenTags).map (sizedParamCase .int)

/-- 戻り値の型の大きさの書き方のうち、構文解析の段階で数字になるもの -/
def returnFoldedTags : List String := ["plus_3", "paren_6"]

/-- 大きさの書き方を変えた形の、戻り値の型の検査（今の `cm` で一致するもの） -/
def sizedReturn : List ExecCase := (shapesOf returnFoldedTags).map (sizedReturnCase .int)

/-- 大きさを名前だけで書いた形の、戻り値の型の検査 -/
def sizedReturnNamed : List ExecCase := namedShapes.map (sizedReturnCase .int)

/-- 大きさを、構文解析の段階で数字にならない式で書いた形の、戻り値の型の検査 -/
def sizedReturnExpr : List ExecCase :=
  (exprShapes.filter fun sh => !returnFoldedTags.contains sh.tag).map (sizedReturnCase .int)

/-- 大きさを名前だけで書いた形の、グローバル変数の検査（今の `cm` で一致するもの） -/
def sizedGlobal : List ExecCase :=
  ((shapesOf ["named_4", "derived_12", "inner_named_4x3", "outer_named_4x3"]).map (lenCase .global .int)) ++
  ((shapesOf ["named_4", "derived_12", "outer_named_4x3"]).map (fillCase .global .loop .int))

/-- 大きさを名前だけで書いた形の、グローバル変数の検査（今の `cm` で誤るもの） -/
def sizedGlobalBroken : List ExecCase :=
  ((shapesOf ["named_4x3", "named_2x3x5"]).map (lenCase .global .int)) ++
  ((shapesOf ["inner_named_4x3", "named_4x3", "named_2x3x5"]).map (fillCase .global .loop .int)) ++
  ((shapesOf ["named_4", "derived_12", "named_4x3", "outer_named_4x3"]).map (sizedGlobalTakeCase .int)) ++
  [sizedGlobalPartialLenCase .int (spelledShape "named_4")]

/-- 大きさを式で書いた形の、グローバル変数の検査 -/
def sizedGlobalExpr : List ExecCase :=
  exprShapes.flatMap fun sh => [lenCase .global .int sh, fillCase .global .loop .int sh]

/-- 続けて宣言した2つの配列の検査 -/
def twinCases : List ExecCase :=
  (pairs Elem.widths [(Shape.plain [5], Shape.plain [4, 3]), (Shape.plain [4, 3], Shape.plain [2, 3, 5]),
    (Shape.plain [2, 3, 5], Shape.plain [5])]).map fun (e, sh, other) => twinCase e sh other

/-- `static` 変数の配列を持つ関数を3回呼ぶ検査 -/
def keepStaticCases : List ExecCase := (pairs (Elem.widths ++ [.text]) coreShapes).map fun (e, sh) => keepStaticCase e sh

/-- グローバル変数の配列を、関数で読み書きする検査 -/
def viaGlobalCases : List ExecCase := (pairs (Elem.widths ++ [.text]) coreShapes).map fun (e, sh) => viaGlobalCase e sh

/-- 構造体の配列の、全ての要素のフィールドの配列の検査 -/
def memberAllCases : List ExecCase :=
  (pairs (Elem.widths ++ [.text]) (plains [[5], [4, 3]])).map fun (e, sh) => memberAllCase e sh

/-- 幾つかの検査をまとめて動かすまとまり -/
def sharedBatches : List Batch :=
  [ { name := "fill-local-loop", cases := fillLocalLoop },
    { name := "fill-local-const", cases := fillLocalConst },
    { name := "fill-local-expr", cases := fillLocalExpr },
    { name := "fill-local-mixed", cases := fillLocalMixed },
    { name := "fill-static", cases := fillSpot .static },
    { name := "fill-field", cases := fillSpot .field },
    { name := "fill-member", cases := fillSpot .member },
    { name := "poke-static", cases := pokeSpot .static },
    { name := "poke-global", cases := pokeSpot .global },
    { name := "poke-field", cases := pokeSpot .field },
    { name := "poke-member", cases := pokeSpot .member },
    { name := "reread-local", cases := rereadLocal },
    { name := "reread-spots", cases := rereadSpots },
    { name := "zero-local", cases := zeroLocal },
    { name := "zero-static", cases := zeroSpot .static },
    { name := "zero-field", cases := zeroSpot .field },
    { name := "zero-member", cases := zeroSpot .member },
    { name := "len", cases := lenCases },
    { name := "literal-local", cases := literalSpot .local },
    { name := "literal-static", cases := literalSpot .static },
    { name := "literal-global", cases := literalSpot .global },
    { name := "partial-local", cases := partialSpot .local },
    { name := "partial-static", cases := partialSpot .static },
    { name := "partial-global", cases := partialSpot .global },
    { name := "sub-typed-spots", cases := subTypedSpots },
    { name := "sized-local", cases := sizedLocal },
    { name := "sized-user", cases := sizedUser },
    { name := "sized-param", cases := sizedParam },
    { name := "sized-return", cases := sizedReturn },
    { name := "sized-global", cases := sizedGlobal },
    { name := "twin", cases := twinCases },
    { name := "keep-static", cases := keepStaticCases },
    { name := "via-global", cases := viaGlobalCases },
    { name := "member-all", cases := memberAllCases },
    { name := "control", cases := controlCases },
    { name := "example", cases := exampleCases ++ [examplePartialCase, aliasLiteralSame] } ] ++
  split "fill-global" 2 (fillSpot .global) ++
  split "poke-local" 2 pokeLocal ++
  split "sub-typed-local" 3 subTypedLocal ++
  byGroup "sub" subOther ++
  byGroup "pass" passCases

/-- 検査ごとに別のまとまりにする検査（今の `cm` で失敗するもの） -/
def soloCases : List ExecCase :=
  sizedParamBroken ++ sizedReturnNamed ++ sizedReturnExpr ++ sizedGlobalBroken ++ sizedGlobalExpr ++ sizedUserLocal ++
  [exampleConstGlobalCase] ++ aliasLiteralBroken

/-- まとまりのソースの量（宣言と本体の文字の数） -/
def batchSize (b : Batch) : Nat :=
  (b.cases.map fun c => ((c.decls ++ c.body).map String.length).foldl (· + ·) 0).foldl (· + ·) 0

/-- 実行の照合のまとまり（検査は、検査の量と種によらない。同時に動かすまとまりの大きさを揃えるために、大きい順に並べる） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  (sharedBatches.mergeSort fun a b => batchSize a ≥ batchSize b) ++ solo (soloCases ++ pairedCases) ++
  [ { name := "reject-line", cases := rejectLineCases },
    { name := "reject-grid", cases := rejectGridCases },
    { name := "reject-sub", cases := rejectSubCases },
    { name := "reject-size", cases := unresolvedCases ++ resolvedCases } ] ++
  runtimeBatches ++ elementBatches ++ halfBatches

def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- `LEVEL=quick` の、1つの最適化レベルでの組み合わせの数 -/
def quickCount : Nat := allCases.length

def item : Item :=
  { id := "CM-MEM-02"
    minCases := 2793
    proof := []
    exec := batches }

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 検査が1つだけのまとまりに入っている検査の名前 -/
def aloneNames : List String :=
  ((batches .quick 1).filter fun b => b.cases.length == 1).flatMap fun b => b.cases.map (·.name)

-- 組み合わせの数は、`minCases` と同じである
#guard item.minCases == quickCount
-- 証明の対象は無い
#guard item.proof.isEmpty
-- 空のまとまりは無い
#guard (batches .quick 1).all fun b => !b.cases.isEmpty
-- まとまりの名前は重ならない
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 検査の名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
-- 検査のソースと名前は、`__` を含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "__"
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
-- 今の `cm` で失敗する形の検査は、検査ごとに別のまとまりである
#guard (soloCases ++ pairedCases).all fun c => aloneNames.contains c.name
#guard soloCases.length == 5 + 6 + 7 + 10 + 18 + 6 + 1 + 3
-- 仮引数、戻り値の型、グローバル変数の大きさの書き方は、全ての書き方を検査している
#guard spelledShapes.all fun sh =>
  allCases.any (·.name == s!"sized_param_int_{sh.tag}") && allCases.any (·.name == s!"sized_return_int_{sh.tag}") &&
  allCases.any (·.name == s!"len_global_int_{sh.tag}") && allCases.any (·.name == s!"fill_loop_global_int_{sh.tag}")
#guard (shapesOf (paramBrokenTags ++ returnFoldedTags)).all (·.tag != "")
-- 要素の型は、どれか1つの組に入っている
#guard Elem.all.all fun e => (elemGroups.filter fun (_, es) => es.contains e).length == 1
-- コンパイルエラーを確かめる検査は、`error: ` と ` --> ` の両方を照合する
#guard (rejectLineCases ++ rejectGridCases ++ rejectSubCases ++ unresolvedCases).all fun c =>
  match c.ending with
  | .reject diags => diags.contains "error: " && diags.contains " --> "
  | _ => false
-- 全ての要素の型と、多くの検査で使う形の全ての組に、ローカル変数の全ての要素へ書いて読む検査がある
#guard Elem.all.all fun e => coreShapes.all fun sh => allCases.any (·.name == s!"fill_loop_local_{e.tag}_{sh.tag}")

end CmVerify.Items.Cm.Mem02
