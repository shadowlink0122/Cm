import CmVerify.Items.Cm.Flow02Unroll.Counts

/-!
# CM-FLOW-02 の、ループの本体の書き方と、回数が定数に決まらないループ

- `unroll_body_<形>`: 定数の回数のループの本体に、途中で抜ける文、入れ子のループ、宣言、呼び出しなどを書く形
- `unroll_vary_<形>`: 定数から始まるように見えても、回数が定数に決まらないので、展開してはいけないループ
- `unroll_asm_<形>`: インラインアセンブリが、ループの変数や、結果を書き換えるループ
-/

namespace CmVerify.Items.Cm.Flow02Unroll

structure Prog where
  tag : String
  decls : List String := []
  body : List String
  out : List String
  deriving Inhabited

def Prog.case (kind why : String) (p : Prog) : ExecCase := { name := s!"{kind}_{p.tag}", decls := p.decls, body := p.body, expect := p.out.map fun l => .exact l why }

def bodies : List Prog := [
  { tag := "break", body := ["int s = 0;", "for (int i = 0; i < 6; i++) {", "    if (i == 3) { break; }", "    s = s * 10 + i + 1;", "}", say "{s}"], out := ["123"] },
  { tag := "break_last", body := ["int s = 0;", "for (int i = 0; i < 6; i++) {", "    s = s * 10 + i;", "    if (i == 5) { break; }", "}", say "{s}"], out := ["12345"] },
  { tag := "continue", body := ["int s = 0;", "for (int i = 0; i < 7; i++) {", "    if (i % 2 == 0) { continue; }", "    s = s * 10 + i;", "}", say "{s}"], out := ["135"] },
  { tag := "break_continue", body := ["int s = 0;", "for (int i = 0; i < 9; i++) {", "    if (i == 1) { continue; }", "    if (i == 4) { break; }", "    s = s * 10 + i;", "}", say "{s}"], out := ["23"] },
  { tag := "nested", body := ["int s = 0;", "for (int i = 0; i < 3; i++) {", "    for (int j = 0; j < 4; j++) { s += i * 10 + j; }", "}", say "{s}"], out := ["138"] },
  { tag := "nested_three", body := ["int s = 0;", "for (int i = 0; i < 3; i++) {", "    for (int j = 0; j < 3; j++) {", "        for (int k = 0; k < 3; k++) { s += i * 100 + j * 10 + k; }", "    }", "}", say "{s}"], out := ["2997"] },
  { tag := "nested_triangle", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {", "    for (int j = 0; j <= i; j++) { s = s + 1; }", "}", say "{s}"], out := ["15"] },
  { tag := "nested_break", body := ["int s = 0;", "for (int i = 0; i < 4; i++) {", "    for (int j = 0; j < 4; j++) {", "        if (j == 2) { break; }", "        s = s * 10 + j + 1;", "    }", "}", say "{s}"], out := ["12121212"] },
  { tag := "nested_continue", body := ["int s = 0;", "for (int i = 0; i < 3; i++) {", "    for (int j = 0; j < 4; j++) {", "        if (j == i) { continue; }", "        s += 1;", "    }", "}", say "{s}"], out := ["9"] },
  { tag := "nested_same_name", body := ["int s = 0;", "for (int i = 0; i < 3; i++) { s += i; }", "for (int i = 5; i > 0; i--) { s = s * 2 + i; }", say "{s}"], out := [toString ((List.range 5).foldl (fun a i => a * 2 + (5 - i)) 3)] },
  { tag := "return", decls := ["int first_over(int limit) { for (int i = 0; i < 8; i++) { if (i * i > limit) { return i; } } return -1; }"], body := [say "{first_over(10)} {first_over(48)} {first_over(100)}"], out := ["4 7 -1"] },
  { tag := "after", body := ["int i = 0;", "for (i = 0; i < 7; i += 2) { }", say "{i}"], out := ["8"] },
  { tag := "after_while", body := ["int i = 10;", "while (i > 0) { i -= 3; }", say "{i}"], out := ["-2"] },
  { tag := "array_write", body := ["int[6] xs;", "for (int i = 0; i < 6; i++) { xs[i] = i * i; }", say "{xs[0]} {xs[1]} {xs[2]} {xs[3]} {xs[4]} {xs[5]}"], out := ["0 1 4 9 16 25"] },
  { tag := "array_read", body := ["int[5] xs = [3, 1, 4, 1, 5];", "int s = 0;", "for (int i = 0; i < 5; i++) { s = s * 10 + xs[i]; }", say "{s}"], out := ["31415"] },
  { tag := "array_shift", body := ["int[5] xs = [1, 2, 3, 4, 5];", "for (int i = 0; i < 4; i++) { xs[i] = xs[i + 1]; }", say "{xs[0]} {xs[1]} {xs[2]} {xs[3]} {xs[4]}"], out := ["2 3 4 5 5"] },
  { tag := "slice_push", body := ["int[] xs = [];", "for (int i = 0; i < 5; i++) { xs.push(i * 2); }", say "{xs.len()} {xs[0]} {xs[4]}"], out := ["5 0 8"] },
  { tag := "string", body := ["string s = \"\";", "for (int i = 0; i < 5; i++) { s = s + \"{i},\"; }", say "{s}"], out := ["0,1,2,3,4,"] },
  { tag := "print", body := ["for (int i = 0; i < 3; i++) {", "    " ++ say "line {i}", "}"], out := ["line 0", "line 1", "line 2"] },
  { tag := "call", decls := ["int calls = 0;", "int note(int x) { calls++; return x * 2; }"], body := ["int s = 0;", "for (int i = 0; i < 5; i++) { s += note(i); }", say "{s} {calls}"], out := ["20 5"] },
  { tag := "fresh_local", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {", "    int k = 1;", "    k += i;", "    s = s * 10 + k;", "}", say "{s}"], out := ["12345"] },
  { tag := "fresh_array", body := ["int s = 0;", "for (int i = 0; i < 4; i++) {", "    int[2] a;", "    a[0] = a[0] + i;", "    s = s * 10 + a[0] + a[1];", "}", say "{s}"], out := ["123"] },
  { tag := "fresh_struct", decls := ["struct Spot { int x; int y; }"], body := ["int s = 0;", "for (int i = 0; i < 4; i++) {", "    Spot p = Spot{x: i, y: 1};", "    p.x += p.y;", "    s = s * 10 + p.x;", "}", say "{s}"], out := ["1234"] },
  { tag := "destructor", decls := ["struct Door { int id; }", "impl Door { ~self() { println(\"closed {self.id}\"); } }"], body := ["for (int i = 0; i < 3; i++) {", "    Door d = Door{id: i};", "    " ++ say "open {d.id}", "}"], out := ["open 0", "closed 0", "open 1", "closed 1", "open 2", "closed 2"] },
  { tag := "destructor_break", decls := ["struct Gate { int id; }", "impl Gate { ~self() { println(\"shut {self.id}\"); } }"], body := ["for (int i = 0; i < 5; i++) {", "    Gate g = Gate{id: i};", "    if (i == 1) { continue; }", "    if (i == 2) { break; }", "    " ++ say "pass {g.id}", "}", say "end"], out := ["pass 0", "shut 0", "shut 1", "shut 2", "end"] },
  { tag := "defer", body := ["for (int i = 0; i < 3; i++) {", "    defer " ++ say "later {i}", "    " ++ say "now {i}", "}"], out := ["now 0", "later 0", "now 1", "later 1", "now 2", "later 2"] },
  { tag := "switch", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {", "    switch (i) {", "        case(1) { s += 10; }", "        case(3) { s += 1000; }", "        else { s += 1; }", "    }", "}", say "{s}"], out := ["1013"] },
  { tag := "match", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {", "    s = s * 10 + match (i) { 0 => 7, 2 => 8, _ => i, };", "}", say "{s}"], out := ["71834"] },
  { tag := "ternary", body := ["int s = 0;", "for (int i = 0; i < 6; i++) { s = s * 10 + (i > 2 ? 1 : 2); }", say "{s}"], out := ["222111"] },
  { tag := "logical", decls := ["int asked = 0;", "bool ask(bool b) { asked++; return b; }"], body := ["int s = 0;", "for (int i = 0; i < 6; i++) { if (ask(i > 1) && ask(i < 4)) { s = s * 10 + i; } }", say "{s} {asked}"], out := ["23 10"] },
  { tag := "capture", body := ["int s = 0;", "for (int i = 0; i < 4; i++) {", "    auto f = (int x) => x * 10 + i;", "    s += f(i);", "}", say "{s}"], out := ["66"] },
  { tag := "address_read", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {", "    int* p = &i;", "    s = s * 10 + *p;", "}", say "{s}"], out := ["1234"] },
  { tag := "address_write", body := ["int s = 0;", "for (int i = 0; i < 9; i++) {", "    int* p = &i;", "    *p = *p + 1;", "    s = s * 10 + i;", "}", say "{s}"], out := ["13579"] },
  { tag := "address_call", decls := ["void bump(int* p) { *p = *p + 2; }"], body := ["int s = 0;", "for (int i = 0; i < 9; i++) {", "    s = s * 10 + i;", "    bump(&i);", "}", say "{s}"], out := ["36"] },
  { tag := "must", body := ["int s = 0;", "for (int i = 0; i < 4; i++) {", "    must { s = s * 10 + i + 1; }", "}", say "{s}"], out := ["1234"] },
  { tag := "static", decls := ["int next_id() { static int id = 0; for (int i = 0; i < 3; i++) { id++; } return id; }"], body := ["next_id();", say "{next_id()}"], out := ["6"] },
  { tag := "double", body := ["double d = 1.0;", "for (int i = 0; i < 5; i++) { d = d / 2.0 + 1.0; }", say "{d}"], out := ["1.96875"] },
  { tag := "long_product", body := ["long p = 1;", "for (long i = 1; i <= 20; i++) { p = p * i; }", say "{p}"], out := ["2432902008176640000"] },
  { tag := "global", decls := ["int total = 0;", "void add_all() { for (int i = 1; i <= 4; i++) { total = total * 10 + i; } }"], body := ["add_all();", "add_all();", say "{total}"], out := ["12341234"] },
  { tag := "method", decls := ["struct Sum { int v; }", "impl Sum { void fill() { for (int i = 1; i < 5; i++) { self.v = self.v * 10 + i; } } }"], body := ["Sum s = Sum{v: 0};", "s.fill();", say "{s.v}"], out := ["1234"] },
  { tag := "generic", decls := ["<T> int count_same(T[] xs, T x) { int n = 0; for (int i = 0; i < 4; i++) { if (xs[i] == x) { n++; } } return n; }"], body := ["int[] a = [1, 2, 1, 1];", "string[] b = [\"p\", \"q\", \"q\", \"r\"];", "string q = \"q\";", say "{count_same(a, 1)} {count_same(b, q)}"], out := ["3 2"] },
  { tag := "lambda_inside", body := ["auto f = (int k) => { int s = 0; for (int i = 0; i < 4; i++) { s += k * i; } return s; };", say "{f(1)} {f(3)}"], out := ["6 18"] },
  { tag := "for_in_array", body := ["int[4] xs = [4, 3, 2, 1];", "int s = 0;", "for (int x in xs) { s = s * 10 + x; }", say "{s}"], out := ["4321"] },
  { tag := "for_in_slice", body := ["int[] xs = [4, 3, 2, 1];", "int s = 0;", "for (int x in xs) { s = s * 10 + x; }", say "{s}"], out := ["4321"] },
  { tag := "empty", body := ["for (int i = 0; i < 5; i++) { }", say "end"], out := ["end"] },
  { tag := "once", body := ["int s = 5;", "for (int i = 0; i < 1; i++) { s = s * 10 + i; }", say "{s}"], out := ["50"] },
  { tag := "never", body := ["int s = 5;", "for (int i = 9; i < 1; i++) { s = 0; }", say "{s}"], out := ["5"] } ]

/-- 回数が定数に決まらないループ -/
def varies : List Prog := [
  { tag := "step_if", body := ["int i = 0;", "int n = 0;", "while (i < 3) {", "    n++;", "    if (n % 2 == 0) { i++; }", "}", say "{n} {i}"], out := ["6 3"] },
  { tag := "step_else", body := ["int i = 0;", "int n = 0;", "while (i < 3) {", "    n++;", "    if (n % 3 != 0) { } else { i++; }", "}", say "{n} {i}"], out := ["9 3"] },
  { tag := "step_continue", body := ["int i = 0;", "int n = 0;", "while (i < 4) {", "    n++;", "    if (n % 2 == 1) { continue; }", "    i++;", "}", say "{n} {i}"], out := ["8 4"] },
  { tag := "step_switch", body := ["int i = 0;", "int n = 0;", "while (i < 2) {", "    n++;", "    switch (n % 4) {", "        case(0) { i++; }", "        else { }", "    }", "}", say "{n} {i}"], out := ["8 2"] },
  { tag := "step_found", body := ["int[] found = [];", "int value = 0;", "int count = 0;", "while (count < 4) {", "    value++;", "    if (value % 3 != 0) {", "        found.push(value);", "        count++;", "    }", "}", say "{found.len()} {value} {count}"], out := ["4 5 4"] },
  { tag := "step_inner", body := ["int i = 0;", "int n = 0;", "while (i < 12) {", "    n++;", "    for (int k = 0; k < 3; k++) { i++; }", "}", say "{n} {i}"], out := ["4 12"] },
  { tag := "step_inner_if", body := ["int i = 0;", "int n = 0;", "while (i < 10) {", "    n++;", "    while (i % 4 != 3) { i++; }", "    i++;", "}", say "{n} {i}"], out := ["3 12"] },
  { tag := "step_two", body := ["int i = 0;", "int n = 0;", "while (i < 10) {", "    n++;", "    i++;", "    if (n > 2) { i += 3; }", "}", say "{n} {i}"], out := ["4 10"] },
  { tag := "step_variable", body := ["int k = 1;", "int n = 0;", "for (int i = 0; i < 20; i += k) {", "    n++;", "    k = k * 2;", "}", say "{n} {k}"], out := ["4 16"] },
  { tag := "init_outside", decls := ["int count_rounds(int rounds) { int i = 0; int n = 0; for (int k = 0; k < rounds; k++) { while (i < 3) { i++; n++; } } return n; }"], body := [say "{count_rounds(4)}"], out := ["3"] },
  { tag := "init_if", decls := ["int count_from(bool b, int start) { int i = start; if (b) { i = 0; } int n = 0; while (i < 3) { i++; n++; } return n; }"], body := [say "{count_from(true, 2)} {count_from(false, 2)}"], out := ["3 1"] },
  { tag := "init_parameter", decls := ["int count_up(int i) { int n = 0; while (i < 5) { i++; n++; } return n; }"], body := [say "{count_up(0)} {count_up(3)} {count_up(9)}"], out := ["5 2 0"] },
  { tag := "init_skipped", decls := ["int count_late(bool b) { int i = 1; int n = 0; if (b) { return 9; } for (; i < 4; i++) { n++; } return n; }"], body := [say "{count_late(true)} {count_late(false)}"], out := ["9 3"] },
  { tag := "init_twice", body := ["int i = 0;", "int n = 0;", "while (i < 3) { i++; n++; }", "i = 1;", "while (i < 3) { i++; n++; }", say "{n} {i}"], out := ["5 3"] },
  { tag := "init_again", body := ["int i = 0;", "int n = 0;", "for (int k = 0; k < 3; k++) {", "    i = 0;", "    while (i < 2) { i++; n++; }", "}", say "{n} {i}"], out := ["6 2"] },
  { tag := "init_kept", body := ["int i = 0;", "int n = 0;", "for (int k = 0; k < 4; k++) {", "    for (; i < 3; i++) { n = n * 10 + i + 1; }", "}", say "{n} {i}"], out := ["123 3"] },
  { tag := "bound_variable", body := ["int last = 6;", "int n = 0;", "for (int i = 0; i < last; i++) { last--; n++; }", say "{n} {last}"], out := ["3 3"] },
  { tag := "bound_call", decls := ["int limit = 5;", "int last_index() { limit--; return limit; }"], body := ["int n = 0;", "for (int i = 0; i < last_index(); i++) { n++; }", say "{n} {limit}"], out := ["2 2"] },
  { tag := "bound_slice", body := ["int[] xs = [1, 2];", "int n = 0;", "for (int i = 0; i < xs.len(); i++) { n++; if (xs.len() < 5) { xs.push(i); } }", say "{n} {xs.len()}"], out := ["5 5"] },
  { tag := "bound_and", body := ["int n = 0;", "for (int i = 0; i < 9 && n < 4; i++) { n += 2; }", say "{n}"], out := ["4"] },
  { tag := "bound_or", body := ["int n = 0;", "for (int i = 0; i < 2 || n < 4; i++) { n += 1; }", say "{n}"], out := ["4"] },
  { tag := "no_bound", body := ["int n = 0;", "for (int i = 0; ; i++) { if (i == 5) { break; } n += i; }", say "{n}"], out := ["10"] },
  { tag := "other_changed", body := ["int a = 0;", "int b = 10;", "while (a < b) { a += 2; b -= 1; }", say "{a} {b}"], out := ["8 6"] },
  { tag := "multiply", body := ["int n = 0;", "for (int i = 1; i < 100; i = i * 3) { n = n * 10 + i % 10; }", say "{n}"], out := [toString ([1, 3, 9, 27, 81].foldl (fun a i => a * 10 + i % 10) 0)] },
  { tag := "double_step", body := ["int n = 0;", "for (double x = 0.0; x < 1.0; x = x + 0.25) { n++; }", say "{n}"], out := ["4"] } ]

/-- インラインアセンブリの命令（arm64 と x86-64） -/
def asm (arm x86 : String) : List String := ["#ifdef __arm64__", s!"__asm__(\"{arm}\");", "#else", s!"__asm__(\"{x86}\");", "#endif"]

def asms : List Prog := [
  { tag := "induction", body := ["int n = 0;", "for (int i = 0; i < 10; i++) {", "    n++;"] ++ asm "add ${+r:i}, ${+r:i}, #1" "addl $$1, ${+r:i}" ++ ["}", say "{n}"], out := ["5"] },
  { tag := "down", body := ["int left = 3;", "int n = 0;", "while (left > 0) {", "    n++;"] ++ asm "sub ${+r:left}, ${+r:left}, #1" "subl $$1, ${+r:left}" ++ ["}", say "{n} {left}"], out := ["3 0"] },
  { tag := "sum", body := ["int s = 0;", "for (int i = 0; i < 5; i++) {"] ++ asm "add ${+r:s}, ${+r:s}, ${r:i}" "addl ${r:i}, ${+r:s}" ++ ["}", say "{s}"], out := ["10"] },
  { tag := "after", body := ["int v = 1;"] ++ asm "add ${+r:v}, ${+r:v}, #41" "addl $$41, ${+r:v}" ++ ["int w = v * 2;", say "{v} {w}"], out := ["42 84"] } ]

def bodyCases : List ExecCase := bodies.map (·.case "unroll_body" "本体を並べた形に置き換えても、書いた順に実行される")
def varyCases : List ExecCase := varies.map (·.case "unroll_vary" "回数が定数に決まらないループの結果は変わらない")
def asmCases : List ExecCase := asms.map (·.case "unroll_asm" "インラインアセンブリが書き換えた値が、後の文と条件で使われる")

end CmVerify.Items.Cm.Flow02Unroll
