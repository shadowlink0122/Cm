import CmVerify.Gen.Flow.Types
import CmVerify.Gen.Zero
import CmVerify.Items.Cm.Flow10.Owners

/-!
# CM-FLOW-10 のうち、表に入らないもの

- `example_*`: 文書の例
- `main_*`: `main` の末尾への到達（終了コードは `0` になる）
- `string_*`: 空の文字列として使えること
- `drop_*`: デストラクタと、戻り値のゼロ値
- `derived_*`: 戻り値の型が、型引数を含む型であるジェネリック関数（`T[]`、`T[2]`、`T*`）
- `generic_slice_*`: 戻り値の型が `T` の関数とメソッドを、スライスで具体化した形
- `higher_*`: スライスのメソッドへ渡したラムダ
- `operator_*`: 演算子の実装
- `large_*`: 大きい構造体と固定長配列、入れ子のスライス
- `other_*`: プリミティブ型へ実装したメソッド、関数ポインタを通した呼び出し、既定の実引数、型引数が2つのジェネリック関数
- `function_pointer_*`: 関数ポインタを返す関数
-/

namespace CmVerify.Items.Cm.Flow10

open CmVerify.Gen.Flow (written)
open CmVerify.Gen.Zero

/-- `x` が正のときにだけ値を返す関数 -/
def onlyPositive (head value : String) : String := fn s!"{head}(int x)" ["if (x > 0) {", s!"    return {value};", "}"]

def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/basics/functions.md` の「returnの書き忘れ」
  written "example_sign" ["println(\"{sign(-1)}\");", "println(\"{sign(3)}\");"] ["0", "1"] [fn "int sign(int x)" ["if (x > 0) {", "    return 1;", "}"]],
  -- `docs/design/CANONICAL_SPEC.md` の10.13節
  written "example_name" ["string s = name(-1);", "bool empty = s == \"\";", "println(\"{empty}\");"] ["true"] [fn "string name(int x)" ["if (x > 0) { return \"pos\"; }"]]]

/-- `main` の末尾へ到達するプログラム -/
def mainCases : List ExecCase := [
  { name := "main_end", whole := some "import std::io::println;\n\nint main() {\n    println(\"last\");\n}\n", expect := [.exact "last"] },
  { name := "main_after_call", expect := [.exact "seven 7"]
    whole := some "import std::io::println;\n\nint seven(int x) {\n    println(\"seven {x}\");\n    return x;\n}\n\nint main() {\n    int r = seven(7);\n    seven_more(r);\n}\n\nint seven_more(int x) {\n    return x * 3;\n}\n" },
  { name := "main_branch_end", expect := [.exact "three 3"]
    whole := some "import std::io::println;\n\nint g_code = 3;\n\nint main() {\n    if (g_code > 5) {\n        return g_code;\n    }\n    println(\"three {g_code}\");\n}\n" },
  { name := "main_branch_return", expect := [.exact "nine 9"], ending := .stop 9
    whole := some "import std::io::println;\n\nint g_code = 9;\n\nint main() {\n    println(\"nine {g_code}\");\n    if (g_code > 5) {\n        return g_code;\n    }\n    println(\"end\");\n}\n" }]

def stringCases : List ExecCase := [
  written "string_empty" ["dirty(5);", "string s = label(-1);", "bool a = s == \"\";", "bool b = s != \"\";", "bool c = \"\" == s;", "println(\"{a} {b} {c} {s.len()}\");"]
    ["true false true 0"] [dirty, onlyPositive "string label" "\"pos\""],
  written "string_join" ["dirty(5);", "string s = label(-1);", "string t = s + \"!\";", "string u = \"<\" + s + label(1) + \">\";", "println(\"{t} {u} {t.len()}\");"]
    ["! <pos> 1"] [dirty, onlyPositive "string label" "\"pos\""],
  written "string_methods" ["dirty(5);", "string key = \"p\";", "string s = label(-1);", "println(\"[{s.toUpperCase()}] [{s.trim()}] {s.indexOf(key)} {s.includes(key)}\");"] ["[] [] -1 false"]
    [dirty, onlyPositive "string label" "\"pos\""],
  written "string_match" ["dirty(5);", "match (label(-1)) {", "    \"pos\" => { println(\"pos\"); }", "    \"\" => { println(\"empty\"); }", "    _ => { println(\"other\"); }", "}"] ["empty"]
    [dirty, onlyPositive "string label" "\"pos\""],
  -- 構造体のフィールドと、固定長配列の要素（構造体と固定長配列のゼロ値は、再帰的に定まる）
  written "string_field_equal" ["dirty(5);", "Tag t = tag(-1);", "bool a = t.name == \"\";", "println(\"{t.id} {a}\");"] ["0 true"]
    [dirty, "struct Tag { int id; string name; }", onlyPositive "Tag tag" "Tag { id: 5, name: \"n\" }"],
  written "string_element_equal" ["dirty(5);", "string[2] t = pair(-1);", "bool a = t[0] == \"\";", "bool b = t[1] == \"\";", "println(\"{a} {b}\");"] ["true true"]
    [dirty, onlyPositive "string[2] pair" "[\"a\", \"b\"]"]]

/-- 作成と破棄を出力する構造体 -/
def tracked : List String := ["struct Track { int id; }", "impl Track {\n    self(int id) {\n        self.id = id;\n        println(\"new {id}\");\n    }\n    ~self() {\n        println(\"drop {self.id}\");\n    }\n}"]

def dropCases : List ExecCase := [
  written "drop_locals" ["println(\"= {drop_locals(-1)}\");", "println(\"= {drop_locals(1)}\");"] ["new 1", "new 2", "end", "drop 2", "drop 1", "= 0", "new 1", "drop 1", "= 6"]
    (tracked ++ [fn "int drop_locals(int x)" ["Track a(1);", "if (x > 0) {", "    return 6;", "}", "Track b(2);", "println(\"end\");"]]),
  written "drop_block" ["println(\"= {drop_block(-1)}\");"] ["new 1", "new 2", "drop 2", "out", "drop 1", "= 0"]
    (tracked ++ [fn "int drop_block(int x)" ["Track a(1);", "{", "    Track b(2);", "    if (x > 0) {", "        return 6;", "    }", "}", "println(\"out\");"]]),
  -- 戻り値のゼロ値も1つの値で、受け取った変数の寿命の終わりに、1回だけ破棄される
  written "drop_result" ["{", "    Track r = drop_result(-1);", "    println(\"got {r.id}\");", "}", "println(\"after\");"] ["end", "got 0", "drop 0", "after"]
    (tracked ++ [fn "Track drop_result(int x)" ["if (x > 0) {", "    Track t(5);", "    return move t;", "}", "println(\"end\");"]])]

def derivedCases : List ExecCase := [
  written "derived_slice" ["int[] a = many(-1, 5);", "a.push(6);", "string word = \"w\";", "string[] b = many(-1, word);", "b.push(\"v\");", "string[] c = many(1, word);", "Point p = Point { x: 1, y: 2 };",
      "Point[] d = many(-1, p);", "d.push(p);", "println(\"{a.len()} {a[0]} {b.len()} {b[0]} {c.len()} {c[1]} {d.len()} {d[0].y}\");"] ["1 6 1 v 2 w 1 2"]
    [pointDecl, "<T> T[] many(int x, T v) {\n    if (x > 0) {\n        T[] out = [];\n        out.push(v);\n        out.push(v);\n        return out;\n    }\n}"],
  written "derived_array" ["dirty(5);", "int[2] a = twice(-1, 5);", "int[2] b = twice(1, 5);", "dirty(6);", "long wide = -5000000001;", "long[2] c = twice(-1, wide);", "long[2] d = twice(1, wide);",
      "println(\"{a[0]} {a[1]} {b[1]} {c[0]} {c[1]} {d[1]}\");"] ["0 0 5 0 0 -5000000001"]
    [dirty, "<T> T[2] twice(int x, T v) {\n    if (x > 0) {\n        return [v, v];\n    }\n}"],
  written "derived_pointer" ["int n = 5;", "dirty(5);", "int* a = same(-1, &n);", "int* b = same(1, &n);", "bool none = a == null;", "println(\"{none} {*b}\");"] ["true 5"]
    [dirty, "<T> T* same(int x, T* v) {\n    if (x > 0) {\n        return v;\n    }\n}"]]

/-- 末尾へ到達した呼び出しの結果が、空の新しいスライスであることを確かめる（渡した値やフィールドのスライスがそのまま返ると、`push` の後の長さが変わる） -/
def genericSliceCases : List ExecCase := [
  written "generic_slice_function" ["int[] xs = [1, 2];", "println(\"{pick_any(1, xs).len()}\");", "dirty(5);", "int[] a = pick_any(-1, xs);", "println(\"{a.len()}\");", "a.push(3);", "println(\"{a.len()} {xs.len()}\");"] ["2", "0", "1 2"]
    [dirty, fn "<T> T pick_any(int x, T v)" ["if (x > 0) {", "    return v;", "}"]],
  written "generic_slice_method" ["Cell<string[]> c = {base: 0, item: [\"a\", \"b\"]};", "println(\"{c.take(1).len()}\");", "dirty(5);", "string[] a = c.take(-1);", "println(\"{a.len()}\");", "a.push(\"c\");",
      "println(\"{a.len()} {c.item.len()}\");"] ["2", "0", "1 2"]
    [dirty, "struct Cell<T> { int base; T item; }", "impl<T> Cell<T> {\n    T take(int x) {\n        if (x > self.base) {\n            return self.item;\n        }\n    }\n}"]]

def higherCases : List ExecCase := [
  written "higher_map" ["int[] xs = [1, 2, 3, 4];", "int[] ys = xs.map((int v) => { if (v > 2) { return v * 10; } });", "println(\"{ys.len()} {ys[0]} {ys[1]} {ys[2]} {ys[3]}\");"] ["4 0 0 30 40"],
  written "higher_filter" ["int[] xs = [1, 2, 3, 4];", "int[] ys = xs.filter((int v) => { if (v % 2 == 0) { return true; } });", "println(\"{ys.len()} {ys[0]} {ys[1]}\");"] ["2 2 4"],
  written "higher_any_all" ["int[] xs = [1, 2, 3, 4];", "bool a = xs.some((int v) => { if (v > 3) { return true; } });", "bool b = xs.every((int v) => { if (v < 4) { return true; } });", "println(\"{a} {b}\");"] ["true false"],
  written "higher_reduce" ["int[] xs = [1, 2, 3, 4];", "int a = xs.reduce((int acc, int v) => { if (v != 3) { return acc + v; } }, 100);", "println(\"{a}\");"] ["4"],
  written "higher_argument" ["println(\"{apply((int v) => { if (v > 2) { return v; } }, 1)} {apply((int v) => { if (v > 2) { return v; } }, 5)}\");"] ["0 5"] ["int apply(int*(int) f, int v) {\n    return f(v);\n}"],
  written "higher_capture" ["int base = 100;", "int*(int) f = (int v) => { if (v > 2) { return v + base; } };", "println(\"{f(1)} {f(3)}\");"] ["0 103"]]

def operatorCases : List ExecCase :=
  let eq := "impl Money for Eq {\n    operator bool ==(Money o) {\n        if (self.v == o.v) {\n            return true;\n        }\n    }\n}"
  let lt := "impl Money for Ord {\n    operator bool <(Money o) {\n        if (self.v < o.v) {\n            return true;\n        }\n    }\n}"
  let add := "impl Money for Add {\n    operator Money +(Money o) {\n        if (o.v > 0) {\n            return Money { v: self.v + o.v };\n        }\n    }\n}"
  let decl := "struct Money { long v; }"
  let values := ["Money a = Money { v: 5000000001 };", "Money b = Money { v: 7 };", "Money z = Money { v: 0 };", "dirty(5);"]
  [ written "operator_equal" (values ++ ["bool p = a == a;", "bool q = a == b;", "bool r = a != b;", "println(\"{p} {q} {r}\");"]) ["true false true"] [dirty, decl, eq],
    written "operator_less" (values ++ ["bool p = b < a;", "bool q = a < b;", "println(\"{p} {q}\");"]) ["true false"] [dirty, decl, lt],
    written "operator_add" (values ++ ["Money p = a + b;", "Money q = a + z;", "println(\"{p.v} {q.v}\");"]) ["5000000008 0"] [dirty, decl, add],
    written "operator_add_big" ["Big a = " ++ bigSource ++ ";", "Big z = Big { a: 1, s: \"z\", c: 0 };", "dirty(5);", "Big p = a + a;", "Big q = a + z;", "println(big_text(p));", "println(big_text(q));"]
      ["(10000000002 6:bigbig -14)", "(0 0: 0)"]
      [dirty, bigDecl, bigText, "impl Big for Add {\n    operator Big +(Big o) {\n        if (o.c != 0) {\n            return Big { a: self.a + o.a, s: self.s + o.s, c: self.c + o.c };\n        }\n    }\n}"] ]

def largeCases : List ExecCase := [
  written "large_struct" ["dirty(5);", "Huge h = huge(-1);", "long acc = 0;", "for (int i = 0; i < 60; i++) { acc = acc | h.cells[i]; }", "Huge k = huge(1);", "println(\"{acc} {h.name.len()} {h.last} {k.cells[59]} {k.name} {k.last}\");"] ["0 0 0 9 h -3"]
    [dirty, "struct Huge { long[60] cells; string name; short last; }", fn "Huge huge(int x)" ["if (x > 0) {", "    Huge h;", "    h.cells[59] = 9;", "    h.name = \"h\";", "    h.last = -3;", "    return h;", "}"]],
  written "large_array" ["dirty(5);", "long[70] h = cells(-1);", "long acc = 0;", "for (int i = 0; i < 70; i++) { acc = acc | h[i]; }", "long[70] k = cells(1);", "println(\"{acc} {k[0]} {k[69]}\");"] ["0 0 -5000000001"]
    [dirty, fn "long[70] cells(int x)" ["if (x > 0) {", "    long[70] out;", "    out[69] = -5000000001;", "    return out;", "}"]],
  written "large_nested_slice" ["dirty(5);", "int[][] a = rows(-1);", "println(\"{a.len()}\");", "a.push([4, 5]);", "println(\"{a.len()} {a[0].len()} {a[0][1]}\");"] ["0", "1 2 5"]
    [dirty, onlyPositive "int[][] rows" "[[1], [2, 3]]"]]

def otherCases : List ExecCase := [
  written "other_primitive_method" ["int a = 7;", "int b = -7;", "dirty(5);", "println(\"[{a.sign_name()}] [{b.sign_name()}] {b.doubled()}\");"] ["[plus] [] 0"]
    [dirty, "interface Signed {\n    string sign_name();\n    long doubled();\n}",
      "impl int for Signed {\n    string sign_name() {\n        if (self > 0) {\n            return \"plus\";\n        }\n    }\n    long doubled() {\n        if (self > 0) {\n            return self * 2;\n        }\n    }\n}"],
  written "other_through_pointer" ["long*(int) f = halved;", "dirty(5);", "long a = f(-1);", "long b = f(1);", "dirty(6);", "println(\"{a} {b} {call_it(halved, -1)} {call_it(halved, 1)}\");"] ["0 5000000001 0 5000000001"]
    [dirty, onlyPositive "long halved" "5000000001", "long call_it(long*(int) f, int v) {\n    return f(v);\n}"],
  written "other_default_argument" ["dirty(5);", "println(\"{scaled(3)} {scaled(3, -1)} {scaled(3, 4)}\");"] ["6 0 12"] [dirty, "int scaled(int x, int by = 2) {\n    if (by > 0) {\n        return x * by;\n    }\n}"],
  written "other_two_parameters" ["dirty(5);", "string word = \"w\";", "long wide = 5000000001;", "string a = second(-1, wide, word);", "long b = second(-1, word, wide);", "long c = second(1, word, wide);", "println(\"[{a}] {b} {c}\");"]
    ["[] 0 5000000001"] [dirty, "<A, B> B second(int x, A a, B b) {\n    if (x > 0) {\n        return b;\n    }\n}"]]

def functionPointerCases : List ExecCase :=
  let inc := "int inc(int v) {\n    return v + 1;\n}"
  [ written "function_pointer_empty" ["dirty(5);", "Handler f = nothing();", "bool none = f == null;", "println(\"{none}\");"] ["true"] [dirty, "typedef Handler = int*(int);", "Handler nothing() {\n}"],
    written "function_pointer_returned" ["Handler f = pick_handler(1);", "println(\"{f(4)}\");"] ["5"] [inc, "typedef Handler = int*(int);", fn "Handler pick_handler(int x)" ["if (x > 0) {", "    return inc;", "}"]],
    written "function_pointer_end" ["Handler f = pick_handler(-1);", "bool none = f == null;", "println(\"{none}\");"] ["true"] [inc, "typedef Handler = int*(int);", fn "Handler pick_handler(int x)" ["if (x > 0) {", "    return inc;", "}"]] ]

end CmVerify.Items.Cm.Flow10
