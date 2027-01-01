import CmVerify.Items.Cm.Mem01.Base

/-!
# CM-MEM-01 の、検査に使う型の一覧

型は、次のまとまりに分ける。

- プリミティブ（`prims`）
- ポインタ、関数ポインタ、`string`、`cstring`、インターフェース値（`pointerLikes`）と、スライス（`slices`）
- リテラル型（`literals`）と、それをフィールドに持つ構造体（`literalRecords`）
- 固定長配列（`arrays`）
- 構造体（`records`）と、フィールドの型を機械的に並べ替えた構造体（`permRecords`、`duoRecords`）
- ジェネリック構造体の具体化と、それをフィールドに持つ構造体（`genericRecords`）
- ペイロードの無いenum、ペイロード付きenum、typedefユニオン（`enums`）

構造体のフィールドの並びは、詰め物の入り方が違うものを選ぶ（同じ幅だけ、幅の小さい順、大きい順、間に挟む形、入れ子）。
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- プリミティブ -/
def prims : List CmTy := Layout.Prim.all.map primTy

def bool : CmTy := primTy .bool
def char : CmTy := primTy .char
def tiny : CmTy := primTy .tiny
def utiny : CmTy := primTy .utiny
def short : CmTy := primTy .short
def ushort : CmTy := primTy .ushort
def int : CmTy := primTy .int
def uint : CmTy := primTy .uint
def long : CmTy := primTy .long
def ulong : CmTy := primTy .ulong
def float : CmTy := primTy .float
def double : CmTy := primTy .double

/-- `struct Mixed { tiny a; int b; tiny c; }`（幅の大きいフィールドを、小さいフィールドで挟む） -/
def mixed : CmTy := structTy "Mixed" [("a", tiny), ("b", int), ("c", tiny)]
/-- `Mixed` と同じフィールドを、幅の大きい順に並べる -/
def packed : CmTy := structTy "Packed" [("b", int), ("a", tiny), ("c", tiny)]
/-- `Mixed` と同じフィールドを、幅の小さい順に並べる -/
def lead : CmTy := structTy "Lead" [("a", tiny), ("c", tiny), ("b", int)]
/-- `struct Inner { tiny t; long l; }` -/
def inner : CmTy := structTy "Inner" [("t", tiny), ("l", long)]
/-- `Inner` と同じフィールドを、逆の順に並べる（後ろに詰め物が入る） -/
def trail : CmTy := structTy "Trail" [("l", long), ("t", tiny)]
/-- 2段の入れ子 -/
def outer : CmTy := structTy "Outer" [("h", tiny), ("i", inner), ("s", short)]
/-- 3段の入れ子 -/
def deep : CmTy := structTy "Deep" [("d", tiny), ("o", outer), ("e", tiny)]
/-- `docs/tutorials/ja/types/structs.md` の「型のサイズ」の例 -/
def point : CmTy := structTy "Point" [("x", int), ("y", int)]
/-- `docs/tutorials/ja/basics/variables.md` の「型のサイズ」の例の `Pair`（ジェネリック構造体の `Pair` と名前が重ならないように、別の名前にする） -/
def pairL : CmTy := structTy "PairL" [("a", long), ("b", long)]
/-- `int` が3つの構造体（12バイトのペイロードに使う） -/
def triple : CmTy := structTy "Triple" [("a", int), ("b", int), ("c", int)]

/-- ポインタと、ポインタと同じ表現の型 -/
def pInt : CmTy := ptrTy "p_int" "int*"
def pVoid : CmTy := ptrTy "p_void" "void*"
def pTiny : CmTy := ptrTy "p_tiny" "tiny*"
def pLong : CmTy := ptrTy "p_long" "long*"
def pDouble : CmTy := ptrTy "p_double" "double*"
def pMixed : CmTy := ptrTy "p_mixed" "Mixed*" mixed.decls
def ppInt : CmTy := ptrTy "pp_int" "int**" (alignDirect := false)
def pString : CmTy := ptrTy "p_string" "string*"
/-- 関数ポインタ（`docs/tutorials/ja/basics/pointers.md` の「関数ポインタ型: 戻り値型*(引数型...)」） -/
def fnBinary : CmTy := fnTy "fn_binary" "int*(int, int)"
def fnVoid : CmTy := fnTy "fn_void" "void*(long)"
def string : CmTy := textTy "string"
def cstring : CmTy := textTy "cstring"

/-- インターフェース値（実装する構造体を1つ添える） -/
def named : CmTy :=
  { tag := "named", src := "Named", alignSrc := "Named", varSrc := "Named"
    decls := ["struct Tagged { int id; }", "interface Named { int ident(); }",
              "impl Tagged for Named { int ident() { return self.id; } }"]
    ty := .interface, placeable := false }

/-- スライス -/
def sliceInt : CmTy := sliceTy int
def sliceLong : CmTy := sliceTy long
def sliceTiny : CmTy := sliceTy tiny
def sliceMixed : CmTy := sliceTy mixed
def sliceString : CmTy := sliceTy string

/-- ポインタ、関数ポインタ、`string`、`cstring`、インターフェース値 -/
def pointerLikes : List CmTy :=
  [pInt, pVoid, pTiny, pLong, pDouble, pMixed, ppInt, pString, fnBinary, fnVoid, string, cstring, named]

/-- スライス（`__alignof__` が、要素のアライメントを返す型を含む） -/
def slices : List CmTy := [sliceInt, sliceLong, sliceTiny, sliceMixed, sliceString]

/--
整数のリテラル型。
`docs/tutorials/ja/types/typedef.md` が、「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます」と書いているので、`int` と同じ配置とする。
-/
def digit : CmTy :=
  { tag := "digit", src := "Digit", alignSrc := "Digit", varSrc := "Digit"
    decls := ["typedef Digit = 0 | 1 | 2 | 3;"], ty := .prim .int }

/-- 文字列のリテラル型（`string` と同じ配置とする） -/
def method : CmTy :=
  { tag := "method", src := "Method", alignSrc := "Method", varSrc := "Method"
    decls := ["typedef Method = \"GET\" | \"POST\";"], ty := .text }

/-- リテラル型 -/
def literals : List CmTy := [digit, method]

/-- リテラル型のフィールドを持つ構造体 -/
def literalRecords : List CmTy :=
  [ structTy "HasDigit" [("t", tiny), ("d", digit), ("u", tiny)],
    structTy "HasMethod" [("t", tiny), ("m", method), ("u", tiny)] ]

/-- ペイロードの無いenum -/
def color : CmTy := plainEnumTy "Color" "Red, Green, Blue"
/-- 値を書いた、ペイロードの無いenum -/
def level : CmTy := plainEnumTy "Level" "Low = 1, Mid = 5, High = 10"
/-- 10.17節の例（8バイト以下のペイロード） -/
def single : CmTy := taggedEnumTy "Single" [("A", some int), ("B", none)]
/-- 「型のサイズ」の例（`enum Shape { Circle(int), Rect(long) }`） -/
def shape : CmTy := taggedEnumTy "Shape" [("Circle", some int), ("Rect", some long)]
/-- 「型のサイズ」の例（`enum Slot { Empty, Full(Pair) }`。16バイトのペイロード） -/
def slot : CmTy := taggedEnumTy "Slot" [("Empty", none), ("Full", some pairL)]
/-- 12バイトのペイロード（10.17節の「12バイトなら`N = 12`でサイズは`16`」） -/
def cell : CmTy := taggedEnumTy "Cell" [("Blank", none), ("Filled", some triple), ("Mark", some tiny)]
/-- 1バイトのペイロードだけ（8バイトへ切り上げる） -/
def small : CmTy := taggedEnumTy "Small" [("Bit", some bool), ("Byte", some utiny), ("Nothing", none)]
/-- `string` と `double` のペイロード -/
def token : CmTy := taggedEnumTy "Token" [("Word", some string), ("Number", some double), ("End", none)]
/-- 入れ子の構造体のペイロード（32バイト） -/
def crate : CmTy := taggedEnumTy "Crate" [("Loaded", some outer), ("Vacant", none)]
/-- 「型のサイズ」の例（`typedef IntOrChar = int | char;`） -/
def intOrChar : CmTy := unionTy "IntOrChar" [int, char]
/-- 10.17節の例（`typedef IL = int | long;`） -/
def intOrLong : CmTy := unionTy "IntOrLong" [int, long]
/-- 16バイトの構造体の変種 -/
def intOrPair : CmTy := unionTy "IntOrPair" [int, pairL]
/-- 12バイトの構造体の変種 -/
def tinyOrTriple : CmTy := unionTy "TinyOrTriple" [tiny, triple]
/-- `string` の変種 -/
def textOrInt : CmTy := unionTy "TextOrInt" [string, int]
/-- `null` の変種（ペイロードを持たない） -/
def maybeInt : CmTy := unionTy "MaybeInt" [int] (withNull := true)

/-- enumとtypedefユニオン -/
def enums : List CmTy :=
  [color, level, single, shape, slot, cell, small, token, crate,
   intOrChar, intOrLong, intOrPair, tinyOrTriple, textOrInt, maybeInt]

/-- 固定長配列 -/
def arrays : List CmTy :=
  [ arrayTy int 3, arrayTy tiny 5, arrayTy long 2, arrayTy bool 7, arrayTy char 10, arrayTy short 3,
    arrayTy double 3, arrayTy float 5,
    -- 多次元（`int[4][3]` は、`int[4]` が3個）
    arrayTy (arrayTy int 4) 3, arrayTy (arrayTy tiny 2) 3, arrayTy (arrayTy (arrayTy short 3) 2) 2,
    -- 構造体、ポインタ、`string`、enumの配列
    arrayTy mixed 4, arrayTy inner 2, arrayTy outer 3, arrayTy pInt 3, arrayTy string 2,
    arrayTy color 3, arrayTy shape 2, arrayTy intOrChar 2,
    -- 要素が1つの配列
    arrayTy long 1, arrayTy mixed 1 ]

/-- 手で並びを決めた構造体 -/
def records : List CmTy :=
  [ -- 同じ幅のフィールドだけ
    point, pairL, triple,
    structTy "Bytes" [("a", tiny), ("b", utiny), ("c", tiny)],
    structTy "Shorts" [("a", short), ("b", ushort)],
    structTy "Wides" [("a", long), ("b", ulong), ("c", long)],
    -- 幅の違うフィールド
    mixed, packed, lead, inner, trail,
    structTy "Ladder" [("a", tiny), ("b", short), ("c", int), ("d", long)],
    structTy "Slide" [("d", long), ("c", int), ("b", short), ("a", tiny)],
    structTy "Zigzag" [("a", tiny), ("d", long), ("b", tiny), ("e", long), ("c", tiny)],
    structTy "Sizes" [("a", primTy .isize), ("b", tiny), ("c", primTy .usize)],
    structTy "Unsigned" [("a", utiny), ("b", uint), ("c", ushort), ("d", ulong)],
    -- フィールドが1つ
    structTy "OneTiny" [("a", tiny)],
    structTy "OneLong" [("a", long)],
    structTy "OneArray" [("a", arrayTy int 3)],
    -- `bool` と `char` だけ
    structTy "Flags" [("b", bool), ("c", char), ("d", bool)],
    structTy "Letter" [("c", char), ("b", bool)],
    -- 浮動小数
    structTy "Reading" [("t", tiny), ("d", double)],
    structTy "Sample" [("f", float), ("t", tiny)],
    structTy "Wave" [("f", float), ("d", double), ("g", float)],
    structTy "Positive" [("t", tiny), ("f", primTy .ufloat), ("d", primTy .udouble), ("u", tiny)],
    -- 入れ子（2段と3段）
    outer, deep,
    structTy "Twin" [("a", mixed), ("b", mixed)],
    structTy "Nest" [("t", tiny), ("m", mixed), ("u", tiny), ("i", inner)],
    -- 固定長配列のフィールド
    structTy "HasArray" [("t", tiny), ("a", arrayTy int 3), ("u", tiny)],
    structTy "HasGrid" [("t", tiny), ("g", arrayTy (arrayTy short 3) 2), ("u", int)],
    structTy "HasItems" [("t", tiny), ("items", arrayTy inner 2), ("u", tiny)],
    -- ポインタ、関数ポインタ、`string`、`cstring` のフィールド
    structTy "HasPointer" [("t", tiny), ("p", pInt), ("u", tiny)],
    structTy "HasPointers" [("t", tiny), ("v", pVoid), ("pp", ppInt), ("m", pMixed), ("u", tiny)],
    structTy "HasFn" [("t", tiny), ("f", fnBinary), ("u", tiny)],
    structTy "HasText" [("t", tiny), ("s", string), ("u", tiny)],
    structTy "HasCText" [("t", tiny), ("c", cstring), ("u", tiny)],
    -- `pointers.md` の `Node`（`int` とポインタ）と同じ並び
    structTy "Link" [("value", int), ("next", pVoid)],
    -- インターフェース値のフィールド
    structTy "HasNamed" [("t", tiny), ("n", named), ("u", tiny)],
    -- enumとtypedefユニオンのフィールド
    structTy "HasColor" [("t", tiny), ("c", color), ("u", tiny)],
    structTy "HasShape" [("t", tiny), ("s", shape), ("u", long)],
    structTy "HasSlot" [("t", tiny), ("s", slot), ("u", tiny)],
    structTy "HasUnion" [("t", tiny), ("v", intOrChar), ("u", long)],
    structTy "HasCell" [("s", short), ("c", cell), ("l", long)] ]

/-- スライスのフィールドを持つ構造体（今の `cm` で、`__sizeof__` と `__alignof__` が実際の配置と合わない型を含む） -/
def sliceRecords : List CmTy :=
  [ structTy "HasSliceInt" [("t", tiny), ("xs", sliceInt), ("u", tiny)],
    structTy "HasSliceLong" [("t", tiny), ("xs", sliceLong), ("u", tiny)],
    structTy "HasSliceTiny" [("t", tiny), ("xs", sliceTiny), ("u", tiny)] ]

/-- 並べ替えに使うプリミティブと、名前に使う文字 -/
def permPrims : List (CmTy × String) := [(tiny, "t"), (short, "s"), (int, "i"), (long, "l")]

/-- 並びの全ての並べ替え -/
def perms {α : Type} : List α → List (List α)
  | [] => [[]]
  | x :: xs => (perms xs).flatMap fun p => (List.range (p.length + 1)).map fun i => p.take i ++ [x] ++ p.drop i

/-- `tiny`、`short`、`int`、`long` を1つずつ持つ構造体の、全ての並べ替え（24個） -/
def permRecords : List CmTy :=
  (perms permPrims).map fun fs =>
    structTy ("Perm" ++ (String.join (fs.map (·.2))).capitalize) (fs.zipIdx.map fun ((t, _), i) => (s!"f{i}", t))

/-- 2つ並べるプリミティブと、名前に使う文字 -/
def duoPrims : List (CmTy × String) :=
  [(char, "c"), (tiny, "t"), (short, "s"), (int, "i"), (long, "l"), (double, "d")]

/-- 2つのプリミティブを並べた構造体の、全ての組（36個） -/
def duoRecords : List CmTy :=
  duoPrims.flatMap fun (a, x) => duoPrims.map fun (b, y) =>
    structTy ("Duo" ++ x.capitalize ++ y) [("f0", a), ("f1", b)]

/-- `struct Pair<A, B> { A first; B second; }` の具体化 -/
def pairOf (a b : CmTy) : CmTy := genericTy "Pair" ["A", "B"] [("first", 0), ("second", 1)] [a, b]

/-- `struct Both<T> { T x; T y; }` の具体化 -/
def bothOf (a : CmTy) : CmTy := genericTy "Both" ["T"] [("x", 0), ("y", 0)] [a]

/-- `struct Trio<A, B, C> { A head; B body; C tail; }` の具体化 -/
def trioOf (a b c : CmTy) : CmTy :=
  genericTy "Trio" ["A", "B", "C"] [("head", 0), ("body", 1), ("tail", 2)] [a, b, c]

/-- ジェネリック構造体の具体化 -/
def genericInstances : List CmTy :=
  [ pairOf tiny long, pairOf long tiny, pairOf int tiny, pairOf tiny tiny, pairOf long long,
    bothOf int, bothOf tiny, bothOf long, bothOf short,
    trioOf tiny int tiny, trioOf tiny long short ]

/-- ジェネリック構造体の具体化をフィールドに持つ、ジェネリックでない構造体 -/
def genericHolders : List CmTy :=
  [ structTy "Wrap" [("t", tiny), ("p", pairOf tiny long), ("u", tiny)],
    structTy "Nums" [("v", bothOf int), ("z", int)],
    structTy "Longs" [("w", bothOf long), ("z", long)],
    structTy "Tinies" [("a", tiny), ("w", bothOf tiny), ("z", short)],
    structTy "Mix" [("s", short), ("q", trioOf tiny int tiny), ("l", long)] ]

/-- ジェネリック構造体が関わる構造体 -/
def genericRecords : List CmTy := genericInstances ++ genericHolders

/-- 全ての構造体 -/
def allRecords : List CmTy :=
  records ++ sliceRecords ++ literalRecords ++ permRecords ++ duoRecords ++ genericRecords

/-- 全ての型 -/
def allTypes : List CmTy := prims ++ pointerLikes ++ slices ++ literals ++ arrays ++ enums ++ allRecords

-- 並べ替えの数
#guard permRecords.length == 24 && duoRecords.length == 36
-- 検査の名前に使う名前は重ならない
#guard (dedup (allTypes.map (·.tag))).length == allTypes.length
-- 名前は、英小文字、数字、1つずつの `_` だけでできている
#guard allTypes.all fun t =>
  !hasText t.tag "__" && !t.tag.startsWith "_" && !t.tag.endsWith "_" &&
  t.tag.toList.all fun c => c.isLower || c.isDigit || c == '_'
-- 全ての型の大きさとアライメントが、規則から決まる
#guard allTypes.all fun t => t.size.isSome && t.align.isSome
-- 全ての道の先の位置が、規則から決まる
#guard allTypes.all fun t => t.paths.all fun p => (t.offsetOf p).isSome
-- 構造体は、フィールドを1つ以上持つ
#guard allRecords.all fun t => t.isRecord && !t.paths.isEmpty
-- 並べ替えた構造体は、どれも同じフィールドを持つが、大きさは並びで変わる
#guard
  let sizes := dedup (permRecords.filterMap (·.size))
  sizes.length == 2 && sizes.contains 16 && sizes.contains 24
#guard permRecords.all fun t => t.align == some 8

end CmVerify.Items.Cm.Mem01
