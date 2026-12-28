import CmVerify.Item

/-!
# CM-CONV-07 の、受理するかどうかを文書が決めていない書き方

固定長の配列とスライスが混ざる書き方のうち、仕様書とチュートリアルに、受理するかどうかを定めた文が無いものを確かめる。
コンパイラが診断を出して拒否するか、受理するなら、同じ要素を持つ値になることを求める（`ExecCase.undecided`）。
受理したうえで別の値になることと、異常終了することは、どちらに決めても誤りである。

- `undecided_fixed_`: スライスの値を、固定長の配列の位置へ書く
- `undecided_branch_`: 三項演算子と式形式の `match` で、固定長の配列の枝と、スライスの枝が混ざる
- `undecided_fnptr_`: 固定長の配列を返す関数とラムダを、スライスを返す関数ポインタの位置へ書く
- `undecided_literal_`: 配列リテラルを、メソッドの実引数へ書く（リテラルの要素の型を、仮引数の型から決めると定めた文が無い）
  - 小数点のあるリテラルの要素は `double` なので、`double` の仮引数へ渡す `method_lit_` の2件は、受理されなければならない

最後の `reject_compound_` は、スライスの変数への複合代入である。
`docs/tutorials/ja/basics/operators.md` の「複合代入演算子」は、`x += 5;` を `x = x + 5;` と説明している。
スライスどうしの `+` は、文書に例も結果も無いので、型エラーとした（末尾へ要素を足す操作は `push` である）。
-/

namespace CmVerify.Items.Cm.Conv07

open CmVerify.Gen

/-- 要素が3つの配列かスライス `name` を、1行に出力する文 -/
def printThree (name : String) : String := "println(\"{" ++ name ++ "[0]} {" ++ name ++ "[1]} {" ++ name ++ "[2]}\");"

/-- 初期化に使う要素の型（名前に使う語、型、3つの要素の書き方、出力） -/
def fixedElems : List (String × String × String) := [
  ("int", "[3, 1, 2]", "3 1 2"),
  ("long", "[3, 1, 2]", "3 1 2"),
  ("tiny", "[3, 1, 2]", "3 1 2"),
  ("string", "[\"c\", \"a\", \"b\"]", "c a b") ]

/-- 要素を3つ持つスライスの宣言 -/
def threeSlice : String := "int[] three = [3, 1, 2];"

/-- スライスの値を、固定長の配列の位置へ書く検査（要素の個数は、配列の長さと同じ） -/
def fixedCases : List ExecCase :=
  fixedElems.map (fun (ty, lit, out) =>
    .undecided s!"fixed_init_{ty}" [] [s!"{ty}[] three = {lit};", s!"{ty}[3] kept = three;", printThree "kept"] [.exact out]) ++
  [ .undecided "fixed_init_global" ["int[] shelf_three = [3, 1, 2];"] ["int[3] kept = shelf_three;", printThree "kept"] [.exact "3 1 2"],
    .undecided "fixed_init_sort" [] ["int[3] raw = [3, 1, 2];", "int[3] kept = raw.sort();", printThree "kept"] [.exact "1 2 3"],
    .undecided "fixed_init_part" [] ["int[4] raw = [3, 1, 2, 9];", "int[3] kept = raw[0:3];", printThree "kept"] [.exact "3 1 2"],
    .undecided "fixed_assign" [] [threeSlice, "int[3] kept = [7, 7, 7];", "kept = three;", printThree "kept"] [.exact "3 1 2"],
    .undecided "fixed_arg" ["string join_three(int[3] a) { return \"{a[0]} {a[1]} {a[2]}\"; }"]
      [threeSlice, "string got = join_three(three);", "println(got);"] [.exact "3 1 2"],
    .undecided "fixed_method_arg"
      ["struct Joiner { int pad; }", "impl Joiner { string join(int[3] a) { return \"{a[0]} {a[1]} {a[2]}\"; } }"]
      [threeSlice, "Joiner j = Joiner{pad: 1};", "string got = j.join(three);", "println(got);"] [.exact "3 1 2"],
    .undecided "fixed_ret" ["int[3] back_three(int[] s) { return s; }"]
      [threeSlice, "int[3] kept = back_three(three);", printThree "kept"] [.exact "3 1 2"],
    .undecided "fixed_field_init" ["struct Shelf { int[3] xs; int tail; }"]
      [threeSlice, "Shelf r = Shelf{xs: three, tail: 9};", printThree "r.xs", "println(\"{r.tail}\");"] [.exact "3 1 2", .exact "9"],
    .undecided "fixed_field_assign" ["struct Shelf { int[3] xs; int tail; }"]
      [threeSlice, "Shelf r = Shelf{xs: [7, 7, 7], tail: 9};", "r.xs = three;", printThree "r.xs", "println(\"{r.tail}\");"]
      [.exact "3 1 2", .exact "9"],
    .undecided "fixed_element" [] [threeSlice, "int[3][2] grid = [[4, 5, 6], three];", printThree "grid[1]"] [.exact "3 1 2"] ]

/-- 枝が混ざる検査で、選ばれなかった枝の値と区別できる2つの値 -/
def branchValues : List String := ["int[4] fixed = [0, 0, 30, 40];", "int[] slice = [5, 6, 7, 8];"]

/-- スライスの長さと両端の要素を、1行にする関数（長さが違うスライスの要素は読まない） -/
def endsDecl : String := "string show_ends(int[] s) {
    int n = s.len();
    if (n != 4) { return \"len={n}\"; }
    return \"len={n} {s[0]} {s[3]}\";
}"

/-- 固定長の配列の枝と、スライスの枝が混ざる検査（選ぶのは、2つ目に書いた枝） -/
def branchCases : List ExecCase :=
  let show2 := ["string got = show_ends(picked);", "println(got);"]
  [ .undecided "branch_ternary_slice_first" [endsDecl]
      (branchValues ++ ["bool first = false;", "int[] picked = first ? slice : fixed;"] ++ show2) [.exact "len=4 0 40"],
    .undecided "branch_match_slice_first" [endsDecl]
      (branchValues ++ ["int key = 2;", "int[] picked = match (key) { 1 => slice, _ => fixed, };"] ++ show2) [.exact "len=4 0 40"],
    .undecided "branch_ternary_array_first" [endsDecl]
      (branchValues ++ ["bool first = false;", "int[] picked = first ? fixed : slice;"] ++ show2) [.exact "len=4 5 8"],
    .undecided "branch_match_array_first" [endsDecl]
      (branchValues ++ ["int key = 2;", "int[] picked = match (key) { 1 => fixed, _ => slice, };"] ++ show2) [.exact "len=4 5 8"] ]

/-- 固定長の配列を返す関数と、スライスを返す関数ポインタの型（要素の先頭の2つが `0` なので、配列のバイトをスライスとして読むと、空のスライスになる） -/
def makerDecls : List String := [
  "typedef Ints = int[];",
  "typedef Maker = Ints*(int);",
  "string show_made(int[] s) {
    int n = s.len();
    if (n != 3) { return \"len={n}\"; }
    return \"len={n} {s[0]} {s[1]} {s[2]}\";
}",
  "int[3] give_three(int k) {
    int[3] a = [0, 0, k];
    return a;
}" ]

/-- 固定長の配列を返す関数とラムダを、スライスを返す関数ポインタの位置へ書く検査 -/
def fnptrCases : List ExecCase :=
  let show2 := ["string text = show_made(got);", "println(text);"]
  [ .undecided "fnptr_var" makerDecls (["Maker f = give_three;", "int[] got = f(30);"] ++ show2) [.exact "len=3 0 0 30"],
    .undecided "fnptr_arg" (makerDecls ++ ["int[] run_maker(Maker f) { return f(30); }"]) (["int[] got = run_maker(give_three);"] ++ show2)
      [.exact "len=3 0 0 30"],
    .undecided "fnptr_lambda" makerDecls (["Maker f = (int k) => [0, 0, k];", "int[] got = f(30);"] ++ show2) [.exact "len=3 0 0 30"] ]

/-- 配列リテラルの要素の型（名前に使う語、型、リテラル、出力） -/
def literalElems : List (String × String × String × String) := [
  ("tiny", "tiny", "[1, 2, 3]", "1 2 3"),
  ("utiny", "utiny", "[1, 2, 3]", "1 2 3"),
  ("short", "short", "[1, 2, 3]", "1 2 3"),
  ("long", "long", "[1, 2, 3]", "1 2 3"),
  ("double", "double", "[1, 2, 3]", "1 2 3"),
  ("float_point", "float", "[1.5, 2.5, 3.5]", "1.5 2.5 3.5") ]

/-- 仮引数 `param` を受け取るメソッドを持つ構造体の宣言 -/
def meterDecls (param result : String) : List String :=
  ["struct Meter { int pad; }", "impl Meter { string show(" ++ param ++ ") { return \"" ++ result ++ "\"; } }"]

/-- 配列リテラルを、メソッドの実引数へ書く検査 -/
def literalCases : List ExecCase :=
  let elems := "{xs[0]} {xs[1]} {xs[2]}"
  let call := fun (args : String) => ["Meter m = Meter{pad: 1};", s!"string got = m.show({args});", "println(got);"]
  literalElems.flatMap (fun (word, ty, lit, out) =>
    [ .undecided s!"literal_slice_{word}" (meterDecls s!"{ty}[] xs" ("{xs.len()} " ++ elems)) (call lit) [.exact s!"3 {out}"],
      .undecided s!"literal_fixed_{word}" (meterDecls s!"{ty}[3] xs" elems) (call lit) [.exact out] ]) ++
  [ .undecided "literal_second_argument" (meterDecls "int skip, tiny[] xs" ("{xs.len()} " ++ elems)) (call "0, [1, 2, 3]") [.exact "3 1 2 3"],
    .undecided "literal_int_method" ["impl int { string show(tiny[] xs) { return \"{xs.len()} " ++ elems ++ "\"; } }"]
      ["int k = 5;", "string got = k.show([1, 2, 3]);", "println(got);"] [.exact "3 1 2 3"] ]

/-- 小数点のある配列リテラルを、`double` の仮引数を持つメソッドへ渡す検査 -/
def doubleLiterals : List ExecCase :=
  let elems := "{xs[0]} {xs[1]} {xs[2]}"
  [("slice", "double[] xs", "{xs.len()} " ++ elems, "3 1.5 2.5 3.5"), ("fixed", "double[3] xs", elems, "1.5 2.5 3.5")].map
    fun (word, param, result, out) =>
      { name := s!"method_lit_{word}_double"
        decls := [s!"struct Gauge_{word} \{ int pad; }",
          s!"impl Gauge_{word} \{ string show(" ++ param ++ ") { return \"" ++ result ++ "\"; } }"]
        body := [s!"Gauge_{word} m = Gauge_{word}\{pad: 1};", "string got = m.show([1.5, 2.5, 3.5]);", "println(got);"]
        expect := [.exact out] }

/-- 受理するかどうかを文書が決めていない書き方の検査 -/
def undecidedCases : List ExecCase := fixedCases ++ branchCases ++ fnptrCases ++ literalCases

/-- スライスの変数への複合代入が、スライスどうしの `+` と同じ型エラーになる検査 -/
def compoundRejects : List ExecCase :=
  [("slices", "int[] more = [7, 8];", "kept += more;"), ("array", "int[2] more = [7, 8];", "kept += more;"),
    ("plus", "int[] more = [7, 8];", "int[] both = kept + more;")].map fun (word, more, line) =>
    { name := s!"reject_compound_{word}"
      body := ["int[] kept = [9];", more, line, "println(\"{kept.len()}\");"]
      expect := []
      ending := .reject ["error: ", " --> "] }

#guard undecidedCases.length == 35 && compoundRejects.length == 3
#guard printThree "r.xs" == "println(\"{r.xs[0]} {r.xs[1]} {r.xs[2]}\");"

end CmVerify.Items.Cm.Conv07
