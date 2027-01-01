import CmVerify.Gen.Batches
import CmVerify.Item

/-!
# CM-FLOW-02 への追加: ループの本体の先頭に書いた代入

ループの中で変わらない計算を外へ移す最適化は、毎回必ず実行される、先頭の文だけを調べる。
条件の無い `for` では、本体の先頭の文が、ここに当たる。
代入する変数が、ループのほかの所で変わるか、代入の前に読まれるなら、その代入は外へ移せない。
検証項目の説明は `docs/design/v0.18.0/lean-items/optimizer-rules.md` にある。

- `head_<代入する値>_<ループの書き方>`: 本体の先頭で値を入れ、1回目だけ、後の文で変える
- `head_body_<形>`: 変え方、読む順序、入れ子のループを変える
-/

namespace CmVerify.Items.Cm.Flow02Head

/-- 本体の先頭の代入と、1回目だけ行う変更 -/
structure Head where
  tag : String
  decls : List String := []
  /-- ループの前の文 -/
  before : List String := []
  head : List String
  change : String
  /-- 出力する文字列（補間を含む） -/
  text : String
  /-- 1回目の出力と、2回目からの出力 -/
  first : String
  rest : String
  deriving Inhabited

def getDecl : String := "int head_get(int n) { return n; }"

/-- 代入する値の形（`s` は、型とグローバル変数の名前を分けるための語） -/
def heads (s : String) : List Head := [
  { tag := "int", head := ["int x = 5;"], change := "x = 8;", text := "{x}", first := "8", rest := "5" },
  { tag := "set", before := ["int x = 0;"], head := ["x = 5;"], change := "x = 8;", text := "{x}", first := "8", rest := "5" },
  { tag := "two", head := ["int x = 5;", "int y = 6;"], change := "x = 8; y = 9;", text := "{x} {y}", first := "8 9", rest := "5 6" },
  { tag := "bool", head := ["bool x = false;"], change := "x = true;", text := "{x as int}", first := "1", rest := "0" },
  { tag := "char", head := ["char x = 'a';"], change := "x = 'b';", text := "{x as int}", first := "98", rest := "97" },
  { tag := "long", head := ["long x = 5000000000;"], change := "x = 8;", text := "{x}", first := "8", rest := "5000000000" },
  { tag := "double", head := ["double x = 1.5;"], change := "x = 2.5;", text := "{x}", first := "2.5", rest := "1.5" },
  { tag := "text", head := ["string x = \"waiting\";"], change := "x = \"started\";", text := "{x}", first := "started", rest := "waiting" },
  { tag := "variable", before := ["int n = head_get(4);"], head := ["int x = n;"], change := "x = 8;", text := "{x}", first := "8", rest := "4" },
  { tag := "sum", before := ["int n = head_get(4);"], head := ["int x = n + 1;"], change := "x = 8;", text := "{x}", first := "8", rest := "5" },
  { tag := "negated", before := ["int n = head_get(4);"], head := ["int x = -n;"], change := "x = 8;", text := "{x}", first := "8", rest := "-4" },
  { tag := "cast", before := ["int n = head_get(4);"], head := ["long x = n as long;"], change := "x = 8;", text := "{x}", first := "8", rest := "4" },
  { tag := "compared", before := ["int n = head_get(4);"], head := ["bool x = n > 3;"], change := "x = false;", text := "{x as int}", first := "0", rest := "1" },
  { tag := "from_field", decls := [s!"struct Spot_{s}x \{ int a; int b; }"], before := [s!"Spot_{s}x spot = Spot_{s}x\{a: head_get(4), b: 2};"], head := ["int x = spot.a;"], change := "x = 8;", text := "{x}", first := "8", rest := "4" },
  { tag := "from_element", before := ["int[2] xs = [head_get(4), 2];"], head := ["int x = xs[0];"], change := "x = 8;", text := "{x}", first := "8", rest := "4" },
  { tag := "from_const", decls := [s!"const int START_{s} = 5;"], head := [s!"int x = START_{s};"], change := "x = 8;", text := "{x}", first := "8", rest := "5" },
  { tag := "field", decls := [s!"struct Spot_{s}x \{ int a; int b; }"], before := [s!"Spot_{s}x spot = Spot_{s}x\{a: 0, b: 0};"], head := ["spot.a = 1;"], change := "spot.a = 7;", text := "{spot.a}", first := "7", rest := "1" },
  { tag := "struct", decls := [s!"struct Spot_{s}x \{ int a; int b; }"], head := [s!"Spot_{s}x spot = Spot_{s}x\{a: 1, b: 2};"], change := "spot.a = 7;", text := "{spot.a} {spot.b}", first := "7 2", rest := "1 2" },
  { tag := "element", before := ["int[2] xs = [0, 0];"], head := ["xs[0] = 1;"], change := "xs[0] = 7;", text := "{xs[0]}", first := "7", rest := "1" },
  { tag := "array", head := ["int[2] xs = [1, 2];"], change := "xs[0] = 7;", text := "{xs[0]} {xs[1]}", first := "7 2", rest := "1 2" },
  { tag := "slice", head := ["int[] xs = [1, 2];"], change := "xs.push(3);", text := "{xs.len()}", first := "3", rest := "2" },
  { tag := "global", decls := [s!"int state_{s} = 0;"], head := [s!"state_{s} = 1;"], change := s!"state_{s} = 7;", text := "{state_" ++ s ++ "}", first := "7", rest := "1" },
  { tag := "static", before := ["static int x = 0;"], head := ["x = 1;"], change := "x = 7;", text := "{x}", first := "7", rest := "1" },
  { tag := "pointer", before := ["int m = 0;", "int* q = &m;"], head := ["*q = 1;"], change := "*q = 7;", text := "{*q}", first := "7", rest := "1" },
  { tag := "address", before := ["int m = head_get(4);"], head := ["int* q = null as int*;"], change := "q = &m;", text := "{(q == null as int*) as int}", first := "0", rest := "1" },
  { tag := "enum", decls := [s!"enum Level_{s}x \{ Low, High }"], head := [s!"Level_{s}x x = Level_{s}x::Low;"], change := s!"x = Level_{s}x::High;", text := "{(x == Level_" ++ s ++ "x::High) as int}", first := "1", rest := "0" },
  { tag := "option", head := ["Option<int> x = Option::None;"], change := "x = Option::Some(7);", text := "{x.unwrap_or(1)}", first := "7", rest := "1" } ]

/-- ループの書き方（どれも3回くり返し、`k` が `0` の回が1回目である） -/
structure Loop where
  tag : String
  head : List String
  /-- 本体の最後の文 -/
  tail : List String := []

/-- 条件を省略した `for` -/
def bare : List Loop := [
  { tag := "for_empty", head := ["int k = 0;", "for (;;) {"], tail := ["k++;", "if (k > 2) { break; }"] },
  { tag := "for_init_step", head := ["for (int k = 0; ; k++) {"], tail := ["if (k > 1) { break; }"] } ]

/-- 条件のあるループ -/
def conditional : List Loop := [
  { tag := "while_true", head := ["int k = 0;", "while (true) {"], tail := ["k++;", "if (k > 2) { break; }"] },
  { tag := "for_less", head := ["for (int k = 0; k < 3; k++) {"] } ]

/-- ほかの書き方（1つの代入についてだけ確かめる） -/
def others : List Loop := [
  { tag := "for_step", head := ["int k = 0;", "for (; ; k++) {"], tail := ["if (k > 1) { break; }"] },
  { tag := "for_init", head := ["for (int k = 0; ; ) {"], tail := ["k++;", "if (k > 2) { break; }"] },
  { tag := "for_true", head := ["for (int k = 0; true; k++) {"], tail := ["if (k > 1) { break; }"] },
  { tag := "for_compare", head := ["for (int k = 0; 1 == 1; k++) {"], tail := ["if (k > 1) { break; }"] },
  { tag := "while_less", head := ["int k = 0;", "while (k < 3) {"], tail := ["k++;"] },
  { tag := "while_compare", head := ["int k = 0;", "while (1 == 1) {"], tail := ["k++;", "if (k > 2) { break; }"] },
  { tag := "while_not", head := ["int k = 0;", "while (!false) {"], tail := ["k++;", "if (k > 2) { break; }"] },
  { tag := "for_continue", head := ["for (int k = 0; ; k++) {"], tail := ["if (k < 2) { continue; }", "break;"] } ]

def headCase (i : Nat) (l : Loop) : List ExecCase :=
  (heads "")[i]?.toList.flatMap fun h0 =>
    let name := s!"head_{h0.tag}_{l.tag}"
    (heads name)[i]?.toList.map fun h =>
      { name, decls := getDecl :: h.decls
        body := h.before ++ l.head ++ (h.head ++ ["if (k == 0) { " ++ h.change ++ " }", s!"println(\"{h.text}\");"] ++ l.tail).map ("    " ++ ·) ++ ["}"]
        expect := [h.first, h.rest, h.rest].zipIdx.map fun (t, k) => Line.exact t s!"{k + 1} 回目の値" }

def headCases : List ExecCase :=
  (List.range (heads "").length).flatMap (fun i => (bare ++ conditional).flatMap (headCase i)) ++ others.flatMap (headCase 0) ++ others.flatMap (headCase 7)

/-- 名前、宣言、本体、出力 -/
def bodies (s : String) : List (String × List String × List String × List String) :=
  let stop := "    if (k > 2) { break; }"
  [ ("old_value", [], ["int last = head_get(1);", "for (int k = 1; ; k++) {", "    int old = last;", "    last = 5;", "    println(\"{old}\");", stop, "}"], ["1", "5", "5"]),
    ("read_later", [], ["int x = head_get(1);", "for (int k = 1; ; k++) {", "    println(\"{x}\");", "    x = 5;", stop, "}"], ["1", "5", "5"]),
    ("inner_for", [], ["int k = 0;", "for (;;) {", "    for (int j = 0; j < 2; j++) { println(\"{k} {j}\"); }", "    k++;", stop, "}"], ["0 0", "0 1", "1 0", "1 1", "2 0", "2 1"]),
    ("inner_while", [], ["int k = 0;", "int j = 0;", "for (;;) {", "    j = 0;", "    while (j < 2) { println(\"{k} {j}\"); j++; }", "    k++;", stop, "}"], ["0 0", "0 1", "1 0", "1 1", "2 0", "2 1"]),
    ("inner_for_in", [], ["int[2] xs = [3, 4];", "int k = 0;", "for (;;) {", "    for (int v in xs) { println(\"{k} {v}\"); }", "    k++;", stop, "}"], ["0 3", "0 4", "1 3", "1 4", "2 3", "2 4"]),
    ("inner_bare", [], ["for (int a = 0; ; a++) {", "    for (int b = 0; ; b++) {", "        println(\"{a} {b}\");", "        if (b == 1) { break; }", "    }", "    if (a == 1) { break; }", "}"], ["0 0", "0 1", "1 0", "1 1"]),
    ("inner_sum", [], ["int k = 0;", "for (;;) {", "    int sum = 0;", "    for (int j = 1; j < 4; j++) { sum += j * (k + 1); }", "    println(\"{sum}\");", "    k++;", stop, "}"], ["6", "12", "18"]),
    ("changed_always", [], ["int n = head_get(3);", "int m = head_get(5);", "int k = 0;", "for (;;) {", "    int x = m;", "    x = x + n;", "    println(\"{x}\");", "    k++;", stop, "}"], ["8", "8", "8"]),
    ("changed_by_call", [s!"void bump_{s}(int* p) \{ *p = *p + 1; }"], ["int k = 0;", "for (;;) {", "    int x = 1;", s!"    bump_{s}(&x);", "    println(\"{x}\");", "    k++;", stop, "}"], ["2", "2", "2"]),
    ("changed_by_pointer", [], ["int k = 0;", "for (;;) {", "    int x = 1;", "    int* p = &x;", "    *p = *p + 1;", "    println(\"{x}\");", "    k++;", stop, "}"], ["2", "2", "2"]),
    ("changed_by_method", [s!"struct Spot_{s}x \{ int a; int b; }\nimpl Spot_{s}x \{ void grow() \{ self.a = self.a + 1; } }"],
      ["int k = 0;", "for (;;) {", s!"    Spot_{s}x p = Spot_{s}x\{a: 1, b: 2};", "    p.grow();", "    println(\"{p.a}\");", "    k++;", stop, "}"], ["2", "2", "2"]),
    ("changed_in_switch", [], ["int k = 0;", "for (;;) {", "    int x = 5;", "    switch (k) { case (0) { x = 8; } else { } }", "    println(\"{x}\");", "    k++;", stop, "}"], ["8", "5", "5"]),
    ("changed_in_match", [], ["Option<int> o = Option::Some(8);", "int k = 0;", "for (;;) {", "    int x = 5;", "    match (o) { Option::Some(v) => { if (k == 0) { x = v; } } Option::None => { } }", "    println(\"{x}\");", "    k++;", stop, "}"], ["8", "5", "5"]),
    ("changed_in_loop", [], ["int k = 0;", "for (;;) {", "    int x = 5;", "    for (int i = k; i < 1; i++) { x = x + 3; }", "    println(\"{x}\");", "    k++;", stop, "}"], ["8", "5", "5"]),
    ("after_call", [], ["int k = 0;", "for (;;) {", "    println(\"go\");", "    int x = 5;", "    if (k == 0) { x = 8; }", "    println(\"{x}\");", "    k++;", stop, "}"], ["go", "8", "go", "5", "go", "5"]),
    ("after_branch", [], ["int k = 0;", "for (;;) {", "    if (k == 9) { println(\"never\"); }", "    int x = 5;", "    if (k == 0) { x = 8; }", "    println(\"{x}\");", "    k++;", stop, "}"], ["8", "5", "5"]),
    ("after_break", [], ["int k = 0;", "for (;;) {", stop, "    int x = 5;", "    if (k == 0) { x = 8; }", "    println(\"{x}\");", "    k++;", "}"], ["8", "5", "5"]),
    ("with_continue", [], ["int m = head_get(5);", "int k = 0;", "for (;;) {", "    int x = m;", "    k++;", "    if (k == 1) { x = 8; continue; }", "    println(\"{x}\");", stop, "}"], ["5", "5"]),
    ("with_return", [s!"int find_{s}(int n) \{\n    for (int k = 0; ; k++) \{\n        int x = 5;\n        if (k == 0) \{ x = 8; }\n        println(\"\{x}\");\n        if (k == n) \{ return x; }\n    }\n}"], [s!"println(\"\{find_{s}(1)}\");"], ["8", "5", "5"]),
    ("condition", [], ["int i = 0;", "int x = 0;", "while ((x = 5) > i) {", "    if (i == 0) { x = 8; }", "    println(\"{x}\");", "    i = i + 2;", "}"], ["8", "5", "5"]),
    ("step", [], ["int x = 0;", "for (int k = 1; ; x = 5) {", "    println(\"{x}\");", "    k++;", "    if (k == 2) { x = 9; }", "    if (k > 3) { break; }", "}"], ["0", "5", "5"]),
    ("match_value", [], ["int k = 0;", "for (;;) {", "    int r = match (k) { 0 => 10, _ => 20 };", "    println(\"{r}\");", "    k++;", stop, "}"], ["10", "20", "20"]),
    ("from_counter", [], ["for (int k = 0; ; k++) {", "    int x = k * 10;", "    println(\"{x}\");", "    if (k > 1) { break; }", "}"], ["0", "10", "20"]),
    ("running_total", [], ["int total = 0;", "for (int k = 1; ; k++) {", "    total = total + k;", "    println(\"{total}\");", stop, "}"], ["1", "3", "6"]),
    ("lambda", [], ["int k = 0;", "for (;;) {", "    int x = 5;", "    if (k == 0) { x = 8; }", "    auto f = (int a) => a + 1;", "    println(\"{x} {f(k)}\");", "    k++;", stop, "}"], ["8 1", "5 2", "5 3"]),
    ("in_method", [s!"struct Spot_{s}x \{ int a; int b; }\nimpl Spot_{s}x \{ void run() \{\n    for (;;) \{\n        int x = 5;\n        if (self.a == 0) \{ x = 8; }\n        println(\"\{x}\");\n        self.a = self.a + 1;\n        if (self.a > 2) \{ break; }\n    }\n} }"],
      [s!"Spot_{s}x p = Spot_{s}x\{a: 0, b: 2};", "p.run();"], ["8", "5", "5"]),
    ("in_generic", [s!"<T> void run_{s}(T first, T other) \{\n    int k = 0;\n    for (;;) \{\n        T x = other;\n        if (k == 0) \{ x = first; }\n        println(\"\{x}\");\n        k++;\n        if (k > 2) \{ break; }\n    }\n}"], [s!"run_{s}(8, 5);"], ["8", "5", "5"]),
    ("in_deferred", [], ["for (int k = 0; ; k++) {", "    int x = 5;", "    defer println(\"end {k}\");", "    if (k == 0) { x = 8; }", "    println(\"{x}\");", "    if (k > 0) { break; }", "}"], ["8", "end 0", "5", "end 1"]) ]

def bodyCases : List ExecCase := ((bodies "").map (·.1)).filterMap fun tag =>
  (bodies s!"head_body_{tag}").find? (·.1 == tag) |>.map fun (_, decls, body, want) =>
    { name := s!"head_body_{tag}", decls := getDecl :: decls, body, expect := want.map fun w => Line.exact w "出力" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  Gen.batched "head" 80 headCases ++ Gen.batched "head-body" 80 bodyCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-FLOW-02", minCases := 152, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Flow02Head
