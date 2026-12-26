import CmVerify.Items.Cm.Mem03.Places

/-!
# CM-MEM-03 の、ポインタを置く場所と、入れ子のスライス

ポインタを、ローカル変数と仮引数のほかの場所に置いて、整数の型 `T` の値で、添字と加減算を書く。

| 場所 | ポインタの式 |
|---|---|
| `global` | グローバル変数 |
| `static` | 関数の中の `static` 変数 |
| `field` | 構造体のフィールド `h.at` |
| `arrow` | ポインタ越しの、構造体のフィールド `hp->at` |
| `element` | 配列の要素 `ps[k1]` |
| `list` | スライスの要素 `ps[k1]` |
| `call` | 関数の戻り値 `echo_pointer_long(p)` |

- `spot_get_<場所>_<整数>`: `P[n]`、`*(P + n)`、`*(n + P)`、`*(Q - n)` を読み、`&P[n]` の位置を確かめる
- `spot_put_<場所>_<整数>`: `P[n]` へ書いた後で、配列の全ての要素を調べる
- `spot_star_<場所>_<整数>`: `*(P + n)`、`*(Q - n)` へ書いた後で、配列の全ての要素を調べる

要素の型は `long` である。
配列に収まらない大きい値は、`CmVerify/Items/Cm/Mem03/Far.lean` の検査で、同じ場所のポインタに使う。

入れ子のスライスと、スライスを要素とする配列では、外側と内側の添字の、それぞれに `T` の値を使う。

| 形 | 型 | `T` の添字 | 範囲の外の添字 |
|---|---|---|---|
| `outer` | `long[][]` | 外側（`rows[x][j]`） | 使う |
| `inner` | `long[][]` | 内側（`rows[i][x]`） | 使う |
| `array_outer` | `long[3][]`（固定長配列のスライス） | 外側 | 使わない |
| `array_inner` | `long[n][]` | 内側 | 使わない |
| `in_array` | `long[][3]`（スライスの固定長配列） | 内側（書き込みだけ） | 使う |

- `rows_get_<形>_<整数>`: 2つの添字を続けて読む
- `rows_put_<形>_<整数>`: 2つの添字を続けて書いた後で、全ての要素と、全ての行の長さを調べる
- スライスの範囲の外の読み出しはゼロ値で、書き込みは何もしない（外側が範囲の外のときも同じ）
- 固定長配列を要素とするスライスの、範囲の外の二重の添字は、文書が規約の対象外としているので、使わない
- `in_array` の要素は、行を変数に取り出してから読む（2つの添字を続けた読み出しは、この項目では扱わない）
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-! ## ポインタを置く場所 -/

/-- ポインタを置く場所 -/
inductive Seat where
  | global
  | static
  | field
  | arrow
  | element
  | list
  | call
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Seat

def all : List Seat := [.global, .static, .field, .arrow, .element, .list, .call]

/-- 検査の名前に使う名前 -/
def tag : Seat → String
  | .global => "global"
  | .static => "static"
  | .field => "field"
  | .arrow => "arrow"
  | .element => "element"
  | .list => "list"
  | .call => "call"

/-- 要素の型 `e` のポインタをフィールドに持つ構造体の名前 -/
def holder (e : Elem) : String := s!"Seat{e.tag.capitalize}"

/-- 検査に要る宣言（`e` は、ポインタの指す要素の型） -/
def decls (s : Seat) (e : Elem) : List String :=
  match s with
  | .global => ["p", "q"].map fun x => s!"{e.ty}* g_seat_{x}_{e.tag} = null as {e.ty}*;"
  | .field | .arrow => [s!"struct {holder e} \{ int mark; {e.ty}* at; {e.ty}* end; }"]
  | .call => [s!"{e.ty}* echo_pointer_{e.tag}({e.ty}* p) \{ return p; }"]
  | _ => []

/-- 検査の関数の先頭に、1回だけ置く文 -/
def before (s : Seat) (e : Elem) : List String :=
  match s with
  | .static => ["p", "q"].map fun x => s!"static {e.ty}* kept_{x} = null as {e.ty}*;"
  | _ => []

/--
ポインタ `{v}p` と `{v}q` を、場所へ入れる文。
`v` は変数の名前の先頭に付ける文字で、`k1` と `k2` は、添字の型の `1` と `2` である。
-/
def setup (s : Seat) (e : Elem) (t : IndexTy) (v : String := "") : List String :=
  let value := s!"{holder e} \{ mark: 1, at: {v}p, end: {v}q }"
  let keys := [s!"{t.name} {v}k1 = 1;", s!"{t.name} {v}k2 = 2;"]
  match s with
  | .global => [s!"g_seat_p_{e.tag} = {v}p;", s!"g_seat_q_{e.tag} = {v}q;"]
  | .static => [s!"kept_p = {v}p;", s!"kept_q = {v}q;"]
  | .field => [s!"{holder e} {v}h = {value};"]
  | .arrow => [s!"{holder e} {v}h = {value};", s!"{holder e}* {v}hp = &{v}h;"]
  | .element => [s!"{e.ty}*[3] {v}ps = [{v}q, {v}p, {v}q];"] ++ keys
  | .list => [s!"{e.ty}*[] {v}ps = [{v}q, {v}p, {v}q];"] ++ keys
  | .call => []

/-- `setup` で場所へ入れた、2つのポインタを書く式 -/
def exprs (s : Seat) (e : Elem) (v : String := "") : String × String :=
  match s with
  | .global => (s!"g_seat_p_{e.tag}", s!"g_seat_q_{e.tag}")
  | .static => ("kept_p", "kept_q")
  | .field => (s!"{v}h.at", s!"{v}h.end")
  | .arrow => (s!"{v}hp->at", s!"{v}hp->end")
  | .element | .list => (s!"{v}ps[{v}k1]", s!"{v}ps[{v}k2]")
  | .call => (s!"echo_pointer_{e.tag}({v}p)", s!"echo_pointer_{e.tag}({v}q)")

end Seat

/-- ポインタを置く場所を変えて読む検査 -/
def seatGetCase (s : Seat) (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := shortLen t
  let vs := Reach.index.values t n
  let ms := Reach.minus.values t n
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let (x, y) := s.exprs e
  { name := s!"spot_get_{s.tag}_{t.name}"
    decls := e.readDecls ++ s.decls e
    body := [s!"long[{n}] a;"] ++ fill e "a" n ++
      [s!"long* p = &a[{p.offset}];", s!"long* q = &a[{q.offset}];"] ++ s.before e ++ s.setup e t ++
      eachValue t "n" vs [
        e.showStmt s!"{x}[n]", e.showStmt s!"*({x} + n)", e.showStmt s!"*(n + {x})", printAll [s!"&{x}[n] - &a[0]"]] ++
      eachValue t "m" ms [e.showStmt s!"*({y} - m)"]
    expect :=
      (vs.flatMap fun v =>
        let c := Index.load (cells n) p v
        [ cellLine e c s!"{t.name} の n = {v} のときの {x}[n]",
          cellLine e c s!"{t.name} の n = {v} のときの *({x} + n)",
          cellLine e c s!"{t.name} の n = {v} のときの *(n + {x})",
          Line.exact (((Index.plus p v).map fun r => toString (Index.gap r (elemAddr 0))).getD undefinedText)
            s!"{t.name} の n = {v} のときの &{x}[n] の位置" ]) ++
      (ms.map fun v =>
        cellLine e ((Index.minus q v).bind (Decay.deref (cells n))) s!"{t.name} の m = {v} のときの *({y} - m)") }

/-- ポインタを置く場所を変えて、`P[n]` へ書く検査 -/
def seatPutCase (s : Seat) (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := shortLen t
  let vs := Reach.index.values t n
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let (x, _) := s.exprs e
  let after := vs.zipIdx.foldlM (fun cells (v, i) => Index.store cells p v (.num (fresh i))) (cells n)
  { name := s!"spot_put_{s.tag}_{t.name}"
    decls := e.writeDecls ++ s.decls e
    body := [s!"long[{n}] a;"] ++ fill e "a" n ++
      [s!"long* p = &a[{p.offset}];", s!"long* q = &a[{q.offset}];"] ++ s.before e ++ s.setup e t ++
      eachValue t "n" vs [s!"{x}[n] = {e.gen s!"{fresh 0} + ni"};"] ++ scan e "a" n ++ [printLine "end"]
    expect := putLines e (cells n) after s!"{t.name} の値による {x}[n] への書き込み" ++ [Line.exact "end" "最後の行"] }

/-- ポインタを置く場所を変えて、`*(P + n)` と `*(Q - n)` へ書く検査 -/
def seatStarCase (s : Seat) (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := shortLen t
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  -- 加算で書く要素と、減算で書く要素が重ならないように、値を2つの組に分ける
  let vs := (Reach.index.values t n).filter fun v => (v.toNat % 2) == 0
  let ms := (Reach.minus.values t n).filter fun v =>
    !(vs.map fun u => (p.offset : Int) + u).contains ((q.offset : Int) - v)
  let (x, y) := s.exprs e
  let after := do
    let ahead ← vs.zipIdx.foldlM (fun cells (v, i) => Index.store cells p v (.num (fresh i))) (cells n)
    ms.zipIdx.foldlM (fun cells (v, i) => Index.store cells q (-v) (.num (fresh (50 + i)))) ahead
  { name := s!"spot_star_{s.tag}_{t.name}"
    decls := e.writeDecls ++ s.decls e
    body := [s!"long[{n}] a;"] ++ fill e "a" n ++
      [s!"long* p = &a[{p.offset}];", s!"long* q = &a[{q.offset}];"] ++ s.before e ++ s.setup e t ++
      eachValue t "n" vs [s!"*({x} + n) = {e.gen s!"{fresh 0} + ni"};"] ++
      eachValue t "m" ms [s!"*({y} - m) = {e.gen s!"{fresh 50} + mi"};"] ++ scan e "a" n ++ [printLine "end"]
    expect := putLines e (cells n) after s!"{t.name} の値による *({x} + n) と *({y} - m) への書き込み" ++ [Line.exact "end" "最後の行"] }

/-! ## 入れ子のスライス -/

/-- 入れ子のスライスの形 -/
inductive Rows where
  | outer
  | inner
  | arrayOuter
  | arrayInner
  | inArray
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Rows

def all : List Rows := [.outer, .inner, .arrayOuter, .arrayInner, .inArray]

/-- 検査の名前に使う名前 -/
def tag : Rows → String
  | .outer => "outer"
  | .inner => "inner"
  | .arrayOuter => "array_outer"
  | .arrayInner => "array_inner"
  | .inArray => "in_array"

/-- 外側の添字に `T` を使うかどうか -/
def onOuter : Rows → Bool
  | .outer | .arrayOuter => true
  | _ => false

/--
範囲の外の添字にも、規則がある形かどうか。
固定長配列を要素とするスライスの、範囲の外の二重の添字（`cells[i][j]`）は、文書が規約の対象外としている。
-/
def ruled : Rows → Bool
  | .arrayOuter | .arrayInner => false
  | _ => true

/-- 外側と内側の長さ（`n` は、`T` の添字を使う次元の長さ） -/
def dims (r : Rows) (n : Nat) : Nat × Nat := if r.onOuter then (n, 3) else (3, n)

/-- 用意する文（値の番号は、外側から順に並べた順である） -/
def setup (r : Rows) (n : Nat) : List String :=
  let (rows, cols) := r.dims n
  let value := s!"gen_long(v * {cols} + w)"
  match r with
  | .outer | .inner =>
    ["long[][] rows = [];"] ++ loop "v" rows (["long[] line = [];"] ++ loop "w" cols [s!"line.push({value});"] ++ ["rows.push(line);"])
  | .arrayOuter | .arrayInner =>
    [s!"long[{cols}][] rows = [];", s!"long[{cols}] line;"] ++
      loop "v" rows (loop "w" cols [s!"line[w] = {value};"] ++ ["rows.push(line);"])
  | .inArray =>
    [s!"long[][{rows}] rows;"] ++ loop "v" rows (["long[] line = [];"] ++ loop "w" cols [s!"line.push({value});"] ++ ["rows[v] = line;"])

end Rows

/--
`T` の添字を使う次元の長さ。

- 範囲の外の添字も使う形では、`utiny` の最大値が範囲の外になる長さにする
- `array_inner` は、行（固定長配列）を値でコピーするので、300個までにする（長い配列を値でコピーするコードは、最適化に時間がかかり、コンパイルの制限の時間を超える）
-/
def rowsLen (r : Rows) (t : IndexTy) : Nat :=
  if r == .arrayInner then min 300 (shortLen t)
  else if r.ruled && t.width == 8 then 220
  else shortLen t

#guard rowsLen .arrayInner .ushort == 300 && rowsLen .arrayInner .utiny == 256 && rowsLen .arrayOuter .ushort == ushortLen

/-- 入れ子のスライスに使う、範囲の外の値（負の値、長さと同じ値、下位の32ビットが範囲の中に入る値、型の最小値と最大値） -/
def rowsOutside (t : IndexTy) (n : Nat) : List Int :=
  dedup ((([-1, (n : Int), 4294967301, -4294967291] : List Int) ++ [t.minVal, t.maxVal]).filter fun v =>
    t.holds v && (Index.position n v).isNone)

/-- 外側と内側の添字の組 -/
def rowSpots (r : Rows) (t : IndexTy) (n : Nat) : List (Int × Int) :=
  let vs := indexes t n ++ (if r.ruled then rowsOutside t n else [])
  if r.onOuter then vs.flatMap fun v => [(v, 0), (v, 2)] else vs.flatMap fun v => [(0, v), (2, v)]

#guard rowsOutside .long 300 ==
  [-1, 300, 4294967301, -4294967291, -9223372036854775808, 9223372036854775807]
#guard rowsOutside .tiny 220 == [-1, -128] && rowsOutside .utiny 220 == [220, 255]
#guard rowsOutside .ushort ushortLen == [35000, 65535] && rowsOutside .uint 300 == [300, 4294967295]

/-- 添字の組を順に使うループ -/
def eachRowSpot (r : Rows) (t : IndexTy) (label : String) (spots : List (Int × Int)) (body : List String) : List String :=
  let (x, y) := if r.onOuter then (t, IndexTy.int) else (IndexTy.int, t)
  [valuesDecl x s!"{label}xs" (spots.map (·.1)), valuesDecl y s!"{label}ys" (spots.map (·.2))] ++
  loop s!"{label}i" spots.length ([s!"{x.name} {label}x = {label}xs[{label}i];", s!"{y.name} {label}y = {label}ys[{label}i];"] ++ body)

/-- 外側から順に並べた中身 -/
def rowsOf (rows cols : Nat) : List (List Cell) :=
  (List.range rows).map fun v => (List.range cols).map fun w => .num (v * cols + w)

/-- 入れ子のスライスを読む検査 -/
def rowsGetCase (r : Rows) (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := rowsLen r t
  let (rows, cols) := r.dims n
  let spots := rowSpots r t n
  let content := rowsOf rows cols
  { name := s!"rows_get_{r.tag}_{t.name}"
    decls := e.readDecls
    body := r.setup n ++ eachRowSpot r t "n" spots [e.showStmt "rows[nx][ny]"]
    expect := spots.map fun (x, y) =>
      let cell := if r.ruled then some (Index.readRows .zero content x y) else Index.readRow content x y
      cellLine e cell s!"{t.name} の添字の rows[{x}][{y}]" }

/-- 入れ子のスライスへ書く検査（`in_array` の外側の添字は、いつも範囲の中なので、入れ子のスライスと同じ定義で求める） -/
def rowsPutCase (r : Rows) (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := rowsLen r t
  let (rows, cols) := r.dims n
  let spots := rowSpots r t n
  let content := rowsOf rows cols
  let after := spots.zipIdx.foldlM (fun cells ((x, y), i) =>
    let v := Cell.num (fresh i)
    if r.ruled then some (Index.writeRows cells x y v) else Index.writeRow cells x y v) content
  -- スライスの固定長配列は、行を変数に取り出してから読む
  let (take, read) := if r == .inArray then (["long[] row = rows[f];"], "row[g]") else ([], "rows[f][g]")
  -- 行がスライスの形では、長さの変わった行の数も数える
  let count := if !r.ruled then [] else
    [s!"if ({if r == .inArray then "row" else "rows[f]"}.len() != {cols}) \{ wrong++; }"]
  let total := if r == .inArray then toString rows else hole "rows.len()"
  { name := s!"rows_put_{r.tag}_{t.name}"
    decls := e.writeDecls
    body := r.setup n ++ eachRowSpot r t "n" spots [s!"rows[nx][ny] = {e.gen s!"{fresh 0} + ni"};"] ++ ["int wrong = 0;"] ++
      loop "f" rows (take ++ count ++ loop "g" cols [
        s!"int k = f * {cols} + g;", s!"if (!same_long({read}, k)) \{ show_at_long(k, {read}); }"]) ++
      [printLine (s!"end {total} " ++ hole "wrong")]
    expect := putLines e content.flatten (after.map List.flatten) s!"{t.name} の添字の書き込み（位置は、外側から順に並べた番号）" ++
      [Line.exact s!"end {rows} 0" "外側の長さと、長さの変わった行の数"] }

-- 書き込みで入れる値は、その位置に最初に入れた値と違う（長い形では、最初に入れる値の番号が、書き込みの番号と重なる）
#guard [Rows.outer, .inner, .inArray].all fun r => [IndexTy.ushort, .long].all fun t =>
  let n := rowsLen r t
  let cols := (r.dims n).2
  (rowSpots r t n).zipIdx.all fun ((x, y), i) => x * cols + y != (fresh i : Int)

/-- ポインタを置く場所を変えた検査（関数の戻り値の添字への書き込みは、`callPutCases` に分ける） -/
def seatCases : List ExecCase := Seat.all.flatMap fun s => IndexTy.all.flatMap fun t =>
  [seatGetCase s t, seatStarCase s t] ++ (if s == .call then [] else [seatPutCase s t])

/-- 関数の戻り値のポインタの、添字への書き込みの検査 -/
def callPutCases : List ExecCase := IndexTy.all.map fun t => seatPutCase .call t

/-- 入れ子のスライスの検査に使う整数の型 -/
def rowsTypes : List IndexTy := [.tiny, .utiny, .ushort, .int, .uint, .long]

/-- 入れ子のスライスの検査 -/
def rowsCases : List ExecCase := Rows.all.flatMap fun r => rowsTypes.flatMap fun t =>
  (if r == .inArray then [] else [rowsGetCase r t]) ++ [rowsPutCase r t]

end CmVerify.Items.Cm.Mem03
