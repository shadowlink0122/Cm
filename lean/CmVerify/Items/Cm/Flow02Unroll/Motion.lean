import CmVerify.Items.Cm.Flow02Unroll.Bodies

/-!
# CM-FLOW-02 の、ループの外へ移してよい計算

最適化は、ループの中で変化しない計算だけを、ループの外へ移す（`docs/architecture/pipeline/mir-optimization-passes.md` の `LoopInvariantCodeMotion`）。

- `motion_zero_<形>`: 1回も回らないか、条件で飛ばされる所にある、止まる計算（`0` での除算など）は、実行されない
- `motion_vary_<形>`: 変化しないように見えても、ループの中の別の文が変える値は、そのつど読み直す
- `motion_asm_<形>`: インラインアセンブリが書き換える値も、同じである
-/

namespace CmVerify.Items.Cm.Flow02Unroll

/-- 実行されない計算（`n` は回数、`z` は `0`） -/
def zeros : List Prog := [
  { tag := "division", decls := ["int divide_all(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { s += a / z; } return s; }"], body := [say "{divide_all(0, 7, 0)} {divide_all(2, 7, 2)}"], out := ["0 6"] },
  { tag := "remainder", decls := ["int rest_all(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { s += a % z; } return s; }"], body := [say "{rest_all(0, 7, 0)} {rest_all(2, 7, 4)}"], out := ["0 6"] },
  { tag := "division_long", decls := ["long divide_long(int n, long a, long z) { long s = 0; for (int i = 0; i < n; i++) { s += a / z; } return s; }"], body := [say "{divide_long(0, 7, 0)} {divide_long(3, 9, 2)}"], out := ["0 12"] },
  { tag := "division_uint", decls := ["uint divide_uint(int n, uint a, uint z) { uint s = 0; for (int i = 0; i < n; i++) { s += a / z; } return s; }"], body := [say "{divide_uint(0, 7, 0)} {divide_uint(3, 9, 2)}"], out := ["0 12"] },
  { tag := "division_while", decls := ["int divide_while(int n, int a, int z) { int s = 0; while (n > 0) { s += a / z; n--; } return s; }"], body := [say "{divide_while(0, 7, 0)} {divide_while(3, 7, 2)}"], out := ["0 9"] },
  { tag := "division_if", decls := ["int divide_if(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { if (z != 0) { s += a / z; } s++; } return s; }"], body := [say "{divide_if(3, 7, 0)} {divide_if(3, 7, 2)}"], out := ["3 12"] },
  { tag := "division_and", decls := ["int divide_and(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { if (z != 0 && a / z == 3) { s++; } } return s; }"], body := [say "{divide_and(4, 7, 0)} {divide_and(4, 7, 2)}"], out := ["0 4"] },
  { tag := "division_ternary", decls := ["int divide_pick(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { s += z == 0 ? 1 : a / z; } return s; }"], body := [say "{divide_pick(4, 7, 0)} {divide_pick(4, 7, 2)}"], out := ["4 12"] },
  { tag := "division_break", decls := ["int divide_break(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { if (z == 0) { break; } s += a / z; } return s; }"], body := [say "{divide_break(4, 7, 0)} {divide_break(4, 7, 2)}"], out := ["0 12"] },
  { tag := "division_continue", decls := ["int divide_skip(int n, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { s++; if (z == 0) { continue; } s += a / z; } return s; }"], body := [say "{divide_skip(4, 7, 0)} {divide_skip(4, 7, 2)}"], out := ["4 16"] },
  { tag := "division_return", decls := ["int divide_return(int n, int a, int z) { for (int i = 0; i < n; i++) { if (i == 1) { return i; } if (z != 0) { return a / z; } } return -1; }"], body := [say "{divide_return(4, 7, 0)} {divide_return(4, 7, 2)} {divide_return(0, 7, 0)}"], out := ["1 3 -1"] },
  { tag := "division_inner", decls := ["int divide_inner(int n, int m, int a, int z) { int s = 0; for (int i = 0; i < n; i++) { s++; for (int j = 0; j < m; j++) { s += a / z; } } return s; }"], body := [say "{divide_inner(3, 0, 7, 0)} {divide_inner(2, 2, 7, 2)}"], out := ["3 14"] },
  { tag := "division_late", decls := ["int divide_late(int n, int a) { int s = 0; for (int i = 0; i < n; i++) { " ++ say "step {i}" ++ " int z = i + 1; s += a / z; } return s; }"], body := [say "{divide_late(3, 12)}"], out := ["step 0", "step 1", "step 2", "22"] },
  { tag := "pointer", decls := ["int read_all(int n, int* p) { int s = 0; for (int i = 0; i < n; i++) { s += *p; } return s; }"], body := ["int v = 7;", say "{read_all(0, null as int*)} {read_all(2, &v)}"], out := ["0 14"] },
  { tag := "pointer_if", decls := ["int read_if(int n, int* p) { int s = 0; for (int i = 0; i < n; i++) { if (p != null) { s += *p; } } return s; }"], body := ["int v = 7;", say "{read_if(3, null as int*)} {read_if(2, &v)}"], out := ["0 14"] },
  { tag := "pointer_field", decls := ["struct Node { int v; Node* next; }", "int read_node(int n, Node* p) { int s = 0; for (int i = 0; i < n; i++) { s += p->v; } return s; }"], body := ["Node a = Node{v: 7, next: null as Node*};", say "{read_node(0, null as Node*)} {read_node(2, &a)}"], out := ["0 14"] },
  { tag := "call", decls := ["int told = 0;", "int tell(int x) { told++; return x; }", "int call_all(int n, int x) { int s = 0; for (int i = 0; i < n; i++) { s += tell(x); } return s; }"], body := [say "{call_all(0, 5)} {call_all(3, 5)}", say "{told}"], out := ["0 15", "3"] } ]

/-- ループの中で変わる値 -/
def changes : List Prog := [
  { tag := "global_call", decls := ["int level = 1;", "void raise() { level = level * 2; }", "int sum_level(int n) { int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + level * 1; raise(); } return s; }"], body := ["int s = sum_level(4);", say "{s} {level}"], out := ["1248 16"] },
  { tag := "global_direct", decls := ["int depth = 1;", "int sum_depth(int n) { int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + depth + 1; depth++; } return s; }"], body := ["int s = sum_depth(3);", say "{s} {depth}"], out := ["234 4"] },
  { tag := "global_array", decls := ["int[2] marks = [1, 2];", "void swap_marks() { int t = marks[0]; marks[0] = marks[1]; marks[1] = t; }", "int sum_marks(int n) { int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + marks[0]; swap_marks(); } return s; }"], body := [say "{sum_marks(4)}"], out := ["1212"] },
  { tag := "pointer_store", decls := ["int sum_through(int n, int* p, int* q) { int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + *p; *q = *q + 1; } return s; }"], body := ["int a = 1;", "int b = 5;", "int s = sum_through(3, &a, &b);", say "{s} {a} {b}", "s = sum_through(3, &a, &a);", say "{s} {a}"], out := ["111 1 8", "123 4"] },
  { tag := "local_by_pointer", body := ["int v = 1;", "int* p = &v;", "int s = 0;", "for (int i = 0; i < 3; i++) {", "    s = s * 10 + (v + 1);", "    *p = *p + 1;", "}", say "{s} {v}"], out := ["234 4"] },
  { tag := "field_method", decls := ["struct Meter { int v; }", "impl Meter { void up() { self.v++; } int sum(int n) { int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + (self.v + 1); self.up(); } return s; } }"], body := ["Meter m = Meter{v: 1};", "int s = m.sum(3);", say "{s} {m.v}"], out := ["234 4"] },
  { tag := "array_element", body := ["int[3] xs = [1, 1, 1];", "int s = 0;", "for (int i = 0; i < 3; i++) {", "    xs[i] = xs[i] + i;", "    s = s * 10 + xs[0] + xs[1] + xs[2];", "}", say "{s}"], out := [toString ((3 * 10 + 4) * 10 + 6)] },
  { tag := "slice_element", body := ["int[] xs = [1, 2, 3];", "int s = 0;", "for (int i = 0; i < 3; i++) {", "    s = s * 10 + xs[0];", "    xs[0] = xs[0] + xs[2];", "}", say "{s}"], out := ["147"] },
  { tag := "slice_len", body := ["int[] xs = [9];", "int s = 0;", "for (int i = 0; i < 4; i++) {", "    s = s * 10 + xs.len();", "    xs.push(i);", "}", say "{s}"], out := ["1234"] },
  { tag := "string_len", body := ["string t = \"a\";", "int s = 0;", "for (int i = 0; i < 4; i++) {", "    s = s * 10 + t.len() as int;", "    t = t + \"b\";", "}", say "{s} {t}"], out := ["1234 abbbb"] },
  { tag := "outer_value", body := ["int s = 0;", "for (int i = 1; i < 4; i++) {", "    for (int j = 0; j < 2; j++) { s = s * 10 + i * i; }", "}", say "{s}"], out := ["114499"] },
  { tag := "swapped", body := ["int a = 1;", "int b = 2;", "int s = 0;", "for (int i = 0; i < 4; i++) {", "    s = s * 10 + a * 3;", "    int t = a;", "    a = b;", "    b = t;", "}", say "{s}"], out := ["3636"] },
  { tag := "first_time", body := ["bool first = true;", "int s = 0;", "for (int i = 0; i < 4; i++) {", "    s = s * 10 + (first ? 1 : 2);", "    first = false;", "}", say "{s}"], out := ["1222"] },
  { tag := "set_then_read", body := ["int k = 5;", "int s = 0;", "for (int i = 0; i < 3; i++) {", "    s = s * 10 + k;", "    k = 7;", "}", say "{s} {k}"], out := ["577 7"] },
  { tag := "set_if", body := ["int k = 5;", "int s = 0;", "for (int i = 0; i < 4; i++) {", "    if (i == 2) { k = 8; }", "    int d = k + 1;", "    s = s * 10 + d;", "}", say "{s}"], out := ["6699"] },
  { tag := "after_loop", body := ["int k = 5;", "int d = 1;", "for (int i = 0; i < 0; i++) { d = k * 2; }", say "{d}"], out := ["1"] },
  { tag := "after_loop_argument", decls := ["int last_double(int n, int k) { int d = 1; for (int i = 0; i < n; i++) { d = k * 2; } return d; }"], body := [say "{last_double(0, 5)} {last_double(1, 5)}"], out := ["1 10"] },
  { tag := "before_set", decls := ["int old_then_new(int n, int k) { int d = 1; int s = 0; for (int i = 0; i < n; i++) { s = s * 10 + d; d = k * 2; } return s; }"], body := [say "{old_then_new(3, 3)}"], out := ["166"] },
  { tag := "static_value", decls := ["int tick() { static int t = 0; t++; return t; }"], body := ["int s = 0;", "for (int i = 0; i < 4; i++) { s = s * 10 + tick(); }", say "{s}"], out := ["1234"] } ]

def zeroCases : List ExecCase := zeros.map (·.case "motion_zero" "実行されない所の計算を、ループの前で行わない")
def asmMotionCases : List ExecCase := asms.map (·.case "motion_asm" "インラインアセンブリが書き換えた値が、後の文と条件で使われる")
def changeCases : List ExecCase := changes.map (·.case "motion_vary" "ループの中で変わる値を、そのつど読み直す")

end CmVerify.Items.Cm.Flow02Unroll
