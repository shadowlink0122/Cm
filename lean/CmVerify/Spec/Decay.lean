import CmVerify.Attr
import CmVerify.Witness

/-!
# 固定長の配列からポインタへの変換の意味論

固定長の配列（`T[N]`）の値を、ポインタの型（`T*`）が期待される場所へ書いたときにできるポインタが、配列のどの要素を指すかと、そのポインタ越しの読み書きが配列の中身とどう対応するかを書く。
配列の値は、要素の並び（Leanの `List`）で表し、ポインタは、同じ配列の先頭から数えた要素の位置で表す。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「ポインタへの変換」
  - 「配列は自動的にポインタに変換されます（Array Decay）。」
  - `int[5] arr = [1, 2, 3, 4, 5];` に対する `int* p = arr;` に「arr[0]のアドレス」、`int first = *p;` に「1」の注釈がある
  - 「関数の引数では、仮引数が固定長配列（`int[5] xs`）なら配列全体が値渡し（コピー）され、ポインタ（`int* p`）なら先頭要素のアドレスが渡ります」
- `docs/tutorials/ja/basics/pointers.md` の「Array Decay」
  - 「配列は自動的にポインタに変換されます。」
  - `void process(int* data, int size)` が `data[i] *= 2;` を全ての要素に行い、`process(arr, 5);` に「配列→ポインタ変換」の注釈がある
- `docs/tutorials/ja/basics/pointers.md` の「ポインタと配列の等価性」
  - `int* p = arr;` の後の `arr[2]`、`p[2]`、`*(p + 2)`、`*(arr + 2)` に「以下は全て同じ」の注釈があり、どれも `30` である（`arr` の中身は `10, 20, 30, 40, 50`）
- `docs/tutorials/ja/basics/pointers.md` の「ポインタ演算」
  - `int* p = arr;` に「配列の先頭アドレス」、`*p` に「1」、`*(p + 1)` に「2」、`*(p + 2)` に「3」の注釈がある
- `docs/tutorials/ja/basics/functions.md` の「固定長配列の引数」
  - 「固定長配列（`int[3]` など）の引数も値渡しで、配列全体がコピーされます。」
  - 「呼び出し元の配列を書き換えるには、ポインタの仮引数（`int*`）で受け取ります。」
  - `int[3] a = [1, 2, 3];` に対して、`xs[0] = 777;` を行う `fill_copy(a)`（仮引数は `int[3] xs`）の後の `a[0]` は `1`、`fill_ptr(a)`（仮引数は `int* xs`）の後の `a[0]` は `777` である
- `docs/design/CANONICAL_SPEC.md` には、固定長の配列からポインタへの変換を定めた節が無い

規則は次のとおりである。

1. 固定長の配列の値を、ポインタの型が期待される場所へ書くと、その配列の先頭の要素を指すポインタになる（配列の複製を指すポインタにはならない）
2. 変換したポインタ `p` について、`*p` は配列の先頭の要素であり、`p[i]` と `*(p + i)` は配列の `i` 番目の要素である
3. 変換したポインタ越しの書き込み（`*p = v`、`p[i] = v`、`*(p + i) = v`）は、配列の同じ位置の要素への代入と同じ結果になる
4. 固定長の配列の仮引数へ渡した配列は複製なので、呼び出し先での要素への代入は、呼び出し元の配列を変えない

仕様に明記が無く、次のように決めた（人が確認する点）。

- 変換元の配列
  - チュートリアルの例は、ローカル変数の配列だけである
  - 「配列は自動的にポインタに変換されます」は、変数の種類を分けていないので、仮引数、グローバル変数、`static` 変数、構造体のフィールド、配列の配列の1行のどれでも、その配列そのものの先頭の要素を指すとした
- 変換が起こる場所
  - チュートリアルが例を書いているのは、宣言の初期化（`int* p = arr;`）と、ポインタの仮引数への実引数だけである
  - 宣言の初期化は、宣言を書く場所を分けていないので、`for` 文の初期化の宣言、`const` のポインタの宣言、グローバル変数の宣言、`static` 変数の宣言も含むと読んだ
  - 「関数の引数では」は、呼び出しの形を分けていないので、メソッド、静的メソッド、コンストラクタ、インターフェースの値を経由した呼び出し、関数ポインタを経由した呼び出し、ラムダの仮引数、デフォルト引数も含むと読んだ
  - それ以外の場所で、コンパイラが固定長の配列を受理し、どの配列の先頭を指すかが式から決まるものの結果は、規則1と同じとした
    - 代入、`return`、構造体リテラルのフィールド
    - 配列リテラルの要素、スライスの `push` の実引数、enumのペイロード
    - 式の型がポインタになる `match` と三項演算子の、配列を書いた枝
  - 受理されたのに変換されない結果（配列の中身のバイトや、配列の複製のアドレスが、ポインタとして読まれる）を正しいとする読み方は、どの文書からも出てこない
- 同じ配列を2回変換した2つのポインタ
  - どちらも同じ配列の先頭の要素を指すので、`==` で等しく、片方で書いた値はもう片方から読めるとした
- 要素の型
  - チュートリアルの例は `int` だけだが、「配列」と「ポインタ」は要素の型を分けていないので、要素の型によらず同じ規則とした
- 変換の後の配列の書き換え
  - ポインタは配列そのものを指すので、変換の後で配列の要素へ代入した値は、ポインタ越しに読めるとした
- 配列の外を指す位置の読み書き、長さ0の配列、配列の配列から「配列へのポインタ」への変換は、規則を定めた文が無いので、扱わない（読みは値を決めず、検査では配列の中の位置だけを使う）
-/

namespace CmVerify.Spec.Decay

/-- 配列の要素を指すポインタ（同じ配列の先頭から数えた、指す要素の位置） -/
structure Pointer where
  /-- 指す要素の位置 -/
  offset : Nat
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 固定長の配列から変換したポインタ（規則1。先頭の要素を指す） -/
@[cm_spec] def decay : Pointer := { offset := 0 }

/-- 配列の `i` 番目の要素のアドレス `&a[i]` -/
@[cm_spec] def elemAddr (i : Nat) : Pointer := { offset := i }

/-- `p + i`（`i` 個先の要素を指す） -/
@[cm_spec] def advance (p : Pointer) (i : Nat) : Pointer := { offset := p.offset + i }

/-- 同じ配列を指す2つのポインタの `p == q`（同じ要素を指すかどうか） -/
@[cm_spec] def same (p q : Pointer) : Bool := p.offset == q.offset

/-- `*p` の値（規則2。配列の外を指すときは、値を決めない） -/
@[cm_spec] def deref (array : List α) (p : Pointer) : Option α := array[p.offset]?

/-- `p[i]` と `*(p + i)` の値（規則2） -/
@[cm_spec] def index (array : List α) (p : Pointer) (i : Nat) : Option α := deref array (advance p i)

/-- 配列の要素への代入 `a[i] = v` の後の配列の中身（位置が配列の中のときだけに使う） -/
@[cm_spec] def write (array : List α) (i : Nat) (v : α) : List α := array.set i v

/-- `*p = v` の後の配列の中身（規則3） -/
@[cm_spec] def store (array : List α) (p : Pointer) (v : α) : List α := write array p.offset v

/-- `p[i] = v` と `*(p + i) = v` の後の配列の中身（規則3） -/
@[cm_spec] def storeAt (array : List α) (p : Pointer) (i : Nat) (v : α) : List α := store array (advance p i) v

/-- 変換したポインタ越しに、先頭から `n` 個の要素を順に読んだ値（`p[0]` から `p[n - 1]`） -/
@[cm_spec] def view (array : List α) (n : Nat) : List (Option α) := (List.range n).map (index array decay)

/-- 配列の中身を変える操作 -/
inductive Step (α : Type) where
  /-- 配列の要素への代入 `a[i] = v` -/
  | writeArray (i : Nat) (v : α)
  /-- 配列から変換したポインタ越しの書き込み `p[i] = v`（`*p = v` は `i` が `0` の場合） -/
  | writePointer (i : Nat) (v : α)
  /-- 固定長の配列の仮引数（値渡しされた複製）の要素への代入 -/
  | writeCopy (i : Nat) (v : α)
  deriving Repr, BEq, Inhabited

/--
操作を1つ行った後の配列の中身。

- 配列への代入と、変換したポインタ越しの書き込みは、同じ位置の要素を置き換える（規則3）
- 複製への代入は、配列を変えない（規則4）
-/
@[cm_spec] def step (array : List α) : Step α → List α
  | .writeArray i v => write array i v
  | .writePointer i v => storeAt array decay i v
  | .writeCopy _ _ => array

/-- 操作を順に行った後の配列の中身 -/
@[cm_spec] def run (array : List α) (steps : List (Step α)) : List α := steps.foldl step array

/-- 変換したポインタは、先頭の要素のアドレスと同じである -/
theorem decay_eq_elemAddr : decay = elemAddr 0 := rfl

/-- 同じ配列から変換した2つのポインタは等しい -/
theorem same_decay : same decay decay = true := rfl

/-- 変換したポインタと `&a[i]` が等しいのは、`i` が `0` のときだけである -/
theorem same_decay_elemAddr (i : Nat) : same decay (elemAddr i) = (i == 0) := by
  cases i <;> rfl

/-- `*p` は、配列の先頭の要素である -/
theorem deref_decay (array : List α) : deref array decay = array[0]? := rfl

/-- `p[i]` と `*(p + i)` は、配列の `i` 番目の要素である -/
theorem index_decay (array : List α) (i : Nat) : index array decay i = array[i]? := by
  simp [index, deref, advance, decay]

/-- ポインタ越しの `p[i] = v` は、配列の要素への代入 `a[i] = v` と同じ結果になる -/
theorem storeAt_decay (array : List α) (i : Nat) (v : α) : storeAt array decay i v = write array i v := by
  simp [storeAt, store, advance, decay]

/-- `*p = v` は、配列の先頭の要素への代入と同じ結果になる -/
theorem store_decay (array : List α) (v : α) : store array decay v = write array 0 v := rfl

/-- ポインタ越しに書いた値は、同じ位置から読める -/
theorem index_storeAt_same (array : List α) (i : Nat) (v : α) (h : i < array.length) :
    index (storeAt array decay i v) decay i = some v := by
  simp [index, deref, storeAt, store, write, advance, decay, h]

witness index_storeAt_same [1, 2] 0 5 (by decide)

/-- ポインタ越しの書き込みは、他の位置の要素を変えない -/
theorem index_storeAt_other (array : List α) (i j : Nat) (v : α) (h : i ≠ j) :
    index (storeAt array decay i v) decay j = index array decay j := by
  simp [index, deref, storeAt, store, write, advance, decay, h]

witness index_storeAt_other [1, 2] 0 1 5 (by decide)

/-- ポインタ越しの書き込みは、配列の長さを変えない -/
theorem length_storeAt (array : List α) (p : Pointer) (i : Nat) (v : α) :
    (storeAt array p i v).length = array.length := by
  simp [storeAt, store, write]

/-- 配列の要素へ代入した値は、変換したポインタ越しに、同じ位置から読める -/
theorem index_write_same (array : List α) (i : Nat) (v : α) (h : i < array.length) :
    index (write array i v) decay i = some v := by
  simp [index, deref, write, advance, decay, h]

witness index_write_same [1, 2] 0 5 (by decide)

/-- 変換したポインタ越しの書き込みの操作は、配列への代入の操作と同じ結果になる -/
theorem step_writePointer (array : List α) (i : Nat) (v : α) :
    step array (.writePointer i v) = step array (.writeArray i v) :=
  storeAt_decay array i v

/-- 複製への代入は、配列を変えない -/
theorem step_writeCopy (array : List α) (i : Nat) (v : α) : step array (.writeCopy i v) = array := rfl

/-- 変換したポインタ越しに、配列の長さだけ読んだ値は、配列の中身と同じである -/
theorem view_length (array : List α) : view array array.length = array.map some := by
  apply List.ext_getElem?
  intro i
  by_cases h : i < array.length
  · simp [view, index_decay, h]
  · simp [view, h]

end CmVerify.Spec.Decay
