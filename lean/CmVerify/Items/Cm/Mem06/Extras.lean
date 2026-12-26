import CmVerify.Items.Cm.Mem06.Script
import CmVerify.Spec.Compound
import CmVerify.Spec.Step

/-!
# CM-MEM-06 の、要素の型の表に入らない検査

- 要素への複合代入、`++` と `--`、要素のフィールドとメソッド
- 添字の型と、小さい型の範囲を超える添字と個数
- スライスと固定長配列の混ざった3段の入れ子
- 文書の例と、直っているはずの不具合の再現プログラム、`for-in`、戻り値からの直接の読み出し
-/

namespace CmVerify.Items.Cm.Mem06

open CmVerify.Spec
open CmVerify.Spec.Nested (Op Place Tree ofRows)

/-- 補間を並べて1行に出力する文 -/
def say (es : List String) : String := "println(\"" ++ " ".intercalate (es.map fun e => "{" ++ e ++ "}") ++ "\");"

/-- 値の並びを空白で区切った行 -/
def spaced [ToString α] (xs : List α) : String := " ".intercalate (xs.map toString)

/-- 書かれたとおりのプログラムの本体を持つ検査 -/
def plain (name : String) (decls body lines : List String) : ExecCase := { name, decls, body, expect := lines.map (Line.exact ·) }

/-- 2段の値の、1つの位置へ書いた後の値（書き込みの規則は `Spec/Nested.lean` で求める） -/
def put (t : Tree Int) (i j : Nat) (v : Int) : Tree Int :=
  (Nested.modify (fun _ => some (.leaf v)) t [i, j]).getD default

/-- 2段の値を、行ごとに空白で区切った行 -/
def flat : Tree Int → String
  | .node rows => " ".intercalate (rows.map fun | .node xs => " ".intercalate (xs.map fun | .leaf v => toString v | _ => "@") | _ => "@")
  | _ => "@"

/-! ## 複合代入と `++`、`--` -/

/-- 複合代入の演算子と、元の値と、右辺（結果が型の範囲に入る値にする） -/
def compounds (t : IntTy) : List (BinOp × Int × Int) :=
  let low := if t.signed then t.minVal else t.maxVal
  let bit : Int := 2 ^ (t.width - 2)
  [(.add, t.maxVal / 3, t.maxVal / 2), (.sub, t.maxVal, t.maxVal / 3), (.mul, t.maxVal / 3, 3), (.div, low, 7), (.mod, low, 10), (.band, t.maxVal, bit + 5),
    (.bor, 1, bit), (.bxor, t.maxVal, bit), (.shl, 3, t.width - 3), (.shr, low, 2)]

/-- 全ての要素を2段の添字で読む補間の並び -/
def allCells (rows cols : Nat) : List String := (List.range rows).flatMap fun i => (List.range cols).map fun j => s!"rows[{i}][{j}]"

/-- 2行5列の要素への、10個の複合代入（添字は、リテラルと変数を交互に使う） -/
def updateCase (f : Form) (n : Num) : ExecCase :=
  let cs := compounds n.ty
  let start := ofRows [(cs.take 5).map (·.2.1), (cs.drop 5).map (·.2.1)]
  let final := cs.zipIdx.foldl (fun t ((op, a, b), i) => put t (i / 5) (i % 5) (Compound.intInt op n.ty n.ty a b).val) start
  let form : Form := if f == ss then ss else [.slice, .fixed 5]
  { name := s!"update_{f.tag}_{n.name}"
    body := [s!"{form.ty n.name} rows = {litTree toString start};", "int one = 1;"] ++
      cs.zipIdx.flatMap (fun ((op, _, b), i) => [s!"{n.name} r{i} = {b};",
        (if i % 2 == 0 then s!"rows[{i / 5}][{i % 5}]" else s!"rows[one - {1 - i / 5}][one + {i % 5} - 1]") ++ s!" {Compound.symbol op} r{i};"]) ++ [say (allCells 2 5)]
    expect := [Line.exact (flat final)] }

-- 複合代入の結果は、どの型でも、値が規定されていて、元の値と違う
#guard nums.all fun n => (compounds n.ty).all fun (op, a, b) => let r := Compound.intInt op n.ty n.ty a b; !r.panic && !r.unspec && r.val != a

/-- 固定長配列を要素とするスライスの要素への `++` と `--`（値を使う形と使わない形の、前置と後置） -/
def stepCase (n : Num) : ExecCase :=
  let start : List Int := [n.ty.maxVal - 1, 7, n.ty.minVal + 1, 0 + n.ty.maxVal / 2]
  let forms : List (Step.Fix × Step.Dir) := [(.pre, .inc), (.post, .inc), (.pre, .dec), (.post, .dec)]
  let stored := forms.zip start |>.map fun ((_, d), x) => (Step.intStoredOf d n.ty x).val
  let used := forms.zip start |>.map fun ((fx, d), x) => (Step.intValueOf fx d n.ty x).val
  let lit := "[" ++ ", ".intercalate (start.map toString) ++ "]"
  { name := s!"step_{sa3.tag}_{n.name}"
    body := [s!"{n.name}[4][] rows = [{lit}, {lit}, {lit}];", "int i = 1;"] ++ forms.zipIdx.map (fun ((fx, d), j) => Step.expr fx d s!"rows[i][{j}]" ++ ";") ++
      forms.zipIdx.map (fun ((fx, d), j) => s!"{n.name} v{j} = " ++ Step.expr fx d s!"rows[2][i + {j} - 1]" ++ ";") ++ [say (allCells 3 4), say ["v0", "v1", "v2", "v3"]]
    expect := [Line.exact (spaced (start ++ stored ++ stored)), Line.exact (spaced used)] }

/-- `double` の要素への複合代入（丸めの起きない値を使う） -/
def updateDouble (f : Form) : ExecCase :=
  plain s!"update_{f.tag}_double" [] [s!"{f.ty "double"} rows = [[1.5, 20.25, -3.5], [0.75, 100.5, 8.25]];", "int i = 1;", "double d = 2.5;", "rows[0][i] += d;", "rows[i][0] -= d;", "rows[i][1] *= d;", "rows[0][2] /= 0.5;",
    say (allCells 2 3)] ["1.5 22.75 -7 -1.75 251.25 8.25"]

/-! ## 要素のフィールドとメソッド -/

def itemDecls : List String := ["struct Item { tiny t; int x; long y; int[] more; }",
  "impl Item { void bump(int by) { self.x = self.x + by; self.y = self.y - 5000000000; } int sum() { return self.x + self.more.len(); } }",
  "Item make_item(int k) { return Item{t: k as tiny, x: k * 10, y: (k as long) * 5000000001, more: [k]}; }",
  "string show_item(Item o) { string s = \"{o.t} {o.x} {o.y}\"; for (int v in o.more) { s = s + \" {v}\"; } return s; }"]

/-- 入れ子の要素の構造体の、フィールドへ書き、メソッドを呼ぶ（両隣の要素と、別の行も読む） -/
def memberCase (f : Form) : ExecCase :=
  let name := "rows"
  plain s!"member_{f.tag}" itemDecls (
    [s!"{(if f == ss then ss else if f == sa3 then sa3 else a3s).ty "Item"} {name} = [" ++ ", ".intercalate ((List.range 3).map fun i =>
      "[" ++ ", ".intercalate ((List.range 3).map fun j => s!"make_item({3 * i + j + 1})") ++ "]") ++ "];", "int i = 1;", "int j = 1;",
      "rows[i][j].x = -77;", "rows[1][1].y = 5000000077;", "rows[i][1].more.push(88);", "rows[1][j].more[0] = 99;", "rows[2][0] = make_item(20);"] ++
    (if f == a3s then [] else ["rows[i][j].x += 7;", "rows[1][1].bump(3);", say ["rows[1][1].sum()", "rows[i][j].y"]]) ++
    ["for (int a = 0; a < 3; a++) {", s!"    Item{if f == sa3 then "[3]" else "[]"} r = rows[a];", "    for (int b = 0; b < 3; b++) { println(show_item(r[b])); }", "}"])
    ((if f == a3s then [] else ["-65 77"]) ++ (List.range 9).map fun n =>
      if n == 4 then (if f == a3s then "5 -77 5000000077 99 88" else "5 -67 77 99 88")
      else let k := if n == 6 then 20 else n + 1; s!"{k} {k * 10} {k * 5000000001} {k}")

/-! ## 添字と個数 -/

/-- 外側と内側の添字の型を変えて、300行のうちの1行を読み書きする（添字は、`tiny` が `100`、`utiny` が `200`、他は `280`） -/
def indexCase (f : Form) (outer inner : String) : ExecCase :=
  let i := if outer == "tiny" then 100 else if outer == "utiny" then 200 else 280
  let cols := if f == ss then 300 else 3
  let j := if f != ss then 1 else if inner == "tiny" then 101 else if inner == "utiny" then 201 else 281
  let v := fun (a b : Nat) => a * 1000 + b
  let make := if f == ss then [s!"int[] line = [];", s!"for (int b = 0; b < {cols}; b++) \{ line.push(a * 1000 + b); }"] else [s!"int[3] line = [a * 1000, a * 1000 + 1, a * 1000 + 2];"]
  { name := s!"index_{f.tag}_{outer}_{inner}"
    body := [s!"{(if f == ss then ss else sa3).ty "int"} rows = [];", "for (int a = 0; a < 300; a++) {"] ++ make.map ("    " ++ ·) ++ ["    rows.push(line);", "}",
      s!"{outer} at = {i};", s!"{inner} in_row = {j};", "int old = rows[at][in_row];", "rows[at][in_row] = -7;", "rows[at][in_row] -= 1;",
      say ["old", s!"rows[{i}][{j}]", s!"rows[{i}][{j - 1}]", s!"rows[{i - 1}][{j}]", s!"rows[{i + 1}][{j}]", s!"rows[{i % 256 % 200}][{j % 256 % 200}]", "rows[at].len()", "rows.len()"]]
    expect := [Line.exact (spaced [(v i j : Int), -8, v i (j - 1), v (i - 1) j, v (i + 1) j,
      if i < 200 && j < 200 then -8 else v (i % 256 % 200) (j % 256 % 200), cols, 300])] }

/-- 66000行のスライスと、66000個の要素を持つ行（`utiny` と `ushort` の範囲を超える添字と個数） -/
def largeCases : List ExecCase := [
  plain "large_outer_ss" [] ["long[][] rows = [];", "for (int i = 0; i < 66000; i++) { long[] line = [(i as long) * 5000000001]; rows.push(line); }", "long at = 65537;",
    "rows[at][0] += 1;", "rows[65538].push(-5);", "int bad = 0;",
    "for (int i = 0; i < 66000; i++) { if (i != 65537 && i != 65538 && (rows[i].len() != 1 || rows[i][0] != (i as long) * 5000000001)) { bad++; } }",
    say ["rows.len()", "bad", "rows[1][0]", "rows[2].len()", "rows[at][0]", "rows[65538].len()", "rows[65538][1]"]]
    [spaced ([66000, 0, 5000000001, 1, 65537 * 5000000001 + 1, 2, -5] : List Int)],
  plain "large_outer_sa3" [] ["int[3][] rows = [];", "for (int i = 0; i < 66000; i++) { int[3] line = [i, i * 2, i * 3]; rows.push(line); }", "uint at = 65537;",
    "rows[at][1] = -1;", "rows[at][2]++;", "int bad = 0;",
    "for (int i = 0; i < 66000; i++) { if (i != 65537 && (rows[i][0] != i || rows[i][1] != i * 2 || rows[i][2] != i * 3)) { bad++; } }",
    say ["rows.len()", "bad", "rows[1][1]", "rows[at][0]", "rows[at][1]", "rows[at][2]"]]
    [spaced ([66000, 0, 2, 65537, -1, 65537 * 3 + 1] : List Int)],
  plain "large_inner_ss" [] ["int[][] rows = [[1], [], [2]];", "for (int i = 0; i < 66000; i++) { rows[1].push(i * 3); }", "int at = 65537;", "rows[1][at] = -1;", "int bad = 0;",
    "for (int i = 0; i < 66000; i++) { if (i != 65537 && rows[1][i] != i * 3) { bad++; } }", "int last = rows[1].pop();",
    say ["rows[0].len()", "rows[1].len()", "rows[2].len()", "bad", "rows[1][at]", "rows[1][1]", "last", "rows[2][0]"]]
    [spaced ([1, 65999, 1, 0, -1, 3, 65999 * 3, 2] : List Int)] ]

/-! ## スライスと固定長配列の混ざった3段の入れ子 -/

def leaf (p : List Nat) (v : Nat) : Act := .writeGen (at' 0 p) v

/-- 固定長配列のスライスを要素とするスライス、2次元の並びのスライス、スライスのスライスの固定長配列（3段の添字の読み出しは、別の検査に分けて、行を取り出して読む） -/
def mixedCases (k : Kind) : List ExecCase :=
  let flat2 : Slot := ⟨"p", [.slice, .fixed 2], ofRows [[4, 5], [6, 7]], none⟩
  let pairs : Slot := ⟨"src", [.fixed 2], row [10, 11], none⟩
  let line : Slot := ⟨"src", [.slice], row [10, 11, 12], none⟩
  let j1 := ofRows [[4, 5], [6]]
  let j2 := ofRows [[7], [8, 9, 13]]
  [ localCase s!"mixed_ssa2_{k.tag}" k [⟨"cube", [.slice, .slice, .fixed 2], .node [], none⟩, flat2, pairs]
      [.op (.pushCopy (at' 0 []) (at' 1 [])), .writeGen (at' 1 [0, 1]) 20, .op (.pushCopy (at' 0 []) (at' 1 [])), .dump 0, leaf [0, 1, 0] 21, .op (.pushCopy (at' 0 [1]) (at' 2 [])),
        .writeGen (at' 2 [0]) 22, .op (.len (at' 0 [1])), .op (.read (at' 0 [1, 2])), .dump 0, .dump 1, .op (.copy (at' 0 [0, 0]) (at' 2 [])), .op (.pop (at' 0 [1])), .dump 0],
    localCase s!"mixed_a2a2s_{k.tag}" k [⟨"cube", [.fixed 2, .fixed 2, .slice], .node [j1, j2], none⟩, line]
      [.dump 0, leaf [0, 1, 0] 21, leaf [1, 1, 2] 22, .op (.push (at' 0 [1, 0]) (.leaf 23)), .op (.len (at' 0 [1, 0])), .op (.pop (at' 0 [0, 0])), .dump 0, .op (.copy (at' 0 [0, 1]) (at' 1 [])),
        .op (.len (at' 0 [0, 1])), .dump 0],
    localCase s!"mixed_a2ss_{k.tag}" k [⟨"cube", [.fixed 2, .slice, .slice], .node [j1, j2],
        some [s!"{k.ty}[][] j1 = {litTree k.lit j1};", s!"{k.ty}[][] j2 = {litTree k.lit j2};", s!"{k.ty}[][][2] cube = [j1, j2];"]⟩, line]
      [.dump 0, leaf [0, 1, 0] 21, leaf [1, 1, 2] 22, .op (.push (at' 0 [1, 0]) (.leaf 23)), .op (.pushCopy (at' 0 [0]) (at' 1 [])), .writeGen (at' 1 [0]) 24, .op (.len (at' 0 [0])),
        .op (.pop (at' 0 [0, 0])), .op (.len (at' 0 [0, 0])), .dump 0, .dump 1] ]

/-! ## 文書の例と、その他の形 -/

/-- 行ごとに `for-in` で読む -/
def eachCase (f : Form) : ExecCase :=
  let row := if f == sa3 then "long[3]" else "long[]"
  plain s!"each_{f.tag}" [] [s!"{(if f == ss then ss else if f == sa3 then sa3 else a3s).ty "long"} rows = " ++
      (if f == sa3 then "[[5000000001, 2, 3], [4, 5, 6], [7, 8, 9]];" else "[[5000000001, 2, 3], [], [7]];"),
      s!"for ({row} r in rows) \{ println(\"row \{r.len()}\"); for (long v in r) \{ println(\"\{v}\"); } }"]
    (if f == sa3 then ["row 3", "5000000001", "2", "3", "row 3", "4", "5", "6", "row 3", "7", "8", "9"] else ["row 3", "5000000001", "2", "3", "row 0", "row 1", "7"])

def examples : List ExecCase := [
  -- `arrays.md` の「多次元スライスの要素操作」（注釈の値と、`pop` の後の長さ）
  plain "example_rows" [] ["int[][] rows = [];", "int[] r0 = [1];", "rows.push(r0);", "rows[0].push(42);", "println(rows[0].len());", "println(rows[0][1]);", "rows[0].pop();",
    say ["rows[0].len()", "rows[0][0]", "r0.len()"]] ["2", "42", "1 1 1"],
  -- 同じ節の「pop/delete/clear/len/capも同様」（`cap()` の値は規定が無いので、`len()` 以上であることだけを確かめる）
  plain "example_methods" [] ["int[][] rows = [[1, 2, 3], [4, 5, 6]];", "rows[0].delete(1);", "bool room = rows[0].cap() >= rows[0].len();", "rows[1].clear();",
    say ["rows[0].len()", "rows[0][0]", "rows[0][1]", "rows[1].len()", "room"]] ["2 1 3 0 true"],
  -- 同じ節の「構造体フィールド経由の混合チェーン（`grid.cells[i].push(v)`）も解決されます」
  plain "example_grid" ["struct Grid { int[][] cells; }"] ["Grid grid = Grid{cells: []};", "for (int i = 0; i < 3; i++) { int[] line = []; grid.cells.push(line); }",
    "for (int i = 0; i < 3; i++) { for (int v = 0; v <= i; v++) { grid.cells[i].push(v * 10 + i); } }",
    "for (int i = 0; i < 3; i++) { println(\"{grid.cells[i].len()} {grid.cells[i][i]} {grid.cells[i][0]}\"); }"] ["1 0 0", "2 11 1", "3 22 2"],
  -- `slices.md` の「ループの中でリテラルを `push` しても各要素は独立した値になります」
  plain "loop_literal" [] ["int[3][] fixed = [];", "int[][] rows = [];", "for (int i = 0; i < 9; i++) { fixed.push([i, i * 10, i * 100]); rows.push([i, i * 7]); rows[i].push(-i); }",
    "fixed[4][1] = -1;", "rows[4][0] = -2;", "for (int i = 0; i < 9; i++) { println(\"{fixed[i][0]} {fixed[i][1]} {fixed[i][2]} {rows[i].len()} {rows[i][0]} {rows[i][1]} {rows[i][2]}\"); }"]
    ((List.range 9).map fun (n : Nat) => let i := Int.ofNat n; spaced [i, if n == 4 then -1 else i * 10, i * 100, 3, if n == 4 then -2 else i, i * 7, -i]),
  -- `slices.md` の「範囲外アクセスの既定挙動」の、固定長配列の要素の全体を読む形
  plain "example_zero_row" [] ["int[2][] cells = [[7, 8], [9, 10]];", "int i = 5;", "int[2] row = cells[i];", say ["row[0]", "row[1]", "cells.len()", "cells[1][1]"]] ["0 0 2 10"],
  -- 入れ子のスライスへ `push` した要素が、元のスライスとデータの領域を共有しないこと
  plain "repro_shared_buffer" [] ["int[][] rows = [];", "int[] r0 = [1, 2];", "rows.push(r0);", "for (int i = 0; i < 1000; i++) {", "    r0.push(i);", "}", "r0[0] = 42;",
    "println(\"rows00={rows[0][0]} rows01={rows[0][1]} r0len={r0.len()}\");", "rows[0].push(7);", "r0[0] = 99;", say ["rows[0].len()", "rows[0][0]", "r0.len()"]]
    ["rows00=1 rows01=2 r0len=1002", "3 1 1002"],
  -- 固定長配列を要素とするスライスの、行の中の要素への代入（隣の行が変わらないこと）
  plain "repro_fixed_row_store" [] ["int[3] a = [1, 2, 3];", "int[3][] rows = [];", "rows.push(a);", "rows.push(a);", "rows.push(a);", "rows[0][1] = 42;", "rows[2][0] += 5;", say (allCells 3 3),
    "int[2][2] m = [[1, 2], [3, 4]];", "int[2][2][] cube = [];", "cube.push(m);", "cube.push(m);", "cube[0][1][0] = 30;",
    say ["cube[0][0][0]", "cube[0][0][1]", "cube[0][1][0]", "cube[0][1][1]", "cube[1][0][0]", "cube[1][0][1]", "cube[1][1][0]", "cube[1][1][1]"]] ["1 42 3 1 2 3 6 2 3", "1 2 30 4 1 2 3 4"],
  -- `slices.md` の「範囲外アクセスの既定挙動」と、`docs/architecture/slices/bounds-checking.md` の「概要」を、スライスのスライスへ当てはめた形（読み出しと、範囲の外の行の `len()` は `0`、書き込みと `push` は何も起こさない）
  plain "range_rows" [] ["int[][] rows = [[1, 2], [3]];", "int i = 1;", "int n = 9;", "int m = -1;", say ["rows[i][n]", "rows[n][0]", "rows[n][n]", "rows[0][m]", "rows[m][0]", "rows[n].len()"],
    "rows[i][n] = 5;", "rows[n][0] = 6;", "rows[0][m] = 7;", "rows[n].push(8);", say ["rows.len()", "rows[0].len()", "rows[1].len()", "rows[0][0]", "rows[0][1]", "rows[1][0]", "rows[n].len()", "rows[n][0]"]]
    ["0 0 0 0 0 0", "2 2 1 1 2 3 0 0"],
  plain "update_deep_slices" [] ["long[][][] cube = [];", "long[][] p = [[5000000001, 2], [3]];", "long[][] q = [[4, 5], [6]];", "cube.push(p);", "cube.push(q);", "int i = 1;", "cube[i][0][1] += 5;",
    "cube[0][1][0] *= 9;", "cube[i][i][0] <<= 3;", "cube[0][0][0] -= 1;", say ["cube[0][0][0]", "cube[0][0][1]", "cube[0][1][0]", "cube[1][0][0]", "cube[1][0][1]", "cube[1][1][0]"]]
    ["5000000000 2 27 4 10 48"],
  plain "update_deep_arrays" [] ["long[2][2][] cube = [[[5000000001, 2], [3, 4]], [[5, 6], [7, 8]]];", "int i = 1;", "long d = 100;", "long v = cube[1][0][0]++;", "cube[i][0][1] += d;", "cube[0][i][0] *= d;",
    "cube[1][1][1] -= d;", "--cube[0][0][0];", "cube[0][0][1] <<= 2;", say ["v", "cube[0][0][0]", "cube[0][0][1]", "cube[0][1][0]", "cube[0][1][1]", "cube[1][0][0]", "cube[1][0][1]", "cube[1][1][0]", "cube[1][1][1]"]]
    ["5 5000000000 8 300 4 6 106 7 -92"],
  -- 変数を並べたリテラルで作る
  plain "variable_rows" [] ["long[] a = [5000000001, 2];", "long[] b = [3];", "long[][] rows = [a, b];", "a[0] = -1;", "a.push(9);", "rows[1].push(4);",
    say ["rows.len()", "rows[0].len()", "rows[0][0]", "rows[1].len()", "rows[1][1]", "a.len()", "b.len()"]] ["2 2 5000000001 2 4 3 1"],
  -- 関数の戻り値から、2段の添字で直接読む
  plain "returned_rows" ["long[][] triangle(int n) {\n    long[][] out = [];\n    for (int i = 0; i < n; i++) {\n        long[] r = [];\n        for (int j = 0; j <= i; j++) { r.push((i as long) * 5000000000 + (j as long)); }\n        out.push(r);\n    }\n    return out;\n}",
    "long[2][] pairs() { return [[5000000001, 2], [3, -5000000004]]; }"]
    [say ["triangle(4).len()", "triangle(4)[3].len()", "triangle(4)[3][2]", "triangle(4)[0][0]", "pairs()[1][1]", "pairs()[0][0]", "pairs().len()"]] ["4 4 15000000002 0 -5000000004 5000000001 2"],
  -- 外側から行を取り除いた後の、残りの行への操作
  plain "remove_rows" [] ["string[][] rows = [[\"a\", \"b\"], [\"c\"], [\"d\", \"e\", \"f\"], [\"g\"]];", "rows.delete(1);", "rows[1].push(\"h\");", "rows.pop();", "rows[0][1] += \"z\";", "rows.push([\"i\"]);",
    say ["rows.len()", "rows[0][1]", "rows[1].len()", "rows[1][3]", "rows[2][0]"]] ["3 bz 4 h i"],
  -- 入れ子を持つ構造体を、入れ子の中に置く
  plain "inner_struct" ["struct Part { long[][] g; int[2][] p; }", "struct Whole { Part a; Part[] bs; }"]
    ["Whole o = Whole{a: Part{g: [[1], [2, 3]], p: [[1, 2]]}, bs: [Part{g: [[4, 5]], p: [[3, 4], [5, 6]]}]};", "o.a.g[1][1] = 5000000030;", "o.bs[0].g[0].push(6);", "o.bs[0].g[0][0] = -5000000040;",
      "o.bs[0].p[1][0] *= 9;", "o.a.p.push([7, 8]);", say ["o.a.g[1][1]", "o.a.g[0][0]", "o.bs[0].g[0].len()", "o.bs[0].g[0][0]", "o.bs[0].g[0][2]", "o.bs[0].p[1][0]", "o.bs[0].p[0][1]", "o.a.p[1][1]"]]
    ["5000000030 1 3 -5000000040 6 45 4 8"],
  plain "update_ss_string" [] ["string[][] rows = [[\"a\", \"b\"], [\"c\"]];", "int i = 1;", "rows[i][0] += \"zz\";", "rows[0][1] = rows[0][0] + rows[i][0];", say ["rows[0][0]", "rows[0][1]", "rows[1][0]"]] ["a aczz czz"],
  plain "update_sa3_string" [] ["string[3][] rows = [[\"a\", \"b\", \"c\"], [\"d\", \"e\", \"f\"]];", "int i = 1;", "rows[i][2] += \"zz\";", "rows[0][1] = rows[0][0] + rows[i][2];",
    say ["rows[0][0]", "rows[0][1]", "rows[0][2]", "rows[1][1]", "rows[1][2]"]] ["a afzz c e fzz"]]

/-- 表に入らない検査のまとまり -/
def extraBatches : List Batch := [
  { name := "update", cases := [ss, sa3].flatMap (fun f => nums.map (updateCase f)) ++ [ss, sa3].map updateDouble ++ nums.map stepCase },
  { name := "member", cases := [ss, sa3, a3s].map memberCase },
  { name := "index", cases := [("tiny", "long"), ("utiny", "ushort"), ("short", "utiny"), ("ushort", "int"), ("int", "ulong"), ("uint", "tiny"), ("long", "short"), ("ulong", "uint")].flatMap
      (fun (a, b) => [indexCase ss a b, indexCase sa3 a b]) },
  { name := "large", cases := largeCases },
  { name := "mixed", cases := [long, text, mixed].flatMap mixedCases },
  { name := "example", cases := [ss, sa3, a3s].map eachCase ++ examples }]

end CmVerify.Items.Cm.Mem06
