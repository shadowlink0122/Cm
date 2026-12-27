import CmVerify.Items.Cm.Builtin02.Script

/-!
# CM-BUILTIN-02 の、キャプチャする変数と、コールバックの渡し方

- `capture_`: キャプチャする変数の型と個数（1つの検査で、`find` と `forEach` のほかの7つのメソッドを呼ぶ）
- `source_`: キャプチャする変数の置き場所（仮引数、ループの変数、`match` の束縛、`const`、`static`、グローバル変数、`self` のフィールド）と、値を読む時点
- `held_`: コールバックを、変数、仮引数、フィールドに入れてから渡す形

キャプチャした値は、`int` の式 `use` にして使い、7つのメソッドの結果の全てに影響するようにする。
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec

/-- 宣言、文、期待する行から検査を作る -/
def written (name : String) (decls body expect : List String) : ExecCase := { name, decls, body, expect := exacts expect }

def int : Kind := Elements.int

/-- `int` の並びの、長さと全ての要素の表記 -/
def ints (xs : List Int) : String := " ".intercalate (s!"{xs.length}:" :: xs.map toString)

/-- `int` の並びを1行に出力する文 -/
def outInts (e : String) : String := s!"println(line_int({e}));"

/-- キャプチャする変数の組1つ（トップレベルの宣言、変数の宣言、`int` の値になる式、その値） -/
structure Capture where
  tag : String
  decls : List String := []
  pre : List String
  use : String
  value : Int

/-- キャプチャの検査で使う要素 -/
def few : List Int := [3, -1, 7, 12, 0, 5]

/-- 7つのメソッドを、キャプチャした値 `use` を使うラムダで呼ぶ文 -/
def sevenBody (xs use : String) : List String :=
  [outInts s!"{xs}.map((int x) => x * 2 + {use})", outInts s!"{xs}.filter((int x) => x < {use})", s!"int total = {xs}.reduce((int acc, int x) => acc * 2 + x + {use}, 1);", out "total",
    s!"int at = {xs}.findIndex((int x) => x == {use});", out "at", s!"bool any = {xs}.some((int x) => x > {use} + 7);", out "any", s!"bool all = {xs}.every((int x) => x + {use} > 2);", out "all",
    outInts s!"{xs}.sortBy((int a, int b) => (a - b) * {use})"]

/-- 7つのメソッドの、期待する行（`v` は、キャプチャした値） -/
def sevenLines (xs : List Int) (v : Int) : List String :=
  [ints (HigherOrder.map (fun x => x * 2 + v) xs), ints (HigherOrder.filter (· < v) xs), toString (HigherOrder.reduce (fun acc x => acc * 2 + x + v) 1 xs),
    toString (HigherOrder.findIndex (· == v) xs), toString (HigherOrder.any (· > v + 7) xs), toString (HigherOrder.all (fun x => x + v > 2) xs),
    ints (HigherOrder.sortBy (fun a b => (a - b) * v) xs)]

def captureCase (c : Capture) : ExecCase :=
  written s!"capture_{c.tag}" (int.decls ++ c.decls) (c.pre ++ [s!"int[] xs = {few};"] ++ sevenBody "xs" c.use ++ [outInts "xs"]) (sevenLines few c.value ++ [ints few])

def wideDecl : String := "struct Wide { long a; tiny b; long c; }"

/-- 正しく動く、キャプチャする変数の型と個数（64ビットの値は、下位の32ビットだけになった誤りが分かるように、値の全体を比べる） -/
def captures : List Capture := [
  { tag := "int", pre := ["int k = 5;"], use := "k", value := 5 },
  { tag := "int2", pre := ["int k = 9;", "int m = 4;"], use := "(k - m)", value := 5 },
  { tag := "int3", pre := ["int k = 9;", "int m = 4;", "int n = 8;"], use := "(k + m - n)", value := 5 },
  { tag := "int5", pre := ["int k = 1;", "int m = 20;", "int n = 300;", "int o = 4000;", "int p = 50000;"], use := "(p - o * 10 - n * 30 - m * 50 + k * 7)", value := 7 },
  { tag := "tiny", pre := ["tiny k = -3;"], use := "(k as int)", value := -3 },
  { tag := "utiny", pre := ["utiny k = 200;"], use := "((k as int) - 195)", value := 5 },
  { tag := "short", pre := ["short k = -300;"], use := "((k as int) + 312)", value := 12 },
  { tag := "ushort", pre := ["ushort k = 60000;"], use := "((k as int) - 59995)", value := 5 },
  { tag := "uint", pre := ["uint k = 4294967295;"], use := "((k as long) == (4294967295 as long) ? 5 : 1)", value := 5 },
  { tag := "long", pre := ["long k = -5000000003;"], use := "(k == (-5000000003 as long) ? 7 : 1)", value := 7 },
  { tag := "ulong", pre := ["ulong k = 18446744073709551615;"], use := "(k == (18446744073709551615 as ulong) ? 5 : 1)", value := 5 },
  { tag := "float", pre := ["float k = -2.5;"], use := "((k * 2.0) as int)", value := -5 },
  { tag := "double", pre := ["double k = 16777217.0;"], use := "((k - 16777210.0) as int)", value := 7 },
  { tag := "bool", pre := ["bool k = true;", "bool m = false;"], use := "((k ? 5 : 1) + (m ? 100 : 2))", value := 7 },
  { tag := "char", pre := ["char k = 'c';"], use := "((k as int) - 92)", value := 7 },
  { tag := "string", pre := ["string k = \"hello\";"], use := "(k.len() as int)", value := 5 },
  { tag := "string2", pre := ["string k = \"ab\";", "string m = \"cde\";"], use := "((k + m).len() as int)", value := 5 },
  { tag := "slice", pre := ["int[] k = [100, 7, 200];"], use := "k[1]", value := 7 },
  { tag := "slices", pre := ["int[] k = [100, 7, 200];", "long[] m = [5000000000, 5000000005];"], use := "(((m[1] - m[0]) as int) + k[2] - k[0] * 2)", value := 5 },
  { tag := "pointer", pre := ["int k = 5;", "int* p = &k;"], use := "(*p)", value := 5 },
  { tag := "wide", decls := [wideDecl], pre := ["Wide k = Wide{a: 5000000003, b: -1, c: -4999999997};"], use := "(k.a == (5000000003 as long) && k.c == (-4999999997 as long) ? (k.b as int) + 6 : 1)", value := 5 },
  { tag := "wide_pointer", decls := [wideDecl], pre := ["Wide k = Wide{a: 5000000003, b: -1, c: -4999999997};", "Wide* p = &k;"], use := "(p->a == (5000000003 as long) && p->c == (-4999999997 as long) ? (p->b as int) + 6 : 1)", value := 5 },
  { tag := "enum", decls := ["enum Tone { Low = -40, High = 70000 }"], pre := ["Tone k = Tone::High;"], use := "((k as int) - 69995)", value := 5 },
  { tag := "function", decls := ["int half(int v) { return v / 2; }"], pre := ["int*(int) k = half;"], use := "k(11)", value := 5 },
  { tag := "mixed", pre := ["double k = 2.5;", "string m = \"xyz\";", "long n = 5000000000;", "utiny o = 255;"],
    use := "(n == (5000000000 as long) ? (k * 2.0) as int + (m.len() as int) + (o as int) - 256 : 1)", value := 7 }]

/-! ## 変数の置き場所と、値を読む時点 -/

/-- 7つのメソッドを呼ぶ関数の宣言（`head` は関数の頭部） -/
def sevenFn (head use : String) : String := "\n".intercalate ([head ++ " {"] ++ (sevenBody "xs" use).map ("    " ++ ·) ++ ["}"])

def sourceCases : List ExecCase := [
  written "source_param" (int.decls ++ [sevenFn "void run(int[] xs, long pad, int k)" "k"]) [s!"run({few}, 1 as long, 5);", s!"run({few}, 1 as long, -3);"] (sevenLines few 5 ++ sevenLines few (-3)),
  written "source_loop" int.decls [s!"int[] xs = {few};", "for (int i = 1; i <= 4; i++) {", "    " ++ outInts "xs.map((int x) => x * i)", "    int n = xs.reduce((int acc, int x) => acc + x * i, i);", "    " ++ out "n", "}"]
    ([1, 2, 3, 4].flatMap fun (i : Int) => [ints (few.map (· * i)), toString (HigherOrder.reduce (fun acc x => acc + x * i) i few)]),
  written "source_forin" int.decls [s!"int[] xs = {few};", "for (int k in [7, -2, 0]) { " ++ outInts "xs.filter((int x) => x > k)" ++ " }"]
    ([7, -2, 0].map fun (k : Int) => ints (few.filter (· > k))),
  written "source_match" (int.decls ++ ["enum Limit { Above(int), Below(int), All }",
      "int[] cut(int[] xs, Limit l) {\n    match (l) {\n        Limit::Above(k) => { return xs.filter((int x) => x > k); }\n        Limit::Below(k) => { return xs.filter((int x) => x < k); }\n        Limit::All => { return xs; }\n    }\n    return [];\n}"])
    [s!"int[] xs = {few};", outInts "cut(xs, Limit::Above(3))", outInts "cut(xs, Limit::Below(3))", outInts "cut(xs, Limit::All)"] [ints (few.filter (· > 3)), ints (few.filter (· < 3)), ints few],
  written "source_const" int.decls (["const int k = 5;", s!"const int[] xs = {few};"] ++ sevenBody "xs" "k") (sevenLines few 5),
  written "source_static" (int.decls ++ ["void step() {\n    static int k = 4;\n    k = k + 1;\n    int[] xs = [3, 5, 9];\n    println(line_int(xs.map((int x) => x + k)));\n    println(line_int(xs.filter((int x) => x < k)));\n}"])
    ["step();", "step();"] [ints [8, 10, 14], ints [3], ints [9, 11, 15], ints [3, 5]],
  written "source_global" (int.decls ++ ["int base = 0;"]) (["base = 5;", s!"int[] xs = {few};"] ++ sevenBody "xs" "base" ++ ["base = -3;", outInts "xs.map((int x) => x + base)"]) (sevenLines few 5 ++ [ints (few.map (· - 3))]),
  written "source_shadow" int.decls [s!"int[] xs = {few};", "if (true) { int k = 2; " ++ outInts "xs.map((int x) => x + k)" ++ " }", "if (true) { int k = 100; " ++ outInts "xs.map((int x) => x + k)" ++ " }"]
    [ints (few.map (· + 2)), ints (few.map (· + 100))],
  -- 値は、メソッドを呼んだ時点のものになる
  written "source_timing" int.decls ["int k = 1;", s!"int[] xs = {few};", "const int*(int) f = (int x) => x * k;", outInts "xs.map(f)", "k = 10;", outInts "xs.map(f)", outInts "xs.map((int x) => x + k)", "k = -1;",
    outInts "xs.map(f)", outInts "xs.map((int x) => x + k)"] [ints few, ints (few.map (· * 10)), ints (few.map (· + 10)), ints (few.map (· * -1)), ints (few.map (· - 1))],
  -- ポインタをキャプチャすると、指す先の変数を読み書きできる
  written "source_write" int.decls ["int seen = 0;", "int* p = &seen;", s!"int[] xs = {few};", outInts "xs.map((int x) => { *p = *p * 2 + x; return *p; })", out "*p",
    outInts "xs.filter((int x) => { *p = *p + 1; return *p % 2 == 1; })", out "*p"]
    (let running := few.foldl (init := (0, ([] : List Int))) fun (s, acc) x => (s * 2 + x, acc ++ [s * 2 + x])
     let kept := few.foldl (init := (running.1, ([] : List Int))) fun (s, acc) x => (s + 1, if (s + 1) % 2 == 1 then acc ++ [x] else acc)
     [ints running.2, toString running.1, ints kept.2, toString kept.1]) ]

/-- 構造体のメソッドの中で、`self` のフィールドを使うラムダを渡す -/
def selfCases : List ExecCase := [
  written "source_self_copy" (int.decls ++ ["struct Bag { int[] items; int limit; }",
      "impl Bag {\n    int[] over() { int k = self.limit; return self.items.filter((int x) => x > k); }\n    int sum() { int k = self.limit; return self.items.reduce((int acc, int x) => acc + x * k, 0); }\n}"])
    [s!"Bag b = Bag\{items: {few}, limit: 4};", outInts "b.over()", out "b.sum()"] [ints (few.filter (· > 4)), toString (few.foldl (fun a x => a + x * 4) 0)],
  written "source_self_field" (int.decls ++ ["struct WideBag { int[] items; int limit; long id; }",
      "impl WideBag {\n    int[] over() { return self.items.filter((int x) => x > self.limit); }\n    int sum() { return self.items.reduce((int acc, int x) => acc + x * self.limit, 0); }\n}"])
    [s!"WideBag b = WideBag\{items: {few}, limit: 4, id: 9};", outInts "b.over()", out "b.sum()"] [ints (few.filter (· > 4)), toString (few.foldl (fun a x => a + x * 4) 0)] ]

/-! ## コールバックを入れておく場所 -/

def heldCases : List ExecCase :=
  let twice := "int twice(int v) { return v * 2; }"
  let odd := "bool odd(int v) { return v % 2 != 0; }"
  let isOdd := fun (x : Int) => x.tmod 2 != 0
  [ written "held_lambda" int.decls [s!"int[] xs = {few};", "const int*(int) f = (int x) => x * 2;", "bool*(int) g = (int x) => { return x > 3; };", "const int*(int, int) h = (int acc, int x) => acc * 2 + x;",
      "const int*(int, int) c = (int a, int b) => b - a;", outInts "xs.map(f)", outInts "xs.filter(g)", "int n = xs.reduce(h, 1);", out "n", outInts "xs.sortBy(c)", "g = (int x) => { return x < 3; };", outInts "xs.filter(g)"]
      [ints (few.map (· * 2)), ints (few.filter (· > 3)), toString (few.foldl (fun a x => a * 2 + x) 1), ints (HigherOrder.sortBy (fun a b => b - a) few), ints (few.filter (· < 3))],
    written "held_function" (int.decls ++ [twice, odd, "int negate(int v) { return -v; }"]) [s!"int[] xs = {few};", "int*(int) f = twice;", outInts "xs.map(f)", "f = negate;", outInts "xs.map(f)", "bool*(int) g = odd;", outInts "xs.filter(g)",
      "int at = xs.findIndex(g);", out "at", "int first = xs.find(g);", out "first"]
      [ints (few.map (· * 2)), ints (few.map (- ·)), ints (few.filter isOdd), toString (HigherOrder.findIndex isOdd few), toString ((HigherOrder.find isOdd few).getD 0)],
    written "held_param" (int.decls ++ [twice, odd, "int[] apply(int[] xs, int*(int) f, bool*(int) p) { return xs.filter(p).map(f); }"])
      [s!"int[] xs = {few};", outInts "apply(xs, twice, odd)", outInts "apply(xs, (int x) => x + 1, (int x) => x > 3)"] [ints ((few.filter isOdd).map (· * 2)), ints ((few.filter (· > 3)).map (· + 1))],
    written "held_field" (int.decls ++ [twice, "struct Step { int id; int*(int) run; }"]) [s!"int[] xs = {few};", "Step s = Step{id: 1, run: twice};", "int*(int) f = s.run;", outInts "xs.map(f)"] [ints (few.map (· * 2))],
    written "held_closure" int.decls ["int n = 7;", s!"int[] xs = {few};", "const int*(int) f = (int x) => x + n;", "auto g = f;", outInts "xs.map(f)", outInts "xs.map(g)", "const bool*(int) p = (int x) => x > n;", outInts "xs.filter(p)",
      "bool any = xs.some(p);", out "any", "const int*(int, int) s = (int acc, int x) => acc + x * n;", "int t = xs.reduce(s, 0);", out "t", "const int*(int, int) c = (int a, int b) => (b - a) * n;", outInts "xs.sortBy(c)"]
      [ints (few.map (· + 7)), ints (few.map (· + 7)), ints (few.filter (· > 7)), "true", toString (few.foldl (fun a x => a + x * 7) 0), ints (HigherOrder.sortBy (fun a b => b - a) few)],
    written "held_address" (int.decls ++ [twice]) [s!"int[] xs = {few};", outInts "xs.map(&twice)"] [ints (few.map (· * 2))],
    written "held_namespace" (int.decls ++ ["namespace util {\n    int thrice(int v) { return v * 3; }\n    bool small(int v) { return v < 4; }\n}"]) [s!"int[] xs = {few};", outInts "xs.map(util::thrice)", outInts "xs.filter(util::small)"]
      [ints (few.map (· * 3)), ints (few.filter (· < 4))] ]

end CmVerify.Items.Cm.Builtin02
