import CmVerify.Items.Cm.Mem04.Forms

/-!
# CM-MEM-04 の、`--sanitize=bounds` の検査

- スライスの範囲の外は、`docs/architecture/slices/bounds-checking.md` の文面を標準出力に出して、終了コード `1` で止まる
- 固定長配列の範囲の外は、trapで止まる（終了コードの値は、環境に依存するので確かめない）
- 範囲の中のアクセスと、`get` の範囲の外は、止まらずに、オプションの無いときと同じ結果になる

止まる検査は、止まる前の行が出力されることと、止まった後の行が出力されないことも確かめる。
-/

namespace CmVerify.Items.Cm.Mem04

open CmVerify.Spec

/-- 検査に使う宣言 -/
def checkedDecls : List String := [pointDecl, Elem.fn "impl Point" ["int mix() { return self.x + self.y; }", "void bump(int k) { self.x += k; }"],
  "struct Pair { int[5] first; int[5] second; }", "struct Hold { int k; int[] xs; }", "typedef Num = int | string;",
  "int[] g_xs = [1, 2, 3];", "int[3] g_fx = [1, 2, 3];",
  "string at_text(string[] v, int i) { return v[i]; }", "int at_array(int[3] v, int i) { return v[i]; }", "<T> T at_any(T[] v, int i) { return v[i]; }"]

/-- 止まる検査（`stmts` の最後の文で止まる） -/
def stopCase (name : String) (setup : List String) (stmt : String) (ending : Ending) (message : List Line) : ExecCase :=
  { name := s!"checked_{name}", decls := checkedDecls
    body := setup ++ ["println(\"before\");", stmt, "println(\"after\");"]
    expect := .exact "before" "止まる前の行" :: message, ending }

/-- スライスの範囲の外（`len` は長さ、`i` は添字） -/
def sliceStop (name setup stmt : String) (len : Nat) (i : Int) : ExecCase :=
  stopCase name [setup] stmt (.stop Bounds.trapCode) ((Bounds.trap len i).map (Line.exact · "検査の文面")).toList

/-- 固定長配列の範囲の外 -/
def arrayStop (name setup stmt : String) : ExecCase := stopCase name [setup] stmt .abort []

/-- スライスの止まる検査 -/
def sliceStops : List ExecCase :=
  let xs := fun (n : Int) => s!"int[] xs = [1, 2, 3]; int n = {n};"
  let ps := fun (n : Int) => s!"Point[] ps = [Point\{x: 1, y: 2}, Point\{x: 3, y: 4}]; int n = {n};"
  let ss := fun (n : Int) => s!"string[] ss = [\"a\", \"bb\", \"c\"]; int n = {n};"
  [ sliceStop "read" (xs 7) "println(\"{xs[n]}\");" 3 7,
    sliceStop "read_end" (xs 3) "int v = xs[n]; println(\"{v}\");" 3 3,
    sliceStop "read_union_negative" "Num[] us = []; us.push(5 as Num); us.push(\"b\" as Num); int n = -1;" "Num u = us[n]; println(\"{u is int}\");" 2 (-1),
    sliceStop "read_empty" "long[] xs = [];" "println(\"{xs[0]}\");" 0 0,
    sliceStop "read_unused" (xs 7) "int v = xs[n];" 3 7,
    sliceStop "read_long_index" "int[] xs = [1, 2, 3]; long n = 4294967297;" "println(\"{xs[n]}\");" 3 4294967297,
    sliceStop "read_string_param" (ss 7) "println(\"{at_text(ss, n)}\");" 3 7,
    sliceStop "read_generic_struct" (ps 2) "Point p = at_any(ps, n); println(\"{p.x}\");" 2 2,
    sliceStop "read_global" "int n = 7;" "println(\"{g_xs[n]}\");" 3 7,
    sliceStop "read_field_slice" "Hold h = Hold{k: 1, xs: [1, 2, 3]}; int n = 3;" "println(\"{h.xs[n]}\");" 3 3,
    sliceStop "loop_read" (xs 0) "for (int i = 0; i <= 3; i++) { n += xs[i]; if (i > 3) { println(\"{n}\"); } }" 3 3,
    sliceStop "write" (xs 3) "xs[n] = 9;" 3 3,
    sliceStop "write_string_negative" (ss (-2)) "ss[n] = \"z\";" 3 (-2),
    sliceStop "compound" (xs 7) "xs[n] += 9;" 3 7,
    sliceStop "remove_struct" (ps 2) "ps.remove(n);" 2 2,
    sliceStop "delete_negative" (xs (-1)) "xs.delete(n);" 3 (-1),
    sliceStop "after_pop" (xs 2) "xs.pop(); println(\"{xs[n]}\");" 2 2,
    sliceStop "field_read" (ps 5) "println(\"{ps[n].x}\");" 2 5,
    sliceStop "field_write" (ps 5) "ps[n].x = 9;" 2 5,
    sliceStop "field_compound" (ps (-1)) "ps[n].y -= 9;" 2 (-1),
    sliceStop "method" (ps 5) "ps[n].bump(3);" 2 5,
    sliceStop "row_read" "int[2][] rows = [[1, 2], [3, 4]]; int n = 7;" "int[2] r = rows[n]; println(\"{r[0]}\");" 2 7,
    sliceStop "row_write" "int[2][] rows = [[1, 2], [3, 4]]; int n = 7;" "rows[n][0] = 5;" 2 7,
    sliceStop "nested_outer_write" "int[][] rows = []; int[] r = [1, 2]; rows.push(r); int n = 7;" "rows[n][0] = 5;" 1 7,
    sliceStop "nested_inner_read" "int[][] rows = []; int[] r = [1, 2]; rows.push(r); int n = 7;" "println(\"{rows[0][n]}\");" 2 7 ]

/-- 固定長配列の止まる検査 -/
def arrayStops : List ExecCase :=
  let fx := fun (n : Int) => s!"int[3] fx = [1, 2, 3]; int n = {n};"
  [ arrayStop "array_read" (fx 7) "println(\"{fx[n]}\");",
    arrayStop "array_write_end" (fx 3) "fx[n] = 9; println(\"{fx[0]}\");",
    arrayStop "array_write_negative" (fx (-1)) "fx[n] = 9; println(\"{fx[0]}\");",
    arrayStop "array_compound" (fx 3) "fx[n] += 9; println(\"{fx[0]}\");",
    arrayStop "array_step" (fx 3) "fx[n]++; println(\"{fx[0]}\");",
    arrayStop "array_example_loop" "int[4] fx; int n = 4;" "for (int i = 0; i <= n; i++) { fx[i] = i; } println(\"done {fx[0]}\");",
    arrayStop "array_global" "int n = 3;" "g_fx[n] = 9; println(\"{g_fx[0]}\");",
    arrayStop "array_param" (fx 3) "println(\"{at_array(fx, n)}\");",
    arrayStop "array_struct_field" "Point[2] ps = [Point{x: 1, y: 2}, Point{x: 3, y: 4}]; int n = 2;" "println(\"{ps[n].y}\");",
    arrayStop "array_field_beyond" "Pair p; int n = 10;" "p.first[n] = 99; println(\"{p.second[0]}\");" ]

/-- 範囲の外の `++` と `--` を、検査が見つける -/
def checkedSteps : List ExecCase := [
  sliceStop "step" s!"int[] xs = [1, 2, 3]; long n = {far};" "xs[n]++;" 3 far,
  sliceStop "step_field" s!"Point[] ps = [Point\{x: 1, y: 2}]; long n = {far};" "--ps[n].y;" 1 far ]

/-- スライスを要素とするスライスの、外側の添字の読み出しを、検査が見つける（行を変数へ受ける形と、続けて内側の添字で読む形） -/
def checkedRows : List ExecCase :=
  let rows := "int[][] rows = []; int[] r = [1, 2]; rows.push(r); int n = 7;"
  [ sliceStop "nested_outer_take" rows "int[] q = rows[n]; println(\"{q.len()}\");" 1 7,
    sliceStop "nested_outer_read" rows "println(\"{rows[n][0]}\");" 1 7 ]

/-- 値を使わない読み出しを、検査が見つける（最適化で読み出しが消えても、検出は残る） -/
def checkedUnused : List ExecCase := [
  arrayStop "array_read_unused" "int[3] fx = [1, 2, 3]; int n = 7;" "int v = fx[n];" ]

/-- 変数の領域の中に収まる、内側の配列の範囲の外を、検査が見つける -/
def checkedInner : List ExecCase := [
  arrayStop "array_field" "Pair p; int n = 5;" "p.first[n] = 99; println(\"{p.second[0]}\");",
  arrayStop "array_grid_inner" "int[3][2] m = [[1, 2, 3], [4, 5, 6]]; int n = 3;" "m[0][n] = 99; println(\"{m[1][0]}\");" ]

/-- 範囲の中だけを読み書きする検査（`get` だけは、範囲の外も使う） -/
def safeCase (tag : String) : ExecCase :=
  let e := elem tag
  let xs := [0, 1, 2].map e.val
  let a := Bounds.remove (Bounds.write xs 1 (e.val 4)) 0
  let popped := Bounds.pop e.ty a
  { name := s!"checked_inside_{tag}", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ [s!"{e.name}[3] fx = [mk_{tag}(0), mk_{tag}(1), mk_{tag}(2)];", s!"dump_{tag}(xs);"] ++
      overIndices [0, 2, 3, -1] [s!"Option<{e.name}> o = xs.get(i);", s!"Option<{e.name}> p = fx.get(i);", "println(\"{o.is_some()} {p.is_some()}\");"] ++
      [s!"xs[1] = mk_{tag}(4);", "xs.remove(0);", s!"dump_{tag}(xs);", s!"{e.name} v = xs.pop();", s!"println(str_{tag}(v));", s!"dump_{tag}(xs);",
        s!"fx[2] = mk_{tag}(3);", s!"for (int i = 0; i < 3; i++) \{ println(str_{tag}(fx[i])); }"]
    expect := [dumped xs "初めの要素"] ++
      (([0, 2, 3, -1] : List Int).map fun i => .exact s!"{(Bounds.get xs i).isSome} {(Bounds.get xs i).isSome}" s!"get({i})") ++
      [dumped a "書き込みと削除の後", .exact ((popped.1.map render).getD "?") "popの値", dumped popped.2 "popの後"] ++
      (Bounds.write xs 2 (e.val 3)).map fun v => .exact (render v) "配列の要素" }

/-- 止まらない検査 -/
def safeCases : List ExecCase := ["tiny", "int", "double", "string", "big", "num", "slot", "pair"].map safeCase

end CmVerify.Items.Cm.Mem04
