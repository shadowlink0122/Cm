import CmVerify.Item

/-!
# CM-FLOW-02 のうち、ソースを直接書く検査

`int` の変数だけの言語（`CmVerify/Spec/Flow.lean`）では書けない形を、ソースと期待する行の組で書く。

| 検査 | 内容 |
|---|---|
| `example_*` | `docs/tutorials/ja/basics/control-flow.md` の「範囲ベースfor」と「独自イテレータ」、`docs/tutorials/ja/stdlib/core-utils.md` の「std::iter」の例 |
| `elem_*` | 要素の型ごとの、配列とスライスの反復 |
| `place_*` | 仮引数、グローバル変数、フィールドなど、反復の対象を置く場所 |
| `count_in_protocol` | 独自イテレータの3つのメソッドを呼ぶ順と回数 |
| `counter_*` | 整数の8つの型の変数で、型の範囲の端の1つ手前まで数えるループ |
| `change_*`、`follow_*` | 本体で、数える変数、上限の変数、スライスの長さを変えるループ |
| `long_*` | 回数の多いループ |
| `event_*` | `break` も `return` も無く、本体で `exit` を呼んで終わるループ |
| `extern_*` | 本体に分岐が無く、呼び出したCの関数がプロセスを終えるループ |
-/

namespace CmVerify.Items.Cm.Flow02

/-- 本体の文と、期待する行から、検査を作る -/
def text (name : String) (body : List String) (lines : List String) (decls : List String := []) (imports : List String := []) : ExecCase :=
  { name, body, decls, imports, expect := lines.map fun l => Line.exact l name }

/-! ## 文書の例 -/

def exampleCases : List ExecCase :=
  [ text "example_in"
      ["int[4] arr = [3, 1, 4, 1];", "for (int n in arr) {", "    println(\"{n}\");", "}", "for (n in arr) {", "    println(\"{n}\");", "}"]
      ["3", "1", "4", "1", "3", "1", "4", "1"],
    text "example_once"
      ["for (x in make_slice()) {", "    println(\"{x}\");", "}", "println(\"{calls}\");"] ["10", "20", "30", "1"]
      ["int calls = 0;", "int[] make_slice() {\n    calls++;\n    int[] xs = [10, 20, 30];\n    return xs;\n}"],
    text "example_string"
      ["string s = \"abc\";", "for (char ch in s) {", "    println(ch);", "}", "string t = \"aé\";", "for (char ch in t) {", "    println(ch as int);", "}",
        "for (cp in t.chars()) {", "    println(cp);", "}"]
      ["a", "b", "c", "97", "195", "169", "97", "233"],
    text "example_points"
      ["Spot[3] points;", "points[0] = Spot { x: 10, y: 20 };", "points[1] = Spot { x: 30, y: 40 };", "points[2] = Spot { x: 50, y: 60 };",
        "for (p in points) {", "    println(\"({p.x}, {p.y})\");", "}"]
      ["(10, 20)", "(30, 40)", "(50, 60)"] ["struct Spot { int x; int y; }"],
    text "example_iterator"
      ["Counter c = Counter { cur: 0, max: 3 };", "for (v in c) { println(\"{v}\"); }"] ["1", "2", "3"]
      ["struct Counter { int cur; int max; }", "struct CounterIter { int cur; int max; }",
        "impl Counter {\n    CounterIter iter() { return CounterIter { cur: self.cur, max: self.max }; }\n}",
        "impl CounterIter {\n    bool has_next() { return self.cur < self.max; }\n    int next() { self.cur = self.cur + 1; return self.cur; }\n}"],
    text "example_range"
      ["for (int v in range(1, 4)) {", "    println(\"{v}\");", "}", "for (int x in range_to(3)) {", "    println(\"{x}\");", "}",
        "const Range r = range(2, 11, 3);", "for (int y in r) {", "    println(\"{y}\");", "}"]
      ["1", "2", "3", "0", "1", "2", "2", "5", "8"] (imports := ["std::iter::*"]) ]

/-! ## 要素の型 -/

/-- 要素の型ごとの、値、`println` に渡す式、出力の行 -/
structure Elem where
  /-- 名前（組み合わせの名前に使う） -/
  name : String
  /-- 要素の型 -/
  type : String
  /-- 値のソースと、出力の行 -/
  values : List (String × String)
  /-- 出力する文字列（変数は `x`） -/
  shown : String := "{x}"
  decls : List String := []
  /-- 反復の前に書く文 -/
  before : List String := []

/-- 整数の型の、値の並び -/
def intElem (type : String) (values : List Int) : Elem :=
  { name := type, type, values := values.map fun v => (toString v, toString v) }

def elems : List Elem :=
  [ intElem "tiny" [-128, -1, 0, 127], intElem "utiny" [0, 127, 128, 255], intElem "short" [-32768, -1, 32767], intElem "ushort" [0, 32768, 65535],
    intElem "int" [-2147483648, -1, 0, 2147483647], intElem "uint" [0, 2147483648, 4294967295],
    intElem "long" [-9223372036854775808, -1, 4294967296, 9223372036854775807], intElem "ulong" [0, 9223372036854775808, 18446744073709551615],
    { name := "bool", type := "bool", values := [("true", "true"), ("false", "false"), ("false", "false"), ("true", "true")] },
    { name := "char", type := "char", values := [("'a'", "97"), ("' '", "32"), ("'~'", "126")], shown := "{x as int}" },
    -- 浮動小数を文字列にするときの桁の選び方は決まっていないので、4倍した整数で確かめる
    { name := "float", type := "float", values := [("1.5", "6"), ("-0.25", "-1"), ("0.0", "0")], shown := "{(x * 4.0) as int}" },
    { name := "double", type := "double", values := [("-2.75", "-11"), ("1024.5", "4098"), ("0.25", "1")], shown := "{(x * 4.0) as int}" },
    { name := "string", type := "string", values := [("\"one\"", "[one]"), ("\"\"", "[]"), ("\"three\"", "[three]")], shown := "[{x}]" },
    { name := "struct", type := "Duo", values := [("Duo { left: 1, right: 4294967296 }", "1 4294967296"), ("Duo { left: -3, right: -4 }", "-3 -4")]
      shown := "{x.left} {x.right}", decls := ["struct Duo { tiny left; long right; }"] },
    { name := "pointer", type := "int*", values := [("&first", "5"), ("&second", "6"), ("&first", "5")], shown := "{*x}"
      before := ["int first = 5;", "int second = 6;"] } ]

/-- 要素の型の検査（配列とスライスのそれぞれで、変数の型を書く形と書かない形を並べる） -/
def elemCases : List ExecCase :=
  elems.flatMap fun e =>
    let listed := s!"[{", ".intercalate (e.values.map (·.1))}]"
    let lines := e.values.map (·.2)
    let loops := [s!"for ({e.type} x in xs) \{", s!"    println(\"{e.shown}\");", "}", "for (x in xs) {", s!"    println(\"{e.shown}\");", "}"]
    [ text s!"elem_{e.name}_array" (e.before ++ [s!"{e.type}[{e.values.length}] xs = {listed};"] ++ loops) (lines ++ lines) e.decls,
      text s!"elem_{e.name}_slice" (e.before ++ [s!"{e.type}[] xs = {listed};"] ++ loops) (lines ++ lines) e.decls ]

/-- 配列とスライスを要素に持つ配列とスライス -/
def rowCases : List ExecCase :=
  [ text "elem_row_array"
      ["int[2][3] grid = [[1, 2], [3, 4], [5, 6]];", "for (row in grid) {", "    println(\"{row[0]} {row[1]}\");", "}",
        "for (int[2] row in grid) {", "    for (int x in row) {", "        println(\"{x}\");", "    }", "}"]
      ["1 2", "3 4", "5 6", "1", "2", "3", "4", "5", "6"],
    text "elem_row_slice"
      ["int[][] rows = [[1, 2], [], [3]];", "for (row in rows) {", "    println(\"len {row.len()}\");", "}",
        "for (int[] row in rows) {", "    for (int x in row) {", "        println(\"{x}\");", "    }", "}"]
      ["len 2", "len 0", "len 1", "1", "2", "3"] ]

/-! ## 反復の対象を置く場所 -/

def placeDecls : List String :=
  ["int[3] fixed_items = [7, 8, 9];", "int[] list_items = [17, 18];", "struct Holder { int[3] fixed; int[] list; }",
    "impl Holder {\n    void each() {\n        for (x in self.fixed) { println(\"{x}\"); }\n        for (int x in self.list) { println(\"{x}\"); }\n    }\n}",
    "int[3] make_fixed() {\n    int[3] xs = [27, 28, 29];\n    return xs;\n}",
    "void each_param(int[3] fixed, int[] list) {\n    for (x in fixed) { println(\"{x}\"); }\n    for (int x in list) { println(\"{x}\"); }\n}"]

def placeCases : List ExecCase :=
  let each := fun (target : String) => s!"for (int x in {target}) \{ println(\"\{x}\"); }"
  let holder := "Holder h = Holder { fixed: [37, 38, 39], list: [47, 48] };"
  [ text "place_param" ["int[3] a = [57, 58, 59];", "int[] b = [67];", "each_param(a, b);"] ["57", "58", "59", "67"] placeDecls,
    text "place_global" [each "fixed_items", each "list_items"] ["7", "8", "9", "17", "18"] placeDecls,
    text "place_field" [holder, each "h.fixed", each "h.list"] ["37", "38", "39", "47", "48"] placeDecls,
    text "place_self" [holder, "h.each();"] ["37", "38", "39", "47", "48"] placeDecls,
    text "place_call" [each "make_fixed()"] ["27", "28", "29"] placeDecls,
    text "place_element" ["int[2][3] grid = [[1, 2], [3, 4], [5, 6]];", "int[][] rows = [[7], [8, 9]];", each "grid[1]", each "rows[1]"] ["3", "4", "8", "9"],
    text "place_empty" ["int[] none = [];", each "none", "println(\"end\");"] ["end"],
    text "place_literal" [each "[5]", each "[6, -7]"] ["5", "6", "-7"] ]

/-! ## 独自イテレータのメソッドを呼ぶ順と回数 -/

/-- `iter()` を1回だけ、`has_next()` を反復の前に1回ずつ、`next()` を反復ごとに1回呼ぶ（`continue` の後も `has_next()` へ進み、`break` の後は何も呼ばない） -/
def protocolCases : List ExecCase :=
  [ text "count_in_protocol"
      ["Steps s = Steps { max: 3 };", "for (int x in s) {", "    if (x == 1) { continue; }", "    println(\"x {x}\");", "}",
        "for (int y in s) {", "    if (y == 1) { break; }", "    println(\"y {y}\");", "}", "println(\"end\");"]
      ["iter", "has 0", "next 0", "x 0", "has 1", "next 1", "has 2", "next 2", "x 2", "has 3",
        "iter", "has 0", "next 0", "y 0", "has 1", "next 1", "end"]
      ["struct Steps { int max; }", "struct StepsIter { int cur; int max; }",
        "impl Steps {\n    StepsIter iter() { println(\"iter\"); return StepsIter { cur: 0, max: self.max }; }\n}",
        "impl StepsIter {\n    bool has_next() { println(\"has {self.cur}\"); return self.cur < self.max; }\n    int next() { println(\"next {self.cur}\"); self.cur = self.cur + 1; return self.cur - 1; }\n}"] ]

/-! ## 数える変数の型 -/

/-- 整数の型と、最小の値、最大の値 -/
def ranges : List (String × Int × Int) :=
  [("tiny", -128, 127), ("utiny", 0, 255), ("short", -32768, 32767), ("ushort", 0, 65535), ("int", -2147483648, 2147483647), ("uint", 0, 4294967295),
    ("long", -9223372036854775808, 9223372036854775807), ("ulong", 0, 18446744073709551615)]

/-- 型の範囲の端まで数える（最後の値の次へは進まないので、あふれない） -/
def counterCases : List ExecCase :=
  ranges.flatMap fun (type, lo, hi) =>
    [ text s!"counter_{type}_up" [s!"for ({type} i = {hi - 4}; i < {hi}; i++) \{", "    println(\"{i}\");", "}"] ([4, 3, 2, 1].map fun d => toString (hi - d)),
      text s!"counter_{type}_down" [s!"for ({type} i = {lo + 4}; i > {lo}; i--) \{", "    println(\"{i}\");", "}"] ([4, 3, 2, 1].map fun d => toString (lo + d)),
      text s!"counter_{type}_while" [s!"{type} i = {hi - 9};", s!"while (i < {hi}) \{", "    i += 3;", "    println(\"{i}\");", "}"]
        ([6, 3, 0].map fun d => toString (hi - d)) ]

/-! ## 本体で、反復に使う値を変えるループ -/

def changeCases : List ExecCase :=
  [ text "change_counter" ["for (int i = 0; i < 10; i++) {", "    if (i == 3) { i = 7; }", "    println(\"{i}\");", "}"] ["0", "1", "2", "7", "8", "9"],
    text "change_limit" ["int n = 5;", "for (int i = 0; i < n; i++) {", "    if (i == 1) { n = 3; }", "    println(\"{i}\");", "}"] ["0", "1", "2"],
    text "change_item" ["int[3] xs = [1, 2, 3];", "for (int x in xs) {", "    x = x * 10;", "    println(\"{x}\");", "}", "println(\"{xs[0]} {xs[1]} {xs[2]}\");"]
      ["10", "20", "30", "1 2 3"],
    text "follow_push" ["int[] xs = [1, 2];", "for (x in xs) {", "    println(\"{x}\");", "    if (xs.len() < 5) { xs.push(x * 10); }", "}"] ["1", "2", "10", "20", "100"],
    text "follow_pop" ["int[] xs = [1, 2, 3, 4];", "for (x in xs) {", "    println(\"{x}\");", "    xs.pop();", "}", "println(\"left {xs.len()}\");"]
      ["1", "2", "left 2"] ]

/-! ## 回数の多いループ -/

/-- `f` を `n` 回適用した値 -/
def times (n : Nat) (f : Nat → Nat) (x : Nat) : Nat := n.fold (fun _ _ v => f v) x

/-- `x` が `1` になるまでの、コラッツの手順の回数（`fuel` は回数の上限） -/
def collatz : Nat → Nat → Nat
  | 0, _ => 0
  | fuel + 1, x => if x == 1 then 0 else 1 + collatz fuel (if x % 2 == 0 then x / 2 else 3 * x + 1)

/-- 回数の多いループの関数（`n` は、実行時に渡す） -/
def longCases : List ExecCase :=
  let mk := fun (name : String) (params body : String) (calls : List (String × Nat)) =>
    text s!"long_{name}" (calls.map fun (args, _) => s!"println(\"\{long_{name}({args})}\");") (calls.map fun (_, v) => toString v)
      [s!"int long_{name}({params}) \{\n    {body}\n}"]
  [ mk "sum" "int n" "int s = 0;\n    for (int i = 0; i < n; i++) { s += i; }\n    return s;"
      ([65536, 65535, 1, 0].map fun n => (toString n, n * (n - 1) / 2)),
    mk "count" "int n" "int s = 0;\n    while (n > 0) {\n        n--;\n        s++;\n    }\n    return s;" ([1000000, 7, 0].map fun n => (toString n, n)),
    mk "nested" "int n, int m" "int s = 0;\n    for (int i = 0; i < n; i++) {\n        for (int j = 0; j < m; j++) { s++; }\n    }\n    return s;"
      [("1000, 1000", 1000000), ("3, 0", 0), ("0, 3", 0)],
    mk "mixed" "int n" "int x = 1;\n    for (int i = 0; i < n; i++) { x = (x * 31 + 7) % 1000003; }\n    return x;"
      ([1000000, 1, 0].map fun n => (toString n, times n (fun x => (x * 31 + 7) % 1000003) 1)),
    mk "collatz" "int n" "int steps = 0;\n    while (true) {\n        if (n == 1) { return steps; }\n        if (n % 2 == 0) { n = n / 2; } else { n = 3 * n + 1; }\n        steps++;\n    }"
      ([27, 97, 1, 6].map fun n => (toString n, collatz 1000 n)),
    mk "break" "int n" "int i = 0;\n    while (true) {\n        i++;\n        if (i >= n) { break; }\n        if (i % 3 == 0) { continue; }\n        i++;\n    }\n    return i;"
      -- `i >= n` を調べるのは、`i` を3で割った余りが0か1のときだけである
      ([1000001, 999999, 2, 1].map fun n => (toString n, if n % 3 == 2 then n + 1 else n)),
    mk "step" "int n" "int s = 0;\n    for (int i = 2147483600; i < n; i += 2) { s++; }\n    return s;" [("2147483646", 23), ("2147483645", 23), ("2147483600", 0)],
    mk "slice" "int n" "int[] xs = [];\n    for (int i = 0; i < n; i++) { xs.push(i % 7); }\n    int s = 0;\n    for (x in xs) { s += x; }\n    return s;"
      ([100000, 8, 0].map fun n => (toString n, (n / 7) * 21 + (n % 7) * (n % 7 - 1) / 2)) ]

/-! ## 終わらないループ -/

/-- 3回目に、終了コード `7` でプロセスを終える -/
def eventDecls : List String :=
  ["use libc { void exit(int code); }", "int tick = 0;",
    "void serve_one() {\n    tick = tick + 1;\n    println(\"tick {tick}\");\n    if (tick == 3) { exit(7); }\n}"]

def eventCases : List ExecCase :=
  let mk := fun (name : String) (body : List String) =>
    { text s!"event_{name}" body ["tick 1", "tick 2", "tick 3"] eventDecls with ending := .stop 7 }
  [ mk "call" ["while (true) {", "    serve_one();", "}"],
    mk "inline" ["int n = 0;", "while (true) {", "    n = n + 1;", "    println(\"tick {n}\");", "    if (n == 3) { exit(7); }", "}"],
    mk "for" ["for (;;) {", "    serve_one();", "}"] ]

/-- 3回目の呼び出しでプロセスを終えるCの関数（ループの本体に分岐を書かずに、プロセスを終える） -/
def externSource : String := "#include <stdlib.h>
static int calls = 0;
void cmverify_event(void) {
    calls++;
    if (calls == 3) { exit(7); }
}
"

/-- 本体に分岐の無い、終わらないループ -/
def externCases : List ExecCase :=
  let mk := fun (name : String) (body : List String) (lines : List String) =>
    { text s!"extern_{name}" body lines ["extern \"C\" { void cmverify_event(); }"] with ending := .stop 7 }
  let ticks := ["tick 1", "tick 2", "tick 3"]
  [ mk "while" ["int n = 0;", "while (true) {", "    n = n + 1;", "    println(\"tick {n}\");", "    cmverify_event();", "}"] ticks,
    mk "for" ["for (int n = 1; ; n++) {", "    println(\"tick {n}\");", "    cmverify_event();", "}"] ticks,
    mk "only_call" ["println(\"start\");", "while (true) {", "    cmverify_event();", "}"] ["start"] ]

/-- ソースを直接書いた検査のまとまり -/
def textBatches : List Batch :=
  [ { name := "text-examples", cases := exampleCases },
    { name := "elements", cases := elemCases ++ rowCases },
    { name := "places", cases := placeCases ++ protocolCases },
    { name := "counters", cases := counterCases },
    { name := "changes", cases := changeCases },
    { name := "long", cases := longCases },
    { name := "events", cases := eventCases },
    { name := "extern-events", cases := externCases, cSources := [("event.c", externSource)] } ]

end CmVerify.Items.Cm.Flow02
