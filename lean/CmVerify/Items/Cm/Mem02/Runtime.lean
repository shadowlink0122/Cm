import CmVerify.Item

/-!
# CM-MEM-02 のうち、大きさに実行時の値を書いた配列の検査

`docs/tutorials/ja/basics/arrays.md` の「基本的な使い方」は、配列の大きさに、実行時にしか決まらない値（`const` でない変数など）を書くと、コンパイルエラーになると定めている。

- `reject_size_<値>_<場所>`: 大きさに、実行時の値を書いたもの
- `accept_size_<値>_<場所>`: 同じ場所に、同じ値の `const` を書いたもの
-/

namespace CmVerify.Items.Cm.Mem02

/-- 大きさの書き方の対。`@` に、`const` を付けるときの語が入る -/
structure Sizing where
  name : String
  decls : List String := []
  body : List String
  /-- 正しい形の出力（正しい形が無いものは、空にする） -/
  expect : List String := []

/-- 変数 `n` か `g_n` を、`const` にするかどうかだけで違う対 -/
def sizings : List Sizing :=
  let two := "int[2] two = [5, 6];"
  [ { name := "var_local", body := ["@int n = 2;", "int[n] a = [5, 6];", "println(\"{a.len()} {a[0]} {a[1]}\");"], expect := ["2 5 6"] },
    { name := "var_static", body := ["@int n = 2;", "static int[n] a;", "a[1] = 6;", "println(\"{a.len()} {a[0]} {a[1]}\");"], expect := ["2 0 6"] },
    { name := "var_expression", body := ["@int n = 2;", "int[n + 1] a = [5, 6, 7];", "println(\"{a.len()} {a[2]}\");"], expect := ["3 7"] },
    { name := "var_inner", body := ["@int n = 2;", "int[n][3] a;", "a[2][1] = 6;", "println(\"{a.len()} {a[0].len()} {a[2][1]}\");"], expect := ["3 2 6"] },
    { name := "var_outer", body := ["@int n = 2;", "int[3][n] a;", "a[1][2] = 6;", "println(\"{a.len()} {a[0].len()} {a[1][2]}\");"], expect := ["2 3 6"] },
    { name := "global_local", decls := ["@int g_size_a = 2;"], body := ["int[g_size_a] a = [5, 6];", "println(\"{a.len()} {a[0]} {a[1]}\");"], expect := ["2 5 6"] },
    { name := "global_field", decls := ["@int g_size_b = 2;", "struct SizedRow { int[g_size_b] xs; int tail; }"], body := ["SizedRow r;", "r.xs[1] = 6;", "r.tail = 7;", "println(\"{r.xs.len()} {r.xs[0]} {r.xs[1]} {r.tail}\");"], expect := ["2 0 6 7"] },
    { name := "global_param", decls := ["@int g_size_c = 2;", "int take_sized(int[g_size_c] a) { return a.len() * 10 + a[1]; }"], body := [two, "println(\"{take_sized(two)}\");"], expect := ["26"] },
    { name := "global_return", decls := ["@int g_size_d = 4;", "int[g_size_d] make_sized() { int[4] r = [5, 6, 7, 8]; return r; }"], body := ["int[4] a = make_sized();", "println(\"{a[0]} {a[1]} {a[2]} {a[3]}\");"], expect := ["5 6 7 8"] },
    { name := "global_typedef", decls := ["@int g_size_e = 2;", "typedef SizedCells = int[g_size_e];"], body := ["SizedCells a = [5, 6];", "println(\"{a.len()} {a[0]} {a[1]}\");"], expect := ["2 5 6"] } ]

/-- 正しい形の無いもの（値の求め方が、実行時である） -/
def runtimeOnly : List Sizing := [
  { name := "call", decls := ["int size_of_row() { return 2; }"], body := ["int[size_of_row()] a;", "println(\"{a.len()}\");"] },
  { name := "const_call", decls := ["int size_of_row() { return 2; }"], body := ["const int n = size_of_row();", "int[n] a;", "println(\"{a.len()}\");"] },
  { name := "global_const_call", decls := ["int size_of_row() { return 2; }", "const int ROW = size_of_row();"], body := ["int[ROW] a;", "println(\"{a.len()}\");"] },
  { name := "param", decls := ["int length(int n) {\n    int[n] a;\n    return a.len();\n}"], body := ["println(\"{length(2)}\");"] },
  { name := "const_param", decls := ["int length(int k) {\n    const int n = k;\n    int[n] a;\n    return a.len();\n}"], body := ["println(\"{length(2)}\");"] },
  { name := "loop", body := ["for (int i = 1; i < 3; i++) {", "    int[i] a;", "    println(\"{a.len()}\");", "}"] } ]

def runtimeRefusals : List ExecCase :=
  (sizings ++ runtimeOnly).map fun s => { name := s!"reject_size_{s.name}", decls := s.decls.map (·.replace "@" ""), body := s.body.map (·.replace "@" ""), expect := [], ending := .reject ["error: ", " --> "] }

def runtimeAccepted : List ExecCase :=
  sizings.map fun s => { name := s!"accept_size_{s.name}", decls := s.decls.map (·.replace "@" "const "), body := s.body.map (·.replace "@" "const "), expect := s.expect.map (Line.exact ·) }

def runtimeBatches : List Batch := [{ name := "size-accepted", cases := runtimeAccepted }, { name := "size-refused", cases := runtimeRefusals }]

-- 対になるものは、`const` を付ける所が1か所だけある
#guard sizings.all fun s => ((s.decls ++ s.body).map fun l => (l.splitOn "@").length - 1).foldl (· + ·) 0 == 1 && !s.expect.isEmpty

end CmVerify.Items.Cm.Mem02
