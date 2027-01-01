import CmVerify.Items.Cm.Life08.Functions

/-!
# CM-LIFE-08 の、初期化子の式の検査と、チュートリアルの例と、使い方の例

初期化子の式を変えて、最初の呼び出しではその値から始まり、2回目からは前の値から始まることを確かめる。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-! ## 初期化子の式 -/

/-- 初期化子の式の検査（`value` は式の値。3回呼んで、`d` ずつ足した値を出力する） -/
def initCase (name ty expr : String) (value : Int) (decls : List String := []) : ExecCase :=
  seqCase s!"init_{name}" (decls ++ [s!"{ty} init_{name}({ty} d) \{ static {ty} s = {expr}; s = s + d; return s; }"]) (callOf s!"init_{name}") (acc value) [0, 1, 20]

/-- 実引数によって初期化子の値が変わる検査（最初の呼び出しのときの値だけが使われる） -/
def onceCase (name : String) (decls : List String) (value : Int → Int) : ExecCase :=
  seqCase s!"once_{name}" decls (callOf s!"once_{name}") (fun a => .decl (value a) fun s => (s + 1, toString (s + 1))) [6, 50, -3]

/-- 呼び出しの間に、別の値でヒープとスタックを使う関数（初期化子が作った値の領域が、次の呼び出しまで残ることを確かめるために挟む） -/
def litterDecl : String := "int g_litter = 0;\nvoid litter(int n) { int[64] pad; string r = \"\"; for (int i = 0; i < n; i++) { pad[i] = i * 7919; r = r + \"{i}J\"; } int t = r.len() as int; for (int i = 0; i < n; i++) { t = t + pad[i]; } g_litter = t; }"

/-- 検査の文の間に、`litter` の呼び出しを挟む -/
def littered (c : ExecCase) : ExecCase := { c with decls := litterDecl :: c.decls, body := c.body.intersperse "litter(40);" }

/-- 文字列を作る式と、インターフェースとユニオンと浮動小数への変換を、初期化子に書いた検査（最初の呼び出しの実引数だけが使われる） -/
def convertCases : List ExecCase := [
  seqCase "init_concat" ["string init_concat(string t) { static string s = \"x\" + t; s = s + \".\"; return s; }"] (fun t => s!"init_concat(\"{t}\")")
    (fun t => .decl ("x" ++ t) fun s => (s ++ ".", s ++ ".")) ["ab", "c", "日本", ""],
  seqCase "init_interpolation" ["string init_interpolation(int k) { static string s = \"<{k}>\"; string r = s; if (k == 0) { s = \"\"; } return r; }"] (fun (k : Int) => s!"init_interpolation({k})")
    (fun k => .decl s!"<{k}>" fun s => (if k == 0 then "" else s, s)) [-2000000000, 5, 60, 0, 7],
  seqCase "init_text_field" ["struct Label { int n; string a; string b; }", "string init_text_field(string t) { static Label s = Label{n: 3, a: t + \"!\", b: \"({t})\"}; s.n = s.n + 1; return \"{s.n} \" + s.a + \" \" + s.b; }"]
    (fun t => s!"init_text_field(\"{t}\")") (fun t => .decl (3, t ++ "!", s!"({t})") fun ((n, a, b) : Int × String × String) => ((n + 1, a, b), s!"{n + 1} {a} {b}")) ["ab", "c", ""],
  seqCase "init_text_element" ["string init_text_element(string t) { static string[3] s = [t + \"a\", \"{t}-{t}\", t]; string r = s[0] + \" \" + s[1] + \" \" + s[2]; s[1] = s[1] + t; return r; }"] (fun t => s!"init_text_element(\"{t}\")")
    (fun t => .decl (t ++ "a", s!"{t}-{t}", t) fun ((a, b, c) : String × String × String) => ((a, b ++ t, c), s!"{a} {b} {c}")) ["ef", "g", "hi", ""],
  -- 構造体の値からインターフェースへの変換（変換した値は、次の呼び出しでも同じ領域にある）
  seqCase "init_upcast" ["interface Riser { long level(); void up(); }", "struct Tide { long low; long high; }", "impl Tide for Riser { long level() { return self.high - self.low; } void up() { self.high = self.high + (1 as long); } }",
      "string init_upcast(long n) { static Riser s = Tide{low: 7, high: n}; s.up(); return \"{s.level()}\"; }"] (fun (n : Int) => s!"init_upcast({n})")
    (fun n => .decl n fun s => (s + 1, toString (s + 1 - 7))) [5000000001, 7, 8],
  seqCase "init_to_union" ["typedef Cargo = int | string;", "string init_to_union(int n) { static Cargo s = n; if (s is int) { int v = s as int; s = v + 1; return \"int {v}\"; } return \"string\"; }"] (fun (n : Int) => s!"init_to_union({n})")
    (fun n => .decl n fun s => (s + 1, s!"int {s}")) [-2000000000, 50, 7],
  seqCase "init_to_double" ["long init_to_double(int n) { static double s = n; s = s + 0.5; return (s * 4.0) as long; }"] (callOf "init_to_double")
    (fun n => .decl (n * 4) fun q => (q + 2, toString (q + 2))) [-16777217, 30, 7] ]

def initCases : List ExecCase := convertCases.map littered ++ [
  initCase "literal" "int" "-2000000000" (-2000000000), initCase "hex" "int" "0x7FFFFF00" 0x7FFFFF00, initCase "long" "long" "9000000000000000000" 9000000000000000000,
  initCase "const" "int" "K_BASE" 4001 ["const int K_BASE = 4001;"],
  initCase "const_expr" "int" "(K_UNIT * 3 + 1) % 100" 1 ["const int K_UNIT = 400;"],
  initCase "long_const" "long" "K_WIDE + K_WIDE" 10000000002 ["const long K_WIDE = 5000000001;"],
  initCase "cast" "int" "(300 as utiny) as int" 44, initCase "bool_cast" "int" "(3 < 4) as int" 1, initCase "char_cast" "int" "'z' as int" 122,
  initCase "ternary" "int" "K_PICK > 3 ? 10 : 20" 10 ["const int K_PICK = 5;"],
  initCase "sizeof" "int" "sizeof(long) as int" 8,
  initCase "element" "int" "g_table[2]" 700 ["int[3] g_table = [5, 60, 700];"],
  initCase "field" "long" "g_conf.high" 5000000003 ["struct Conf { int low; long high; }", "Conf g_conf = Conf{low: 1, high: 5000000003};"],
  initCase "length" "int" "\"abcd\".len() as int" 4,
  initCase "call" "int" "init_seed()" 77 ["int init_seed() { return 77; }"],
  -- 初期化子の中の、同じ名前の参照は、グローバル変数を指す
  initCase "same_name" "int" "g_origin + 1" 31 ["int g_origin = 30;"] |> fun c =>
    { c with decls := ["int g_origin = 30;", "int init_same_name(int d) { static int g_origin = g_origin + 1; g_origin = g_origin + d; return g_origin; }"] },
  -- 別の `static` 変数の、宣言のときの値
  seqCase "init_other_static" ["int init_other(int d) { static int a = 10; a = a + d; static int b = a * 100; b = b + 1; return b; }"] (callOf "init_other")
    (fun d => .decl (10, (10 + d) * 100) fun ((a, b) : Int × Int) => ((a + d, b + 1), toString (b + 1))) [5, 9, 1],
  -- 仮引数、グローバル変数、ローカル変数、関数の呼び出しは、最初の呼び出しのときの値になる
  onceCase "parameter" ["int once_parameter(int k) { static int s = k; s = s + 1; return s; }"] id,
  onceCase "expression" ["int once_expression(int k) { int t = k * 2; static int s = t + k * 100; s = s + 1; return s; }"] fun k => k * 102,
  onceCase "global" ["int g_now = 1;", "int once_read() { static int s = g_now; s = s + 1; return s; }", "int once_global(int k) { g_now = k; return once_read(); }"] id,
  onceCase "call" ["int once_square(int v) { return v * v; }", "int once_call(int k) { static int s = once_square(k) - 1; s = s + 1; return s; }"] fun k => k * k - 1,
  onceCase "moved" ["int once_moved(int k) { int x = k + 5; static int s = move x; s = s + 1; return s; }"] (· + 5),
  onceCase "condition" ["int once_condition(int k) { static int s = k > 10 ? 1000 : 2000; s = s + 1; return s; }"] fun k => if k > 10 then 1000 else 2000,
  onceCase "match" ["int once_match(int k) { static int s = match (k) { 6 => 60, 50 => 500, _ => 0 }; s = s + 1; return s; }"] fun k => if k == 6 then 60 else if k == 50 then 500 else 0,
  -- 初期化子が呼び出す関数も `static` 変数を持つ（その関数の変数は、初期化のときの1回だけ進む）
  { name := "init_nested_static", decls := ["int nx_id() { static int n = 0; n = n + 1; return n; }", "int nx_first() { static int me = nx_id(); return me; }", "int nx_second() { static int me = nx_id() * 10; return me; }"]
    body := ["println(\"{nx_first()}\");", "println(\"{nx_second()}\");", "println(\"{nx_first()}\");", "println(\"{nx_id()}\");", "println(\"{nx_second()}\");", "println(\"{nx_id()}\");"]
    expect := exacts ["1", "20", "1", "3", "20", "4"] } ]

/-! ## 使い方の例 -/

/-- フィボナッチ数列 -/
def fib (n : Nat) : Nat := ((List.range n).foldl (fun (a, b) _ => (b, a + b)) (0, 1)).1

/-- xorshift の1歩 -/
def xorshift (s : BitVec 64) : BitVec 64 :=
  let a := s ^^^ (s <<< 13)
  let b := a ^^^ (a >>> 7)
  b ^^^ (b <<< 17)

def usageCases : List ExecCase := [
  -- チュートリアルの「static変数」の例（問題2の解答例も同じ）
  { name := "example_counter", decls := ["void counter() {\n    static int count = 0;\n    count++;\n    println(\"Count: {count}\");\n}"], body := ["counter();", "counter();", "counter();"]
    expect := exacts (Static.run (Static.always 0 fun (n : Int) (_ : Unit) => (n + 1, s!"Count: {n + 1}")) [(), (), ()]) },
  seqCase "use_memo" ["long us_fib(int n) { static long[91] memo; if (n < 2) { return n as long; } if (memo[n] != 0) { return memo[n]; } long v = us_fib(n - 1) + us_fib(n - 2); memo[n] = v; return v; }"] (callOf "us_fib")
    (Static.always () fun _ n => ((), toString (fib n.toNat))) [50, 90, 3, 89, 1],
  seqCase "use_random" ["ulong us_rand() { static ulong s = 88172645463325252; s = s ^ (s << 13); s = s ^ (s >> 7); s = s ^ (s << 17); return s; }"] (fun (_ : Unit) => hole "us_rand()")
    (Static.always (88172645463325252#64) fun s _ => (xorshift s, toString (xorshift s).toNat)) [(), (), (), ()],
  seqCase "use_first_time" ["bool us_first() { static bool done = false; if (done) { return false; } done = true; return true; }"] (fun (_ : Unit) => hole "us_first()")
    (Static.always false fun s _ => (true, toString (!s))) [(), (), ()],
  seqCase "use_state" ["enum Light { Red, Green, Yellow }",
      "string us_light() { static Light now = Light::Red; string r = match (now) { Light::Red => \"red\", Light::Green => \"green\", Light::Yellow => \"yellow\" }; match (now) { Light::Red => { now = Light::Green; } Light::Green => { now = Light::Yellow; } Light::Yellow => { now = Light::Red; } } return r; }"]
    (fun (_ : Unit) => "us_light()") (Static.always (0 : Nat) fun s _ => ((s + 1) % 3, ["red", "green", "yellow"].getD s "")) (List.replicate 5 ()),
  -- 最後の4個の値の合計（要素の配列と、書く位置を持つ）
  seqCase "use_window" ["int us_window(int v) { static int[4] ring = [0, 0, 0, 0]; static int at = 0; ring[at] = v; at = (at + 1) % 4; return ring[0] + ring[1] + ring[2] + ring[3]; }"] (callOf "us_window")
    (Static.always ([] : List Int) fun s v => let w := (v :: s).take 4; (w, toString (w.foldl (· + ·) 0))) [1, 20, 300, 4000, 50000, 600000],
  seqCase "use_maximum" ["long us_max(long v) { static long best = -9000000000 as long; if (v > best) { best = v; } return best; }"] (callOf "us_max")
    (Static.always (-9000000000) fun s v => (max s v, toString (max s v))) [-8000000000, -8500000000, 5, 4, 6000000000, 0],
  -- 関数ポインタを持つ変数
  seqCase "use_handler" ["int hd_add(int v) { return v + 1; }", "int hd_mul(int v) { return v * 100; }", "int us_handler(int v) { static int*(int) f = hd_add; int r = f(v); if (v == 5) { f = hd_mul; } return r; }"] (callOf "us_handler")
    (Static.always false fun s v => (s || v == 5, toString (if s then v * 100 else v + 1))) [1, 5, 6, 5, 7],
  -- デストラクタを持つ構造体（関数を抜けても破棄されない）
  { seqCase "use_resource" ["int g_released = 0;", "struct Handle { int id; }", "impl Handle { ~self() { g_released = g_released + 1; } void bump(int d) { self.id = self.id + d; } }",
        "int us_resource(int d) { static Handle h = Handle{id: 40}; h.bump(d); return h.id; }"] (callOf "us_resource") (acc 40) [1, 2, 30] with
    body := [1, 2, 30].map (fun (a : Nat) => out (hole s!"us_resource({a})")) ++ [out (hole "g_released")], expect := exacts ["41", "43", "73", "0"] },
  -- 大きい配列
  seqCase "use_large_array" ["long us_large(int i) { static long[3000] a; a[i] = a[i] + (i as long) + (1 as long); long t = 0; for (int k = 0; k < 3000; k++) { t = t + a[k] * ((k % 7) as long + (1 as long)); } return t; }"] (callOf "us_large")
    (Static.always 0 fun s i => let v := s + (i + 1) * (i % 7 + 1); (v, toString v)) [2999, 0, 2999, 1500],
  -- スライスのフィールドを持つ構造体（構造体リテラルで初期化する）
  seqCase "use_log" ["struct Trail { int n; string[] names; }", "string us_log(string t) { static Trail g = Trail{n: 0, names: []}; g.n = g.n + 1; g.names.push(t); string r = \"{g.n} {g.names.len()}\"; for (int i = 0; i < g.names.len() as int; i++) { string x = g.names[i]; r = r + \" \" + x; } return r; }"]
    (fun (t : String) => s!"us_log(\"{t}\")") (Static.always ([] : List String) fun s t => let v := s ++ [t]; (v, " ".intercalate (toString v.length :: toString v.length :: v))) ["a", "bb", "c", "dd", "e", "f"] ]

end CmVerify.Items.Cm.Life08
