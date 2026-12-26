import CmVerify.Spec.Layout

/-!
# `Spec/Layout.lean` の定義の確認

`Spec/Layout.lean` の定義を、ビルドのときに次の方法で確かめる。

- 文書に書かれた値（`docs/tutorials/ja/basics/variables.md` の「型のサイズ」の表と例、`docs/design/CANONICAL_SPEC.md` の10.17節の例、`docs/architecture/codegen/pointers-ffi/pointers.md` の `Node`、`docs/tutorials/ja/types/structs.md` の `Point`）
- 規則から手で決まる例（幅の違うフィールドを持つ構造体、入れ子の構造体、固定長配列）
- 入れ子の構造体のフィールドと、固定長配列の要素をたどった先の位置（`offsetAt`）
- 結果を規定しない型
- プリミティブを3個まで並べた全ての構造体についての性質（フィールドが重ならない、位置がアライメントの倍数である、など）
- 証明で使う形（型を表す値に `sizeOf` と `alignOf` を当てた式）を、`simp only [cm_spec]` が数まで計算できること
-/

namespace CmVerify.Spec.Layout.Test

open CmVerify.Spec

/-- `tiny` -/
def tiny : Ty := .prim .tiny
/-- `short` -/
def short : Ty := .prim .short
/-- `int` -/
def int : Ty := .prim .int
/-- `long` -/
def long : Ty := .prim .long
/-- `char` -/
def char : Ty := .prim .char

/-- プリミティブの大きさ -/
def primSize (p : Prim) : Option Nat := Layout.sizeOf (.prim p)

-- 「型のサイズ」の表（ビット数を8で割った値）
#guard primSize .tiny == some 1 && primSize .utiny == some 1
#guard primSize .short == some 2 && primSize .ushort == some 2
#guard primSize .int == some 4 && primSize .uint == some 4
#guard primSize .long == some 8 && primSize .ulong == some 8
#guard primSize .float == some 4 && primSize .double == some 8
#guard primSize .ufloat == some 4 && primSize .udouble == some 8
#guard primSize .bool == some 1 && primSize .char == some 1
-- `isize` と `usize` は `i64` である（`mir-to-llvm.md` の表）
#guard primSize .isize == some 8 && primSize .usize == some 8
-- プリミティブのアライメントは、大きさと同じである
#guard Prim.all.all fun p => Layout.alignOf (.prim p) == primSize p
-- 全てのプリミティブが `Prim.all` に1回ずつ入っている
#guard Prim.all.length == 16 && (Prim.all.map (·.name)).eraseDups.length == 16

-- ポインタ、関数ポインタ、`string`、スライスは8バイトである（「64bitのターゲットで8バイト」）
#guard [Ty.pointer, .function, .text, .slice].all fun t => Layout.sizeOf t == some 8 && Layout.alignOf t == some 8
-- インターフェース値はポインタ2個分である
#guard Layout.sizeOf .interface == some 16 && Layout.alignOf .interface == some 8
-- 整数のリテラル型は `int` と同じ配置、文字列のリテラル型は `string` と同じ配置で表す
#guard Layout.sizeOf (.struct [tiny, int, tiny]) == some 12 && Layout.sizeOf (.struct [tiny, .text, tiny]) == some 24

-- 「型のサイズ」の例の `struct Pair { long a; long b; }`
def pair : Ty := .struct [long, long]
-- `enum Color { Red, Green, Blue }` は4
#guard Layout.sizeOf .plainEnum == some 4 && Layout.alignOf .plainEnum == some 4
-- `enum Shape { Circle(int), Rect(long) }` は12（「タグ4 + ペイロード8」）で、`__alignof__(Shape)` は4
#guard Layout.sizeOf (.tagged [int, long]) == some 12 && Layout.alignOf (.tagged [int, long]) == some 4
-- `enum Slot { Empty, Full(Pair) }` は20（「タグ4 + ペイロード16」）
#guard Layout.sizeOf (.tagged [pair]) == some 20 && Layout.alignOf (.tagged [pair]) == some 4
-- `typedef IntOrChar = int | char;` は12（「タグ4 + 8へ切り上げたペイロード」）
#guard Layout.sizeOf (.tagged [int, char]) == some 12 && Layout.alignOf (.tagged [int, char]) == some 4

-- 10.17節の例: `enum E { A(int), B }` と `typedef IL = int | long;` は12
#guard Layout.sizeOf (.tagged [int]) == some 12
#guard Layout.sizeOf (.tagged [int, long]) == some 12
-- 10.17節: 最大のペイロードが12バイトなら16、16バイトなら20
#guard Layout.sizeOf (.tagged [.struct [int, int, int]]) == some 16
#guard Layout.sizeOf (.tagged [.struct [int, int, int, int]]) == some 20
-- 最大のペイロードで決まる（変種の順によらない）
#guard Layout.sizeOf (.tagged [tiny, pair, int]) == some 20 && Layout.sizeOf (.tagged [pair, tiny]) == some 20

-- `pointers.md` の `struct Node { int value; Node* next; }` は「パディング込みで16バイト」
#guard Layout.sizeOf (.struct [int, .pointer]) == some 16
#guard Layout.offsets [int, .pointer] == some [0, 8]
-- `structs.md` の `struct Point { int x; int y; }` は「合計: 8 bytes」
#guard Layout.sizeOf (.struct [int, int]) == some 8 && Layout.alignOf (.struct [int, int]) == some 4

-- 規則から手で決まる例: `struct Mixed { tiny a; int b; tiny c; }`
def mixed : Ty := .struct [tiny, int, tiny]
#guard Layout.sizeOf mixed == some 12 && Layout.alignOf mixed == some 4
#guard Layout.offsets [tiny, int, tiny] == some [0, 4, 8]
-- 同じフィールドを、幅の大きい順に並べると、詰め物が減る
#guard Layout.sizeOf (.struct [int, tiny, tiny]) == some 8 && Layout.offsets [int, tiny, tiny] == some [0, 4, 5]
-- `struct Inner { tiny t; long l; }` と、それをフィールドに持つ `struct Outer { tiny h; Inner i; short s; }`
def inner : Ty := .struct [tiny, long]
def outer : Ty := .struct [tiny, inner, short]
#guard Layout.sizeOf inner == some 16 && Layout.alignOf inner == some 8
#guard Layout.sizeOf outer == some 32 && Layout.alignOf outer == some 8
#guard Layout.offsets [tiny, inner, short] == some [0, 8, 24]
#guard Layout.offsetOf [tiny, inner, short] 1 == some 8 && Layout.offsetOf [tiny, inner, short] 2 == some 24
#guard Layout.offsetOf [tiny, inner, short] 3 == none
-- 3段の入れ子
#guard Layout.sizeOf (.struct [tiny, outer, tiny]) == some 48 && Layout.offsets [tiny, outer, tiny] == some [0, 8, 40]
-- フィールドが1つの構造体は、フィールドと同じ大きさである
#guard Prim.all.all fun p => Layout.sizeOf (.struct [.prim p]) == primSize p
-- `bool` と `char` だけの構造体には、詰め物が無い
#guard Layout.sizeOf (.struct [.prim .bool, char, .prim .bool]) == some 3
-- ポインタ、`string`、スライス、インターフェース値、enumのフィールド
#guard Layout.sizeOf (.struct [tiny, .text, tiny]) == some 24
#guard Layout.sizeOf (.struct [tiny, .slice, tiny]) == some 24 && Layout.alignOf (.struct [tiny, .slice, tiny]) == some 8
#guard Layout.sizeOf (.struct [tiny, .interface, tiny]) == some 32 && Layout.offsets [tiny, .interface, tiny] == some [0, 8, 24]
#guard Layout.sizeOf (.struct [tiny, .plainEnum, tiny]) == some 12
#guard Layout.sizeOf (.struct [tiny, .tagged [int, long], long]) == some 24
#guard Layout.offsets [tiny, .tagged [int, long], long] == some [0, 4, 16]

-- 固定長配列は、要素の大きさに要素の数を掛けた大きさで、アライメントは要素と同じである
#guard Layout.sizeOf (.array int 3) == some 12 && Layout.alignOf (.array int 3) == some 4
#guard Layout.sizeOf (.array tiny 5) == some 5 && Layout.alignOf (.array tiny 5) == some 1
-- `int[4][3]` は「`int[4]` が3個」
#guard Layout.sizeOf (.array (.array int 4) 3) == some 48
-- 構造体の配列（要素の間隔は、詰め物を含む構造体の大きさ）
#guard Layout.sizeOf (.array mixed 4) == some 48 && Layout.alignOf (.array mixed 4) == some 4
-- 配列のフィールド
#guard Layout.sizeOf (.struct [tiny, .array int 3, tiny]) == some 20 && Layout.offsets [tiny, .array int 3, tiny] == some [0, 4, 16]

-- 入れ子のフィールドの位置は、外側での位置に、内側での位置を足した値である
#guard Layout.offsetAt outer [] == some 0
#guard Layout.offsetAt outer [1] == some 8 && Layout.offsetAt outer [1, 0] == some 8 && Layout.offsetAt outer [1, 1] == some 16
#guard Layout.offsetAt outer [2] == some 24
-- 3段の入れ子（`struct Deep { tiny d; Outer o; tiny e; }` の `o.i.l` は、8 + 8 + 8）
#guard Layout.offsetAt (.struct [tiny, outer, tiny]) [1, 1, 1] == some 24
#guard Layout.offsetAt (.struct [tiny, outer, tiny]) [1, 2] == some 32 && Layout.offsetAt (.struct [tiny, outer, tiny]) [2] == some 40
-- 固定長配列の要素は、要素の大きさの間隔で並ぶ
#guard Layout.offsetAt (.array int 3) [2] == some 8 && Layout.offsetAt (.array mixed 4) [3, 1] == some 40
#guard Layout.offsetAt (.struct [tiny, .array int 3, tiny]) [1, 2] == some 12
#guard Layout.offsetAt (.array (.array int 4) 3) [2, 3] == some 44
-- 範囲の外の番号と、たどれない型は `none`
#guard Layout.offsetAt outer [3] == none && Layout.offsetAt (.array int 3) [3] == none
#guard Layout.offsetAt int [0] == none && Layout.offsetAt outer [0, 0] == none
#guard Layout.offsetAt (.struct [int, .unspecified]) [0] == none

-- 結果を規定しない型
#guard Layout.sizeOf .unspecified == none && Layout.alignOf .unspecified == none
#guard Layout.sizeOf (.struct []) == none && Layout.alignOf (.struct []) == none
#guard Layout.sizeOf (.array int 0) == none && Layout.alignOf (.array int 0) == none
-- `4 + N` が4の倍数にならないペイロード（9バイト）は規定しないが、アライメントは4である
#guard Layout.sizeOf (.tagged [.array tiny 9]) == none && Layout.alignOf (.tagged [.array tiny 9]) == some 4
-- 規定しない型を、フィールド、要素、ペイロードに持つ型
#guard Layout.sizeOf (.struct [int, .unspecified]) == none && Layout.offsets [int, .unspecified] == none
#guard Layout.sizeOf (.array .unspecified 2) == none && Layout.sizeOf (.tagged [int, .unspecified]) == none
#guard Layout.offsetOf [int, .unspecified] 0 == none

/-- 構造体のフィールドに使う型（プリミティブと、幾つかの型） -/
def fieldTys : List Ty :=
  Prim.all.map .prim ++ [.pointer, .text, .interface, .plainEnum, .tagged [int, long], mixed, inner, .array int 3]

/-- フィールドを3個まで並べた、全ての並び -/
def fieldLists : List (List Ty) :=
  fieldTys.map (fun a => [a]) ++
  fieldTys.flatMap (fun a => fieldTys.map fun b => [a, b]) ++
  fieldTys.flatMap (fun a => fieldTys.flatMap fun b => fieldTys.map fun c => [a, b, c])

/-- 構造体の配置が、規則の性質を全て満たすかどうか -/
def wellPlaced (fields : List Ty) : Bool :=
  match Layout.sizeOf (.struct fields), Layout.alignOf (.struct fields), Layout.offsets fields,
    fields.mapM Layout.sizeOf, fields.mapM Layout.alignOf with
  | some size, some al, some offs, some sizes, some aligns =>
    let spans := offs.zip sizes
    -- 位置は、フィールドの数だけある
    offs.length == fields.length &&
    -- 最初のフィールドは、先頭に置く
    offs.head? == some 0 &&
    -- それぞれの位置は、フィールドのアライメントの倍数である
    (offs.zip aligns).all (fun (o, a) => o % a == 0) &&
    -- フィールドは、宣言の順に、重ならずに並ぶ
    (spans.zip (offs.drop 1)).all (fun ((o, s), next) => o + s ≤ next) &&
    -- 構造体のアライメントは、フィールドのアライメントの最大である
    aligns.all (· ≤ al) && aligns.contains al &&
    -- 大きさは、アライメントの倍数で、最後のフィールドの終わりから、アライメントより小さい詰め物しか足さない
    size % al == 0 &&
    (match spans.getLast? with
     | some (o, s) => o + s ≤ size && size < o + s + al
     | none => false) &&
    -- 詰め物は、次のフィールドのアライメントより小さい
    ((spans.zip (offs.drop 1)).zip (aligns.drop 1)).all (fun (((o, s), next), a) => next < o + s + a)
  | _, _, _, _, _ => false

#guard fieldLists.length == 24 + 24 * 24 + 24 * 24 * 24
#guard fieldLists.all wellPlaced
-- 1段だけたどると、`offsetOf` と同じである
#guard fieldLists.all fun fs => (List.range fs.length).all fun i => Layout.offsetAt (.struct fs) [i] == Layout.offsetOf fs i
-- 同じ幅のフィールドだけの構造体には、詰め物が無い
#guard Prim.all.all fun p => [1, 2, 3, 4].all fun n =>
  Layout.sizeOf (.struct (List.replicate n (.prim p))) == (primSize p).map (· * n)
-- 構造体を固定長配列にしても、要素の間隔は構造体の大きさである
#guard fieldLists.all fun fs =>
  Layout.sizeOf (.array (.struct fs) 3) == (Layout.sizeOf (.struct fs)).map (· * 3)

-- 型を表すLeanの式
#guard mixed.term ==
  "(Spec.Layout.Ty.struct [(Spec.Layout.Ty.prim Spec.Layout.Prim.tiny), (Spec.Layout.Ty.prim Spec.Layout.Prim.int), (Spec.Layout.Ty.prim Spec.Layout.Prim.tiny)])"
#guard (Ty.array (.tagged [.pointer]) 2).term ==
  "(Spec.Layout.Ty.array (Spec.Layout.Ty.tagged [Spec.Layout.Ty.pointer]) 2)"
#guard (Ty.struct []).term == "(Spec.Layout.Ty.struct [])"
-- プリミティブの名前は、構成子の名前と同じである（`Ty.term` が、名前から構成子を書く）
#guard (Ty.prim .udouble).term == "(Spec.Layout.Ty.prim Spec.Layout.Prim.udouble)"

-- 証明で使う形を、`simp only [cm_spec]` が数まで計算できること
example : Layout.word 64 (Layout.sizeOf (Layout.Ty.struct [(Layout.Ty.prim Layout.Prim.tiny),
    (Layout.Ty.prim Layout.Prim.int), (Layout.Ty.prim Layout.Prim.tiny)])) = 12#64 := by
  simp only [cm_spec]
example : Layout.word 32 (Layout.alignOf (Layout.Ty.struct [(Layout.Ty.prim Layout.Prim.tiny),
    (Layout.Ty.struct [(Layout.Ty.prim Layout.Prim.tiny), (Layout.Ty.prim Layout.Prim.long)]),
    (Layout.Ty.prim Layout.Prim.short)])) = 8#32 := by
  simp only [cm_spec]
example : Layout.word 64 (Layout.sizeOf (Layout.Ty.array (Layout.Ty.array (Layout.Ty.prim Layout.Prim.int) 4) 3)) = 48#64 := by
  simp only [cm_spec]
example : Layout.word 64 (Layout.sizeOf (Layout.Ty.tagged [(Layout.Ty.struct [(Layout.Ty.prim Layout.Prim.long),
    (Layout.Ty.prim Layout.Prim.long)])])) = 20#64 := by
  simp only [cm_spec]
example : Layout.word 64 (Layout.alignOf (Layout.Ty.tagged [(Layout.Ty.prim Layout.Prim.int),
    (Layout.Ty.prim Layout.Prim.char)])) = 4#64 := by
  simp only [cm_spec]
example : Layout.word 64 (Layout.sizeOf (Layout.Ty.struct [Layout.Ty.text, Layout.Ty.interface, Layout.Ty.slice,
    Layout.Ty.plainEnum, Layout.Ty.pointer, Layout.Ty.function])) = 56#64 := by
  simp only [cm_spec]
example : Layout.offsets [(Layout.Ty.prim Layout.Prim.tiny),
    (Layout.Ty.struct [(Layout.Ty.prim Layout.Prim.tiny), (Layout.Ty.prim Layout.Prim.long)]),
    (Layout.Ty.prim Layout.Prim.short)] = some [0, 8, 24] := by
  simp only [cm_spec]

end CmVerify.Spec.Layout.Test
