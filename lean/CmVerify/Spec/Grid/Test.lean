import CmVerify.Spec.Grid

/-!
# `Spec/Grid.lean` の定義の確認

`Spec/Grid.lean` の定義を、ビルドのときに次の方法で確かめる。

- 文書に書かれた例（`docs/tutorials/ja/basics/arrays.md` の「多次元配列」の `matrix`、「低次元部分配列の取り出し」の `cube` と `row` と `plane`、「基本的な使い方」の `partial`、「要素の型検査」の `m`）
- 規則から手で決まる例（正方でない2次元と3次元の配列の、添字と位置の対応）
- 小さい形の全ての配列についての性質（添字の並びと位置が1対1に対応する、書き込みが他の要素を変えない、部分配列の要素が元の配列の要素と同じである、など）
- 値を定めない場合（範囲の外の添字、添字の数の過不足、要素の多すぎるリテラル）
-/

namespace CmVerify.Spec.Grid.Test

open CmVerify.Spec

/-- 確認に使う形（型に書いた順の大きさの並び。正方でない形と、大きさが1の次元を含む） -/
def shapes : List (List Nat) :=
  [[1], [2], [5], [4, 3], [3, 4], [1, 5], [5, 1], [2, 2], [2, 3, 5], [5, 3, 2], [3, 3, 3], [4, 1, 2], [1, 1, 1]]

/-- 位置の番号を要素にした配列（要素は、全て違う値になる） -/
def numbered (dims : List Nat) : Grid Nat :=
  { dims, cells := List.range (Grid.product dims) }

/-- 配列の全ての添字の並び（外側から） -/
def allIndices (g : Grid α) : List (List Nat) := Grid.indices g.shape

-- チュートリアルの `int[4][3] matrix` を `matrix[i][j] = i * 4 + j` で埋めた配列
/-- `int[4][3] matrix` を、`matrix[i][j] = i * 4 + j` で埋めた配列 -/
def matrix : Grid Nat :=
  Grid.tabulate [4, 3] fun idx =>
    match idx with
    | [i, j] => i * 4 + j
    | _ => 0

-- 添字を書く順の大きさは、3（行）、4（列）である
#guard matrix.shape == [3, 4]
#guard matrix.wellFormed
-- 行ごとに並べると、`i * 4 + j` の値が、行の順、列の順に並ぶ
#guard matrix.rows == [[0, 1, 2, 3], [4, 5, 6, 7], [8, 9, 10, 11]]
-- 外側の添字が行、内側の添字が列である
#guard matrix.get? [0, 0] == some 0
#guard matrix.get? [0, 3] == some 3
#guard matrix.get? [1, 0] == some 4
#guard matrix.get? [2, 3] == some 11
-- 行の添字は3未満、列の添字は4未満である
#guard matrix.get? [3, 0] == none
#guard matrix.get? [0, 4] == none
#guard matrix.get? [2, 4] == none
-- `matrix.dim()` は2で、要素数は3（`int[4]` が3個）である
#guard matrix.dim == 2
#guard matrix.len == 3
-- 行を取り出すと、`int[4]` になる
#guard matrix.sub? [1] == some { dims := [4], cells := [4, 5, 6, 7] }
#guard (matrix.sub? [1]).map (·.len) == some 4
#guard (matrix.sub? [1]).map (·.dim) == some 1

-- チュートリアルの `int[3][3][3] cube; cube[2][1][0] = 7;`
/-- 初期化子の無い `int[3][3][3] cube` -/
def cubeZero : Grid Nat := Grid.replicate [3, 3, 3] 0

/-- `cube[2][1][0] = 7;` の後の `cube` -/
def cube : Grid Nat := (cubeZero.set? [2, 1, 0] 7).getD cubeZero

#guard cubeZero.cells.all (· == 0)
#guard cubeZero.count == 27
#guard cube.get? [2, 1, 0] == some 7
-- 書いた要素のほかは、0 のままである
#guard (allIndices cube).all fun idx => idx == [2, 1, 0] || cube.get? idx == some 0
-- `int[3] row = cube[2][1];` は、`[7, 0, 0]` になる
#guard cube.sub? [2, 1] == some { dims := [3], cells := [7, 0, 0] }
-- `auto plane = cube[2];` は、`int[3][3]` になり、`plane[1][0]` が7である
#guard (cube.sub? [2]).map (·.dims) == some [3, 3]
#guard (cube.sub? [2]).bind (·.get? [1, 0]) == some 7
#guard (cube.sub? [2]).map (·.cells) == some [0, 0, 0, 7, 0, 0, 0, 0, 0]

/-- `int[3] row = cube[2][1];` で取り出した `row` -/
def row : Grid Nat := (cube.sub? [2, 1]).getD (Grid.replicate [3] 0)

/-- `row[0] = 99;` の後の `row` -/
def rowChanged : Grid Nat := (row.set? [0] 99).getD row

-- `row[0] = 99;` は `row` だけを変え、`cube[2][1][0]` は7のままである（複製である）
#guard rowChanged.get? [0] == some 99
#guard cube.get? [2, 1, 0] == some 7
-- 元の `cube` を書き換えても、取り出した `row` は変わらない
#guard ((cube.set? [2, 1, 0] 55).bind (·.get? [2, 1, 0])) == some 55
#guard row.get? [0] == some 7
-- 要素の数が合わない取り出し（`int[2] bad = cube[2][1];`）は、取り出した配列の型が `int[3]` なので、型が合わない
#guard (cube.sub? [2, 1]).map (·.dims) != some [2]

-- `int[5] numbers;` は、全ての要素が0である
#guard (Grid.replicate [5] 0 : Grid Nat) == { dims := [5], cells := [0, 0, 0, 0, 0] }
-- `int[5] partial = [1, 2];` は、`[1, 2, 0, 0, 0]` になる
#guard Grid.literal1 0 5 [1, 2] == some { dims := [5], cells := [1, 2, 0, 0, 0] }
-- `int[3] values = [1, 2, 3];`
#guard Grid.literal1 0 3 [1, 2, 3] == some { dims := [3], cells := [1, 2, 3] }
-- 要素が多すぎるリテラルは、値を定めない
#guard Grid.literal1 0 2 [1, 2, 3] == none
-- `int[2][2] m = [[1, 2], [3, 4]];`
#guard Grid.literal2 0 2 2 [[1, 2], [3, 4]] == some { dims := [2, 2], cells := [1, 2, 3, 4] }
#guard (Grid.literal2 0 2 2 [[1, 2], [3, 4]]).bind (·.get? [1, 0]) == some 3
-- 正方でない `int[2][3] n = [[1, 2], [3, 4], [5, 6]];` は、リテラルの行が、外側の添字に対応する
#guard (Grid.literal2 0 2 3 [[1, 2], [3, 4], [5, 6]]).bind (·.get? [2, 1]) == some 6
#guard (Grid.literal2 0 2 3 [[1, 2], [3, 4], [5, 6]]).bind (·.get? [0, 1]) == some 2
#guard (Grid.literal2 0 2 3 [[1, 2], [3, 4], [5, 6]]).bind (·.get? [1, 0]) == some 3
-- 省いた行は、全ての要素が0になり、内側で省いた末尾の要素も0になる
#guard Grid.literal2 0 2 3 [[1, 2]] == some { dims := [2, 3], cells := [1, 2, 0, 0, 0, 0] }
#guard Grid.literal2 0 2 3 [[1], [2], [3]] == some { dims := [2, 3], cells := [1, 0, 2, 0, 3, 0] }
#guard Grid.literal2 0 2 3 [] == some { dims := [2, 3], cells := [0, 0, 0, 0, 0, 0] }
-- 行が多すぎるリテラルと、行の要素が多すぎるリテラルは、値を定めない
#guard Grid.literal2 0 2 3 [[1, 2], [3, 4], [5, 6], [7, 8]] == none
#guard Grid.literal2 0 2 3 [[1, 2, 3]] == none
-- 3段の入れ子のリテラル（`int[2][3][2]` は、`int[2][3]` が2個）
#guard Grid.literal3 0 2 3 2 [[[1, 2], [3, 4], [5, 6]], [[7, 8], [9, 10], [11, 12]]]
  == some { dims := [2, 3, 2], cells := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] }
#guard (Grid.literal3 0 2 3 2 [[[1, 2], [3, 4], [5, 6]], [[7, 8], [9, 10], [11, 12]]]).bind (·.get? [1, 2, 0]) == some 11
#guard Grid.literal3 0 2 3 2 [[[1, 2]]] == some { dims := [2, 3, 2], cells := [1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] }
#guard Grid.literal3 0 2 3 2 [[[1, 2], [3, 4], [5, 6]], [[7, 8], [9, 10], [11, 12]], [[13]]] == none

-- 正方でない3次元の `int[2][3][5]`（`int[2][3]` が5個）の、添字と位置の対応
#guard (numbered [2, 3, 5]).shape == [5, 3, 2]
#guard Grid.offset? [5, 3, 2] [0, 0, 0] == some 0
#guard Grid.offset? [5, 3, 2] [0, 0, 1] == some 1
#guard Grid.offset? [5, 3, 2] [0, 1, 0] == some 2
#guard Grid.offset? [5, 3, 2] [1, 0, 0] == some 6
#guard Grid.offset? [5, 3, 2] [4, 2, 1] == some 29
-- 外側の添字は5未満、中の添字は3未満、内側の添字は2未満である
#guard Grid.offset? [5, 3, 2] [5, 0, 0] == none
#guard Grid.offset? [5, 3, 2] [0, 3, 0] == none
#guard Grid.offset? [5, 3, 2] [0, 0, 2] == none
-- 型に書いた順を逆にした `int[5][3][2]` では、範囲が逆になる
#guard Grid.offset? [2, 3, 5] [1, 2, 4] == some 29
#guard Grid.offset? [2, 3, 5] [2, 0, 0] == none
-- 添字の数が多すぎるときは、位置が無い
#guard Grid.offset? [5, 3, 2] [0, 0, 0, 0] == none
-- 添字の数が少ないときは、部分配列の先頭の位置になる
#guard Grid.offset? [5, 3, 2] [1] == some 6
#guard Grid.offset? [5, 3, 2] [1, 2] == some 10
#guard Grid.offset? [5, 3, 2] [] == some 0
-- `len()` はいちばん外側の要素の数で、`dim()` は次元数である
#guard (numbered [2, 3, 5]).len == 5
#guard (numbered [2, 3, 5]).dim == 3
#guard (numbered [5]).len == 5
#guard (numbered [5]).dim == 1
#guard ((numbered [2, 3, 5]).sub? [0]).map (·.len) == some 3
#guard ((numbered [2, 3, 5]).sub? [0]).map (·.dim) == some 2
#guard ((numbered [2, 3, 5]).sub? [0, 0]).map (·.len) == some 2
#guard ((numbered [2, 3, 5]).sub? [0, 0]).map (·.dim) == some 1

-- 全ての形で、要素の並びの長さが、型から決まる要素の数と同じである
#guard shapes.all fun d => (numbered d).wellFormed && (Grid.replicate d 0).wellFormed
#guard shapes.all fun d => (Grid.tabulate d fun idx => idx.length).wellFormed
-- 全ての形で、添字の並びの数が、要素の数と同じである
#guard shapes.all fun d => (allIndices (numbered d)).length == (numbered d).count
-- 全ての形で、添字の並びと位置が、1対1に対応する（どの要素も、他の要素と重ならない）
#guard shapes.all fun d =>
  (allIndices (numbered d)).map (Grid.offset? (numbered d).shape) == (List.range (numbered d).count).map some
-- 全ての形で、全ての添字の並びが読める
#guard shapes.all fun d => (allIndices (numbered d)).all fun idx => ((numbered d).get? idx).isSome
-- 全ての形で、どの次元でも、大きさと同じ添字は読めない
#guard shapes.all fun d =>
  (List.range d.length).all fun k =>
    let idx := (numbered d).shape.zipIdx.map fun (n, j) => if j == k then n else 0
    ((numbered d).get? idx).isNone
-- 全ての形で、添字の数が次元の数と違う読み書きは、値を定めない
#guard shapes.all fun d =>
  ((numbered d).get? (List.replicate (d.length + 1) 0)).isNone &&
  ((numbered d).get? (List.replicate (d.length - 1) 0)).isNone &&
  ((numbered d).set? (List.replicate (d.length + 1) 0) 1).isNone
-- 全ての形の全ての添字で、書いた値が同じ添字で読め、他の要素は変わらない
#guard shapes.all fun d =>
  let g := numbered d
  (allIndices g).all fun idx =>
    match g.set? idx 1000 with
    | some h =>
      h.dims == g.dims && h.wellFormed && h.get? idx == some 1000 &&
      (allIndices g).all fun other => other == idx || h.get? other == g.get? other
    | none => false
-- 全ての形で、添字の並びで決まる値を入れた配列は、同じ添字でその値が読める
#guard shapes.all fun d =>
  let g := Grid.tabulate d fun idx => idx
  (allIndices g).all fun idx => g.get? idx == some idx
-- 全ての形で、外側から1つか2つの添字で取り出した部分配列の要素は、元の配列の同じ添字の要素である
#guard shapes.all fun d =>
  let g := numbered d
  (List.range d.length).all fun k =>
    (Grid.indices (g.shape.take k)).all fun outer =>
      if k == 0 then (g.sub? outer).map (·.cells) == some g.cells
      else
        match g.sub? outer with
        | some s =>
          s.dims == d.take (d.length - k) && s.wellFormed &&
          (allIndices s).all fun inner => s.get? inner == g.get? (outer ++ inner)
        | none => false
-- 全ての次元の添字を書いた取り出しは、部分配列ではない
#guard shapes.all fun d => ((numbered d).sub? (List.replicate d.length 0)).isNone
-- 取り出した部分配列を書き換えても、元の配列は変わらない（値として別である）
#guard shapes.all fun d =>
  let g := numbered d
  d.length < 2 ||
    match g.sub? [0] with
    | some s => (s.set? (List.replicate (d.length - 1) 0) 1000).isSome && g == numbered d
    | none => false
-- 行ごとに分けた並びをつなぐと、要素の並びに戻る
#guard shapes.all fun d => (numbered d).rows.flatten == (numbered d).cells
#guard shapes.all fun d => (numbered d).rows.all fun r => r.length == d.head?.getD 0
-- 全ての要素を書いたリテラルは、添字の並びの順に要素が入る
#guard Grid.literal2 0 4 3 (numbered [4, 3]).rows == some (numbered [4, 3])
#guard Grid.literal3 0 2 3 5 (Grid.chunks 3 (numbered [2, 3, 5]).rows) == some (numbered [2, 3, 5])

end CmVerify.Spec.Grid.Test
