import CmVerify.Items.Cm.Mem02.Init
import CmVerify.Items.Cm.Mem02.Rejects

/-!
# CM-MEM-02 の、場所ごとの追加の検査と、文書の例

場所に固有の動作を確かめる検査と、文書の例をそのまま使う検査を置く。

- `twin_`: 続けて宣言した2つの配列の、全ての要素へ違う値を書いて、両方を読む（2つの配列の要素は重ならない）
- `keep_static_`: `static` 変数の配列を持つ関数を3回呼び、呼ぶたびに、仮引数の添字の要素へ書いて、全体を読む（前の呼び出しで書いた値が残る）
- `via_global_`: グローバル変数の配列を、添字を仮引数で受け取る関数で読み書きする
- `member_all_`: 構造体の配列の、全ての要素のフィールドの配列へ違う値を書いて、全てを読む（要素どうしは重ならない）
- `example_`: チュートリアルの例（出力の無い例には、値を出力する文を足す）
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 2つ目の配列に入れる値の、番号のずらし方 -/
def twinShift : Nat := 20

/-- 続けて宣言した2つの配列へ書いて、両方を読む（2つ目の形は `other`） -/
def twinCase (e : Elem) (sh other : Shape) : ExecCase :=
  { name := s!"twin_{e.tag}_{sh.tag}_{other.tag}"
    imports := ["std::io::print"]
    decls := e.decls
    body := [s!"{arrayTy e sh} a;", s!"{arrayTy e other} b;"] ++
      fillLoop "w" e sh "a" ++ fillLoop "x" e other "b" twinShift ++
      dumpLoop "p" e sh "a" ++ dumpLoop "q" e other "b" ++
      fillLoop "y" e sh "a" (twinShift * 2) ++
      dumpLoop "r" e other "b" ++ dumpLoop "t" e sh "a"
    expect :=
      dumpLines e (filled e sh) "1つ目の配列" ++ dumpLines e (filled e other twinShift) "2つ目の配列" ++
      dumpLines e (filled e other twinShift) "1つ目の配列へ書き直した後の、2つ目の配列" ++
      dumpLines e (filled e sh (twinShift * 2)) "書き直した後の、1つ目の配列" }

/-- `static` 変数の配列を持つ関数を3回呼ぶ -/
def keepStaticCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"keep_static_{e.tag}_{sh.tag}"
  let fn := s!"bump_{name}"
  let steps : List (List Nat × Nat) := [(lastIndex sh, 3), (firstIndex sh, 5), (midIndex sh, 8)]
  let grids := steps.foldl (fun (acc : List (Grid (Option Nat))) (idx, k) =>
    let prev := acc.getLast?.getD (zeroed sh)
    acc ++ [(prev.set? idx (some k)).getD prev]) []
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ [
      fnDecl s!"void {fn}({indexParams sh.rank}, int code)" (
        [s!"static {arrayTy e sh} kept;", s!"{access "kept" (indexNames sh.rank)} = {e.gen "code"};"] ++
        dumpLoop "r" e sh "kept") ]
    body := steps.map fun (idx, k) => s!"{fn}({", ".intercalate (idx.map toString)}, {k});"
    expect := grids.zipIdx.flatMap fun (g, i) => dumpLines e g s!"{i + 1} 回目の呼び出しの後の配列" }

/-- グローバル変数の配列を、添字を仮引数で受け取る関数で読み書きする -/
def viaGlobalCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"via_global_{e.tag}_{sh.tag}"
  let g := s!"g_{name}"
  let g0 := filled e sh globalShift
  let vars := loopVars "r" sh.rank
  let outer := vars.dropLast
  let last := sh.sizes.getLast?.getD 1
  let v := vars.getLast?.getD "r"
  let call (idx : List String) : String := s!"get_{name}({", ".intercalate idx})"
  let row :=
    (if last > 1 then
      [s!"for (int {v} = 0; {v} < {last - 1}; {v}++) \{", s!"    {e.ty} got = {call vars};",
       "    " ++ printPart (e.render "got" ++ " "), "}"]
     else []) ++
    [s!"{e.ty} tail = {call (outer ++ [toString (last - 1)])};", printLine (e.render "tail")]
  let wvars := loopVars "w" sh.rank
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ [
      s!"{arrayTy e sh} {g} = {fullLiteral e sh g0};",
      fnDecl s!"void set_{name}({indexParams sh.rank}, {e.ty} v)" [s!"{access g (indexNames sh.rank)} = v;"],
      fnDecl s!"{e.ty} get_{name}({indexParams sh.rank})" [s!"return {access g (indexNames sh.rank)};"] ]
    body := dumpLoop "p" e sh g ++
      loops wvars sh.sizes [
        s!"set_{name}({", ".intercalate wvars}, {e.gen (codeExpr e sh (flatExpr sh.sizes wvars))});" ] ++
      loops outer sh.sizes.dropLast row
    expect :=
      dumpLines e g0 "初期化子の値を、そのまま読んだ配列" ++
      dumpLines e (filled e sh) "関数で書いて、関数で読んだ配列" }

/-- 構造体の配列の要素ごとに入れる値の、番号のずらし方 -/
def memberShift : Nat := 20

/-- 構造体の配列の、全ての要素のフィールドの配列へ違う値を書いて、全てを読む -/
def memberAllCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"member_all_{e.tag}_{sh.tag}"
  let vars := loopVars "w" sh.rank
  let holder := holderName e sh
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ [holderDecl e sh]
    body := [s!"{holder}[3] hs;"] ++
      ["for (int k = 0; k < 3; k++) {"] ++ indent (
        ["hs[k].before = (k + 100) as long;", "hs[k].after = (k + 200) as long;"] ++
        loops vars sh.sizes [
          s!"{access "hs[k].cells" vars} = {e.gen s!"{flatExpr sh.sizes vars} + k * {memberShift} + 1"};" ]) ++ ["}"] ++
      (List.range 3).flatMap (fun k => dumpLoop s!"r{k}x" e sh s!"hs[{k}].cells") ++
      [printAll ((List.range 3).flatMap fun k => [s!"hs[{k}].before", s!"hs[{k}].after"])]
    expect :=
      (List.range 3).flatMap (fun k => dumpLines e (filled e sh (k * memberShift)) s!"{k} 番目の要素のフィールドの配列") ++
      [.exact "100 200 101 201 102 202" "配列のフィールドの前後のフィールド"] }

/-- チュートリアルの `Point` -/
def pointDecl : String := "struct Point {\n    int x;\n    int y;\n}"

/-- 文書の例（今の `cm` で、全ての最適化レベルで動くもの） -/
def exampleCases : List ExecCase := [
  -- `arrays.md` の「基本的な使い方」
  { name := "example_basic"
    body := [
      "int[5] numbers;",
      "int[3] values = [1, 2, 3];",
      "println(\"{numbers[0]} {numbers[1]} {numbers[2]} {numbers[3]} {numbers[4]}\");",
      "println(\"{values[0]} {values[1]} {values[2]}\");" ]
    expect := [.exact "0 0 0 0 0" "`int[5] numbers;`", .exact "1 2 3" "`int[3] values = [1, 2, 3];`"] },
  -- `arrays.md` の「基本的な使い方」の、大きさの式
  { name := "example_size_expressions"
    decls := ["const int N = 2;"]
    body := [
      "int[2 + 1] a = [1, 2, 3];",
      "int[(1 + 2) * 2] b;",
      "int[N + 1] c;",
      "int[sizeof(int)] d;",
      "println(\"{a.len()} {b.len()} {c.len()} {d.len()}\");",
      "b[5] = 6;",
      "c[2] = 3;",
      "d[3] = 4;",
      "println(\"{a[0]} {a[1]} {a[2]} {b[0]} {b[5]} {c[0]} {c[2]} {d[0]} {d[3]}\");" ]
    expect := [
      .exact "3 6 3 4" "`int[2 + 1]`、`int[(1 + 2) * 2]`、`int[N + 1]`、`int[sizeof(int)]` の長さ",
      .exact "1 2 3 0 6 0 3 0 4" "それぞれの配列の、最初と最後の要素" ] },
  -- `arrays.md` の「要素のアクセス」
  { name := "example_access"
    body := [
      "int[5] numbers;",
      "int first = numbers[0];",
      "numbers[1] = 10;",
      "println(\"{first} {numbers[0]} {numbers[1]} {numbers[2]}\");" ]
    expect := [.exact "0 0 10 0" "`numbers[1] = 10;` の後の値"] },
  -- `arrays.md` の「構造体配列」
  { name := "example_struct_array"
    decls := [pointDecl]
    body := [
      "Point[3] points;",
      "points[0].x = 10;",
      "points[0].y = 20;",
      "Point[2] pts = [",
      "    Point { x: 1, y: 2 },",
      "    Point { x: 3, y: 4 }",
      "];",
      "println(\"{points[0].x} {points[0].y} {points[1].x} {points[1].y} {points[2].x} {points[2].y}\");",
      "println(\"{pts[0].x} {pts[0].y} {pts[1].x} {pts[1].y}\");" ]
    expect := [.exact "10 20 0 0 0 0" "`Point[3] points;`", .exact "1 2 3 4" "`Point[2] pts`"] },
  -- `arrays.md` の「要素の型検査」
  { name := "example_element_types"
    decls := [pointDecl]
    body := [
      "tiny t = 1;",
      "short s = 2;",
      "int[3] a = [t, s, 3];",
      "Point[2] pts = [{ x: 1, y: 2 }, { x: 3, y: 4 }];",
      "int[2][2] m = [[1, 2], [3, 4]];",
      "println(\"{a[0]} {a[1]} {a[2]}\");",
      "println(\"{pts[0].x} {pts[0].y} {pts[1].x} {pts[1].y}\");",
      "println(\"{m[0][0]} {m[0][1]} {m[1][0]} {m[1][1]}\");" ]
    expect := [
      .exact "1 2 3" "`int[3] a = [t, s, 3];`", .exact "1 2 3 4" "`Point[2] pts`",
      .exact "1 2 3 4" "`int[2][2] m = [[1, 2], [3, 4]];`" ] },
  -- `arrays.md` の「多次元配列」
  { name := "example_matrix"
    body := [
      "int[4][3] matrix;",
      "matrix[0][0] = 1;",
      "matrix[0][1] = 2;",
      "println(\"{matrix[0][0]} {matrix[0][1]} {matrix[0][2]} {matrix[1][0]}\");",
      "for (int i = 0; i < 3; i++) {",
      "    for (int j = 0; j < 4; j++) {",
      "        matrix[i][j] = i * 4 + j;",
      "    }",
      "}",
      "int d = matrix.dim();",
      "println(\"{matrix[0][0]} {matrix[0][1]} {matrix[0][2]} {matrix[0][3]}\");",
      "println(\"{matrix[1][0]} {matrix[1][1]} {matrix[1][2]} {matrix[1][3]}\");",
      "println(\"{matrix[2][0]} {matrix[2][1]} {matrix[2][2]} {matrix[2][3]}\");",
      "println(\"{d}\");" ]
    expect :=
      [.exact "1 2 0 0" "`matrix[0][0] = 1; matrix[0][1] = 2;` の後の値"] ++
      (Grid.Test.matrix.rows.map fun r => .exact (" ".intercalate (r.map toString)) "`matrix[i][j] = i * 4 + j` で埋めた行") ++
      [.exact (toString Grid.Test.matrix.dim) "`matrix.dim()`"] },
  -- `arrays.md` の「低次元部分配列の取り出し」
  { name := "example_cube"
    body := [
      "int[3][3][3] cube;",
      "cube[2][1][0] = 7;",
      "int[3] row = cube[2][1];",
      "auto plane = cube[2];",
      "println(row[0]);",
      "row[0] = 99;",
      "println(cube[2][1][0]);",
      "println(\"{row[0]} {row[1]} {row[2]} {plane[1][0]} {plane[0][0]} {plane.len()} {plane[0].len()} {plane.dim()}\");" ]
    expect := [
      .exact (toString ((Grid.Test.row.get? [0]).getD 0)) "`println(row[0]);`",
      .exact (toString ((Grid.Test.cube.get? [2, 1, 0]).getD 0)) "`row[0] = 99;` の後の `println(cube[2][1][0]);`",
      .exact "99 0 0 7 0 3 3 2" "`row` の要素と、`plane` の要素、長さ、次元数" ] },
  -- `functions.md` の「固定長配列の引数」
  { name := "example_fill_copy"
    decls := [
      "void fill_copy(int[3] xs) {\n    xs[0] = 777;\n}",
      "void fill_ptr(int* xs) {\n    xs[0] = 777;\n}" ]
    body := [
      "int[3] a = [1, 2, 3];",
      "fill_copy(a);",
      "println(\"{a[0]}\");",
      "fill_ptr(a);",
      "println(\"{a[0]}\");" ]
    expect := [.exact "1" "`fill_copy(a);` の後の `a[0]`", .exact "777" "`fill_ptr(a);` の後の `a[0]`"] },
  -- `const.md` の「配列サイズにconstを使用」
  { name := "example_const_size"
    decls := ["const int SIZE = 10;", "const int DOUBLE_SIZE = SIZE * 2;"]
    body := [
      "int[SIZE] arr1;",
      "int[DOUBLE_SIZE] arr2;",
      "println(\"arr1.size() = {arr1.size()}\");",
      "println(\"arr2.size() = {arr2.size()}\");",
      "arr1[9] = 1;",
      "arr2[19] = 2;",
      "println(\"{arr1[0]} {arr1[9]} {arr2[0]} {arr2[19]}\");" ]
    expect := [
      .exact "arr1.size() = 10" "`int[SIZE] arr1;`", .exact "arr2.size() = 20" "`int[DOUBLE_SIZE] arr2;`",
      .exact "0 1 0 2" "それぞれの配列の、最初と最後の要素" ] } ]

/--
`arrays.md` の「基本的な使い方」の、部分的な初期化の例。
要素は、ループの変数の添字で読む（宣言と同じ並びの文の中で、定数の添字で読む形は、今の `cm` の `-O3` では、読まれる値が動かし方で変わるので、検査として固定できない。項目の文書の「対象にしないもの」に書く）。
-/
def examplePartialCase : ExecCase :=
  { name := "example_partial"
    imports := ["std::io::print"]
    body := [
      "int[5] partial = [1, 2];",
      "for (int i = 0; i < 4; i++) {",
      "    print(\"{partial[i]} \");",
      "}",
      "println(\"{partial[4]}\");" ]
    expect := [.exact "1 2 0 0 0" "`int[5] partial = [1, 2];`"] }

/-- `const.md` の「例」の、グローバル変数の配列の大きさに定数を使う宣言 -/
def exampleConstGlobalCase : ExecCase :=
  { name := "example_const_global"
    decls := [
      "const int A = 10;", "const int B = 20;", "const int SUM = A + B;", "const int PRODUCT = A * B;",
      "const int SHIFTED = A << 2;", "const int MAX = A > B ? A : B;", "int[SUM] data;" ]
    body := [
      "println(\"{data.len()} {SUM} {PRODUCT} {SHIFTED} {MAX}\");",
      "data[29] = 5;",
      "println(\"{data[0]} {data[29]}\");" ]
    expect := [.exact "30 30 200 40 20" "`int[SUM] data;` の長さと、定数の値", .exact "0 5" "最初と最後の要素"] }

-- 文書の例の期待値は、`Spec/Grid/Test.lean` の `matrix`、`cube`、`row` から求めた値である
#guard ((exampleCases.find? (·.name == "example_matrix")).map (·.expect.map (·.text))) == some
  ["1 2 0 0", "0 1 2 3", "4 5 6 7", "8 9 10 11", "2"]
#guard ((exampleCases.find? (·.name == "example_cube")).map (·.expect.map (·.text))) == some
  ["7", "7", "99 0 0 7 0 3 3 2"]
-- 3回の呼び出しで書く要素は、形の要素が3個以上なら、違う位置である
#guard [Shape.plain [5], Shape.plain [4, 3], Shape.plain [2, 3, 5]].all fun sh =>
  (dedup [lastIndex sh, firstIndex sh, midIndex sh]).length == 3
-- 構造体の配列の要素ごとの値は、要素の数が番号のずらし方より少なければ、重ならない
#guard (Shape.plain [4, 3]).count ≤ memberShift

end CmVerify.Items.Cm.Mem02
