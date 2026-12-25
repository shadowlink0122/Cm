import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、`Eq` を実装していない入れ子の構造体の中の、配列とスライスの検査

`Eq` を導出した構造体が、`Eq` を実装していない構造体をフィールドに持ち、その中に固定長の配列かスライスのフィールドがある形を確かめる。

```
struct Carrier_int_slice { int[] items; int n; }
struct Keeper_int_slice with Eq { Carrier_int_slice inner; int k; }
```

- `with-keyword.md` は「ネストした構造体フィールドは再帰的に比較されます」と書いているので、中の配列とスライスも、直接のフィールドと同じ規則で比べるものとして、期待値を決める
  - 固定長の配列は、対応する位置の要素が全て等しいときに等しい
  - スライスは、長さが同じで、対応する位置の要素が全て等しいときに等しい
  - `string` の要素は、内容で比べる
- 中に置く並びは、`int` のスライス、`int` の固定長の配列、`string` の固定長の配列、`string` のスライスである
- `string` を含む並びは、左の値をリテラルから、右の値を実行時の連結から作る検査も足す
- `string` のスライスで、左右の作り方を変える検査は、2つに分ける
  - 文字列の実体の場所を比べても同じ結果になる組（内容の違う組と、空のスライスどうしの組）
  - 文字列の実体の場所を比べると違う結果になる組（別々に作った、同じ内容の、空でないスライスどうしの組）
- 直接のフィールドに置いた配列とスライスは、`Derived.lean` の検査で確かめる
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 中に並びを持つ、`Eq` を実装していない構造体の名前 -/
def carrierTy (e : Kind) : String := s!"Carrier_{e.name}"

/-- 外側の、`Eq` を導出した構造体の名前 -/
def keeperTy (e : Kind) : String := s!"Keeper_{e.name}"

/--
並びの種類 `e` の値を、`Eq` を実装していない構造体に入れ、それを、`Eq` を導出した構造体に入れた値の種類。

並びのほかのフィールドは、どの値でも同じにする（値の違いは、並びの違いだけになる）。
-/
def keeperKind (e : Kind) : Kind :=
  let wrap : Source → Source := fun src =>
    { tables := src.tables
      value := fun i => s!"{keeperTy e}\{inner: {carrierTy e}\{items: {src.value i}, n: 1}, k: 2}" }
  { name := keeperTy e
    ty := keeperTy e
    decls := e.decls ++ [
      s!"struct {carrierTy e} \{ {e.ty} items; int n; }",
      s!"struct {keeperTy e} with Eq \{ {carrierTy e} inner; int k; }" ]
    atoms := e.atoms.map fun v => Equal.Value.record .derived [.record .plain [v, .int 32 1], .int 32 2]
    labels := e.labels.map fun v => s!"\{inner: \{items: {v}, n: 1}, k: 2}"
    src := wrap e.src
    alt := e.alt.map wrap }

/--
並びの種類 `e` を中に持つ値の、番号の組を順に比べる検査。

`mixed` が真のときは、左の値をリテラルから、右の値を実行時の連結から作る（`string` を含む並びだけ）。
-/
def keeperCase (name : String) (e : Kind) (rel : Rel) (mixed : Bool) (ps : List (Nat × Nat)) : ExecCase :=
  let k := keeperKind e
  { name
    decls := k.decls ++ dedup [atomMakerDecl k false, atomMakerDecl k mixed] ++ [atomFnDecl k rel]
    body := pairBody k.ty (atomMaker k false) (atomMaker k mixed) (atomFn k rel) rel ps
    expect := ps.map fun (i, j) =>
      resultLine (rel.eval (k.atom i) (k.atom j)) 3 s!"{k.label i} {rel.symbol} {k.label j}" }

/-- 中に置く `int` のスライス -/
def innerIntSlice : Kind := sliceKind (intKind .int)

/-- 中に置く `int` の固定長の配列 -/
def innerIntArray : Kind := arrayKind (intKind .int) 3

/-- 中に置く `string` の固定長の配列 -/
def innerTextArray : Kind := arrayKind textKind 2

/-- 中に置く `string` のスライス -/
def innerTextSlice : Kind := sliceKind textKind

/-- 同じ番号どうしの組のうち、空でないスライスの組（別々に作ると、内容は同じで、文字列の実体の場所が違う） -/
def sameFilledPairs : List (Nat × Nat) :=
  (allPairs 6).filter fun (i, j) => i == j && !(sliceParts.getD i []).isEmpty

/-- それ以外の組（番号の違う組と、空のスライスどうしの組） -/
def placeFreePairs : List (Nat × Nat) := (allPairs 6).filter fun p => !sameFilledPairs.contains p

/-- `Eq` を実装していない入れ子の構造体の中の、配列とスライスの検査（文字列の実体の場所を比べても、同じ結果になるもの） -/
def plainSeqCases : List ExecCase :=
  Rel.all.flatMap fun rel => [
    keeperCase s!"plain_seq_{rel.name}_int_slice" innerIntSlice rel false (allPairs 6),
    keeperCase s!"plain_seq_{rel.name}_int_x3" innerIntArray rel false (allPairs 6),
    keeperCase s!"plain_seq_{rel.name}_string_x2" innerTextArray rel false (allPairs 6),
    keeperCase s!"plain_seq_{rel.name}_string_x2_mixed" innerTextArray rel true (allPairs 6),
    keeperCase s!"plain_seq_{rel.name}_string_slice" innerTextSlice rel false (allPairs 6),
    keeperCase s!"plain_seq_{rel.name}_string_slice_apart" innerTextSlice rel true placeFreePairs ]

/-- 別々に作った、同じ内容の、空でない `string` のスライスを中に持つ値どうしの検査 -/
def plainSeqSameCases : List ExecCase :=
  Rel.all.map fun rel =>
    keeperCase s!"plain_seq_{rel.name}_string_slice_same" innerTextSlice rel true sameFilledPairs

-- 生成する宣言の形
#guard (keeperKind innerIntSlice).decls.drop 1 == [
  "struct Carrier_int_slice { int[] items; int n; }",
  "struct Keeper_int_slice with Eq { Carrier_int_slice inner; int k; }" ]
#guard (keeperKind innerTextArray).decls == [
  "struct Carrier_string_x2 { string[2] items; int n; }",
  "struct Keeper_string_x2 with Eq { Carrier_string_x2 inner; int k; }" ]
#guard (keeperKind innerIntSlice).src.value "n" ==
  "Keeper_int_slice{inner: Carrier_int_slice{items: slice_int(n), n: 1}, k: 2}"
#guard (keeperKind innerTextSlice).altOr.value "n" ==
  "Keeper_string_slice{inner: Carrier_string_slice{items: slice_string_joined(n), n: 1}, k: 2}"
#guard (keeperKind innerIntArray).src.value "n" ==
  "Keeper_int_x3{inner: Carrier_int_x3{items: [atoms[parts[n * 3 + 0]], atoms[parts[n * 3 + 1]], atoms[parts[n * 3 + 2]]], n: 1}, k: 2}"
#guard (keeperCase "c" innerTextSlice .eq true sameFilledPairs).body == [
  "int[5] ls = [0, 1, 2, 4, 5];",
  "int[5] rs = [0, 1, 2, 4, 5];",
  "for (int p = 0; p < 5; p++) {",
  "    Keeper_string_slice x = make_Keeper_string_slice(ls[p]);",
  "    Keeper_string_slice y = make_Keeper_string_slice_joined(rs[p]);",
  "    Keeper_string_slice[2] box = [x, y];",
  "    println(\"{eq_Keeper_string_slice(x, y)} {x == y} {box[0] == box[1]}\");",
  "}" ]
-- 組の分け方
#guard sameFilledPairs == [(0, 0), (1, 1), (2, 2), (4, 4), (5, 5)]
#guard placeFreePairs.length == 31 && placeFreePairs.contains (3, 3)
-- どの種類でも、6つの値は互いに違う（同じ番号どうしだけが等しい）
#guard [innerIntSlice, innerIntArray, innerTextArray, innerTextSlice].all fun e =>
  (allPairs 6).all fun (i, j) =>
    let r := Equal.eq ((keeperKind e).atom i) ((keeperKind e).atom j)
    !r.unspec && r.val == (i == j)
-- 分けた組は、どれも等しい（期待する行は、`==` が `true`、`!=` が `false` である）
#guard plainSeqSameCases.map (fun c => c.expect.map (·.text)) ==
  [List.replicate 5 "true true true", List.replicate 5 "false false false"]
-- まとめた組のうち、等しいのは、空のスライスどうしの組だけである（要素が無いので、文字列の実体の場所に左右されない）
#guard placeFreePairs.all fun (i, j) =>
  (Equal.eq ((keeperKind innerTextSlice).atom i) ((keeperKind innerTextSlice).atom j)).val == (i == 3 && j == 3)
#guard plainSeqCases.length == 12 && plainSeqSameCases.length == 2

end CmVerify.Items.Cm.Op14
