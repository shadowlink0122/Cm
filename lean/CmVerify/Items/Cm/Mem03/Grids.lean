import CmVerify.Items.Cm.Mem03.Arrays

/-!
# CM-MEM-03 の、多次元の固定長配列の添字

多次元の固定長配列の、それぞれの次元の添字に、整数の型 `T` の値を使う。
`E[4][3]` は「`E[4]` が3個」なので、`m[i][j]` の `i` は `0` から `2`、`j` は `0` から `3` である。

| 形 | 型 | `T` の添字 |
|---|---|---|
| `inner` | `E[n][3]` | 内側（`m[i][x]`） |
| `outer` | `E[3][n]` | 外側（`m[x][j]`。1つの行 `E[3] row = m[x];` も取り出す） |
| `middle` | `E[2][n][3]` | 3次元の真ん中（`m[i][x][j]`） |
| `both` | `E[20][13]` | 両方（`m[x][y]`） |

- `grid_get_<形>_<要素>_<整数>`: 読む
- `grid_put_<形>_<要素>_<整数>`: 書いた後で、全ての要素を調べる
- `grid_long_<形>_<整数>`: 1つの次元の長さが70000の配列（16ビット以上の型）

要素には、メモリに並ぶ順の番号から決まる値を入れるので、次元や行の取り違えがあると、出力が変わる。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)

/-- 多次元の配列の形 -/
inductive Shape where
  | inner
  | outer
  | middle
  | both
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Shape

def all : List Shape := [.inner, .outer, .middle, .both]

/-- 検査の名前に使う名前 -/
def tag : Shape → String
  | .inner => "inner"
  | .outer => "outer"
  | .middle => "middle"
  | .both => "both"

/-- それぞれの次元の長さ（外側から順に並べる。2次元の配列は、いちばん外側を `1` とする） -/
def dims (s : Shape) (n : Nat) : Nat × Nat × Nat :=
  match s with
  | .inner => (1, 3, n)
  | .outer => (1, n, 3)
  | .middle => (3, n, 2)
  | .both => (1, 13, 20)

/-- 配列の型の、大きさの並び（Cmの書き方では、内側の次元から左に書く） -/
def suffix (s : Shape) (n : Nat) : String :=
  let (a, b, c) := s.dims n
  if s == .middle then s!"[{c}][{b}][{a}]" else s!"[{c}][{b}]"

/-- 要素を指す式（`i`、`x`、`j` は、外側から順の添字） -/
def path (s : Shape) (m i x j : String) : String :=
  if s == .middle then s!"{m}[{i}][{x}][{j}]" else s!"{m}[{x}][{j}]"

end Shape

#guard Shape.inner.suffix 256 == "[256][3]" && Shape.outer.suffix 256 == "[3][256]" && Shape.middle.suffix 256 == "[2][256][3]"

/-- 3次元の並び（外側から `a` 個、`b` 個、`c` 個。値の番号は、メモリに並ぶ順） -/
def cubeOf (a b c : Nat) : List (List (List Cell)) :=
  (List.range a).map fun i => (List.range b).map fun x => (List.range c).map fun j => .num ((i * b + x) * c + j)

/-- 3次元の並びの要素 -/
def readCube (cube : List (List (List Cell))) (i x j : Int) : Option Cell :=
  (Index.readArray cube i).bind (Index.readRow · x j)

/-- 3次元の並びの要素へ書いた後の中身 -/
def writeCube (cube : List (List (List Cell))) (i x j : Int) (v : Cell) : Option (List (List (List Cell))) :=
  (Index.readArray cube i).bind fun grid => (Index.writeRow grid x j v).bind fun grid => Index.writeArray cube i grid

-- 使う番号は、値を作れる範囲に収まる
#guard Shape.all.all fun s => let (a, b, c) := s.dims 300; a * b * c < 71000

/-- 添字を確かめる次元の長さ（多次元の配列では、どの型も300個までにして、16ビット以上の型の大きい値は、長い次元の検査で使う） -/
def gridLen (t : IndexTy) : Nat := min 300 (shortLen t)

/-- 配列の宣言と、全ての要素へ値を入れる文 -/
def gridSetup (s : Shape) (e : Elem) (n : Nat) (keyword : String := "") : List String :=
  let (a, b, c) := s.dims n
  let write := s!"{s.path "m" "u" "v" "w"} = {e.gen s!"(u * {b} + v) * {c} + w"};"
  [s!"{keyword}{e.ty}{s.suffix n} m;"] ++ loop "u" a (loop "v" b (loop "w" c [write]))

/-- 最初に入れた値と違う要素を、番号を付けて出力する文 -/
def gridScan (s : Shape) (e : Elem) (n : Nat) : List String :=
  let (a, b, c) := s.dims n
  let element := s.path "m" "f" "g" "h"
  loop "f" a (loop "g" b (loop "h" c [
    s!"int k = (f * {b} + g) * {c} + h;",
    s!"if (!same_{e.tag}({element}, k)) \{ show_at_{e.tag}(k, {element}); }"]))

/-- 添字の組（外側、`x` の次元、内側。`T` の値は、`x` の次元か内側に使う） -/
def gridSpots (s : Shape) (t : IndexTy) (n : Nat) : List (Int × Int × Int) :=
  let vs := indexes t n
  match s with
  | .inner => vs.flatMap fun v => [(0, 0, v), (0, 1, v), (0, 2, v)]
  | .outer => vs.flatMap fun v => [(0, v, 0), (0, v, 2)]
  | .middle => vs.flatMap fun v => [(0, v, 0), (1, v, 1), (2, v, 0)]
  | .both => [(0, 0, 0), (0, 12, 19), (0, 7, 3), (0, 3, 7), (0, 1, 19)]

/-- 添字の型（`T` を使う次元は `T`、他の次元は `int`） -/
def gridTypes (s : Shape) (t : IndexTy) : IndexTy × IndexTy :=
  match s with
  | .inner => (.int, t)
  | .outer | .middle => (t, .int)
  | .both => (t, t)

/-- 添字の組を順に使って回すループ -/
def eachSpot (s : Shape) (t : IndexTy) (spots : List (Int × Int × Int)) (body : List String) : List String :=
  let (tx, tj) := gridTypes s t
  (if s == .middle then [valuesDecl .int "outs" (spots.map (·.1))] else []) ++
  [valuesDecl tx "mids" (spots.map (·.2.1)), valuesDecl tj "ins" (spots.map (·.2.2))] ++
  loop "r" spots.length (
    (if s == .middle then ["int i = outs[r];"] else []) ++ [s!"{tx.name} x = mids[r];", s!"{tj.name} j = ins[r];"] ++ body)

/-- 添字の組の説明 -/
def spotText (s : Shape) (t : IndexTy) (spot : Int × Int × Int) : String :=
  let (i, x, j) := spot
  let name := s.path "m" (toString i) (toString x) (toString j)
  s!"{t.name} の添字の {name}"

/-- 多次元の配列を読む検査 -/
def gridGetCase (s : Shape) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := gridLen t
  let (a, b, c) := s.dims n
  let cube := cubeOf a b c
  let spots := gridSpots s t n
  let row := s == .outer
  { name := s!"grid_get_{s.tag}_{e.tag}_{t.name}"
    decls := e.readDecls
    body := gridSetup s e n ++ eachSpot s t spots ([e.showStmt (s.path "m" "i" "x" "j")] ++
      (if row then [s!"{e.ty}[3] row = m[x];", e.showStmt "row[j]"] else []) ++
      [s!"{e.ty}* p = &{s.path "m" "i" "x" "j"};", e.showStmt "*p"])
    expect := spots.flatMap fun (i, x, j) =>
      let line := cellLine e (readCube cube i x j)
      let what := spotText s t (i, x, j)
      [line what] ++
      (if row then
        [cellLine e (((Index.readArray cube i).bind (Index.readArray · x)).bind (Index.readArray · j)) s!"{what} を、行を取り出して読んだ値"]
       else []) ++ [line s!"{what} のアドレスの指す値"] }

/-- 多次元の配列へ書く検査 -/
def gridPutCase (s : Shape) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := gridLen t
  let (a, b, c) := s.dims n
  let cube := cubeOf a b c
  let spots := gridSpots s t n
  let after := spots.zipIdx.foldlM (fun cube ((i, x, j), r) => writeCube cube i x j (.num (fresh r))) cube
  let flat := fun (cube : List (List (List Cell))) => (cube.map List.flatten).flatten
  { name := s!"grid_put_{s.tag}_{e.tag}_{t.name}"
    decls := e.writeDecls
    body := gridSetup s e n ++ eachSpot s t spots [s!"{s.path "m" "i" "x" "j"} = {e.gen s!"{fresh 0} + r"};"] ++
      gridScan s e n ++ [printLine "end"]
    expect := putLines e (flat cube) (after.map flat) s!"{t.name} の添字の書き込み（位置は、メモリに並ぶ順の番号）" ++
      [Line.exact "end" "最後の行"] }

/-! ## 長い次元 -/

/-- 長い次元の検査に使う、短い方の次元の長さ -/
def longRows : Nat := 2

/--
1つの次元の長さが70000の配列の検査。
要素は `int` で、値は、メモリに並ぶ順の番号である。
-/
def gridLongCase (outer : Bool) (t : IndexTy) : ExecCase :=
  let vs := (indexes t longLen).filter fun v => v == 0 || v == 200 || v ≥ 32767
  -- 番号は、外側の添字と内側の添字から決まる
  let number := fun (i j : Int) => if outer then i * longRows + j else i * longLen + j
  let shape := if outer then s!"[{longRows}][{longLen}]" else s!"[{longLen}][{longRows}]"
  let (rows, cols) := if outer then (longLen, longRows) else (longRows, longLen)
  let element := if outer then "m[x][1]" else "m[1][x]"
  let position := fun (v : Int) => if outer then (v, (1 : Int)) else (1, v)
  let known := fun (i j : Int) =>
    ((Index.position rows i).bind fun i => (Index.position cols j).map fun j => number i j)
  let show_ := fun (v : Int) => (((known (position v).1 (position v).2).map toString).getD undefinedText)
  { name := s!"grid_long_{if outer then "outer" else "inner"}_{t.name}"
    decls := []
    body := [s!"static int{shape} m;"] ++
      loop "v" rows (loop "w" cols [s!"m[v][w] = v * {cols} + w;"]) ++
      eachValue t "x" vs [printAll [element], s!"{element} = -1 - xi;"] ++
      loop "g" rows (loop "h" cols [s!"if (m[g][h] != g * {cols} + h) \{ {printAll ["g", "h", "m[g][h]"]} }"])
    expect :=
      (vs.map fun v => Line.exact (show_ v) s!"{t.name} の x = {v} のときの {element}") ++
      (vs.zipIdx.map fun (v, i) =>
        let (g, h) := position v
        Line.exact s!"{g} {h} {-1 - (i : Int)}" s!"{t.name} の x = {v} の {element} への書き込みの後の要素") }

/-- 多次元の配列の検査に使う要素の型（2次元の、1つの次元を確かめる形だけ、構造体も使う） -/
def gridElems : Shape → List Elem
  | .inner | .outer => [.long, .tri]
  | .middle | .both => [.long]

/-- 多次元の配列の検査 -/
def gridCases : List ExecCase :=
  Shape.all.flatMap fun s => (elemIndexPairs (gridElems s)).flatMap fun (e, t) => [gridGetCase s e t, gridPutCase s e t]

/-- 長い次元の検査 -/
def gridLongCases : List ExecCase := [false, true].flatMap fun outer => wideTypes.map fun t => gridLongCase outer t

end CmVerify.Items.Cm.Mem03
