import CmVerify.Items.Cm.Mem08.Extras

/-!
# CM-MEM-08 の今のコンパイラで誤る形の検査

今の `cm` で、誤った値になるか、コンパイルできない形を、検査ごとに別のプログラムにする（同じプログラムの他の検査を巻き込まないため）。
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen

/-- 固定長配列の値を `as` でポインタへ変換して、ポインタ越しに書く（元の配列に届く） -/
def castCases : List ExecCase :=
  let fill := "void fill(int* p, int n) {\n    for (int i = 0; i < n; i++) {\n        *(p + i) = (i + 1) * 11;\n    }\n}"
  let first := "void set_first(void* p, int v) {\n    int* ip = p as int*;\n    *ip = v;\n}"
  [ plain "cast_array_typed" [fill] ["int[4] c = [1, 2, 3, 4];", "fill(c as int*, 4);", "println(\"{c[0]} {c[1]} {c[2]} {c[3]}\");"] ["11 22 33 44"],
    plain "cast_array_void" [first] ["int[4] c = [1, 2, 3, 4];", "set_first(c as void*, 99);", "println(\"{c[0]} {c[1]}\");"] ["99 2"],
    plain "cast_array_global" [fill, "int[4] cast_g = [1, 2, 3, 4];"] ["fill(cast_g as int*, 4);", "println(\"{cast_g[0]} {cast_g[3]}\");"] ["11 44"],
    plain "cast_array_equal" [] ["long[3] c = [1, 2, 3];", "long* p = c as long*;", "println(\"{*p} {p == &c[0]}\");"] ["1 true"] ]

/-- ポインタの添字で書いた値を、同じ基本ブロックの中で直接読む -/
def indexCases : List ExecCase := [
  plain "index_write_element" [] ["int[4] a = [1, 2, 3, 4];", "int* p = &a[0];", "p[2] = 9;", "println(\"{a[2]} {p[2]}\");"] ["9 9"],
  plain "index_write_scalar" [] ["int x = 1;", "int* px = &x;", "px[0] = 9;", "println(\"{x}\");"] ["9"],
  plain "index_write_field" [ptDecl] ["Pt pt = Pt{x: 1, y: 2};", "Pt* pp = &pt;", "pp[0].y = 9;", "println(\"{pt.y}\");"] ["9"]]

/-- 関数ポインタの場所のアドレス -/
def functionCases : List ExecCase :=
  let ops := ["typedef BinOp = int*(int, int);", "int add2(int a, int b) {\n    return a + b;\n}", "int sub2(int a, int b) {\n    return a - b;\n}"]
  let use := ["BinOp g = *pf;", "println(\"{g(5, 3)}\");"]
  [ plain "function_variable" ops (["BinOp f = add2;", "BinOp* pf = &f;"] ++ use) ["8"],
    plain "function_element" ops (["BinOp[2] fs = [add2, sub2];", "BinOp* pf = &fs[1];"] ++ use) ["2"],
    plain "function_field" (ops ++ ["struct Ops { int n; BinOp f; }"]) (["Ops o = Ops{n: 1, f: sub2};", "BinOp* pf = &o.f;"] ++ use) ["2"] ]

/-- 借用が終わった後の、直接の代入 -/
def releaseCases : List ExecCase := [
  plain "release_assign" [] ["int x = 100;", "{", "    int* px = &x;", "    println(\"{*px}\");", "}", "x = 200;", "println(\"{x}\");"] ["100", "200"],
  plain "release_increment" [] ["int x = 100;", "{", "    int* px = &x;", "    println(\"{*px}\");", "}", "x++;", "println(\"{x}\");"] ["100", "101"],
  plain "release_move" [] ["int x = 100;", "{", "    int* px = &x;", "    println(\"{*px}\");", "}", "int y = move x;", "println(\"{y}\");"] ["100", "100"],
  plain "release_if" [] ["int x = 100;", "if (x == 100) {", "    int* px = &x;", "    *px = 150;", "}", "x = x + 1;", "println(\"{x}\");"] ["151"],
  plain "release_function" ["int rf_g = 5;", "void rf_first() {\n    int* p = &rf_g;\n    *p = 6;\n}", "void rf_second() {\n    rf_g = rf_g + 1;\n}"]
    ["rf_first();", "rf_second();", "println(\"{rf_g}\");"] ["7"],
  plain "release_global_init" ["int rg_a = 1;", "int* rg_p = &rg_a;"] ["rg_a = 2;", "println(\"{*rg_p}\");"] ["2"]]

/-- スライスのスライスの行のアドレス -/
def rowCases : List ExecCase := [
  plain "slice_row_address" [] ["int[] a = [7, 8, 9];", "int[] b = [5, 6];", "int[][] rows = [a, b];", "int[]* p = &rows[0];", "println(\"{rows[0].len()} {(*p).len()}\");"] ["3 3"]]

/-- ポインタ越しに書き換える変数を、ループの条件の式か、`for (;;)` の本体の先頭で読む（`n == 20` の `break` は、条件が偽にならないときに、決まった値で止めるためにある） -/
def loopCases : List ExecCase :=
  let advance := "void advance(int* p, int by) {\n    *p = *p + by;\n}"
  let stop := ["    n = n + 1;", "    if (n == 20) { break; }", "}"]
  [ plain "loop_condition_call" [advance] (["int i = 0;", "int n = 0;", "while (i < 10) {", "    advance(&i, 3);"] ++ stop ++ ["println(\"{i} {n}\");"]) ["12 4"],
    plain "loop_condition_deref" [] (["long i = 0;", "int n = 0;", "long* p = &i;", "while (i != 5000000000) {", "    *p = *p + 1000000000;"] ++ stop ++ ["println(\"{i} {n}\");"]) ["5000000000 5"],
    plain "loop_forever_head" [advance, "int doubles(int x) {\n    int n = 0;\n    int seen = 0;\n    for (;;) {\n        int a = x * 2;\n        advance(&x, 1);\n        seen = seen * 10 + a;\n        n = n + 1;\n        if (n == 4) {\n            break;\n        }\n    }\n    return seen;\n}"]
      ["println(\"{doubles(1)}\");"] ["2468"],
    plain "loop_condition_only" [advance] ["int i = 0;", "while (i < 10) {", "    advance(&i, 3);", "}", "println(\"{i}\");"] ["12"] ]

/-- 今のコンパイラで誤る形の検査 -/
def oddCases : List ExecCase := castCases ++ indexCases ++ functionCases ++ releaseCases ++ rowCases ++ loopCases

end CmVerify.Items.Cm.Mem08
