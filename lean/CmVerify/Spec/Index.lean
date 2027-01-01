import CmVerify.Spec.Decay

/-!
# 添字と、ポインタの加算と減算に使う整数の意味論

配列とスライスの添字と、ポインタへ足し引きする整数の値が、何個目の要素を指すかを書く。
配列とスライスの値は、要素の並び（Leanの `List`）で表す。
ポインタは、`CmVerify/Spec/Decay.lean` と同じく、同じ配列の先頭から数えた要素の位置（`Decay.Pointer`）で表す。

根拠にした文書は次のとおりである。

- `docs/design/v0.18.0/pointer-arithmetic-and-param-address.md` の「ポインタ演算の型と値」
  - 「`ポインタ ± 整数` はポインタ型で、整数は `tiny` から `ulong`、`isize`、`usize` のどの型でもよい」
  - 「`整数 + ポインタ` は `ポインタ + 整数` と同じアドレスになる」
  - 「`ポインタ - ポインタ` は `long` で、値は要素数の差になる」
  - 「`p[i]` は `*(p + i)` と同じ位置を指し、`p` がローカル変数か仮引数かによらない」
- 同じ文書の「添字と変位の拡張」
  - 「符号なしの型（`utiny`、`ushort`、`uint`、`char` など）はゼロ拡張し、符号付きの型は符号拡張する」
  - 「固定長配列、スライス、ポインタの添字と、ポインタの加減算の全てで同じ規則を使う」
- `docs/tutorials/ja/basics/pointers.md` の「ポインタ演算」
  - 「ポインタの加減算は、整数の型によらず要素単位で進みます。」
  - 「符号なしの整数型の値は負の数として扱われず、`utiny` の `200` は200要素先を指す（配列の添字でも同じ）」
  - 「ポインタどうしの差 `q - p` は、バイト数ではなく要素数の差を `long` で返す」
- `docs/tutorials/ja/basics/arrays.md` の「多次元配列」
  - 「配列サフィックスは左から積みます: `int[4][3]` は「`int[4]` が3個」、つまり3行×4列の2次元配列です。」
- `docs/tutorials/ja/advanced/slices.md` の「範囲外アクセスの既定挙動（v0.18.0で統一）」
  - 「スライスの範囲外アクセスは全バックエンドで同じ既定挙動になります。」
  - 「範囲外・負添字の読み出しは `0` を黙って返します」
  - 「範囲外への書き込みは無害なno-opで、長さ・既存要素は変わりません」
  - 「構造体・ユニオン・ペイロード付きenum・固定長配列を要素とするスライスも同じ規約に従い、範囲外・負添字の読み出しは要素型のゼロ値を返します。」
  - 「範囲外の要素のフィールドへの代入（`ps[i].x = 9;`）と、範囲外の要素に対する自身を書き換えるメソッドの呼び出しは、何も起こしません」
- `docs/tutorials/ja/advanced/slices.md` の「部分スライス」
  - 「部分スライス `xs[a:b]` は、添字 `a` から `b` の手前までの要素を持つスライスを返します（固定長配列にもスライスにも使えます）。」
  - 「開始を省略すると先頭から、終端を省略すると末尾までになります」
  - 「負の開始は末尾からの位置です」
  - 「範囲はスライスの長さに合わせて切り詰められ、空の範囲は空スライスになります」
  - 「添字には `int` と `long` のどちらの値も使えます」
- `docs/design/CANONICAL_SPEC.md` の「10.6 未初期化ローカル変数のゼロ初期化（v0.18.0確定）」
  - 「構造体・ユニオン・固定長配列はフィールド/要素が再帰的にゼロ初期化され、スライスは空スライス（長さ0）になる。」（スライスの型のゼロ値）
- 整数の型の幅は、`docs/tutorials/ja/basics/variables.md` の型の表と、`docs/architecture/codegen-native/mir-to-llvm.md` の「型マッピング」の表（`isize` と `usize` は `i64`）による
- `docs/design/CANONICAL_SPEC.md` には、添字とポインタの加算に使う整数の型の規則を定めた節が無い

規則は次のとおりである。

1. 添字とずらす量は、その整数の型の値を、そのまま要素の数として扱う
   - 符号なしの型の値は、最上位のビットが立っていても、負の数にならない
   - 符号付きの型の負の値は、負の数である
   - 64ビットの型の値の、上位のビットを捨てない
2. 固定長配列の `a[n]` は、先頭から `n` 個目の要素（先頭が `0`）である
3. スライスの `xs[n]` も同じで、範囲の外（負の添字を含む）の読み出しは要素の型のゼロ値、書き込みは何もしない
   - 入れ子のスライスの `rows[i][j]` は、スライス `rows[i]` の `j` 個目の要素である
   - `i` が範囲の外のときの `rows[i]` は、スライスの型のゼロ値の、空のスライスなので、`rows[i][j]` の読み出しはゼロ値、書き込みは何もしない
4. `p + n` と `n + p` は、`p` から `n` 要素先（`n` が負なら手前）を指し、`p - n` は、`n` 要素手前（`n` が負なら先）を指す
5. `p[n]`、`*(p + n)`、`*(n + p)` は、`p` から `n` 要素先の要素である
6. `q - p` は、`p` から `q` までの要素の数である（`q` が手前なら負の数）
7. 要素の大きさが `size` バイトのとき、`n` 要素先のアドレスは、`n * size` バイト先である

仕様に明記が無く、次のように決めた（人が確認する点）。

- 指す先が配列の外になるときの、`p + n`、`p - n`、`q - p` の値
  - どの文書も、配列の外を指すポインタを計算してよいかを書いていない
  - 「ポインタの加減算は、整数の型によらず要素単位で進みます。」は、配列の中を指すかどうかを分けていないので、読み書きをしなければ、配列の外でも同じ規則で進むとした
  - ただし、指す先のアドレスが64ビットに収まらないときは、値を定めない（32ビットのターゲットについては「`uint` の大きな変位はアドレスの一周として扱われる」と書かれているが、64ビットのターゲットについては書かれていない）
- 配列の先頭より手前を指すポインタ
  - この定義の `Decay.Pointer` は、先頭から数えた位置を自然数で持つので、先頭より手前の位置は値を定めない（`none`）
- 固定長配列と、ポインタの指す先の範囲の外の読み書きは、値を定めない（`CM-MEM-04` で扱う）
- 入れ子のスライスの、外側の添字が範囲の外のときの `rows[i][j]`
  - 「要素型のゼロ値を返します。」の文が挙げている要素の型に、スライスは無い
  - 文書が規約の対象外としている2つ（`string` 要素のスライスと、固定長配列を要素とするスライスの `cells[i][j]`）にも、入れ子のスライスは無いので、同じ規則が当たるとした
- スライスの範囲の外の要素への、複合代入と `++` と `--`
  - 文書は「範囲外への書き込みは無害なno-op」と書いていて、書き込みの書き方を分けていない
  - どちらも、要素を読み出して、計算した値を書き込む文なので、読み出しがゼロ値、書き込みは何もしないとした（後置の `xs[n]++` の値は、読み出したゼロ値になる）
-/

namespace CmVerify.Spec.Index

open CmVerify.Spec.Decay (Pointer)

/-- 添字と、ポインタへ足し引きする量に使える整数の型 -/
inductive IndexTy where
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
  deriving Repr, DecidableEq, BEq, Inhabited

namespace IndexTy

/-- 全ての型 -/
def all : List IndexTy := [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong, .isize, .usize]

/-- Cmのソースでの型の名前 -/
def name : IndexTy → String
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

/-- 型の幅（ビット数） -/
def width : IndexTy → Nat
  | .tiny | .utiny => 8
  | .short | .ushort => 16
  | .int | .uint => 32
  | .long | .ulong | .isize | .usize => 64

/-- 符号付きかどうか -/
def signed : IndexTy → Bool
  | .tiny | .short | .int | .long | .isize => true
  | .utiny | .ushort | .uint | .ulong | .usize => false

/-- 最小値 -/
def minVal (t : IndexTy) : Int := if t.signed then -(2 ^ (t.width - 1) : Int) else 0

/-- 最大値 -/
def maxVal (t : IndexTy) : Int :=
  if t.signed then (2 ^ (t.width - 1) : Int) - 1 else (2 ^ t.width : Int) - 1

/-- 型の範囲に入る値かどうか -/
def holds (t : IndexTy) (v : Int) : Bool := t.minVal ≤ v && v ≤ t.maxVal

end IndexTy

/--
整数の型の値を、添字やずらす量として使うときの、要素の数（規則1）。
`signed` は型が符号付きかどうか、`n` は型の幅のビットの並びである。
-/
def elems (signed : Bool) (n : BitVec w) : Int := if signed then n.toInt else (n.toNat : Int)

/-! ## 固定長配列とスライスの添字 -/

/-- 添字 `i` が、長さ `len` の並びの中を指すときの位置（範囲の外と負の添字は `none`） -/
def position (len : Nat) (i : Int) : Option Nat :=
  if 0 ≤ i ∧ i < (len : Int) then some i.toNat else none

/-- 固定長配列の `a[i]` の値（規則2。範囲の外は値を定めない） -/
def readArray (array : List α) (i : Int) : Option α := (position array.length i).bind (array[·]?)

/-- 固定長配列の `a[i] = v` の後の中身（範囲の外は定めない） -/
def writeArray (array : List α) (i : Int) (v : α) : Option (List α) := (position array.length i).map (array.set · v)

/-- 2次元の固定長配列の `m[i][j]` の値（`i` は外側、`j` は内側の添字） -/
def readRow (grid : List (List α)) (i j : Int) : Option α := (readArray grid i).bind (readArray · j)

/-- 2次元の固定長配列の `m[i][j] = v` の後の中身 -/
def writeRow (grid : List (List α)) (i j : Int) (v : α) : Option (List (List α)) :=
  (readArray grid i).bind fun row => (writeArray row j v).bind fun row => writeArray grid i row

/-- スライスの `xs[i]` の値（規則3。範囲の外と負の添字は、要素の型のゼロ値 `zero`） -/
def readSlice (zero : α) (xs : List α) (i : Int) : α := (readArray xs i).getD zero

/-- スライスの `xs[i] = v` の後の中身（規則3。範囲の外と負の添字は、何もしない） -/
def writeSlice (xs : List α) (i : Int) (v : α) : List α := (writeArray xs i v).getD xs

/-- 入れ子のスライスの `rows[i][j]` の値（規則3。外側の `i` が範囲の外のときは、空のスライスから読む） -/
def readRows (zero : α) (rows : List (List α)) (i j : Int) : α := readSlice zero (readSlice [] rows i) j

/-- 入れ子のスライスの `rows[i][j] = v` の後の中身（規則3。外側か内側の添字が範囲の外のときは、何もしない） -/
def writeRows (rows : List (List α)) (i j : Int) (v : α) : List (List α) :=
  writeSlice rows i (writeSlice (readSlice [] rows i) j v)

/-- 部分スライスの開始の位置（省くと先頭。負の値は末尾から数え、範囲は長さに合わせて切り詰める） -/
def sliceStart (len : Nat) : Option Int → Nat
  | none => 0
  | some a => min len (if a < 0 then (len : Int) + a else a).toNat

/-- 部分スライスの終端の位置（省くと末尾。範囲は長さに合わせて切り詰める。負の値の意味は文書に無いので、値を定めない） -/
def sliceStop (len : Nat) : Option Int → Option Nat
  | none => some len
  | some b => if b < 0 then none else some (min len b.toNat)

/-- 部分スライス `xs[a:b]`（`a` か `b` を省いた形は `none` を渡す） -/
def slicePart (xs : List α) (a b : Option Int) : Option (List α) :=
  (sliceStop xs.length b).map fun stop => (xs.take stop).drop (sliceStart xs.length a)

/-! ## ポインタの加算と減算 -/

/-- `p + n` と `n + p`（規則4。配列の先頭より手前になるときは、値を定めない） -/
def plus (p : Pointer) (n : Int) : Option Pointer :=
  if 0 ≤ (p.offset : Int) + n then some { offset := ((p.offset : Int) + n).toNat } else none

/-- `p - n`（規則4） -/
def minus (p : Pointer) (n : Int) : Option Pointer := plus p (-n)

/-- `q - p`（規則6） -/
def gap (q p : Pointer) : Int := (q.offset : Int) - (p.offset : Int)

/-- `p[n]`、`*(p + n)`、`*(n + p)` の値（規則5。配列の外を指すときは、値を定めない） -/
def load (array : List α) (p : Pointer) (n : Int) : Option α := (plus p n).bind (Decay.deref array)

/-- `p[n] = v`、`*(p + n) = v`、`*(n + p) = v` の後の配列の中身（配列の外を指すときは、定めない） -/
def store (array : List α) (p : Pointer) (n : Int) (v : α) : Option (List α) :=
  (plus p n).bind fun q => if q.offset < array.length then some (Decay.store array q v) else none

/-! ## アドレスの計算（全ての入力についての証明に使う） -/

/-- 要素の数を、アドレスの計算に使う64ビットの値にする（符号付きの型は符号拡張、符号なしの型はゼロ拡張） -/
@[cm_spec] def count (signed : Bool) (n : BitVec w) : BitVec 64 :=
  if signed then n.signExtend 64 else n.setWidth 64

/-- 要素の大きさが `size` バイトのときの、`p + n` と `n + p` のアドレス（規則7） -/
@[cm_spec] def addressPlus (size : Nat) (p : BitVec 64) (signed : Bool) (n : BitVec w) : BitVec 64 :=
  p + count signed n * BitVec.ofNat 64 size

/-- 要素の大きさが `size` バイトのときの、`p - n` のアドレス（規則7） -/
@[cm_spec] def addressMinus (size : Nat) (p : BitVec 64) (signed : Bool) (n : BitVec w) : BitVec 64 :=
  p - count signed n * BitVec.ofNat 64 size

/-- 要素の数を、アドレスが64ビットに収まるかどうかを調べるための72ビットの値にする -/
@[cm_spec] def count72 (signed : Bool) (n : BitVec w) : BitVec 72 :=
  if signed then n.signExtend 72 else n.setWidth 72

/-- `p + n` のアドレスが、64ビットに収まらないかどうか（収まらないときは、値を規定しない） -/
@[cm_spec] def plusEscapes (size : Nat) (p : BitVec 64) (signed : Bool) (n : BitVec w) : Bool :=
  (p.setWidth 72 + count72 signed n * BitVec.ofNat 72 size).extractLsb' 64 8 != 0#8

/-- `p - n` のアドレスが、64ビットに収まらないかどうか（収まらないときは、値を規定しない） -/
@[cm_spec] def minusEscapes (size : Nat) (p : BitVec 64) (signed : Bool) (n : BitVec w) : Bool :=
  (p.setWidth 72 - count72 signed n * BitVec.ofNat 72 size).extractLsb' 64 8 != 0#8

/--
`q` が `p` の `k` 要素先を指すときの、`q - p` のバイト数が、符号付き64ビットに収まらないかどうか。
収まらないときは、値を規定しない。
-/
@[cm_spec] def gapEscapes (size : Nat) (k : BitVec 64) : Bool := BitVec.smulOverflow k (BitVec.ofNat 64 size)

/-- 配列の先頭のアドレスが `base`、要素の大きさが `size` バイトのときの、`p` が指す要素のアドレス -/
def address (base : BitVec 64) (size : Nat) (p : Pointer) : BitVec 64 := base + BitVec.ofNat 64 (p.offset * size)

end CmVerify.Spec.Index
