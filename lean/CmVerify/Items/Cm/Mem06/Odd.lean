import CmVerify.Items.Cm.Mem06.Extras

/-!
# CM-MEM-06 の、今の `cm` が誤る形の検査

誤った値になる形、異常終了する形、コンパイルできない形を、正しく動く形の検査から分けて置く。
異常終了する形とコンパイルできない形は、1つのまとまりに1つだけ置く（同じプログラムの他の検査を巻き込まないため）。
実行のたびに変わる値を出す形は、期待する値との比較の結果だけを出力して、出力を決まったものにする。
-/

namespace CmVerify.Items.Cm.Mem06

open CmVerify.Spec
open CmVerify.Spec.Nested (Op Place Tree ofRows)

/-! ## スライスの固定長配列の、2段の添字の読み出し -/

def readsActs : List Act := [.op (.read (at' 0 [0, 1])), .op (.read (at' 0 [2, 0]))]

/-- 2段の添字で要素を読む形、要素を読んで書く形、要素のアドレスを取る形 -/
def readCases : List ExecCase := [
  localCase "read_a3s_long" long [rowsSlot a3s] readsActs,
  localCase "read_a3s_string" text [rowsSlot a3s] readsActs,
  plain "read_a3s_field" ["struct Pack { tiny head; int[][2] c; }"] ["Pack g = Pack{head: 1, c: [[1, 2], [3]]};", say ["g.c[0][1]", "g.c[1][0]"]] ["2 3"],
  plain "update_a2s_int" [] ["int[][2] c = [[1, 2], [3]];", "c[0][1] += 20;", "int[] r = c[0];", say ["r[0]", "r[1]"]] ["1 22"],
  plain "step_a2s_int" [] ["int[][2] c = [[1, 2], [3]];", "c[0][1]++;", "int[] r = c[0];", say ["r[0]", "r[1]"]] ["1 3"],
  localCase "address_a3s_long" long [rowsSlot a3s] [.poke (at' 0 [0, 1]) 20, .dump 0],
  localCase "read_a2a2s_int" int [⟨"cube", [.fixed 2, .fixed 2, .slice], .node [ofRows [[4, 5], [6]], ofRows [[7], [8, 9, 13]]], none⟩] [.op (.read (at' 0 [1, 1, 2]))],
  localCase "read_a2ss_int" int [⟨"cube", [.fixed 2, .slice, .slice], .node [ofRows [[4, 5], [6]], ofRows [[7], [8, 9, 13]]],
    some ["int[][] j1 = [[0, 1], [2]];", "int[][] j2 = [[3], [4, 5, 9]];", "int[][][2] cube = [j1, j2];"]⟩] [.op (.read (at' 0 [0, 0, 1]))] ]

/-! ## スライスのスライスの、行の全体の置き換え -/

def assignCase (k : Kind) : ExecCase :=
  localCase s!"assign_ss_{k.tag}" k [rowsSlot ss, srcSlot ss [13, 14]] [.op (.copy (at' 0 [1]) (at' 1 [])), .op (.write (at' 0 [0]) (row [15, 16])), .dump 0]

def assignCases : List ExecCase := [long, text, mixed].map assignCase ++ [
  plain "assign_field" ["struct Board { int[][] c; }"] ["Board g = Board{c: [[1, 2], [3]]};", "int[] o = [7, 8, 9];", "g.c[1] = o;", say ["g.c.len()", "g.c[1].len()", "g.c[1][0]"]] ["2 3 7"],
  plain "assign_returned" ["int[] three(int k) { return [k, k + 1, k + 2]; }"] ["int[][] rows = [[1, 2], [3]];", "rows[1] = three(7);", say ["rows.len()", "rows[1].len()", "rows[1][0]"]] ["2 3 7"],
  plain "assign_row_to_row" [] ["int[][] rows = [[1, 2, 3], [4]];", "rows[1] = rows[0];", say ["rows[1].len()", "rows[1][0]"]] ["3 1"],
  plain "assign_deep_row" [] ["int[][][] cube = [];", "int[][] p = [[1, 2], [3]];", "cube.push(p);", "int[] o = [7, 8, 9];", "cube[0][1] = o;", say ["cube[0][1].len()", "cube[0][1][0]"]] ["3 7"],
  plain "assign_deep_plane" [] ["int[][][] cube = [];", "int[][] p = [[1, 2], [3]];", "cube.push(p);", "int[][] q = [[7], [8], [9]];", "cube[0] = q;", say ["cube[0].len()", "cube[0][0][0]"]] ["3 7"] ]

/-!
## スライスのスライスの要素への `++`、`--` と、要素のアドレス

`++` と `--` の検査は、外側の添字が `0` の要素を先に書いて、出力する。
外側の添字が `0` なら、誤って書き換わるのが、ヘッダへのポインタの下位の4バイトになり、出力の前の読み出しで必ず異常終了する。
外側の添字が `1` だと、4GiB離れた場所を読むので、結果が実行のたびに変わる。
外側の添字が `1` の要素は、その後で書いて、正しく動くようになったときに確かめる。
-/

/-- 2行（3個と2個）の全ての要素 -/
def cells : List String := ["rows[0][0]", "rows[0][1]", "rows[0][2]", "rows[1][0]", "rows[1][1]"]

def stepCases : List ExecCase := [
  plain "step_ss_inc" [] ["int[][] rows = [[1, 2, 3], [4, 5]];", "rows[0][1]++;", say (cells ++ ["rows.len()"]), "rows[1][1]++;", say cells] ["1 3 3 4 5 2", "1 3 3 4 6"],
  plain "step_ss_dec" [] ["int[][] rows = [[1, 2, 3], [4, 5]];", "--rows[0][1];", say (cells ++ ["rows.len()"]), "--rows[1][1];", say cells] ["1 1 3 4 5 2", "1 1 3 4 4"],
  plain "step_ss_value" [] ["int[][] rows = [[1, 2, 3], [4, 5]];", "int v = rows[0][2]++;", say (["v"] ++ cells), "int w = --rows[1][1];", say (["w"] ++ cells)] ["3 1 2 4 4 5", "4 1 2 4 4 4"],
  plain "step_ss_field" ["struct Dot { int x; int[3] w; }"] ["Dot[][] rows = [[Dot{x: 1, w: [1, 2, 3]}, Dot{x: 2, w: [4, 5, 6]}]];", "rows[0][1].x++;", say ["rows[0][1].x", "rows[0][1].w[0]"]] ["3 4"],
  plain "step_ss_field_array" ["struct Dot { int[3] w; int x; }"] ["Dot[][] rows = [[Dot{w: [3, 2, 1], x: 1}, Dot{w: [4, 5, 6], x: 2}]];", "rows[0][0].w[0]++;", say ["rows[0][0].x", "rows[0][0].w[0]"],
    "rows[0][1].w[2]++;", say ["rows[0][1].w[1]", "rows[0][1].w[2]", "rows[0][1].x"]] ["1 4", "5 7 2"],
  plain "step_ssa2" [] ["int[2][][] cube = [];", "int[2][] p = [[1, 2], [3, 4]];", "cube.push(p);", "cube.push(p);", "cube[0][1][0]++;", "int[2] r = cube[0][1];", say ["r[0]", "r[1]", "cube.len()"],
    "cube[1][0][1]++;", "int[2] s = cube[1][0];", "int[2] t = cube[0][0];", say ["s[0]", "s[1]", "t[1]"]] ["4 4 2", "1 3 2"],
  plain "address_ss" ["void poke(int* p, int v) {\n    *p = v;\n}"] ["int[][] rows = [[1, 2, 3], [4, 5]];", "poke(&rows[1][1], 77);", say ["rows[1][1]", "rows[1][0]"]] ["77 4"] ]

/-! ## 行を取り除いた値、スライスの固定長配列からの変換 -/

def popCases : List ExecCase := [
  plain "pop_row_int" [] ["int[][] rows = [[1, 2], [3, 4, 5]];", "int[] t = rows.pop();", "println(\"{t.len() == 3}\");", say ["rows.len()"]] ["true", "1"],
  plain "pop_row_string" [] ["string[][] rows = [[\"a\", \"b\"], [\"c\", \"d\", \"e\"]];", "string[] t = rows.pop();", "println(\"{t.len() == 3}\");", say ["rows.len()"]] ["true", "1"] ]

/-- 1行目が2個、2行目が1個の行であることを確かめる式 -/
def rowsOk (e : String) : String := "println(\"{" ++ e ++ ".len()} {" ++ e ++ "[0].len() == 2} {" ++ e ++ "[1].len() == 1}\");"

def convertCases : List ExecCase := [
  plain "convert_variable" [] ["int[] a = [1, 2];", "int[] b = [3];", "int[][2] fixed = [a, b];", "int[][] rows = fixed;", rowsOk "rows"] ["2 true true"],
  plain "convert_global" ["int[][] g_table = [[1, 2], [3]];"] [rowsOk "g_table"] ["2 true true"],
  plain "convert_return" ["int[][] table() {\n    return [[1, 2], [3]];\n}"] ["int[][] rows = table();", rowsOk "rows"] ["2 true true"],
  plain "convert_argument" ["void check(int[][] rows) {\n    " ++ rowsOk "rows" ++ "\n}"] ["check([[1, 2], [3]]);"] ["2 true true"],
  plain "convert_deep" [] ["int[][][] cube = [[[1, 2], [3]]];", rowsOk "cube[0]"] ["2 true true"] ]

/-! ## 3段の入れ子 -/

/-- 2次元の固定長配列のスライスの要素へ、要素と幅の違う整数のリテラルを書く（書く位置は、4バイトを書いても配列の中に収まる位置にする） -/
def widthCases : List ExecCase := [("tiny", "-57"), ("short", "-57"), ("long", "7")].map fun (t, v) =>
  let big := if t == "long" then "5000000000" else "9"
  plain s!"width_sa3a2_{t}" [] [s!"{t}[2][3][] cube = [];", s!"{t}[2][3] p = [[{big}, {big}], [{big}, {big}], [{big}, {big}]];", "cube.push(p);", s!"cube[0][0][1] = {v};",
    say ["cube[0][0][0]", "cube[0][0][1]", "cube[0][1][0]", "cube[0][1][1]", "cube[0][2][0]"]] [s!"{big} {v} {big} {big} {big}"]

/-- スライスのスライスを、別のスライスへ `push` した後の、元の変数からの独立性 -/
def shareCases : List ExecCase := [
  localCase "share_deep_write" int [⟨"cube", [.slice, .slice, .slice], .node [], none⟩, ⟨"p", ss, ofRows [[4, 5], [6]], none⟩]
    [.op (.pushCopy (at' 0 []) (at' 1 [])), .op (.write (at' 1 [0, 0]) (.leaf 20)), .dump 0, .dump 1],
  plain "share_deep_grow" [] ["int[][][] cube = [];", "int[][] p = [[1, 2], [3, 4, 5, 6]];", "cube.push(p);", "for (int i = 0; i < 100; i++) { p[1].push(-1); }", "p[1][0] = -2;", "p[1][3] = -3;",
    "int[] r = cube[0][1];", "println(\"{r.len() == 4} {r[0] == 3 && r[3] == 6}\");", say ["p[1].len()"]] ["true true", "104"] ]

/-- スライスの固定長配列を要素とするスライスの、2番目以降の要素
誤った読み出しは、先頭の要素を `push` したときに写った領域を読む。
読む行は、その `push` の後で作り、中身も比べるので、偶然に期待と一致することは無い -/
def strideCases : List ExecCase := [
  plain "stride_sa2s_push" [] ["int[][2][] cube = [];", "int[] a = [1, 2];", "int[] b = [3];", "int[][2] p = [a, b];", "cube.push(p);", "int[] c = [4, 5, 6];", "int[] d = [7];",
    "int[][2] q = [c, d];", "cube.push(q);", "int[] r = cube[1][0];", "println(\"{r.len() == 3 && r[0] == 4 && r[2] == 6}\");"] ["true"],
  plain "stride_sa2s_loop" ["int[][2] made(int i) {\n    int[] a = [i, 5, 6];\n    int[] b = [7];\n    int[][2] out = [a, b];\n    return out;\n}"]
    ["int[][2][] cube = [];", "for (int i = 1; i < 5; i++) { cube.push(made(i)); }", "int[] r = cube[2][0];", "println(\"{r.len() == 3 && r[0] == 3}\");"] ["true"] ]

/-- スライスと固定長配列の混ざった3段の添字の読み出し -/
def mixedReadCases : List ExecCase := [
  plain "read_ssa2" [] ["int[2][][] cube = [];", "int[2][] p = [[1, 2], [3, 4]];", "cube.push(p);", "bool same = cube[0][1][0] == 3;", say ["same"]] ["true"],
  plain "read_sa2s" [] ["int[][2][] cube = [];", "int[] a = [1, 2];", "int[] b = [3];", "int[][2] p = [a, b];", "cube.push(p);", "bool same = cube[0][0][1] == 2;", say ["same"]] ["true"],
  plain "update_ssa2" [] ["int[2][][] cube = [];", "int[2][] p = [[1, 2], [3, 4]];", "cube.push(p);", "cube[0][1][0] += 30;", "int[2] r = cube[0][1];", "println(\"{r[0] == 33} {r[1] == 4}\");"] ["true true"] ]

/-- 1件ずつのまとまり -/
def alone (cs : List ExecCase) : List Batch := cs.map fun c => { name := "odd-" ++ c.name.replace "_" "-", cases := [c] }

def oddAlone : List ExecCase := readCases ++ stepCases ++ popCases ++ convertCases ++ shareCases ++ strideCases ++ mixedReadCases

def oddBatches : List Batch := [{ name := "odd-assign", cases := assignCases }, { name := "odd-width", cases := widthCases }] ++ alone oddAlone

end CmVerify.Items.Cm.Mem06
