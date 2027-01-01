import CmVerify.Items.Cm.Mem04.Elems

/-!
# CM-MEM-04 の、書き込みの形、スライスを置く場所、文書の例の検査

- 書き込みの形: 複合代入、要素のフィールド、要素の中の配列とスライス、自身を書き換えるメソッド、`++` と `--`
- 添字の形: リテラル、`const`、32ビットを超える `long`
- スライスを置く場所と、作り方
- `get` の戻り値の調べ方
- チュートリアルの例

期待値は、どれも `CmVerify/Spec/Bounds.lean` の関数で求める。
-/

namespace CmVerify.Items.Cm.Mem04

open CmVerify.Spec
open CmVerify.Spec.Bounds (Ty Value)

/-- 数の並びを、空白で区切った1行にする -/
def numLine (xs : List Int) (what : String := "") : Line := .exact (" ".intercalate (xs.map toString)) what

/-- 数の並びからの読み出し -/
def readNum (xs : List Int) (i : Int) : Int :=
  match Bounds.read .num (xs.map .num) i with
  | some (.num n) => n
  | _ => 0

/-- 数のスライスを1行で出力する関数（長さと、全ての要素） -/
def dumpNums (ty : String) : String :=
  Elem.fn s!"void show_{ty}s({ty}[] v)" [
    "string s = \"{v.len()}:\";", "for (int i = 0; i < v.len(); i++) { s = s + \" {v[i]}\"; }", "println(s);"]

/-- `dumpNums` の行 -/
def dumpedNums (xs : List Int) (what : String) : Line := dumped (xs.map .num) what

/-! ## 書き込みの形 -/

/-- 複合代入: 範囲の外の要素へ、型で使える全ての複合代入を行っても、何も変わらない -/
def compoundCase (tag : String) : ExecCase :=
  let e := elem tag
  let ops := if e.ty matches .float then ["+=", "-=", "*=", "/="] else ["+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]
  let rhs := if e.ty matches .float then "mk_" ++ tag ++ "(4)" else "3"
  let xs := outside.foldl (fun s i => Bounds.update s i fun _ => e.val 4) ([0, 1, 2].map e.val)
  { name := s!"compound_{tag}", decls := e.helpers
    body := build e "lo" [3, 2, 1] ++ build e "xs" [0, 1, 2] ++ build e "hi" [1, 3, 0] ++
      overIndices outside (ops.map (fun op => s!"xs[i] {op} {rhs};") ++ [s!"println(str_{tag}(xs[i]));"]) ++
      ["lo", "xs", "hi"].map fun v => s!"dump_{tag}({v});"
    expect := outside.map (fun i => .exact (readText e xs i) s!"xs[{i}]") ++
      [dumped ([3, 2, 1].map e.val) "前のスライス", dumped xs "対象のスライス", dumped ([1, 3, 0].map e.val) "後ろのスライス"] }

/-- 要素のフィールドの読み出し -/
def fieldReadCase : ExecCase :=
  let e := elem "deep"
  let line := fun (v : Value) => match v with
    | .struct [.num t, .struct [.num a, .text s, .num c], .seq cells, .bool on, .seq items] =>
      let cell := match cells.getD 1 default with
        | .num n => n
        | _ => 0
      s!"{t} {a} {s.length} {c} {cell} {on} {items.length}"
    | _ => "?"
  let idx := [1] ++ outside
  { name := "field_read", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ overIndices idx [
      "println(\"{xs[i].t} {xs[i].inner.a} {xs[i].inner.s.len()} {xs[i].inner.c} {xs[i].cells[1]} {xs[i].on} {xs[i].items.len()}\");"]
    expect := idx.map fun i => .exact (((Bounds.read e.ty ([0, 1, 2].map e.val) i).map line).getD "?") s!"xs[{i}] のフィールド" }

/-- 要素のフィールドへの書き込み（1つの文を、範囲の外の全ての添字で行い、全ての要素が変わらないことを確かめる） -/
def fieldWriteCase (name stmt : String) : ExecCase :=
  let e := elem "deep"
  let xs := outside.foldl (fun s i => Bounds.update s i fun _ => default) ([0, 1, 2].map e.val)
  { name := s!"field_{name}", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ overIndices outside [stmt, "Deep v = xs[i];", "println(str_deep(v));"] ++ ["dump_deep(xs);"]
    expect := outside.map (fun i => .exact (readText e xs i) s!"書いた後のxs[{i}]") ++ [dumped xs "書いたスライス"] }

/-- フィールドへの書き込みの形 -/
def fieldWrites : List (String × String) := [
  ("assign", "xs[i].t = 5;"), ("assign_long", "xs[i].inner.a = 5000000077;"), ("assign_text", "xs[i].inner.s = \"zz\";"),
  ("assign_struct", "xs[i].inner = mk_big_value();"), ("assign_cell", "xs[i].cells[2] = 9;"), ("compound", "xs[i].inner.c += 5;"),
  ("compound_cell", "xs[i].cells[1] -= 3;"), ("push", "xs[i].items.push(4);"), ("shrink", "xs[i].items.pop(); xs[i].items.remove(0); xs[i].items.clear();") ]

/-- 構造体の値を作る関数を足した検査にする -/
def withBig (c : ExecCase) : ExecCase :=
  { c with decls := c.decls ++ [s!"Big mk_big_value() \{ return {(big 77 "new" 78).1}; }"] }

/-- 範囲の外の要素をレシーバにしたメソッドの呼び出し -/
def methodCase : ExecCase :=
  let xs := [[1, 2], [3, 4]]
  let idx : List Int := [1] ++ outside
  let pointOf := fun (i : Int) => match Bounds.read pointTy (xs.map fun p => .struct (p.map .num)) i with
    | some (.struct [.num x, .num y]) => [x + y * 10, x, y]
    | _ => []
  { name := "method_receiver"
    decls := [pointDecl, Elem.fn "impl Point" ["int mix() { return self.x + self.y * 10; }", "void bump(int k) { self.x += k; self.y = k; }"]]
    body := ["Point[] ps = [Point{x: 1, y: 2}, Point{x: 3, y: 4}];"] ++
      overIndices idx ["if (i != 1) { ps[i].bump(5); }", "println(\"{ps[i].mix()} {ps[i].x} {ps[i].y}\");"] ++
      ["println(\"{ps.len()} {ps[0].x} {ps[0].y} {ps[1].x} {ps[1].y}\");"]
    expect := idx.map (fun i => numLine (pointOf i) s!"ps[{i}]") ++ [numLine [2, 1, 2, 3, 4] "全ての要素"] }

/--
固定長配列を要素とするスライスの、範囲の外の行の要素への書き込み。
複合代入は使わない（文書が値を定めていない、二重の添字の読み出しを含む）。
-/
def rowWriteCase : ExecCase :=
  let e := elem "trio"
  let xs := [0, 1, 2].map e.val
  { name := "row_write", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ overIndices outside ["xs[i][0] = 9;", "xs[i][2] = -9;", "long[3] v = xs[i];", "println(str_trio(v));"] ++ ["dump_trio(xs);"]
    expect := outside.map (fun i => .exact (readText e xs i) s!"xs[{i}]") ++ [dumped xs "全ての行"] }

/-- スライスを要素とするスライス: 範囲の外の行と、行の中の範囲の外 -/
def nestedCase : ExecCase :=
  let rows : List (List Int) := [[10, 20], [30]]
  let rowOf := fun (i : Int) => (Bounds.get rows i).getD []
  let idx : List Int := [2, 3, 1000000, -1]
  { name := "nested_slice", decls := [dumpNums "int"]
    body := ["int[][] rows = [];", "int[] r0 = [10, 20];", "int[] r1 = [30];", "rows.push(r0);", "rows.push(r1);"] ++
      overIndices idx ["rows[i][0] = 5;", "rows[i][0] += 5;", "rows[0][i] = 6;", "rows[1][i] += 6;", "rows[i].push(7);",
        "int[] r = rows[i];", "println(\"{rows[i].len()} {rows[i][0]} {rows[0][i]} {r.len()}\");"] ++
      ["show_ints(rows[0]);", "show_ints(rows[1]);", "println(\"{rows.len()}\");"]
    expect := idx.map (fun i => numLine [(rowOf i).length, readNum (rowOf i) 0, readNum [10, 20] i, (rowOf i).length] s!"rows[{i}]") ++
      [dumpedNums [10, 20] "rows[0]", dumpedNums [30] "rows[1]", numLine [2] "行の数"] }

/--
範囲の外の要素への `++` と `--` に使う添字。
範囲を確かめずに位置を計算すると、どの要素の型でも、使える番地の範囲の外になる（近い添字では、別のデータを書き換えるだけで終わることがあり、出力が実行のたびに変わる）。
-/
def far : Int := 2 ^ 48

/-- 範囲の外の要素への `++` と `--`（`value` は式の値、`keep` は範囲の中の要素） -/
def stepCase (name decl stmt : String) (value : Option Int) (keep : List Int) (show_ : String) : ExecCase :=
  { name := s!"step_{name}", decls := (elem "deep").helpers
    body := [decl, s!"long far = {far};", stmt] ++ (if value.isSome then ["println(\"{old}\");"] else []) ++ [s!"println(\"{show_}\");"]
    expect := (value.map fun v => numLine [v] "式の値").toList ++ [numLine keep "範囲の中の要素"] }

/-- `++` と `--` の検査（式の値は、範囲の外の読み出しの値 `0` と、それに1を足した値） -/
def stepCases : List ExecCase :=
  let ints := "int[] xs = [1, 2, 3];"
  let all := "{xs.len()} {xs[0]} {xs[2]}"
  let deep := s!"Deep[] ds = [{((elem "deep").vals.getD 0 default).1}];"
  [ stepCase "post_inc" ints "xs[far]++;" none [3, 1, 3] all,
    stepCase "pre_dec" "long[] xs = [1, 2, 3];" "--xs[-far];" none [3, 1, 3] all,
    stepCase "post_value" ints "int old = xs[far]++;" (some (readNum [1, 2, 3] far)) [3, 1, 3] all,
    stepCase "pre_value" ints "int old = ++xs[far];" (some (readNum [1, 2, 3] far + 1)) [3, 1, 3] all,
    stepCase "field" deep "ds[far].inner.c++;" none [1, 1] "{ds.len()} {ds[0].inner.c}",
    stepCase "cell" deep "ds[far].cells[2]--;" none [1, 7] "{ds.len()} {ds[0].cells[2]}" ]

/--
範囲の外の要素のスライスのフィールドを通した書き込み（`bags[n].items[0] = v`）。
先に行った範囲の外への書き込みが、後の書き込みの行き先を決めてはいけない。
-/
def sinkCases : List ExecCase :=
  let decls := ["struct Bag { int[] items; int k; }"]
  let setup := ["int[] seed = [1, 2];", "Bag[] bags = [Bag{items: seed, k: 3}];", "int n = 5;"]
  let see := "println(\"{bags.len()} {bags[0].items.len()} {bags[0].items[0]} {bags[0].items[1]}\");"
  [ { name := "sink_alias", decls, body := setup ++ ["bags[n] = bags[0];", "bags[n].items[0] = 55;", see]
      expect := [numLine [1, 2, 1, 2] "範囲の中の要素"] },
    { name := "sink_alias_compound", decls, body := setup ++ ["bags[n] = bags[0];", "bags[n].items[1] += 40;", see]
      expect := [numLine [1, 2, 1, 2] "範囲の中の要素"] },
    { name := "sink_repeat", decls, body := setup ++ ["bags[n].items[0] = 7;", see, "bags[n].items[0] = 7;", see]
      expect := [numLine [1, 2, 1, 2] "1回目の後の要素", numLine [1, 2, 1, 2] "2回目の後の要素"] } ]

/-- 範囲の外の構造体の、文字列のフィールドは、空の文字列と等しい -/
def emptyTextCase : ExecCase :=
  { name := "empty_text_field", decls := [bigDecl]
    body := ["Big[] bs = [Big{a: 1, s: \"x\", c: 2}];", "int n = 4;", "Big b = bs[n];", "bool same = b.s == \"\";", "println(\"{same}\");"]
    expect := [.exact (toString (Bounds.zero .text == Value.text "")) "空の文字列との比較"] }

/-! ## 添字の形 -/

/-- リテラルと `const` の添字（コンパイラが値を知っている経路） -/
def literalCase (tag : String) : ExecCase :=
  let e := elem tag
  let xs := [0, 1, 2].map e.val
  let ats : List (String × Int) := [("3", 3), ("100", 100), ("-1", -1), ("FAR", 70000), ("1", 1)]
  { name := s!"literal_{tag}", decls := e.helpers ++ ["const int FAR = 70000;"]
    body := build e "xs" [0, 1, 2] ++ [s!"{e.name}[3] fx = [mk_{tag}(0), mk_{tag}(1), mk_{tag}(2)];"] ++
      ats.zipIdx.flatMap (fun ((src, _), k) => [s!"{e.name} v{k} = xs[{src}];", s!"println(str_{tag}(v{k}));",
        s!"Option<{e.name}> o{k} = xs.get({src});", s!"Option<{e.name}> p{k} = fx.get({src});", s!"println(\"\{o{k}.is_some()} \{p{k}.is_some()}\");"]) ++
      [s!"xs[3] = mk_{tag}(4);", s!"xs[-1] = mk_{tag}(4);", s!"xs[FAR] = mk_{tag}(4);", "xs.remove(3);", "xs.delete(-1);", "xs.remove(FAR);", s!"dump_{tag}(xs);"]
    expect := ats.flatMap (fun (src, i) => [.exact (readText e xs i) s!"xs[{src}]",
      .exact s!"{(Bounds.get xs i).isSome} {(Bounds.get xs i).isSome}" s!"get({src})"]) ++ [dumped xs "全ての要素"] }

/-- 32ビットを超える `long` の添字（下位の32ビットだけを見ると、範囲の中になる値を含む） -/
def longIndexCase (tag : String) : ExecCase :=
  let e := elem tag
  let xs := [0, 1, 2].map e.val
  let ats : List Int := [4294967296, 4294967297, -4294967295, 2305843009213693952, 4611686018427387905, 9223372036854775807, -9223372036854775807, 1]
  { name := s!"long_index_{tag}", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ [s!"{e.name}[3] fx = [mk_{tag}(0), mk_{tag}(1), mk_{tag}(2)];",
      s!"long[{ats.length}] at = {ats};", s!"for (int n = 0; n < {ats.length}; n++) \{", "    long i = at[n];",
      s!"    if (i != 1) \{ xs[i] = mk_{tag}(4); xs.remove(i); }", s!"    {e.name} v = xs[i];", s!"    string s = str_{tag}(v);",
      s!"    Option<{e.name}> o = xs.get(i);", s!"    Option<{e.name}> p = fx.get(i);", "    println(\"{s} {o.is_some()} {p.is_some()}\");", "}", s!"dump_{tag}(xs);"]
    expect := ats.map (fun i => .exact s!"{readText e xs i} {(Bounds.get xs i).isSome} {(Bounds.get xs i).isSome}" s!"添字 {i}") ++ [dumped xs "全ての要素"] }

/-! ## スライスを置く場所と、作り方 -/

/-- `recv` で書くスライス（中身は `xs`）を、範囲の外で読み書きし、空になるまで取り出す文 -/
def drill (recv : String) (count : Nat) (get : Bool) : List String :=
  overIndices [count, 70000, -1] ([s!"long a = {recv}[i];", s!"{recv}[i] = 9;", s!"{recv}[i] += 9;", s!"{recv}.remove(i);", s!"long b = {recv}[i];"] ++
    if get then [s!"Option<long> o = {recv}.get(i);", "println(\"{a} {b} {o.is_some()}\");"] else ["println(\"{a} {b} false\");"]) ++
  [s!"for (int j = 0; j < {count + 2}; j++) \{", s!"    long p = {recv}.pop();", s!"    println(\"\{p} \{{recv}.len()}\");", "}"]

/-- `drill` の行 -/
def drilled (xs : List Int) : List Line :=
  let at_ := [(xs.length : Int), 70000, -1].map fun i => Line.exact s!"{readNum xs i} {readNum xs i} {(Bounds.get xs i).isSome}" s!"添字 {i}"
  let pops := (List.range (xs.length + 2)).foldl (init := (([] : List Line), xs.map Value.num)) fun (acc, s) _ =>
    let (v, s') := Bounds.pop .num s
    (acc ++ [.exact s!"{render (v.getD default)} {s'.length}" "popの値と長さ"], s')
  at_ ++ pops.1

/-- 場所ごとの検査の、スライスの中身 -/
def placed : List Int := [5000000001, -2, 3]

/-- `placed` のリテラル -/
def placedLit : String := toString placed

/-- スライスを置く場所 -/
def placeCases : List ExecCase :=
  let n := placed.length
  let bag := "struct Hold { long k; long[] xs; }"
  let mk := fun (name : String) (decls body : List String) => ({ name := s!"place_{name}", decls, body, expect := drilled placed } : ExecCase)
  [ mk "global" [s!"long[] g_xs = {placedLit};"] (drill "g_xs" n true),
    mk "static" [] (s!"static long[] sx = {placedLit};" :: drill "sx" n true),
    mk "field" [bag] (s!"Hold h = Hold\{k: 1, xs: {placedLit}};" :: drill "h.xs" n true),
    mk "element_field" [bag] ([s!"Hold[] hs = [Hold\{k: 1, xs: {placedLit}}];"] ++ drill "hs[0].xs" n false),
    mk "array_field" [bag] ([s!"Hold[2] hs = [Hold\{k: 1, xs: [7]}, Hold\{k: 2, xs: {placedLit}}];"] ++ drill "hs[1].xs" n false),
    mk "self" ["struct Own { long k; long[] xs; }", Elem.fn "impl Own" ([ "void drill() {" ] ++ drill "self.xs" n true ++ ["}"])]
      [s!"Own h = Own\{k: 1, xs: {placedLit}};", "h.drill();"],
    mk "param" [Elem.fn "void drill_param(long[] xs)" (drill "xs" n true)] [s!"long[] got = {placedLit};", "drill_param(got);"],
    mk "return" [s!"long[] make_placed() \{ return {placedLit}; }"] ("long[] got = make_placed();" :: drill "got" n true),
    mk "part" [] ([s!"long[] w = [8, 5000000001, -2, 3, 9];", "long[] got = w[1:4];"] ++ drill "got" n true),
    mk "from_array" [] ([s!"long[3] w = {placedLit};", "long[] got = w;"] ++ drill "got" n true),
    mk "filter" [] ([s!"long[] w = [5000000001, 100, -2, 100, 3];", "long[] got = w.filter((long x) => { return x != 100; });"] ++ drill "got" n true),
    mk "map" [] ([s!"long[] w = [5000000000, -3, 2];", "long[] got = w.map((long x) => { return x + 1; });"] ++ drill "got" n true),
    mk "no_initializer" [] (["long[] got;", "got.push(5000000001);", "got.push(-2);", "got.push(3);"] ++ drill "got" n true) ]

/-- ジェネリック関数の中の、範囲の外の読み書きと `get` -/
def genericCase (tag : String) : ExecCase :=
  let e := elem tag
  let xs := [0, 1, 2].map e.val
  { name := s!"generic_{tag}"
    decls := e.helpers ++ ["<T> T pick_at(T[] v, int i) { return v[i]; }", "<T> void put_at(T[] v, int i, T x) { v[i] = x; }",
      "<T> bool has_at(T[] v, int i) { Option<T> o = v.get(i); return o.is_some(); }"]
    body := build e "xs" [0, 1, 2] ++ overIndices ([1] ++ outside) [s!"if (i != 1) \{ put_at(xs, i, mk_{tag}(4)); }",
      s!"{e.name} v = pick_at(xs, i);", s!"string s = str_{tag}(v);", "println(\"{s} {has_at(xs, i)}\");"] ++ [s!"dump_{tag}(xs);"]
    expect := ([1] ++ outside).map (fun i => .exact s!"{readText e xs i} {(Bounds.get xs i).isSome}" s!"添字 {i}") ++ [dumped xs "全ての要素"] }

/-- ループの中の範囲の外の読み出し（範囲をまたぐ合計、`0` で止まる走査、伸び縮みしたスライス） -/
def loopCases : List ExecCase :=
  let sum := ((List.range 9).map fun (k : Nat) => readNum [4, 5, 6] ((k : Int) - 3)).foldl (· + ·) 0
  let grown := (List.range 300).map fun (k : Nat) => (k : Int) + 1000
  let shrunk := grown.take 10
  [ { name := "loop_sum", body := ["int[] xs = [4, 5, 6];", "int total = 0;", "for (int i = -3; i < 6; i++) { total += xs[i]; }", "println(\"{total}\");"]
      expect := [numLine [sum] "範囲をまたぐ合計"] },
    { name := "loop_scan", body := ["int[] xs = [4, 5, 6];", "int i = 0;", "while (xs[i] != 0) { i++; }", "println(\"{i}\");"]
      expect := [numLine [((List.range 9).find? fun (k : Nat) => readNum [4, 5, 6] k == 0).getD 9] "0が読める最初の添字"] },
    { name := "loop_grow", body := ["int[] xs = [];", "for (int i = 0; i < 300; i++) { xs.push(i + 1000); }",
        "println(\"{xs[299]} {xs[300]} {xs[511]} {xs[-1]} {xs.len()}\");", "for (int i = 0; i < 290; i++) { xs.pop(); }",
        "println(\"{xs[9]} {xs[10]} {xs[299]} {xs[300]} {xs.len()}\");"]
      expect := [numLine ([299, 300, 511, -1].map (readNum grown) ++ [300]) "伸ばした後", numLine ([9, 10, 299, 300].map (readNum shrunk) ++ [10]) "縮めた後"] } ]

/-! ## `get` の使い方 -/

/-- `get` の戻り値を、既定値、`?`、`match` で調べる。`recv` は、中身が `[7, -8, 5000000009]` の配列かスライスである -/
def getUseCase (name : String) (decls setup : List String) (recv : String) : ExecCase :=
  let xs : List Int := [7, -8, 5000000009]
  let idx : List Int := [0, 2, 3, 70000, -1]
  { name := s!"get_use_{name}", decls
    body := setup ++ overIndices idx [s!"Option<long> o = {recv}.get(i);", "long a = o.unwrap_or(-1);", "bool s = o.is_some();",
      "long m = match (o) { Option::Some(v) => v, Option::None => -2, };", "println(\"{a} {s} {m}\");"]
    expect := idx.map fun i => .exact s!"{(Bounds.get xs i).getD (-1)} {(Bounds.get xs i).isSome} {(Bounds.get xs i).getD (-2)}" s!"get({i})" }

/-- `get` のレシーバの種類 -/
def getUseCases : List ExecCase :=
  let lit := "[7, -8, 5000000009]"
  let both := "struct Both { long[3] fx; long[] xs; }"
  let value := s!"Both b = Both\{fx: {lit}, xs: {lit}};"
  [ getUseCase "slice" [] [s!"long[] xs = {lit};"] "xs", getUseCase "array" [] [s!"long[3] fx = {lit};"] "fx",
    getUseCase "global_array" [s!"long[3] g_fx = {lit};"] [] "g_fx", getUseCase "global_slice" [s!"long[] g_sl = {lit};"] [] "g_sl",
    getUseCase "field_array" [both] [value] "b.fx", getUseCase "field_slice" [both] [value] "b.xs",
    { name := "get_use_try"
      decls := ["Option<long> next_of(long[] v, int i) { long x = v.get(i)?; return Option::Some(x + 1); }"]
      body := [s!"long[] xs = {lit};"] ++ overIndices [0, 2, 3, -1] ["Option<long> o = next_of(xs, i);", "println(\"{o.is_some()} {o.unwrap_or(0)}\");"]
      expect := ([0, 2, 3, -1] : List Int).map fun i =>
        let r := (Bounds.get [7, -8, 5000000009] i).map (· + 1)
        .exact s!"{r.isSome} {r.getD 0}" s!"next_of({i})" },
    { name := "get_use_param"
      decls := ["long or_minus(long[3] v, int i) { Option<long> o = v.get(i); return o.unwrap_or(-1); }"]
      body := [s!"long[3] fx = {lit};"] ++ overIndices [2, 3, -1] ["println(\"{or_minus(fx, i)}\");"]
      expect := ([2, 3, -1] : List Int).map fun i => numLine [(Bounds.get [7, -8, 5000000009] i).getD (-1)] s!"or_minus({i})" },
    { name := "get_use_rows"
      body := ["int[3][2] m = [[1, 2, 3], [4, 5, 6]];"] ++ overIndices [1, 2, -1] ["Option<int[3]> o = m.get(i);",
        "match (o) {", "    Option::Some(r) => { println(\"{r[0]} {r[2]}\"); }", "    Option::None => { println(\"none\"); }", "}"]
      expect := ([1, 2, -1] : List Int).map fun i => match Bounds.get [[1, 2, 3], [4, 5, 6]] i with
        | some r => numLine [r.getD 0 0, r.getD 2 0] s!"m.get({i})"
        | none => .exact "none" s!"m.get({i})" } ]

/-! ## 文書の例 -/

/-- `slices.md` の「範囲外アクセスの既定挙動」の例（`0 0` と `1 0`） -/
def exampleCase : ExecCase :=
  { name := "example_struct_slice", decls := [pointDecl]
    body := ["Point[] ps = [];", "ps.push(Point { x: 1, y: 2 });", "int i = 5;", "Point p = ps[i];", "println(\"{p.x} {p.y}\");",
      "ps[i].x = 9;", "println(\"{ps.len()} {ps[i].x}\");"]
    expect := [numLine [0, 0] "範囲の外の構造体", numLine [1, 0] "書き込みの後"] }

/-- この場所の検査の全て（今の `cm` で失敗する形を除く） -/
def formCases : List ExecCase :=
  ["tiny", "uint", "long", "double"].map compoundCase ++ [fieldReadCase] ++
  fieldWrites.map (fun (n, s) => withBig (fieldWriteCase n s)) ++ [methodCase, rowWriteCase, nestedCase] ++
  ["int", "ulong", "double", "big", "num", "pair"].map literalCase ++ ["utiny", "int", "big", "trio"].map longIndexCase ++
  ["ushort", "udouble", "big", "sum"].map genericCase ++ loopCases ++ [exampleCase]

#guard (drilled [4]).map (·.text) == ["0 0 false", "0 0 false", "0 0 false", "4 0", "0 0", "0 0"]
#guard (loopCases.map fun c => c.expect.map (·.text)) == [["15"], ["3"], ["1299 0 0 0 300", "1009 0 0 0 10"]]

end CmVerify.Items.Cm.Mem04
