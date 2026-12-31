import CmVerify.Items.Cm.Call05.Rejects

/-!
# CM-CALL-05 の、グローバル変数と型の名前を使うラムダの検査

`docs/design/CANONICAL_SPEC.md` の10.21節の、キャプチャになる名前と、ならない名前の区別を確かめる。

- `undecided_global_`: グローバル変数を使うラムダを、関数ポインタの値として持ち出す
  - 10.21節は、グローバル変数の扱いを確定していない（今はキャプチャになり、しない規則へ変える提案がある）
  - キャプチャになるなら拒否し、ならないならグローバル変数の値を使って計算するのが正しいので、そのどちらかになることを確かめる
- `uncaptured_`: キャプチャにならない名前（名前空間とモジュールの名前で修飾した変数と、型の名前）を使うラムダを、持ち出すか、その場で使う
-/

namespace CmVerify.Items.Cm.Call05

/-! ## グローバル変数を使うラムダの持ち出し -/

/--
グローバル変数を使うラムダを、持ち出す検査。

- `use x` は、持ち出したラムダを、実引数 `x` で呼び出す式である
- 1回目の呼び出しの後で、`g_added` を `70005` から `80005` に変える（受理するなら、名前付き関数と同じに、呼び出した時点の値を読む）
- 今の `cm` が受理する形は、呼び出す側が渡していない引数を読むので、値を大きくして、レジスタに残った値と偶然に一致しないようにする
-/
def globalCase (name : String) (decls prepare : List String) (use : Nat → String) (first second : Nat) (diags : List String := anyDiag) : ExecCase :=
  { ExecCase.undecided ("global_" ++ name) (["typedef Way = int*(int);", "int g_added = 70005;"] ++ decls)
      (prepare ++ [s!"int a = {use 1};", "g_added = 80005;", s!"int b = {use 2};", "println(\"{a} {b}\");"]) [.exact s!"{first} {second}"] with ending := .rejectOr diags }

/-- グローバル変数を使うラムダを持ち出す場所（宣言の初期化子、デフォルト引数の値、引数渡し、`return`、代入） -/
def globalCases : List ExecCase :=
  let added := "(int x) => x + g_added"
  let call := fun f => fun (n : Nat) => s!"{f}({n})"
  let large := fun (n : Nat) => s!"g_slot({n}0001)"
  let defaulted := fn s!"int fn_default(int v, int*(int) way = {added})" ["return way(v);"]
  [ -- 宣言の初期化子
    globalCase "variable" [s!"Way g_slot = {added};"] [] (call "g_slot") 70006 80007,
    globalCase "const" [s!"const Way G_SLOT = {added};"] [] (call "G_SLOT") 70006 80007,
    globalCase "union" ["typedef Either = int*(int) | int;", s!"Either g_either = {added};"] ["Way f = g_either as Way;"] (call "f") 70006 80007,
    globalCase "namespace" ["\n".intercalate (braces "namespace ns_slot" [s!"Way slot = {added};"])] ["Way f = ns_slot::slot;"] (call "f") 70006 80007,
    globalCase "field" ["struct Keeper { int*(int) cb; int z; }", s!"Keeper g_kept = Keeper\{cb: {added}, z: 1};"] [] (call "(g_kept.cb)") 70006 80007,
    globalCase "element" [s!"Way[2] g_row = [{added}, (int x) => x];"] ["Way f = g_row[0];"] (call "f") 70006 80007,
    globalCase "static" [] [s!"static int*(int) kept = {added};"] (call "kept") 70006 80007,
    -- 定数を使うラムダ（`macro` の定数は本体に埋め込まれ、渡されないのは実引数の方なので、実引数も大きくする）
    globalCase "of_const" ["const int G_STEP = 70005;", "Way g_slot = (int x) => x + G_STEP;"] [] large 80006 90006,
    globalCase "of_macro" ["macro int G_STEP = 70005;", "Way g_slot = (int x) => x + G_STEP;"] [] large 80006 90006,
    -- デフォルト引数の値（`default_unused` は、実引数を渡して、デフォルト値を使わない形）
    globalCase "default" [defaulted] [] (call "fn_default") 70006 80007,
    globalCase "default_unused" [defaulted] [] (fun n => s!"fn_default({n}, (int x) => x * 9)") 9 18,
    globalCase "default_middle" [fn s!"int fn_default(int v, int*(int) way = {added}, int w = 3)" ["return way(v) * 2 + w;"]] [] (call "fn_default") 140015 160017,
    globalCase "default_generic" [fn s!"<T> int fn_default(T v, int*(int) way = {added})" ["T w = v;", "return way(1);"]] ["string s = \"a\";"]
      (fun n => if n == 1 then "fn_default(5000000000)" else "fn_default(s)") 70006 80006,
    globalCase "default_method" ["struct Tool { int k; }", "\n".intercalate (braces "impl Tool" (braces s!"int take(int v, int*(int) way = {added})" ["return way(v) + self.k;"]))]
      ["Tool m = Tool{k: 10};"] (call "m.take") 70016 80017,
    -- 引数渡し、`return`、代入（前の2つは、チュートリアルが診断の文面を書いている）
    globalCase "passed" [fn "int fn_apply(int*(int) way, int v)" ["return way(v);"]] [] (fun n => s!"fn_apply({added}, {n})") 70006 80007 [passText 1 "fn_apply"],
    globalCase "returned" [fn "int*(int) fn_make()" [s!"return {added};"]] ["int*(int) f = fn_make();"] (call "f") 70006 80007 [returnText],
    globalCase "assigned" ["Way g_slot = (int x) => x;"] [s!"g_slot = {added};"] (call "g_slot") 70006 80007 ]

/-! ## キャプチャにならない名前を使うラムダ -/

/-- 名前空間の変数と型の名前を使うラムダを、関数の戻り値にして持ち出す検査 -/
def uncapturedCases : List ExecCase := [
  -- 名前空間の変数は、直接読み書きする
  plain "uncaptured_namespace_outside" ["int*(int) f = fn_outside();", "int a = f(1);", "int b = f(10);", "println(\"{a} {b} {ns_out::base}\");", "ns_out::base = 40;", "int c = f(2);", "println(\"{c} {ns_out::base}\");"] ["1006 1016 16", "1042 42"]
    ["namespace ns_out {\n    int base = 5;\n    const int STEP = 1000;\n}",
      fn "int*(int) fn_outside()" (["return (int x) => {"] ++ indent ["ns_out::base = ns_out::base + x;", "return ns_out::base + ns_out::STEP;"] ++ ["};"])],
  plain "uncaptured_namespace_inside" ["Way7 f = ns_in::add;", "Way7 h = ns_in::make();", "int a = f(1);", "int b = h(1);", "println(\"{a} {b}\");", "ns_in::base = 40;", "int c = f(1);", "int d = h(2);", "println(\"{c} {d} {ns_in::base}\");"] ["6 1006", "41 1042 42"]
    ["typedef Way7 = int*(int);", "\n".intercalate (braces "namespace ns_in" (["int base = 5;", "const int STEP = 1000;", "Way7 add = (int x) => x + base;"] ++
      braces "Way7 make()" ["return (int x) => { base = base + x; return base + STEP; };"]))],
  -- 型の名前（宣言、リテラル、enumの変種、静的メソッド、キャスト、`sizeof`）
  plain "uncaptured_types" ["int*(int) f = fn_typed();", "int a = f(4);", "int b = f(5);", "println(\"{a} {b}\");"] ["41 4 8 4 70000", "51 5 10 5 70000", "8 8"]
    ["struct Mark { int x; int y; }", "\n".intercalate (braces "impl Mark" (braces "self(int x, int y)" ["self.x = x;", "self.y = y;"] ++ braces "static int twice(int v)" ["return v * 2;"])),
      "enum Level { Low = 3, High = 70000 }", "enum Form { Dot(int), Gone }",
      fn "int*(int) fn_typed()" (["return (int v) => {"] ++ indent (["Mark p(v, 1);", "Mark q = Mark{x: 2, y: v};", "Form s = Form::Dot(v);", "int r = 0;"] ++ braces "match (s)" ["Form::Dot(n) => { r = n; },", "Form::Gone => { r = -1; }"] ++
        ["println(\"{p.x}{p.y} {q.y} {Mark::twice(v)} {r} {Level::High as int}\");", "return sizeof(Mark) as int;"]) ++ ["};"])] ]

/-- 取り込んだモジュールの名前で修飾した変数を使うラムダを、関数の戻り値にして持ち出す検査（モジュールの変数も、直接読む） -/
def moduleCases : List ExecCase := [
  { plain "uncaptured_module" ["double*(double) f = fn_scaled();", "long a = (f(2.0) * 1000000.0) as long;", "long b = (f(-3.0) * 1000000.0) as long;", "println(\"{a} {b}\");"] ["6283185 -9424777"]
      [fn "double*(double) fn_scaled()" ["return (double x) => x * math::PI;"]] with imports := ["native::math"] } ]

/-- 1つの引数を受け取るコンストラクタを持つ構造体 -/
def mark : List String := ["struct Mark { int x; int y; }", "\n".intercalate (braces "impl Mark" (braces "self(int v)" ["self.x = v;", "self.y = v + 1;"]))]

/-- 式の形のコンストラクタ（`Mark(v)`）を使うラムダの検査（構造体の名前は、キャプチャにならない） -/
def constructorCases : List ExecCase :=
  let body := "Mark p = Mark(v); return p.x * 10 + p.y;"
  let way := "(int v) => { " ++ body ++ " }"
  [ plain "uncaptured_constructor_called" [s!"const int*(int) f = {way};", "println(\"{f(4)}\");"] ["45"] mark,
    plain "uncaptured_constructor_captured" ["int k = 100;", "const int*(int) f = (int v) => { Mark p = Mark(v); return p.x * 10 + p.y + k; };", "println(\"{f(4)}\");", "k = 200;", "println(\"{f(5)}\");"] ["145", "256"] mark,
    plain "uncaptured_constructor_value" ["const Mark*(int) f = (int v) => { Mark p = Mark(v); return p; };", "Mark q = f(4);", "println(\"{q.x} {q.y}\");"] ["4 5"] mark,
    plain "uncaptured_constructor_mapped" ["int[] xs = [1, 2, 3];", s!"int[] ys = xs.map({way});", "println(\"{ys[0]} {ys[1]} {ys[2]}\");"] ["12 23 34"] mark,
    plain "uncaptured_constructor_passed" [s!"int r = fn_apply({way}, 4);", "println(\"{r}\");"] ["45"] (mark ++ [fn "int fn_apply(int*(int) way, int v)" ["return way(v);"]]),
    plain "uncaptured_constructor_returned" ["int*(int) f = fn_make();", "println(\"{f(4)}\");"] ["45"] (mark ++ [fn "int*(int) fn_make()" [s!"return {way};"]]) ]

end CmVerify.Items.Cm.Call05
