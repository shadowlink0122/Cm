import CmVerify.Spec.Construct

/-!
# `Spec/Construct.lean` の定義の確認

`Spec/Construct.lean` の定義を、ビルドのときに次の方法で確かめる。

- 文書に書かれた例（`docs/tutorials/ja/types/structs.md` の `Point`、`Rectangle`、`Value`、`docs/tutorials/ja/types/ownership.md` の `Res`）
- 文書の表に書かれた組（`docs/design/CANONICAL_SPEC.md` の10.3節の「拡大」と「意味変化」の行、10.16節）
- 規則から手で決まる例（個数の合うコンストラクタが無い呼び出し、型の合わない実引数）
- 結果を規定しない組
- 仮引数の個数が3個までのコンストラクタの、全ての組み合わせについての性質
-/

namespace CmVerify.Spec.Construct.Test

open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- `int` -/
def int : Ty := .int .int
/-- `long` -/
def long : Ty := .int .long
/-- `char` -/
def char : Ty := .int .char
/-- `double` -/
def double : Ty := .float .double

-- 「デフォルトコンストラクタ」と「引数付きコンストラクタ」の `Point`（`self()` と `overload self(int x, int y)`）
def point : Ctors := [[], [int, int]]
-- `Point p1;` は「デフォルト: (0, 0)」（引数なしのコンストラクタ）、`Point p2(10, 20);` は「引数付き: (10, 20)」
#guard bare point == some (.calls 0)
#guard call point [int, int] == some (.calls 1)

-- 「複数のコンストラクタ」の `Rectangle`（`self()`、`overload self(int size)`、`overload self(int w, int h)`）
def rectangle : Ctors := [[], [int], [int, int]]
-- `Rectangle r1;` は「1x1」、`Rectangle r2(5);` は「5x5」、`Rectangle r3(3, 4);` は「3x4」
#guard bare rectangle == some (.calls 0)
#guard call rectangle [int] == some (.calls 1)
#guard call rectangle [int, int] == some (.calls 2)
-- 括弧だけの宣言は、初期化子の無い宣言と同じ結果になる（`generics.md` の「括弧形…と同じ結果」）
#guard call rectangle [] == bare rectangle

-- 「複数のコンストラクタ」の `Value`（`self()` と `overload self(long n)`）の `Value a(5);`
def value : Ctors := [[], [long]]
-- 整数のリテラル `5` は、`long` の仮引数に適合するリテラルである（10.3節）
#guard intLitTy long 5 == some long
#guard call value [long] == some (.calls 1)

-- 「直接実装」の `Point`（`self(int x, int y)` だけ）の `Point p(10, 20);`
#guard call [[int, int]] [int, int] == some (.calls 0)

-- `ownership.md` の `Res`（`self(int id)` だけ）の `Res c;` は「ゼロ値（id=0）」
#guard bare [[int]] == some .zero
-- コンストラクタの無い構造体の、初期化子の無い宣言は、ゼロ値になる（10.6節）
#guard bare [] == some .zero
-- 型パラメータそのものを型にした、初期化子の無い宣言は、引数なしのコンストラクタがあっても、ゼロ値になる（10.6節）
#guard bareParam point == .zero && bareParam rectangle == .zero && bareParam [[int]] == .zero
#guard bare point != some (bareParam point)

-- 10.3節の「拡大（値を保存）」の行の組は、値を変えずに仮引数へ入る
#guard fit long int == some .widen
#guard fit int (.int .short) == some .widen
#guard fit long (.int .uint) == some .widen
#guard fit (.float .float) int == some .widen
#guard fit double int == some .widen
#guard fit double (.float .float) == some .widen
#guard widenPairs.length == 6
-- 逆の向き（縮小）は、この定義では規定しない
#guard widenPairs.all fun (p, a) => fit a p == none

-- 10.3節の「意味変化」の行の組は、型エラーになる
#guard fit int char == some .mismatch && fit char int == some .mismatch
#guard fit int .bool == some .mismatch && fit .bool int == some .mismatch
#guard fit int .string == some .mismatch && fit .string int == some .mismatch
#guard fit double .string == some .mismatch && fit .string double == some .mismatch
-- 「数値」は、`char` を除く整数の8つの型と、浮動小数の4つの型である
#guard IntTy.arith.all fun t => fit (.int t) .string == some .mismatch && fit .string (.int t) == some .mismatch
#guard FloatTy.all.all fun t => fit (.float t) .string == some .mismatch && fit .string (.float t) == some .mismatch
-- `char` と `string`、`bool` と `string`、`char` と `bool` は、表に無いので規定しない
#guard fit char .string == none && fit .string char == none
#guard fit .bool .string == none && fit .string .bool == none
#guard fit char .bool == none && fit .bool char == none
-- `int` のほかの整数の型と、`char` や `bool` の組は、表に無いので規定しない
#guard fit long char == none && fit long .bool == none

-- 10.16節: ペイロード付きenumの値を `int` の引数へ渡すと、型不一致のコンパイルエラーになる
#guard fit int (.tagged "Opt") == some .mismatch
-- ペイロード付きenumの仮引数へ、同じenumの値を渡すのは、同じ型である
#guard fit (.tagged "Opt") (.tagged "Opt") == some .same

-- 同じ型は、どの種類の型でも合う
#guard [int, long, char, double, .bool, .string, .record "Pt", .tagged "Opt", .other "int[3]", .other "int*"].all
  fun t => fit t t == some .same
-- 名前の違う構造体どうし、構造体と整数、表記の違う「そのほかの型」は、規則を定めた文が無いので規定しない
#guard fit (.record "Pt") (.record "Qt") == none
#guard fit (.record "Pt") int == none && fit int (.record "Pt") == none
#guard fit (.other "int[]") (.other "int[3]") == none

-- 整数のリテラルの型
-- `short s = 5;`、`uint u = 7;`、`ulong u = 0xFFFFFFFFFFFFFFFF;` は、宛先に適合するリテラルである
#guard intLitTy (.int .short) 5 == some (.int .short)
#guard intLitTy (.int .uint) 7 == some (.int .uint)
#guard intLitTy (.int .ulong) 0xFFFFFFFFFFFFFFFF == some (.int .ulong)
-- 宛先に収まらない値は、`int` の値として扱う
#guard intLitTy (.int .tiny) 200 == some int
-- 宛先が整数の型でなければ、`int` の値として扱う（`bool`、`char`、`string` の仮引数では型エラーになる）
#guard intLitTy .bool 1 == some int && intLitTy char 65 == some int && intLitTy .string 5 == some int
#guard (intLitTy .bool 1).bind (fit .bool) == some .mismatch
#guard (intLitTy char 65).bind (fit char) == some .mismatch
#guard (intLitTy .string 5).bind (fit .string) == some .mismatch
-- `int` に収まらない値を、整数の型でない宛先へ書いた形は、規定しない
#guard intLitTy .string 4000000000 == none

-- 小数のリテラルの型（`float f = 2.5;` は、宛先に適合するリテラルである）
#guard floatLitTy (.float .float) == .float .float
#guard floatLitTy (.float .udouble) == .float .udouble
#guard floatLitTy .string == double && fit .string (floatLitTy .string) == some .mismatch

-- 個数の合うコンストラクタが無い呼び出しは、コンパイルエラーになる
#guard call [[int]] [int, int, int] == some .reject
#guard call [[int, int]] [int] == some .reject
#guard call point [int] == some .reject
#guard call rectangle [int, int, int] == some .reject
-- 型の合わない実引数は、コンパイルエラーになる
#guard call [[int]] [.string] == some .reject
#guard call [[int, int, int]] [int, .string, int] == some .reject
#guard call rectangle [int, .string] == some .reject
-- 型エラーの実引数が1つでもあれば、規定しない組が混ざっていても、コンパイルエラーになる
#guard call [[int, int]] [.record "Pt", .string] == some .reject
-- 「拡大」の実引数は受理される
#guard call value [int] == some (.calls 1)

-- 結果を規定しない呼び出し
-- コンストラクタを持たない構造体への、実引数を書いた呼び出し
#guard call [] [int, int] == none && call [] [] == none
-- 引数なしのコンストラクタが無い構造体への、括弧だけの呼び出し
#guard call [[int]] [] == none
-- 個数が同じコンストラクタが2つ以上ある構造体の、その個数の呼び出し
#guard call [[int], [.string]] [int] == none
#guard bare [[], []] == none
-- 規則を定めた文が無い組の実引数（縮小の変換、構造体と整数）
#guard call [[int]] [long] == none
#guard call [[.record "Pt"]] [int] == none

/-- 仮引数が全て `int` で、個数が `arities` の並びのコンストラクタの一覧 -/
def intCtors (arities : List Nat) : Ctors := arities.map fun n => List.replicate n int

/-- 重なりの無い個数の並び（`0` から `3` の4つから選んだ、全ての並び） -/
def arityLists : List (List Nat) :=
  let pick := fun (xs : List Nat) => [0, 1, 2, 3].filter (!xs.contains ·)
  let one := [0, 1, 2, 3].map fun a => [a]
  let two := one.flatMap fun xs => (pick xs).map fun b => xs ++ [b]
  let three := two.flatMap fun xs => (pick xs).map fun b => xs ++ [b]
  let four := three.flatMap fun xs => (pick xs).map fun b => xs ++ [b]
  one ++ two ++ three ++ four

#guard arityLists.length == 4 + 12 + 24 + 24

-- 個数の合うコンストラクタがあれば、その番号のコンストラクタが呼ばれる
#guard arityLists.all fun ar => ar.zipIdx.all fun (n, i) =>
  call (intCtors ar) (List.replicate n int) == some (.calls i)
-- 個数の合うコンストラクタが無く、実引数が1個以上なら、コンパイルエラーになる
#guard arityLists.all fun ar => [1, 2, 3, 4].all fun n =>
  ar.contains n || call (intCtors ar) (List.replicate n int) == some .reject
-- 引数なしのコンストラクタが無いときの括弧だけの呼び出しは、規定しない
#guard arityLists.all fun ar => ar.contains 0 || call (intCtors ar) [] == none
-- 初期化子の無い宣言は、引数なしのコンストラクタがあればそれを呼び、無ければゼロ値になる
#guard arityLists.all fun ar =>
  bare (intCtors ar) == (match ar.zipIdx.find? (·.1 == 0) with
    | some (_, i) => some (.calls i)
    | none => some .zero)
-- 呼ばれるコンストラクタの仮引数の個数は、実引数の個数と同じである
#guard arityLists.all fun ar => [0, 1, 2, 3, 4].all fun n =>
  match call (intCtors ar) (List.replicate n int) with
  | some (.calls i) => ar[i]? == some n
  | _ => true

-- 整数どうしの「拡大」の変換は、変換元の型の全ての範囲の端の値を変えない
#guard [(IntTy.int, IntTy.long), (.short, .int), (.uint, .long)].all fun (s, d) =>
  [s.minVal, s.minVal + 1, -1, 0, 1, s.maxVal - 1, s.maxVal].all fun v =>
    v < s.minVal || v > s.maxVal || widenInt s d v == v
-- 符号なしの型の最大値は、ゼロ拡張で同じ値になる（符号拡張の `-1` にならない）
#guard widenInt .uint .long 4294967295 == 4294967295
-- 符号付きの型の負の値は、符号拡張で同じ値になる
#guard widenInt .int .long (-2147483648) == -2147483648 && widenInt .short .int (-32768) == -32768

end CmVerify.Spec.Construct.Test
