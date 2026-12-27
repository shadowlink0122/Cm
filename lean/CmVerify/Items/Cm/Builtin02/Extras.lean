import CmVerify.Items.Cm.Builtin02.Captures

/-!
# CM-BUILTIN-02 の、レシーバの形、連鎖、呼ばれる順序、文書の例

- `receiver_`: レシーバの式の形
- `chain_`: 戻り値に続けて呼ぶ形と、戻り値を式の中で直接使う形
- `count_`: 要素の数（空、1個、300個）
- `order_`: コールバックが呼ばれる順序と回数（`map`、`filter`、`reduce`、`forEach`）
- `fresh_`: 結果のスライスが、元と領域を共有しないこと
- `acc_`: アキュムレータの型が、要素の型と違う `reduce`
- `nested_`: コールバックの中で、別の高階メソッドを呼ぶ形
- `enum_`: 値だけのenumの要素
- `example_`: チュートリアルの例を、書かれたとおりの式で確かめる
- `reject_`: 構造体と `string` の要素で、コンパイルエラーになること
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec

/-! ## レシーバの式の形 -/

/-- 式 `x` をレシーバにして、キャプチャしないラムダと、変数 `k` をキャプチャするラムダを渡す文（要素の型は `int`） -/
def fiveBody (x : String) : List String :=
  [outInts s!"{x}.map((int x) => x - 1)", outInts s!"{x}.filter((int x) => x > k)", out s!"{x}.reduce((int acc, int x) => acc * 2 + x, 1)", out s!"{x}.findIndex((int x) => x == k)",
    outInts s!"{x}.sortBy((int u, int v) => v - u)"]
def fiveLines (xs : List Int) (k : Int) : List String :=
  [ints (xs.map (· - 1)), ints (xs.filter (· > k)), toString (HigherOrder.reduce (fun acc x => acc * 2 + x) 1 xs), toString (HigherOrder.findIndex (· == k) xs), ints (HigherOrder.sortBy (fun a b => b - a) xs)]

/-- レシーバの形1つ（名前、宣言、前の文、式、要素） -/
def receiver (tag : String) (decls pre : List String) (e : String) (xs : List Int) : ExecCase :=
  written s!"receiver_{tag}" (int.decls ++ decls) (["int k = 4;"] ++ pre ++ fiveBody e) (fiveLines xs 4)

def receiverCases : List ExecCase := [
  receiver "literal" [] [] "[9, 4, 2]" [9, 4, 2],
  receiver "result" ["int[] made(int n) {\n    int[] r = [];\n    for (int i = 0; i < n; i++) { r.push(i * i); }\n    return r;\n}"] [] "made(5)" [0, 1, 4, 9, 16],
  receiver "field" ["struct Bag { int id; int[] items; }"] ["Bag b = Bag{id: 1, items: [4, 8, 6]};"] "b.items" [4, 8, 6],
  receiver "array_field" ["struct Row { long id; int[4] cells; }"] ["Row b = Row{id: 1, cells: [4, 8, 6, 5]};"] "b.cells" [4, 8, 6, 5],
  receiver "pointer_field" ["struct Bag { int id; int[] items; }"] ["Bag b = Bag{id: 1, items: [4, 8, 6]};", "Bag* p = &b;"] "p->items" [4, 8, 6],
  receiver "row" [] ["int[3][2] m = [[1, 2, 3], [7, 4, 9]];"] "m[1]" [7, 4, 9],
  receiver "nested" [] ["int[][] m = [[1], [5, 4, 6], []];"] "m[1]" [5, 4, 6],
  receiver "part" [] ["int[] a = [1, 9, 4, 7, 2];"] "a[1:4]" [9, 4, 7],
  receiver "array_part" [] ["int[5] a = [1, 9, 4, 7, 2];"] "a[1:4]" [9, 4, 7],
  receiver "global" ["int[] pool = [4, 5, 6];"] [] "pool" [4, 5, 6],
  receiver "global_array" ["int[3] fixed_pool = [6, 4, 5];"] [] "fixed_pool" [6, 4, 5],
  receiver "const" ["const int[3] POOL = [6, 4, 5];"] [] "POOL" [6, 4, 5],
  receiver "ternary" [] ["int[] a = [1, 2];", "int[] b = [4, 7];", "bool c = false;"] "(c ? a : b)" [4, 7],
  receiver "deref" [] ["int[] a = [4, 7, 3];", "int[]* p = &a;"] "(*p)" [4, 7, 3],
  written "receiver_self" (int.decls ++ ["struct OwnBag { int[] items; long pad; int k; }", "\n".intercalate (["impl OwnBag {", "    void run(int k) {"] ++ (fiveBody "self.items").map ("        " ++ ·) ++ ["    }", "}"])])
    ["OwnBag b = OwnBag{items: [4, 8, 6], pad: 1, k: 2};", "b.run(4);"] (fiveLines [4, 8, 6] 4) ]

/-! ## 連鎖と、式の中での使い方 -/

def chainCases : List ExecCase :=
  let xs : List Int := [5, 12, -3, 8, 7, 12, 0, -8]
  let decl := s!"int[] xs = {xs};"
  [ written "chain_lambda" int.decls [decl, outInts "xs.filter((int x) => x > 0).map((int x) => x * 3).sortBy((int a, int b) => a - b)", outInts "xs.map((int x) => x + 1).filter((int x) => x % 2 == 0)",
      out "xs.map((int x) => x * 2).filter((int x) => x > 10).reduce((int acc, int x) => acc + x, 1)", outInts "xs"]
      [ints (HigherOrder.sortBy (· - ·) ((xs.filter (· > 0)).map (· * 3))), ints ((xs.map (· + 1)).filter fun x => x.tmod 2 == 0), toString (((xs.map (· * 2)).filter (· > 10)).foldl (· + ·) 1), ints xs],
    written "chain_capture" int.decls [decl, "int low = 0;", "int by = 3;", "int start = 100;", outInts "xs.filter((int x) => x > low).map((int x) => x * by).sortBy((int a, int b) => (b - a) * by)",
      out "xs.filter((int x) => x > low).map((int x) => x * by).reduce((int acc, int x) => acc + x * by, start)", out "xs.map((int x) => x - by).findIndex((int x) => x == low - by)"]
      [ints (HigherOrder.sortBy (fun a b => b - a) ((xs.filter (· > 0)).map (· * 3))), toString (((xs.filter (· > 0)).map (· * 3)).foldl (fun a x => a + x * 3) 100), toString (HigherOrder.findIndex (· == -3) (xs.map (· - 3)))],
    written "chain_builtin" int.decls [decl, outInts "xs.sort().filter((int x) => x > 0)", outInts "xs.filter((int x) => x > 0).reverse()", out "xs.filter((int x) => x > 0).len()", out "xs.map((int x) => -x).first()", out "xs.map((int x) => -x)[2]",
      outInts "xs.map((int x) => -x)[1:3]", out "xs.map((int x) => x * 2).includes(24)", out "xs.reverse().find((int x) => x > 5)", out "xs.sort().every((int x) => x > -9)"]
      [ints ((xs.mergeSort (· ≤ ·)).filter (· > 0)), ints (xs.filter (· > 0)).reverse, toString (xs.filter (· > 0)).length, "-5", "3", ints [-12, 3], "true", "12", "true"],
    written "chain_uses" (int.decls ++ ["int plus(int a, int b) { return a * 100 + b; }"]) [decl, "for (int x in xs.map((int v) => v * 2)) { println(\"{x}\"); }", "for (int x in xs.sortBy((int u, int v) => v - u)) { println(\"{x}\"); }",
      "if (xs.some((int x) => x < -5) && !xs.every((int x) => x > 0)) { println(\"yes\"); }", out "plus(xs.findIndex((int x) => x == 8), xs.reduce((int acc, int x) => acc + x, 0))",
      "int n = xs.some((int x) => x == 1) ? 1 : xs.findIndex((int x) => x == 7);", out "n", "int[] ys = [];", "for (int i = 0; i < 3; i++) { ys.push(xs.map((int x) => x + i).reduce((int acc, int x) => acc + x, 0)); }", outInts "ys",
      "println(\"some={xs.some((int x) => x > 11)} index={xs.findIndex((int x) => x > 11)}\");"]
      (xs.map (toString <| · * 2) ++ (HigherOrder.sortBy (fun a b => b - a) xs).map toString ++ ["yes", "333", "4", ints [33, 41, 49], "some=true index=1"]),
    written "chain_named" (int.decls ++ ["bool positive(int v) { return v > 0; }", "int triple(int v) { return v * 3; }", "int down(int a, int b) { return b - a; }", "int add(int a, int b) { return a + b; }"])
      [decl, outInts "xs.filter(positive).map(triple).sortBy(down)", out "xs.filter(positive).map(triple).reduce(add, 0)", "println(\"{xs.some(positive)} {xs.every(positive)}\");"]
      [ints (HigherOrder.sortBy (fun a b => b - a) ((xs.filter (· > 0)).map (· * 3))), toString (((xs.filter (· > 0)).map (· * 3)).foldl (· + ·) 0), "true false"] ]

/-! ## 要素の数 -/

/-- 要素の型 `k` の、空の並びでの全てのメソッド（`find` は、値を定めないので呼ばない） -/
def emptyCase (k : Kind) (s : Style) : ExecCase :=
  let a := Kind.acc k
  let cbs := [mapper k s 1 "k0", predicate k s 1 "k1", folder k s a 1 "k2", comparator k s false "k3"]
  let text := fun (i : Nat) => (cbs[i]!).text
  { name := s!"count_none_{s.tag}_{k.tag}", decls := k.decls ++ cbs.flatMap (·.decls)
    body := cbs.flatMap (·.pre) ++ [s!"{k.ty}[] xs = [];", s!"{k.ty}[] m = xs.map({text 0});", s!"println(line_{k.tag}(m));", s!"m.push({Kind.lit k 1});", s!"println(line_{k.tag}(m));",
      s!"println(line_{k.tag}(xs.filter({text 1})));", s!"{a} r = xs.reduce({text 2}, {small a 7});"] ++ outSmall a "r" ++
      [s!"println(line_{k.tag}(xs.sortBy({text 3})));", s!"println(line_{k.tag}(xs.filter({text 1}).map({text 0}).sortBy({text 3})));", s!"println(line_{k.tag}(xs));"]
    expect := exacts ["0:", k.line [1], "0:", "7", "0:", "0:", "0:"] }

/-- 空の並びの、真偽と位置を返すメソッド -/
def emptyTests : ExecCase :=
  written "count_none_tests" int.decls ["int k = 1;", "int[] xs = [];", out "xs.some((int x) => true)", out "xs.every((int x) => false)", out "xs.findIndex((int x) => true)", out "xs.some((int x) => x == k)", out "xs.every((int x) => x == k)",
    out "xs.findIndex((int x) => x == k)", "xs.forEach((int x) => println(\"{x}\"));", out "xs.len()"] ["false", "true", "-1", "false", "true", "-1", "0"]

/-- 1個と300個の要素（固定長配列とスライス） -/
def countCases : List ExecCase :=
  let many : List Int := (List.range 300).map fun i => ((i * 37 % 101 : Nat) : Int) - 50
  [ written "count_one" int.decls (["int k = 4;"] ++ ["int[] xs = [4];", "int[1] ys = [9];"] ++ fiveBody "xs" ++ fiveBody "ys") (fiveLines [4] 4 ++ fiveLines [9] 4),
    written "count_many" int.decls (["int k = 4;", "int[] xs = [];", "int[300] ys;", "for (int i = 0; i < 300; i++) { int v = i * 37 % 101 - 50; xs.push(v); ys[i] = v; }"] ++
      ["xs", "ys"].flatMap fun x => [outInts s!"{x}.map((int x) => x * k)", outInts s!"{x}.filter((int x) => x > k * 10)", out s!"{x}.reduce((int acc, int x) => acc + x * k, 0)", out s!"{x}.findIndex((int x) => x == k)",
        outInts s!"{x}.sortBy((int a, int b) => (a - b) * k)", out s!"{x}.every((int x) => x < 51)", out s!"{x}.some((int x) => x > 50)"])
      (let one := [ints (many.map (· * 4)), ints (many.filter (· > 40)), toString (many.foldl (fun a x => a + x * 4) 0), toString (HigherOrder.findIndex (· == 4) many), ints (many.mergeSort (· ≤ ·)), "true", "false"]
       one ++ one) ]

/-! ## 呼ばれる順序と回数 -/

/-- コールバックが受け取った値を、グローバル変数に積む（名前つきの関数） -/
def orderCases : List ExecCase :=
  let xs : List Int := [3, 1, 2, 1]
  let decls := int.decls ++ ["int[] seen = [];", "int note(int x) { seen.push(x); return x; }", "bool keep(int x) { seen.push(x); return x != 1; }", "int join(int acc, int x) { seen.push(acc); seen.push(x); return acc * 10 + x; }",
    "void each(int x) { seen.push(x); }"]
  let one := fun (name call : String) (result : List String) (log : List Int) =>
    written s!"order_{name}" decls ["seen.clear();", s!"int[] xs = {xs};", s!"int[4] ys = {xs};", call.replace "@" "xs", outInts "seen", "seen.clear();", call.replace "@" "ys", outInts "seen"] (result ++ [ints log] ++ result ++ [ints log])
  [ one "map" (outInts "@.map(note)") [ints xs] xs, one "filter" (outInts "@.filter(keep)") [ints [3, 2]] xs, one "reduce" (out "@.reduce(join, 7)") ["73121"] [7, 3, 73, 1, 731, 2, 7312, 1], one "forEach" "@.forEach(each);" [] xs,
    -- ポインタをキャプチャして、呼ばれた順に数字を並べる
    written "order_capture" int.decls ["int log = 0;", "int* p = &log;", s!"int[] xs = {xs};", outInts "xs.map((int x) => { *p = *p * 10 + x; return x; })", out "*p", outInts "xs.filter((int x) => { *p = *p * 10 + x; return x > 1; })", out "*p",
      "*p = 0;", out "xs.reduce((int acc, int x) => { *p = *p * 10 + x; return acc + x; }, 0)", out "*p"] [ints xs, "3121", ints [3, 2], "31213121", "7", "3121"] ]

/-! ## 結果のスライスの独立 -/

def freshCase (k : Kind) (s : Style) : ExecCase :=
  let cbs := [("map", mapper k s 1 "k0", HigherOrder.map (Kind.picked k 1)), ("filter", predicate k s 1 "k1", HigherOrder.filter (Kind.holds k 1)), ("sortBy", comparator k s false "k2", HigherOrder.sortBy (Kind.compare k 1))]
  { name := s!"fresh_{s.tag}_{k.tag}", decls := k.decls ++ cbs.flatMap (·.2.1.decls)
    body := cbs.flatMap (·.2.1.pre) ++ [s!"{k.ty}[] xs = {k.arr sliceItems};", s!"{k.ty} w = gen_{k.tag}(6);"] ++ cbs.zipIdx.flatMap (fun ((m, cb, _), i) =>
      [s!"{k.ty}[] r{i} = xs.{m}({cb.text});", s!"r{i}[0] = w;", s!"r{i}.push(w);", s!"println(line_{k.tag}(r{i}));", s!"println(line_{k.tag}(xs));"]) ++ ["xs[0] = w;", s!"println(line_{k.tag}(r0));"]
    expect := exacts (cbs.flatMap (fun (_, _, f) => [k.line (6 :: (f sliceItems).drop 1 ++ [6]), k.line sliceItems]) ++ [k.line (6 :: (HigherOrder.map (Kind.picked k 1) sliceItems).drop 1 ++ [6])]) }

/-! ## アキュムレータの型 -/

/-- アキュムレータの型が、要素の型と違う組（型検査が受理する組） -/
def accPairs : List (String × String) :=
  [("int", "long"), ("int", "ulong"), ("uint", "long"), ("uint", "ulong"), ("int", "uint"), ("uint", "int"), ("short", "uint"), ("ushort", "int"), ("ulong", "long"), ("long", "ulong")]

/-- 1つの組の `reduce`（初期値は、アキュムレータの型でだけ表せる大きい値にする） -/
def accCase (elem acc : String) (s : Style) : ExecCase :=
  let k := (kinds.find? (·.ty == elem)).getD int
  let start : Int := if acc == "long" || acc == "ulong" then 5000000000 else if acc == "uint" then 3000000000 else 1000000000
  let cb := callback s s!"tally_{elem}_{acc}" acc [(acc, "acc"), (elem, "x")] (elem, Kind.lit k 1) "k" fun e => s!"acc + (x > {e} ? {small acc 3} : {small acc 1})"
  let total := fun (xs : List Nat) => HigherOrder.reduce (fun a x => a + if Kind.holds k 1 x then 3 else 1) start xs
  { name := s!"acc_{elem}_{acc}_{s.tag}", decls := k.decls ++ cb.decls
    body := cb.pre ++ [s!"{elem}[] xs = {k.arr sliceItems};", s!"{elem}[{arrayItems.length}] ys = {k.arr arrayItems};", s!"{acc} start = {start};", s!"{acc} a = xs.reduce({cb.text}, start);", out "a", s!"{acc} b = ys.reduce({cb.text}, ({start} as {acc}));", out "b"]
    expect := exacts [toString (total sliceItems), toString (total arrayItems)] }

def accCases : List ExecCase := accPairs.flatMap fun (e, a) =>
  -- キャプチャする書き方は、要素が32ビットより狭いと、今の `cm` で合計が要素の幅に切り詰められる（`Odd.lean`）
  ([Style.named, .expr, .capture].filter fun s => s != .capture || (e != "short" && e != "ushort")).map (accCase e a)

/-! ## 入れ子 -/

def nestedCases : List ExecCase :=
  let rows : List (List Int) := [[1, 2, 3], [4, 5, 6]]
  [ written "nested_local" int.decls ["int[] xs = [1, 2, 3];", outInts "xs.map((int x) => { int[] ys = [10, 20]; return ys.map((int y) => y + 1).reduce((int a, int y) => a + y, 0) + x; })"] [ints [33, 34, 35]],
    written "nested_capture" int.decls ["int by = 2;", "int[] xs = [1, 2, 3];", "int[] ys = [10, 20];", outInts "xs.map((int x) => ys.map((int y) => y * by + x).reduce((int a, int y) => a + y, 0))", outInts "xs.filter((int x) => ys.some((int y) => y == x * 10))",
      out "xs.reduce((int acc, int x) => acc + ys.reduce((int a, int y) => a + y * x, 0), 0)"] [ints [62, 64, 66], ints [1, 2], "180"],
    written "nested_loop" int.decls [s!"int[][] rows = {rows};", "for (int i = 0; i < rows.len(); i++) { int[] r = rows[i]; " ++ outInts "r.map((int x) => x * (i + 1))" ++ " }"] (rows.zipIdx.map fun (r, i) => ints (r.map (· * ((i : Int) + 1)))) ]

/-! ## 値だけのenum -/

def enumCases : List ExecCase :=
  let k := tone
  let xs := [3, 1, 5, 2, 1, 4, 0]
  let isRe := fun (n : Nat) => n == 1
  let num := fun (n : Nat) => (k.val n).key
  [ { name := "enum_lambda", decls := k.decls
      body := [s!"Tone[] xs = {k.arr xs};", "println(line_tone(xs.filter((Tone t) => t != Tone::Re)));", out "xs.findIndex((Tone t) => t == Tone::Re)", out "xs.some((Tone t) => t == Tone::Mi)", out "xs.every((Tone t) => t == Tone::Mi)",
        "println(line_tone(xs.map((Tone t) => t == Tone::Re ? Tone::La : t)));", "println(line_tone(xs.sortBy((Tone a, Tone b) => (a as int) - (b as int))));", "Tone f = xs.find((Tone t) => (t as int) > 1000);", "println(show_tone(f));",
        out "xs.reduce((int acc, Tone t) => acc * 2 + (t == Tone::Re ? 1 : 0), 1)", "xs.forEach((Tone t) => { int n = t as int; println(\"{n}\"); });"]
      expect := exacts ([k.line (xs.filter (!isRe ·)), "1", "true", "false", k.line (xs.map fun n => if isRe n then 5 else n), k.line (HigherOrder.sortBy (fun a b => num a - num b) xs), (k.val 3).out,
        toString (xs.foldl (fun a n => a * 2 + if isRe n then 1 else 0) 1)] ++ xs.map fun n => (k.val n).out) },
    { name := "enum_capture", decls := k.decls
      body := [s!"Tone[] xs = {k.arr xs};", "Tone key = Tone::Re;", "println(line_tone(xs.filter((Tone t) => t != key)));", out "xs.findIndex((Tone t) => t == key)", "println(line_tone(xs.map((Tone t) => t == key ? Tone::La : t)));"]
      expect := exacts [k.line (xs.filter (!isRe ·)), "1", k.line (xs.map fun n => if isRe n then 5 else n)] } ]

/-! ## チュートリアルの例 -/

def exampleCases : List ExecCase := [
  written "example_arrays_hof" (int.decls ++ ["bool is_even(int x) {\n    return x % 2 == 0;\n}", "int add(int acc, int x) {\n    return acc + x;\n}"])
    ["int[5] numbers = [1, 2, 3, 4, 5];", "bool has_even = numbers.some((int x) => { return x % 2 == 0; });", "bool all_positive = numbers.every((int x) => { return x > 0; });", "int idx = numbers.findIndex((int x) => { return x > 3; });",
      "println(\"{has_even} {all_positive} {idx}\");", "int[] evens = numbers.filter(is_even);", outInts "evens", "int[] doubled = numbers.map((int x) => { return x * 2; });", outInts "doubled", "int total = numbers.reduce(add, 0);",
      "bool s = numbers.some(is_even);", "println(\"some={s} total={total}\");", "println(\"{numbers.some(is_even)}\");", "int[5] nums = [3, 1, 4, 1, 5];", "int[] desc = nums.sortBy((int a, int b) => { return b - a; });", outInts "desc"]
    ["true true 3", ints [2, 4], ints [2, 4, 6, 8, 10], "some=true total=15", "true", ints [5, 4, 3, 1, 1]],
  written "example_slices_hof" (int.decls ++ ["bool is_even(int x) {\n    return x % 2 == 0;\n}"])
    ["int[] nums = [1, 2, 3, 4, 5];", "int[] doubled = nums.map((int x) => { return x * 2; });", outInts "doubled", "int[] evens = nums.filter(is_even);", outInts "evens", "int total = nums.reduce((int acc, int x) => { return acc + x; }, 0);",
      "int found = nums.find(is_even);", "bool has_even = nums.some(is_even);", "bool all_even = nums.every(is_even);", "println(\"total={total} found={found}\");", "println(\"{has_even} {all_even}\");"]
    [ints [2, 4, 6, 8, 10], ints [2, 4], "total=15 found=2", "true false"],
  written "example_slices_chain" [] ["int[10] numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];", "int total = numbers\n        .filter((int x) => { return x % 2 == 0; })\n        .map((int x) => { return x * x; })\n        .reduce((int acc, int x) => { return acc + x; }, 0);",
    out "total"] ["220"],
  written "example_slices_empty" int.decls ["int[] empty = [];", "int[] doubled = empty.map((int x) => { return x * 2; });",
      "int total = empty\n        .filter((int x) => { return x > 0; })\n        .map((int x) => { return x * x; })\n        .reduce((int acc, int x) => { return acc + x; }, 100);", "println(\"len={doubled.len()} total={total}\");", "doubled.push(7);",
      "println(\"len={doubled.len()}\");", outInts "doubled"] ["len=0 total=100", "len=1", ints [7]],
  written "example_lambda_hof" int.decls ["int[5] arr = [1, 2, 3, 4, 5];", outInts "arr.map((int x) => x * 2)", outInts "arr.filter((int x) => x % 2 == 0)", "int total = arr.reduce((int acc, int x) => acc + x, 0);", out "total", "int[4] a = [3, 1, 4, 2];",
      "int[] desc = a.sortBy((int x, int y) => y - x);", outInts "desc"] [ints [2, 4, 6, 8, 10], ints [2, 4], "15", ints [4, 3, 2, 1]],
  written "example_lambda_closure" int.decls ["int n = 7;", "const int*(int) f = (int x) => x + n;", "auto g = f;", "int[3] arr = [1, 2, 3];", "int[] added = arr.map(g);", outInts "added"] [ints [8, 9, 10]],
  written "example_types" int.decls ["double[] prices = [1.5, 2.25, 3.0];", "double sum = prices.reduce((double acc, double x) => acc + x, 0.0);", "bool right = sum == 6.75;", out "right", "tiny[] bytes = [100, 100, 100];",
      "int wide = bytes.reduce((int acc, tiny x) => acc + x, 0);", out "wide"] ["true", "300"] ]

/-! ## コンパイルエラーになる要素の型 -/

/-- 構造体と `string` の要素（文書は、`js` と `ts` の専用で、nativeではコンパイルエラーになると書いている） -/
def rejectCases : List ExecCase :=
  let calls := fun (t good : String) => [("map", s!"({t} v) => v"), ("filter", s!"({t} v) => {good}"), ("reduce", s!"(int acc, {t} v) => acc + ({good} ? 1 : 0), 0"), ("find", s!"({t} v) => {good}"), ("findIndex", s!"({t} v) => {good}"),
    ("some", s!"({t} v) => {good}"), ("every", s!"({t} v) => {good}"), ("forEach", s!"({t} v) => println(\"\{{good}}\")"), ("sortBy", s!"({t} a, {t} b) => 0")]
  let one := fun (tag decl t items : String) (m cb : String) =>
    { name := s!"reject_{m}_{tag}", decls := if decl == "" then [] else [decl], body := [s!"{t}[] vs = {items};", s!"vs.{m}({cb});"], expect := [], ending := .reject ["error: ", " --> "] : ExecCase }
  (calls "Pair" "v.x > 1").map (fun (m, cb) => one "pair" "struct Pair { int x; int y; }" "Pair" "[Pair{x: 1, y: 2}, Pair{x: 3, y: 4}]" m cb) ++
    (calls "string" "v.len() > 1").map fun (m, cb) => one "string" "" "string" "[\"a\", \"bc\"]" m cb

end CmVerify.Items.Cm.Builtin02
