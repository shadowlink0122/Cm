import CmVerify.Items.Cm.Life07.Script

/-!
# CM-LIFE-07 の、右辺の式の形と、文の形を変える検査

- 右辺の式の形（`form_`）: 三項演算子、`match`、メソッド、ポインタ越しの読み出しなど、値の作り方を変える
- 文の形（`flow_`）: 分岐、ループ、再帰、`defer` の中と前後で再代入する
- 使い方（`use_`）: 再代入の後の変数を、`for-in`、`==`、組み込みメソッドで使う
- 今の `cm` で異常終了するか、他のデータを壊す検査（`odd…`）: 検査ごとに別のプログラムにする
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen
open CmVerify.Spec

/-- 書いたとおりの式の再代入（値は `vs`） -/
def put (code : String) (vs : List Nat) : Act := .set 0 (.text code (.fresh vs))

/-- 前置きの文 `setup` の後で、ローカル変数 `xs`（番号 `0`）と `ys`（番号 `1`）に操作を行う検査 -/
def formCase (name : String) (setup : List String) (acts : List Act) (extra : List String := []) (k : Kind := long) (xs : List Nat := [0, 1, 2])
    (ys : List Nat := [5, 6]) : ExecCase :=
  let c := localCase name k [("xs", xs), ("ys", ys)] acts extra
  { c with name := name, body := setup ++ c.body }

/-- 値を変えずに、長さの違う値を2回代入する操作（後ろに `push` を続ける） -/
def twice (a : String) (as : List Nat) (b : String) (bs : List Nat) : List Act :=
  [put a as, .show 0, .push 0 9, .show 0, put b bs, .show 0, .push 0 10, .show 0]

/-- 検査の宣言と前置きで使う値 -/
def a5 : String := long.arr (seq 3 5)
def b1 : String := long.arr [8]

/-- 代入先の今の要素を並べ替えるリテラルの右辺（`is` は、読む要素の位置） -/
def pick (lhs : String) (is : List Nat) : Src :=
  .text ("[" ++ ", ".intercalate (is.map fun i => s!"{lhs}[{i}]") ++ "]") (.made (fun vs => is.map (vs.getD · 0)) 0)

/-- 要素が代入先の今の要素を読む、同じ長さの配列リテラル（要素を1つ書くたびに次を読むと、値が変わる） -/
def swapCase (name : String) (k : Kind) : ExecCase :=
  localCase name k [("xs", [3, 4, 5])] [.set 0 (pick "xs" [2, 0, 1]), .show 0, .set 0 (pick "xs" [1, 0, 0]), .show 0, .push 0 6, .show 0]

/-- フィールドの今の要素を読む、短い配列リテラルと、長い配列リテラル -/
def swapField : Run :=
  play named [("h.items", [0, 1, 2])] [.set 0 (pick "h.items" [2, 0]), .show 0, .set 0 (pick "h.items" [1, 0, 0, 1]), .show 0, .push 0 6, .show 0]

/-- 右辺の式の形を変える検査 -/
def formCases : List ExecCase := [
  formCase "form_self" [] [.set 0 (.var 0), .show 0, .push 0 4, .show 0, .set 0 (.var 0), .show 0],
  formCase "form_ternary" [s!"long[] a = {a5};", s!"long[] b = {b1};", "bool t = a.len() == 5;"] (twice "t ? a : b" (seq 3 5) "t ? b : a" [8]),
  formCase "form_match" [s!"long[] a = {a5};", s!"long[] b = {b1};", "int n = b.len();"]
    (twice "match (n) { 1 => a, _ => b }" (seq 3 5) "match (n) { 5 => a, _ => b }" [8]),
  formCase "form_field" [s!"FBag a = FBag\{id: 1, items: {a5}};", s!"FBag b = FBag\{id: 2, items: {b1}};"] (twice "a.items" (seq 3 5) "b.items" [8])
    ["struct FBag { int id; long[] items; }"],
  formCase "form_element" [s!"long[][2] arr = [{b1}, {a5}];", "int i = arr[0].len();"] (twice "arr[i]" (seq 3 5) "arr[0]" [8]),
  formCase "form_row" [s!"long[][] rows = [{b1}, {a5}];", "int i = rows[0].len();"] (twice "rows[i]" (seq 3 5) "rows[0]" [8]),
  formCase "form_global" [] (twice "g_form_a" (seq 3 5) "g_form_b" [8]) [s!"long[] g_form_a = {a5};", s!"long[] g_form_b = {b1};"],
  formCase "form_deref" [s!"long[] a = {a5};", s!"long[] b = {b1};", "long[]* p = &a;", "long[]* q = &b;"] (twice "*p" (seq 3 5) "*q" [8]),
  formCase "form_method" [s!"GBag a = GBag\{items: {a5}};"] (twice "a.own()" (seq 3 5) "GBag::fresh(8, 1)" [8])
    ["struct GBag { long[] items; }", "impl GBag { long[] own() { return self.items; } static long[] fresh(int a, int n) { return make_long(a, n); } }"],
  formCase "form_interface" ["HBag b = HBag{base: 3};", "Giver m = b as Giver;"] (twice "m.give(5)" (seq 3 5) "m.give(1)" [3])
    ["interface Giver { long[] give(int n); }", "struct HBag { int base; }", "impl HBag for Giver { long[] give(int n) { return make_long(self.base, n); } }"],
  formCase "form_fnptr" ["MakeFn f = make_long;"] (twice "f(3, 5)" (seq 3 5) "f(8, 1)" [8]) ["typedef Longs = long[];", "typedef MakeFn = Longs*(int, int);"],
  formCase "form_generic" [] (twice "doubled(xs)" [0, 1, 2, 0, 1, 2] "doubled(ys)" [5, 6, 5, 6])
    ["<T> T[] doubled(T[] v) { T[] r = []; for (int i = 0; i < v.len() * 2; i++) { r.push(v[i % v.len()]); } return r; }"],
  formCase "form_union" [s!"long[] a = {a5};", "UForm u = a as UForm;"] (twice "u as long[]" (seq 3 5) "make_long(8, 1)" [8]) ["typedef UForm = long[] | string;"],
  formCase "form_copy" [s!"CBag a = CBag\{items: {a5}};"] (twice "a.clone().items" (seq 3 5) "a.items[4:]" [7]) ["#[derive(Clone)]\nstruct CBag { long[] items; }"],
  formCase "form_chain" ["long[] a = [1];"] [put "a = make_long(3, 5)" (seq 3 5), .show 0, .raw ["println(line_long(a, 5));"] [long.line (seq 3 5)]],
  -- 番号の `6`、`5`、`7` の値は、この順に小さい（`sort` の後の並びは、元の並びとも、逆順とも違う）
  formCase "form_order" ["long[] zs = make_long(5, 3);"] [.set 0 (.text "ys.reverse()" (.made List.reverse 1)), .show 0, .show 1, .set 0 (.lit []),
    put "zs.sort()" [6, 5, 7], .show 0, .raw ["println(line_long(zs, 3));"] [long.line [5, 6, 7]]],
  formCase "form_methods" [] [put "make_long(0, 8).filter(keep_long)[1:4].map(next_long)" [3, 4, 6], .show 0, .push 0 7, .show 0] long.hofDecls,
  formCase "form_struct" [s!"SBag h = SBag\{id: 1, items: {b1}};", s!"SBag j = SBag\{id: 2, items: {a5}};", "h = j;", "println(line_long(h.items, 5));",
      s!"h = SBag\{id: 3, items: {long.arr [2, 3]}};", "println(line_long(h.items, 2));", "println(\"{h.id}\");"]
    [.raw [] [long.line (seq 3 5), long.line [2, 3], "3"], .show 0] ["struct SBag { int id; long[] items; }"],
  swapCase "form_swap" long, swapCase "form_swap" named,
  -- フィールドでは、長さの変わるリテラルも、代入先の今の要素を読む
  { formCase "form_swap_field" [] [] with
    decls := named.decls ++ [s!"struct WBag \{ int id; {named.ty}[] items; long tail; }"]
    body := s!"WBag h = WBag\{id: 1, items: {named.arr [0, 1, 2]}, tail: -5000000001};" :: swapField.code ++ ["println(\"{h.id} {h.tail}\");"]
    expect := swapField.expect ++ [Line.exact "1 -5000000001"] },
  -- 実行時の値を並べたリテラル（変数は同じ長さ、フィールドは短い長さと長い長さ）
  formCase "form_values" [] [.raw ["blend_long(gen_long(3), gen_long(6));", "blend_long(gen_long(11), gen_long(0));"]
      ([(3, 6), (11, 0)].flatMap fun (a, b) => [[a, b, a], [b], [a, a, b, b]].map long.line)]
    ["struct VBag { int id; long[] items; }", Kind.fn "void blend_long(long a, long b)" [s!"long[] v = {long.arr [0, 1, 2]};", "v = [a, b, a];", "println(line_long(v, 3));",
      "VBag h = VBag{id: 1, items: [b, a]};", "h.items = [b];", "println(line_long(h.items, 1));", "h.items = [a, a, b, b];", "println(line_long(h.items, 4));"]] ]

/-- 文の形を変える検査 -/
def flowCases : List ExecCase := [
  -- 短い、長い、短い、空、長い、の順に繰り返す
  let ns := [1, 6, 2, 0, 40, 3, 0, 5]
  formCase "flow_repeat" [s!"int[8] ns = {ns.map toString};"]
    [.raw ["for (int i = 0; i < 8; i++) { xs = make_long(i, ns[i]); println(line_long(xs, ns[i])); }"] (ns.zipIdx.map fun (n, i) => long.line (seq i n)),
     put "make_long(2, 2)" [2, 3], .show 0],
  formCase "flow_repeat_push" [] [.raw ["for (int i = 1; i < 6; i++) {", "    xs = [];", "    for (int j = 0; j < i; j++) { xs.push(gen_long(i + j)); }",
    "    println(line_long(xs, i));", "}"] ((seq 1 5).map fun i => long.line (seq i i))],
  formCase "flow_cut" [] [.raw ["while (xs.len() > 0) { xs = xs[1:]; println(line_long(xs, xs.len())); }"] ((seq 1 7).map fun i => long.line (seq i (7 - i)))]
    (xs := seq 0 7),
  -- どの分岐も通らない反復では、前の中身のままになる
  formCase "flow_branch" [] [.raw ["for (int i = 0; i < 5; i++) {", "    if (i == 1) { xs = make_long(1, 4); } else if (i == 3) { xs = ys; } else if (i == 4) { xs = []; }",
    "    println(line_long(xs, xs.len()));", "}"] ([[0, 1, 2], seq 1 4, seq 1 4, [5, 6], []].map long.line)],
  formCase "flow_switch" [] [.raw ["for (int i = 0; i < 3; i++) {", "    switch (i) {", "        case(0) { xs = make_long(1, 4); }", "        case(1) { xs = ys; }",
    "        else { xs = xs[1:]; }", "    }", "    println(line_long(xs, xs.len()));", "}"] [long.line (seq 1 4), long.line [5, 6], long.line [6]]],
  formCase "flow_recursion" [] [.raw [] ([seq 4 5, seq 6 3, seq 7 2, [8]].map long.line), put "halve(make_long(0, 9))" [8], .show 0]
    ["long[] halve(long[] v) {\n    if (v.len() < 2) { return v; }\n    v = v[v.len() / 2:];\n    println(line_long(v, v.len()));\n    return halve(v);\n}"],
  formCase "flow_defer" [] [.raw ["later_long();"] [long.line [8], long.line [3, 4]], .show 0]
    ["void later_long() {\n    long[] v = make_long(8, 1);\n    defer println(line_long(v, 2));\n    println(line_long(v, 1));\n    v = make_long(3, 2);\n}"],
  formCase "flow_lambda" [] [.raw ["int*(int) f = (int n) => {", "    int[] v = [1, 2, 3, 4];", "    int[] w = [n];", "    v = v[1:];", "    int a = v.len();",
    "    v = w;", "    v.push(7);", "    return a * 100 + v.len() * 10 + v[0];", "};", "int r = f(5);", "println(\"{r}\");"] ["325"]],
  -- 別の関数が再代入するグローバル変数を、呼び出しの前後で読む
  formCase "flow_global" [] [.raw (["int n0 = g_turn.len();", "println(line_long(g_turn, 2));"] ++
      ([3, 0, 1].flatMap fun n => [s!"turn_long({n});", s!"int n{n + 1} = g_turn.len();", s!"println(line_long(g_turn, {n}));"]) ++ ["println(\"{n0} {n4} {n1} {n2}\");"])
    ([[7, 8], seq 1 3, [], [1]].map long.line ++ ["2 3 0 1"])]
    [s!"long[] g_turn = {long.arr [7, 8]};", "void turn_long(int n) { g_turn = make_long(1, n); }"],
  formCase "flow_two" [] [.set 0 (.call 3 4), .set 1 (.call 0 1), .show 0, .show 1, .set 1 (.part 0 2 none), .show 1, .show 0, .set 0 (.call 9 2), .show 0] ]

/-- 再代入の後の変数を、いろいろな式で使う検査 -/
def useCases : List ExecCase :=
  let c := long.shown
  [ formCase "use_length" [] [.set 0 (.call 3 5), .raw ["println(\"{xs.len()} {xs.size()} {xs.length()}\");"] ["5 5 5"],
      put "make_long(1, 2)" [1, 2], .raw ["println(\"{xs.len()} {xs.size()} {xs.length()}\");"] ["2 2 2"],
      .set 0 (.call 3 20), .raw ["println(\"{xs.cap() >= 20}\");"] ["true"], .set 0 (.call 3 1), .raw ["println(\"{xs.cap() >= 1}\");"] ["true"]],
    formCase "use_forin" [] [.set 0 (.call 3 5), .raw ["for (long v in xs) { println(\"{v}\"); }"] ((seq 3 5).map c), .set 0 (.var 1),
      .raw ["for (long v in xs) { println(\"{v}\"); }"] [c 5, c 6]],
    formCase "use_equal" ["long[] same = make_long(5, 2);", "long[] more = make_long(5, 3);"]
      [.set 0 (.call 5 2), .raw ["bool a = xs == same;", "bool b = xs == more;", "println(\"{a} {b}\");"] ["true false"], .set 0 (.lit []),
       .raw ["long[] none = [];", "bool e = xs == none;", "bool f = xs == same;", "println(\"{e} {f}\");"] ["true false"]],
    formCase "use_ends" [] [.set 0 (.call 3 5), .raw ["println(\"{xs.first()} {xs.last()}\");"] [s!"{c 3} {c 7}"], .set 0 (.part 0 1 (some 3)),
      .raw ["println(\"{xs.first()} {xs.last()}\");"] [s!"{c 4} {c 5}"], .set 0 (.var 1), .raw [s!"println(\"\{xs.indexOf({c 6})} \{xs.indexOf({c 2})} \{xs.includes({c 1})}\");"] ["1 -1 false"]] ]

/-! ## 今の `cm` で異常終了するか、他のデータを壊す検査 -/

/-- 前の容量より長い配列リテラル（今の `cm` は、ヒープの領域の外へ書く）と、空の初期化子の静的な記憶域の変数への配列リテラル -/
def oddLiterals : List ExecCase :=
  let lits : List Act := [.set 0 (.lit [5, 6, 7]), .show 0]
  [ localCase "odd_beyond" long [("xs", [0])] lits,
    { name := "odd_global_empty", decls := int.decls ++ ["int[] g_odd = [];"], body := (play int [("g_odd", [])] lits).code, expect := (play int [("g_odd", [])] lits).expect },
    { name := "odd_static_empty", decls := int.decls, body := "static int[] xs = [];" :: (play int [("xs", [])] lits).code, expect := (play int [("xs", [])] lits).expect } ]

/-- 入れ子のスライスへ、行を並べた配列リテラルを代入する検査と、行を置き換える検査 -/
def oddRows : List ExecCase :=
  let k := list
  let rows := [s!"int[] p = {k.lit 4};", s!"int[] q = {k.lit 5};"]
  let bag := "struct RBag { int id; int[][] items; }"
  let one := fun (name : String) (extra setup : List String) (vars : List (String × List Nat)) (acts : List Act) =>
    let r := play k vars acts
    { name, decls := k.decls ++ extra, body := setup ++ r.code, expect := r.expect : ExecCase }
  let h := s!"RBag h = RBag\{id: 1, items: {k.arr [0, 1]}};"
  let xs := declare k "xs" [0, 1]
  let replaced := (Reassign.changed [0, 1] (.write 0 5)).getD []
  [ one "odd_rows_literal" [] [xs] [("xs", [0, 1])] [.set 0 (.lit [4, 5]), .show 0],
    one "odd_rows_field_literal" [bag] [h] [("h.items", [0, 1])] [.set 0 (.lit [4, 5]), .show 0],
    one "odd_row_call" [] (rows ++ [xs]) [("xs", [0, 1])] [.raw ["xs[0] = q;", "println(line_list(xs, 2));"] [k.line replaced]],
    one "odd_row_literal" [] [xs] [("xs", [0, 1])] [.write 0 0 5, .show 0] ]

/-- インターフェース値の配列リテラルを、フィールドへ代入する検査（要素は、2番目から読む） -/
def oddInterface : ExecCase :=
  { name := "odd_field_speak", decls := speak.decls ++ ["struct SpeakBag { int id; Speak[] items; }"]
    body := [s!"SpeakBag h = SpeakBag\{id: 1, items: {speak.arr [0]}};", s!"h.items = {speak.arr [1, 2]};", "println(\"{h.items.len()}\");",
      "println(show_speak(h.items[1]));"]
    expect := ["2", speak.shown 2].map (Line.exact ·) }

/-- 1件ずつ別のプログラムにする検査 -/
def oddCases : List ExecCase := oddLiterals ++ oddRows ++ [oddInterface]

end CmVerify.Items.Cm.Life07
