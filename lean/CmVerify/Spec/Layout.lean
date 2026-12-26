import CmVerify.Attr

/-!
# 型の大きさ、アライメント、フィールドの位置の意味論

型から、`__sizeof__` と `__alignof__` が返す値と、構造体のフィールドの位置を求める。
文書が定めている規則だけを書き、文書が値を定めていない型は、結果を規定しない（`none`）。
対象は、ポインタが64ビットのターゲット（nativeバックエンドのmacOS arm64とLinux x86_64）である。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/variables.md` の「型のサイズ」
  - 表: `tiny` と `utiny` は8bit、`short` と `ushort` は16bit、`int` と `uint` は32bit、`long` と `ulong` は64bit、`float` と `ufloat` は32bit、`double` と `udouble` は64bit、`bool` と `char` は8bit
  - 「型のバイト数は `__sizeof__(型)`、アライメントは `__alignof__(型)` で取得できます。」
  - 「ペイロード無しのenumは `int` と同じ4バイトです」
  - 「ペイロード付きのenumとtypedefユニオンは、4バイトのタグの後ろに、最大のペイロードを最低8バイトへ切り上げた領域が続きます」
  - 「アライメントはどちらも4です」
  - 例: `enum Color { Red, Green, Blue }` は4、`enum Shape { Circle(int), Rect(long) }` は12、`enum Slot { Empty, Full(Pair) }`（`Pair` は `long` が2つ）は20、`typedef IntOrChar = int | char;` は12、`__alignof__(Shape)` は4
- `docs/design/CANONICAL_SPEC.md` の10.17節
  - ペイロード無しのenumは、`__sizeof__` が `4`、`__alignof__` が `4`
  - ペイロード付きenumとtypedefユニオンは、`__sizeof__` が `4 + N`、`__alignof__` が `4`
  - 「レイアウトは`{i32 tag, [N x i8] payload}`であり、`N`は最大のペイロードのサイズを最低8へ切り上げた値である」
  - 「コード生成の実レイアウトと一致し、全バックエンドで共通」
  - 「ジェネリックenumの具体化（`Option<T>`など）には、この規則を適用しない。」
- `docs/architecture/codegen-native/mir-to-llvm.md` の「型マッピング」の表
  - `bool`、`tiny`、`utiny`、`char` は `i8`、`short` と `ushort` は `i16`、`int` と `uint` は `i32`、`long`、`ulong`、`isize`、`usize` は `i64`
  - `string`、`cstring`、ポインタは `ptr`、スライスは `ptr`（ランタイムのヘッダへのポインタ）、固定長配列は `[N x elem]`
- `docs/architecture/codegen/structs/struct-decl-access.md`
  - 「フィールドは宣言順のままLLVM型の要素順に並ぶ」
  - 「ネストした構造体はポインタではなく`%Point`そのものが埋め込まれる」
  - 「パディングと合計サイズの計算はLLVM DataLayoutに一本化されている」
  - 「ジェネリック構造体は使用された型引数の組ごとに単相化され」、型引数を入れたフィールドの並びの型になる（`%Pair__int__string = type { i32, ptr }`）
- `docs/architecture/codegen/pointers-ffi/pointers.md`
  - 「`__sizeof__(T)` はDataLayoutに基づくコンパイル時定数に解決され」、`struct Node { int value; Node* next; }` は「パディング込みで16バイト」である
  - 「関数ポインタ型 `int*(int, int)` も値としてはただの `ptr`」
- `docs/tutorials/ja/basics/pointers.md` の「ポインタへのポインタ」
  - 「ポインタの大きさ（64bitのターゲットで8バイト、wasmなどの32bitのターゲットで4バイト）」
- `docs/architecture/interface/dynamic-dispatch.md`
  - インターフェース値は、データへのポインタとvtableへのポインタの組（`{ptr data, ptr vtable}`）である
  - 「インターフェイス値の配列・スライスの要素strideはポインタ2個分である」
- `docs/architecture/generics/monomorphization.md`
  - 特殊化した型の大きさとアライメントは、「自然アライメントのCレイアウトで再帰計算する」
- `docs/tutorials/en/types/structs.md` の「Type Size」
  - 「The size of a struct is the sum of the sizes of all its fields (plus padding).」
- `docs/tutorials/ja/types/typedef.md` の「関数引数・戻り値でのリテラル型」
  - 「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます。」
- `docs/architecture/types/union-types.md`
  - ユニオン型は、「実行時には`{i32 tag, [N x i8] payload}`のタグ付きunion構造体として表現される」
  - リテラル型は、「実行時タグを持たず、基底型の値そのものとして扱われる」
- `docs/architecture/slices/runtime-representation.md` と `docs/architecture/strings/representation.md`
  - スライスは、「Cm側の値としてはこのヘッダへのポインタ（`CmSlice*`）が受け渡される」
  - 「Cmの`string`はLLVMレベルでは素の`char*`（opaqueポインタ）」である
- `docs/architecture/memory/aggregate-copy.md`
  - 大きさとアライメントの計算は、「Array（要素サイズ×要素数）・ネスト構造体（フィールド再帰）・Union（最大バリアント）を正しく扱う」
- `docs/tutorials/ja/basics/arrays.md`
  - `int[4][3]` は、「`int[4]` が3個」である

規則は次のとおりである。

1. プリミティブの大きさは、「型のサイズ」の表のビット数を8で割った値である。`isize` と `usize` は8である
2. ポインタ、関数ポインタ、`string`、`cstring`、スライスの大きさは、ポインタの大きさ（8）である
3. インターフェース値の大きさは、ポインタ2個分（16）である
4. 固定長配列の大きさは、要素の大きさに要素の数を掛けた値で、アライメントは要素と同じである
5. 構造体は、フィールドを宣言の順に、それぞれの型のアライメントの倍数の位置へ置く。構造体のアライメントは、フィールドのアライメントの最大である。大きさは、最後のフィールドの終わりを、構造体のアライメントの倍数へ切り上げた値である
6. ペイロードの無いenumは、大きさもアライメントも4である
7. 型引数を持たないペイロード付きenumとtypedefユニオンは、大きさが `4 + N`（`N` は、最大のペイロードの大きさと8の大きい方）、アライメントが4である

仕様に明記が無く、次のように決めた（人が確認する点）。

- プリミティブとポインタのアライメント
  - アライメントの値を型ごとに書いた表は無い
  - 大きさと同じ値（自然アライメント）とした
  - `monomorphization.md` の「自然アライメントのCレイアウト」、`pointers.md` の `Node`（`int` とポインタで16バイト）、`docs/tutorials/ja/stdlib/mem.md` の「`align_of<double>()`」が「8」であることに合う
- 構造体の詰め物
  - `docs/tutorials/ja/types/structs.md` の「型のサイズ」は「構造体のサイズは、全フィールドのサイズの合計です」と書き、詰め物に触れない（例は `int` が2つの構造体で、詰め物が無い）
  - 英語版の同じ節の「(plus padding)」と、`pointers.md` の「パディング込みで16バイト」から、規則5のとおり詰め物が入るとした
- `isize` と `usize` の大きさ
  - 「型のサイズ」の表に行が無い
  - `mir-to-llvm.md` の表（`i64`）から、8とした
- インターフェース値のアライメント
  - ポインタ2個の組なので、ポインタと同じ8とした
- リテラル型（`typedef Digit = 0 | 1 | 2;`、`typedef Method = "GET" | "POST";`）の配置
  - 大きさを書いた文書は無い
  - `typedef.md` の「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます」と、`union-types.md` の「基底型の値そのものとして扱われる」から、整数のリテラル型は `int` と同じ配置、文字列のリテラル型は `string` と同じ配置とした（`typedef.md` の文は、関数の引数と戻り値の説明の中にある）
  - 構成子は足さず、整数のリテラル型は `Ty.prim .int`、文字列のリテラル型は `Ty.text` で表す

次の型は、結果を規定しない（`none`）。

- フィールドの無い構造体（大きさを定めた文書が無い）
- 要素の数が0の固定長配列（書けるかどうかを定めた文書が無い）
- `4 + N` が4の倍数にならないペイロード付きenumとtypedefユニオン
  - 10.17節の表の `4 + N` と、`{i32 tag, [N x i8] payload}` という配置（アライメントが4なので、大きさは4の倍数になる）の、どちらの値になるかが決まらない
- `Ty.unspecified` で表す型
  - ジェネリックenumの具体化（10.17節が、規則を適用しないと書いている）
  - インターフェースへのポインタ（`pointers.md` の「8バイト」と、`dynamic-dispatch.md` の「fat pointer値そのもの」が合わない）
- 規定しない型を、フィールド、要素、ペイロードに持つ型

型を足すときは、`Ty` に構成子を足し、`sizeOf`、`alignOf`、`Ty.term` に場合を足す（`Ty.unspecified` で表していた型の規則が決まったときも同じ）。

証明では、`simp only [cm_spec]` が、型を表す値に `sizeOf` と `alignOf` を当てた式を、数まで計算する。
そのために、このファイルの定義に `cm_spec` の印を付け、自然数の定数の計算と、条件が決まった `if` の簡約を、同じ集まりへ足す。
-/

namespace CmVerify.Spec.Layout

-- 自然数の定数の式（`1 + 4`、`12 / 4 * 4`、`1 < 4`）を計算する手続きと、条件が決まった `if` を簡約する手続き
attribute [cm_spec_proc] Nat.reduceAdd Nat.reduceSub Nat.reduceMul Nat.reduceDiv Nat.reduceMod Nat.reduceLT reduceIte

/-- プリミティブ -/
inductive Prim where
  | bool
  | char
  | tiny
  | utiny
  | short
  | ushort
  | int
  | uint
  | long
  | ulong
  | isize
  | usize
  | float
  | double
  | ufloat
  | udouble
  deriving Repr, DecidableEq, BEq, Inhabited

namespace Prim

/-- Cmのソースでの型の名前（構成子の名前と同じ） -/
def name : Prim → String
  | .bool => "bool"
  | .char => "char"
  | .tiny => "tiny"
  | .utiny => "utiny"
  | .short => "short"
  | .ushort => "ushort"
  | .int => "int"
  | .uint => "uint"
  | .long => "long"
  | .ulong => "ulong"
  | .isize => "isize"
  | .usize => "usize"
  | .float => "float"
  | .double => "double"
  | .ufloat => "ufloat"
  | .udouble => "udouble"

/-- 全てのプリミティブ -/
def all : List Prim :=
  [.bool, .char, .tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong, .isize, .usize,
   .float, .double, .ufloat, .udouble]

/-- 大きさ（バイト数）。「型のサイズ」の表のビット数を8で割った値で、`isize` と `usize` は `i64` の8である -/
@[cm_spec] def size : Prim → Nat
  | .bool | .char | .tiny | .utiny => 1
  | .short | .ushort => 2
  | .int | .uint | .float | .ufloat => 4
  | .long | .ulong | .isize | .usize | .double | .udouble => 8

end Prim

/-- 型（配置を決めるのに要る情報だけを持つ） -/
inductive Ty where
  /-- プリミティブ -/
  | prim (p : Prim)
  /-- ポインタ（`T*` と `void*`。指す先の型は配置に関係しない。インターフェースへのポインタは含めない） -/
  | pointer
  /-- 関数ポインタ -/
  | function
  /-- `string` と `cstring` -/
  | text
  /-- スライス（`T[]`） -/
  | slice
  /-- インターフェース値 -/
  | interface
  /-- 固定長配列（`T[N]`。`int[4][3]` は、`int[4]` を要素とする長さ3の配列である） -/
  | array (elem : Ty) (len : Nat)
  /-- 構造体（フィールドの型を宣言の順に並べる。ジェネリック構造体の具体化は、型引数を入れたフィールドの並びで表す） -/
  | struct (fields : List Ty)
  /-- ペイロードの無いenum -/
  | plainEnum
  /-- 型引数を持たないペイロード付きenumとtypedefユニオン（ペイロードを持つ変種の、ペイロードの型の並び） -/
  | tagged (payloads : List Ty)
  /-- 文書が配置を定めていない型 -/
  | unspecified
  deriving Repr, Inhabited

/-- ポインタの大きさ（64ビットのターゲット） -/
@[cm_spec] def pointerSize : Nat := 8

/-- ペイロード付きenumとtypedefユニオンのタグの大きさ（10.17節の `i32 tag`）。アライメントも同じ値である -/
@[cm_spec] def tagSize : Nat := 4

/-- ペイロードの領域の最低の大きさ（10.17節の「最低8へ切り上げた値」） -/
@[cm_spec] def minPayload : Nat := 8

/-- `n` を、`a` の倍数へ切り上げる -/
@[cm_spec] def alignUp (n a : Nat) : Nat := (n + a - 1) / a * a

/-- 2つの数の大きい方 -/
@[cm_spec] def larger (a b : Nat) : Nat := if a < b then b else a

/-- 最大のペイロードの大きさ `m` から、ペイロード付きenumとtypedefユニオンの大きさを求める（`4 + N` が4の倍数にならなければ規定しない） -/
@[cm_spec] def taggedSize (m : Nat) : Option Nat :=
  if 0 < (tagSize + larger m minPayload) % tagSize then none else some (tagSize + larger m minPayload)

mutual

/-- 型の大きさ（バイト数）。文書が定めていなければ `none` -/
@[cm_spec] def sizeOf : Ty → Option Nat
  | .prim p => some p.size
  | .pointer => some pointerSize
  | .function => some pointerSize
  | .text => some pointerSize
  | .slice => some pointerSize
  | .interface => some (2 * pointerSize)
  | .array e n =>
    match sizeOf e with
    | some s => if 0 < n then some (s * n) else none
    | none => none
  | .struct [] => none
  | .struct (f :: rest) =>
    match place (f :: rest) 0 1 with
    | some (stop, al) => some (alignUp stop al)
    | none => none
  | .plainEnum => some tagSize
  | .tagged ps =>
    match maxPayload ps 0 with
    | some m => taggedSize m
    | none => none
  | .unspecified => none

/-- 型のアライメント。文書が定めていなければ `none` -/
@[cm_spec] def alignOf : Ty → Option Nat
  | .prim p => some p.size
  | .pointer => some pointerSize
  | .function => some pointerSize
  | .text => some pointerSize
  | .slice => some pointerSize
  | .interface => some pointerSize
  | .array e n =>
    match alignOf e with
    | some a => if 0 < n then some a else none
    | none => none
  | .struct [] => none
  | .struct (f :: rest) =>
    match place (f :: rest) 0 1 with
    | some (_, al) => some al
    | none => none
  | .plainEnum => some tagSize
  | .tagged ps =>
    match maxPayload ps 0 with
    | some _ => some tagSize
    | none => none
  | .unspecified => none

/--
フィールドを順に置く。
`off` は、ここまでのフィールドの終わりの位置で、`al` は、ここまでのフィールドのアライメントの最大である。
結果は、最後のフィールドの終わりの位置と、アライメントの最大である。
-/
@[cm_spec] def place : List Ty → Nat → Nat → Option (Nat × Nat)
  | [], off, al => some (off, al)
  | f :: rest, off, al =>
    match sizeOf f, alignOf f with
    | some s, some a => place rest (alignUp off a + s) (larger al a)
    | _, _ => none

/-- ペイロードの大きさの最大（`m` は、ここまでの最大） -/
@[cm_spec] def maxPayload : List Ty → Nat → Option Nat
  | [], m => some m
  | p :: rest, m =>
    match sizeOf p with
    | some s => maxPayload rest (larger m s)
    | none => none

end

/-- フィールドを `off` から順に置いたときの、それぞれのフィールドの位置 -/
@[cm_spec] def offsetsFrom : List Ty → Nat → Option (List Nat)
  | [], _ => some []
  | f :: rest, off =>
    match sizeOf f, alignOf f with
    | some s, some a =>
      match offsetsFrom rest (alignUp off a + s) with
      | some tail => some (alignUp off a :: tail)
      | none => none
    | _, _ => none

/-- 構造体のフィールドの位置の並び（フィールドの型を宣言の順に渡す。構造体の配置が決まらなければ `none`） -/
@[cm_spec] def offsets (fields : List Ty) : Option (List Nat) :=
  match sizeOf (.struct fields) with
  | some _ => offsetsFrom fields 0
  | none => none

/-- 構造体の `i` 番目（0始まり）のフィールドの位置（構造体の先頭からのバイト数） -/
def offsetOf (fields : List Ty) (i : Nat) : Option Nat :=
  match offsets fields with
  | some os => os[i]?
  | none => none

/--
入れ子の構造体のフィールドと、固定長配列の要素をたどった先の位置（型 `t` の値の先頭からのバイト数）。
`path` は、それぞれの段でたどる番号（構造体ではフィールドの番号、固定長配列では要素の番号。どちらも0始まり）である。
入れ子の構造体は、構造体そのものが埋め込まれるので、外側での位置に、内側での位置を足す。
固定長配列の要素は、要素の大きさの間隔で並ぶ。
-/
def offsetAt : Ty → List Nat → Option Nat
  | _, [] => some 0
  | .struct fs, i :: rest =>
    match offsetOf fs i, fs[i]? with
    | some o, some f =>
      match offsetAt f rest with
      | some inside => some (o + inside)
      | none => none
    | _, _ => none
  | .array e n, i :: rest =>
    match sizeOf e, offsetAt e rest with
    | some s, some inside => if i < n then some (s * i + inside) else none
    | _, _ => none
  | _, _ :: _ => none

/--
バイト数を、幅 `w` のビットベクタにする。
証明の定理で、`__sizeof__` と `__alignof__` を返す関数の戻り値と比べるのに使う。
規定しない型は `0` にするが、規定しない型を証明の対象にはしない。
-/
@[cm_spec] def word (w : Nat) : Option Nat → BitVec w
  | some n => BitVec.ofNat w n
  | none => BitVec.ofNat w 0

mutual

/-- 型を表すLeanの式（`open CmVerify` をした定理のファイルに書く） -/
def Ty.term : Ty → String
  | .prim p => s!"(Spec.Layout.Ty.prim Spec.Layout.Prim.{p.name})"
  | .pointer => "Spec.Layout.Ty.pointer"
  | .function => "Spec.Layout.Ty.function"
  | .text => "Spec.Layout.Ty.text"
  | .slice => "Spec.Layout.Ty.slice"
  | .interface => "Spec.Layout.Ty.interface"
  | .array e n => s!"(Spec.Layout.Ty.array {e.term} {n})"
  | .struct fs => s!"(Spec.Layout.Ty.struct [{termList fs}])"
  | .plainEnum => "Spec.Layout.Ty.plainEnum"
  | .tagged ps => s!"(Spec.Layout.Ty.tagged [{termList ps}])"
  | .unspecified => "Spec.Layout.Ty.unspecified"

/-- 型の並びを表すLeanの式（角括弧の中身） -/
def termList : List Ty → String
  | [] => ""
  | [t] => t.term
  | t :: rest => t.term ++ ", " ++ termList rest

end

end CmVerify.Spec.Layout
