/-!
# 多次元の固定長配列の、添字と要素の対応

固定長配列（1次元から多次元まで）の値を、型に書いた次元ごとの大きさの並びと、要素の並びで表し、添字の並びを指定した読み出し、書き込み、低い次元の部分配列の取り出しを書く。
配列の値は、Leanの値として持つので、取り出した部分配列や、関数へ渡した配列は、元の配列と別の値になる（複製である）。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「多次元配列」
  - 「配列サフィックスは左から積みます: `int[4][3]` は「`int[4]` が3個」、つまり3行×4列の2次元配列です。」
  - 例の注釈「2次元配列（int[4]の行が3個）」「ループでアクセス（外側の添字が行、内側が列）」
  - 例: `int[4][3] matrix;` を、`i` が `0` から `2`、`j` が `0` から `3` の `matrix[i][j] = i * 4 + j;` で埋める
  - 例: `int d = matrix.dim();  // 2（次元数）`
- `docs/tutorials/ja/basics/arrays.md` の「低次元部分配列の取り出し」
  - 「多次元配列に低次元の添字を与えると、部分配列がコピーで取り出せます。」
  - 「`auto` による推論、関数引数・戻り値、任意の要素型（`double`・`string`・構造体等）とスライスにも対応します。」
  - 例: `int[3][3][3] cube; cube[2][1][0] = 7;` の後の `int[3] row = cube[2][1];`（注釈「最内1次元をコピーで取り出す」）と `auto plane = cube[2];`（注釈「int[3][3] と推論される」）
  - 例: `row[0]` は `7` で、`row[0] = 99;` の後も `cube[2][1][0]` は `7` である（注釈「コピーなので元のcubeへは波及しない」）
  - 例の注釈「要素数が合わない取り出しは型エラーになる」
- `docs/tutorials/ja/basics/arrays.md` の「基本的な使い方」
  - `int[5] numbers;` の注釈「基本的な配列宣言（ゼロ初期化）」
  - `int[5] partial = [1, 2];  // [1, 2, 0, 0, 0]`（注釈「部分初期化（残りは0）」）
- `docs/tutorials/ja/basics/arrays.md` の「要素の型検査」
  - 例: `int[2][2] m = [[1, 2], [3, 4]];`
- `docs/tutorials/ja/basics/arrays.md` の「要素のアクセス」
  - 「固定長配列への範囲外の定数添字（負値を含む）はコンパイルエラーになります」
- `docs/tutorials/ja/basics/arrays.md` の「メソッド一覧」
  - `.size()` / `.len()` / `.length()` は「要素数」、`.dim()` は「次元数（多次元配列用）」
- `docs/tutorials/ja/basics/functions.md` の「固定長配列の引数」
  - 「固定長配列（`int[3]` など）の引数も値渡しで、配列全体がコピーされます。」
  - 「呼び出し先で要素を書き換えても、呼び出し元の配列は変わりません」
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 「構造体・ユニオン・固定長配列はフィールド/要素が再帰的にゼロ初期化され」
- `docs/design/CANONICAL_SPEC.md` の10.19節
  - 「定数だけを要素・フィールドに持つ固定長配列のリテラルと構造体リテラル（省いた末尾の要素と省いたフィールドはゼロ値）」
- `docs/design/cm_grammar.md` の型と後置式の文法
  - `type '[' const_expr ']'`（配列）と、`postfix_expr '[' expression ']'`（配列添字）

規則は次のとおりである。

1. 型 `T[n1][n2]…[nk]` は、「`T[n1]…[n(k-1)]` が `nk` 個」の配列である（配列のサフィックスは左から積む）
   - 最後に書いた大きさ `nk` が、いちばん外側の配列の要素の数になる
   - 最初に書いた大きさ `n1` が、いちばん内側の配列の要素の数になる
2. 添字は、外側から書く。`a[i1][i2]…[ik]` の `i1` は `nk` 個の中から選び、`ik` は `n1` 個の中から選ぶ
   - 添字の大きさの並び（外側から）は、型に書いた大きさの並びを逆にしたものになる（`int[4][3]` なら、`3`、`4` の順）
3. 全ての次元の添字を書いた `a[i1]…[ik]` は、1つの要素を指す。添字の並びが違えば、違う要素である
4. 要素への書き込みは、その添字の要素だけを変える。同じ添字で読むと、書いた値が読める
5. 次元の数より少ない添字を書いた `a[i1]…[ij]` は、残りの次元の配列（型は `T[n1]…[n(k-j)]`）を、複製で取り出す
   - 取り出した配列の要素 `[i(j+1)]…[ik]` は、取り出したときの `a[i1]…[ik]` と同じ値である
6. 要素の数（`size()`、`len()`、`length()`）は、いちばん外側の配列の要素の数（`nk`）である
7. 次元数（`dim()`）は、型に書いた大きさの数（`k`）である
8. 初期化子の無い宣言は、全ての要素がゼロ値になる
9. 配列リテラルの初期化は、リテラルの `i` 番目の要素を、配列の `i` 番目の要素にする。省いた末尾の要素は、ゼロ値になる

仕様に明記が無く、次のように決めた（人が確認する点）。

- 多次元の配列の `len()` の値
  - 「メソッド一覧」は「要素数」としか書いていない
  - 「`int[4][3]` は「`int[4]` が3個」」という説明から、`int[4][3]` の要素は `int[4]` で、要素数は `3` とした（全ての次元の積の `12` ではない）
- 1次元の配列の `dim()` の値
  - 「メソッド一覧」は「次元数（多次元配列用）」と書いていて、例は2次元の `2` だけである
  - 型に書いた大きさの数として、1次元の配列は `1` とした
- 取り出した部分配列の `len()` と `dim()`
  - 部分配列は、残りの次元の配列（規則5）なので、その型の値とした（`int[4][3]` の `m[0]` は `int[4]` で、`len()` は `4`、`dim()` は `1`）
- 入れ子の配列リテラルの、内側のリテラルで省いた末尾の要素
  - チュートリアルの例は1次元（`int[5] partial = [1, 2];`）で、10.19節は「省いた末尾の要素」としか書いていない
  - 外側の配列の要素は内側の配列なので、省いた行は、全ての要素がゼロ値の配列（10.6節）とした
  - 内側のリテラルにも同じ規則を当てて、内側で省いた末尾の要素もゼロ値とした
- 要素の並びの順
  - この定義は、要素を、外側の添字の小さい順（同じ外側の添字の中では、内側の添字の小さい順）に並べて持つ
  - これは値の表し方で、メモリの上の配置を定めるものではない（チュートリアルの「パフォーマンス最適化」は、多次元の配列を内部で1次元へ変換することを「ユーザーに透過的」と書いている）

次の場合は、値を定めない（関数は `none` を返す）。

- どれかの添字が、その次元の大きさ以上である（定数の添字はコンパイルエラーになり、実行時の値の添字の結果は規定されていない）
- 添字の数が、次元の数より多い
- 要素の読み書きで、添字の数が次元の数より少ない（部分配列の取り出しになる）
- 配列リテラルの要素の数が、宣言した要素の数より多い

負の添字と、`int` でない型の添字は、この定義では扱わない（添字は自然数で表す）。
-/

namespace CmVerify.Spec

/-- 多次元の固定長配列の値 -/
structure Grid (α : Type) where
  /-- 型に書いた順の、次元ごとの大きさ（`int[4][3]` なら `[4, 3]`、`int[5]` なら `[5]`） -/
  dims : List Nat
  /-- 要素の並び（外側の添字の小さい順。同じ外側の添字の中では、内側の添字の小さい順） -/
  cells : List α
  deriving Repr, BEq, Inhabited

namespace Grid

/-- 大きさの並びの積 -/
def product (ns : List Nat) : Nat := ns.foldl (· * ·) 1

/-- 添字を書く順（外側から）の、次元ごとの大きさ（規則2。`int[4][3]` なら `[3, 4]`） -/
def shape (g : Grid α) : List Nat := g.dims.reverse

/-- 全ての次元を合わせた、要素の数 -/
def count (g : Grid α) : Nat := product g.dims

/-- 要素の並びの長さが、型から決まる要素の数と同じである -/
def wellFormed (g : Grid α) : Bool := g.cells.length == g.count

/--
添字の並び（外側から）が指す、要素の並びの中の位置（規則2と規則3）。

- `sizes` は、添字を書く順（外側から）の、次元ごとの大きさである
- 添字の数が次元の数より少ないときは、その添字が選ぶ部分配列の、先頭の要素の位置になる
- どれかの添字が範囲の外にあるか、添字の数が次元の数より多いときは、位置が無い
-/
def offset? : (sizes idx : List Nat) → Option Nat
  | _, [] => some 0
  | [], _ :: _ => none
  | n :: rest, i :: is =>
    if i < n then (offset? rest is).map (i * product rest + ·) else none

/-- 大きさの並び `sizes`（外側から）の配列の、全ての添字の並び（要素の並びと同じ順） -/
def indices : (sizes : List Nat) → List (List Nat)
  | [] => [[]]
  | n :: rest => (List.range n).flatMap fun i => (indices rest).map (i :: ·)

/-- 全ての次元の添字を書いた読み出し（規則3） -/
def get? (g : Grid α) (idx : List Nat) : Option α :=
  if idx.length == g.dims.length then (offset? g.shape idx).bind (g.cells[·]?) else none

/-- 全ての次元の添字を書いた書き込み（規則4。その添字の要素だけが変わる） -/
def set? (g : Grid α) (idx : List Nat) (v : α) : Option (Grid α) :=
  if idx.length == g.dims.length then
    (offset? g.shape idx).map fun p => { g with cells := g.cells.set p v }
  else none

/--
次元の数より少ない添字を書いた、部分配列の取り出し（規則5）。
結果は、残りの次元の配列で、元の配列とは別の値である。
-/
def sub? (g : Grid α) (idx : List Nat) : Option (Grid α) :=
  if idx.length < g.dims.length then
    (offset? g.shape idx).map fun p =>
      let dims := g.dims.take (g.dims.length - idx.length)
      { dims, cells := (g.cells.drop p).take (product dims) }
  else none

/-- 要素の数（規則6。`size()`、`len()`、`length()` の値で、いちばん外側の配列の要素の数） -/
def len (g : Grid α) : Nat := g.dims.getLast?.getD 0

/-- 次元数（規則7。`dim()` の値） -/
def dim (g : Grid α) : Nat := g.dims.length

/-- 全ての要素が `v` の配列（規則8。`v` にゼロ値を渡すと、初期化子の無い宣言の値になる） -/
def replicate (dims : List Nat) (v : α) : Grid α :=
  { dims, cells := List.replicate (product dims) v }

/-- 添字の並び（外側から）で決まる値を、全ての要素に入れた配列 -/
def tabulate (dims : List Nat) (f : List Nat → α) : Grid α :=
  { dims, cells := (indices dims.reverse).map f }

/-- 並びを、`n` 個ずつに分ける -/
def chunks (n : Nat) (xs : List α) : List (List α) :=
  if n == 0 then [] else (List.range (xs.length / n)).map fun i => (xs.drop (i * n)).take n

/-- いちばん内側の配列ごとに分けた、要素の並び（1次元の配列は、全体が1つの行になる） -/
def rows (g : Grid α) : List (List α) := chunks (g.dims.head?.getD 0) g.cells

/-- 並びの末尾を、長さが `n` になるまで `zero` で埋める（規則9。`n` より長い並びは、値を定めない） -/
def pad (zero : α) (n : Nat) (xs : List α) : Option (List α) :=
  if xs.length ≤ n then some (xs ++ List.replicate (n - xs.length) zero) else none

/-- 1次元の配列リテラルで初期化した、型 `T[n]` の配列（規則9） -/
def literal1 (zero : α) (n : Nat) (xs : List α) : Option (Grid α) :=
  (pad zero n xs).map fun cells => { dims := [n], cells }

/--
2段の入れ子の配列リテラルで初期化した、型 `T[inner][outer]` の配列（規則9）。
リテラルの要素（行）は `inner` 個までの値の並びで、行は `outer` 個まで書ける。
-/
def literal2 (zero : α) (inner outer : Nat) (xss : List (List α)) : Option (Grid α) :=
  (xss.mapM (pad zero inner)).bind fun rs =>
    (pad (List.replicate inner zero) outer rs).map fun full =>
      { dims := [inner, outer], cells := full.flatten }

/--
3段の入れ子の配列リテラルで初期化した、型 `T[inner][middle][outer]` の配列（規則9）。
-/
def literal3 (zero : α) (inner middle outer : Nat) (xsss : List (List (List α))) : Option (Grid α) :=
  (xsss.mapM fun xss => (literal2 zero inner middle xss).map (·.cells)).bind fun ps =>
    (pad (List.replicate (inner * middle) zero) outer ps).map fun full =>
      { dims := [inner, middle, outer], cells := full.flatten }

end Grid

end CmVerify.Spec
