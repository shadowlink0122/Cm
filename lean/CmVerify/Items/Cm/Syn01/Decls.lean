import CmVerify.Items.Cm.Syn01.Types

/-!
# CM-SYN-01 の宣言の別の書き方

- `var_`: `auto` の別名の `var`
- `modifier_`: 関数の前に書く `static`、`inline`、`constexpr`、`export`
- `attribute_declaration_`、`port_`: 宣言の前に書く属性（`docs/architecture/pipeline/attributes.md`）
- `namespace_`: 基本の型の名前を付けた名前空間
- `enum_`、`declarator_`: 文字の値を持つenumと、宣言と一緒に変数を書く構造体とenum
- `literal_`: 小数のリテラル型
- `module_`、`export_`、`use_`: モジュールの名前、`export` の一覧、中身の無い `use`
- `operator_`: 演算子の戻り値の型の、別の書き方
- `reject_`: 文法は読むが、まだ使えない書き方
-/

namespace CmVerify.Items.Cm.Syn01

def varCases : List ExecCase :=
  let c := case "var"
  [ c "int" [] ["var x = 42;", "x = x + 1;", show1 "{x} {sizeof(x)}"] [("43 4", "`var x = 42;` は `int`")],
    c "string" [] ["var s = \"Cm\";", "s = s + \"!\";", show1 "{s} {s.len()}"] [("Cm! 3", "`var s = \"Cm\";` は `string`")],
    c "double" [] ["var d = 1.5;", "d = d * 2.0;", show1 "{d} {sizeof(d)}"] [("3 8", "`var d = 1.5;` は `double`")],
    c "bool" [] ["var b = 2 > 1;", show1 "{b} {!b}"] [("true false", "`var b = 2 > 1;` は `bool`")],
    c "char" [] ["var k = 'k';", show1 "{k} {k as int}"] [("k 107", "`var k = 'k';` は `char`")],
    c "long" [] ["long a = 4294967301;", "var b = a;", "b = b + 1;", show1 "{b} {sizeof(b)}"] [("4294967302 8", "`long` の値で初期化した `var`")],
    c "struct" ["struct Spot { int x; int y; }"] ["var p = Spot{x: 1, y: 2};", "p.y = 7;", show1 "{p.x} {p.y}"] [("1 7", "構造体のリテラルで初期化した `var`")],
    c "array" [] ["int[3] a = [5, 6, 7];", "var b = a;", "b[1] = 9;", show1 "{a[1]} {b[1]} {b.len()}"] [("6 9 3", "固定長配列で初期化した `var`（複製になる）")],
    c "pointer" [] ["int x = 5;", "var p = &x;", "*p = 7;", show1 "{x}"] [("7", "ポインタで初期化した `var`")],
    c "lambda" [] ["var f = (int n) => n * 2;", show1 "{f(21)}"] [("42", "ラムダで初期化した `var`")],
    c "call" ["long big_value() { return 4294967301; }"] ["var v = big_value();", show1 "{v}"] [("4294967301", "関数の戻り値で初期化した `var`")],
    c "for" [] ["int total = 0;", "for (var i = 0; i < 5; i++) { total = total + i; }", show1 "{total}"] [("10", "`for (var i = 0; …)`")],
    c "for_in" [] ["int[3] a = [5, 6, 7];", "int total = 0;", "for (var v in a) { total = total + v; }", show1 "{total}"] [("18", "`for (var v in a)`")],
    c "global_int" ["var shared_total = 7;"] ["shared_total = shared_total + 1;", show1 "{shared_total}"] [("8", "`int` のグローバル変数の `var`")],
    c "global_long" ["var shared_size = 4294967301;"] [show1 "{shared_size}"] [("4294967301", "`long` のグローバル変数の `var`")],
    c "global_bool" ["var shared_flag = true;"] [show1 "{shared_flag}"] [("true", "`bool` のグローバル変数の `var`")],
    c "global_char" ["var shared_mark = 'k';"] [show1 "{shared_mark}"] [("k", "`char` のグローバル変数の `var`")],
    c "global_double" ["var shared_rate = 1.5;"] [show1 "{shared_rate}"] [("1.5", "`double` のグローバル変数の `var`")],
    c "global_string" ["var shared_name = \"ab\";"] [show1 "{shared_name}"] [("ab", "`string` のグローバル変数の `var`")],
    c "global_auto" ["auto shared_auto = 4294967301;"] [show1 "{shared_auto}"] [("4294967301", "`long` のグローバル変数の `auto`")],
    c "global_const" ["const auto SHARED_LIMIT = 4294967301;"] [show1 "{SHARED_LIMIT}"] [("4294967301", "`long` のグローバルの `const auto`")],
    c "global_const_size" ["const auto SHARED_COUNT = 3;"] ["int[SHARED_COUNT] a;", show1 "{a.len()}"] [("3", "`const auto` の値を、配列の大きさに使う")] ]

/-- 関数の前に書く語（名前、語） -/
def modifiers : List (String × String) := [("static", "static"), ("inline", "inline"), ("static_inline", "static inline"), ("export_static", "export static"), ("export_inline", "export inline"), ("export_static_inline", "export static inline")]

def modifierCases : List ExecCase :=
  (modifiers.flatMap fun (n, m) => [
    case "modifier" s!"{n}_call" [s!"{m} int cube_{n}(int v) \{ return v * v * v; }"] [show1 ("{cube_" ++ n ++ "(3)} {cube_" ++ n ++ "(-2)}")] [("27 -8", s!"`{m}` の関数")],
    case "modifier" s!"{n}_recursive" [s!"{m} long power_{n}(long b, int e) \{ if (e == 0) \{ return 1 as long; } return b * power_{n}(b, e - 1); }"] [show1 ("{power_" ++ n ++ "(3 as long, 30)}")] [("205891132094649", s!"自分を呼ぶ `{m}` の関数")],
    case "modifier" s!"{n}_pointer" [s!"{m} int half_{n}(int v) \{ return v / 2; }"] [s!"int*(int) f = half_{n};", show1 "{f(9)}"] [("4", s!"関数ポインタにした `{m}` の関数")],
    case "modifier" s!"{n}_struct" [s!"struct Spot_{n} \{ int x; string s; }", s!"{m} Spot_{n} make_{n}(int x, string s) \{ return Spot_{n}\{x: x, s: s}; }"] [s!"Spot_{n} p = make_{n}(5, \"ab\");", show1 "{p.x} {p.s}"] [("5 ab", s!"構造体を返す `{m}` の関数")],
    case "modifier" s!"{n}_generic" [s!"{m} <T> T second_{n}(T a, T b) \{ return b; }"] [show1 ("{second_" ++ n ++ "(5, 7)} {second_" ++ n ++ "(\"ab\", \"cd\")}" |>.replace "\"" "\\\"" |>.replace "second_" "second_")] [("7 cd", s!"`{m}` のジェネリック関数")] ]) ++ [
    case "modifier" "static_calls" ["static int count_calls() { static int calls = 0; calls = calls + 1; return calls; }"] ["count_calls();", "count_calls();", show1 "{count_calls()}"] [("3", "`static` の関数の中の `static` 変数")],
    case "modifier" "inline_effect" ["int shared_log = 0;", "inline int note_value(int v) { shared_log = shared_log * 10 + v; return v; }"] ["int t = note_value(1);", "t = t + note_value(2);", "t = t + note_value(3);", show1 "{t} {shared_log}"] [("6 123", "`inline` の関数の副作用の順序")],
    case "modifier" "constexpr_call" ["constexpr int square_of(int v) { return v * v; }"] ["int n = 6;", show1 "{square_of(5)} {square_of(n)}"] [("25 36", "`constexpr` の関数（ふつうの関数として動く）")],
    case "modifier" "constexpr_recursive" ["constexpr long factorial(int n) { if (n <= 1) { return 1 as long; } return (n as long) * factorial(n - 1); }"] [show1 "{factorial(15)}"] [("1307674368000", "自分を呼ぶ `constexpr` の関数")],
    case "modifier" "method_export" ["struct Spot { int x; int y; }", "impl Spot { export int total() { return self.x + self.y; } export static Spot same(int v) { return Spot{x: v, y: v}; } static int zero() { return 0; } private int hidden() { return self.x; } int shown() { return self.hidden(); } }"]
      ["Spot p = Spot{x: 2, y: 3};", "Spot q = Spot::same(4);", show1 "{p.total()} {q.total()} {Spot::zero()} {p.shown()}"] [("5 8 0 2", "`export`、`static`、`private` のメソッド")] ]

/-- 意味の無い属性（nativeでは、警告を出して無視する） -/
def attributeForms : List (String × String) := [
  ("hash", "#[note]"), ("at", "@[note]"), ("inline_hash", "#[inline]"), ("inline_at", "@[inline]"), ("scope", "#[sv::sync]"), ("deprecated", "#[deprecated(\"use other\")]"), ("text", "#[note(\"a b\")]"), ("number", "#[note(3)]"), ("negated", "#[note(!a)]"), ("name", "#[note(a)]"),
  ("pair_text", "#[note(k: \"v\")]"), ("pair_number", "#[note(k: 4)]"), ("pair_name", "#[note(k: v)]"), ("many", "#[note(!a, \"b\", 3, c, d: \"e\", f: 4, g: h)]"), ("stacked", "#[note] @[other(1)] #[sv::sync]"), ("cfg", "#[cfg(debug)]") ]

def attributeCases2 : List ExecCase :=
  (attributeForms.map fun (n, a) => case "attribute" s!"declaration_{n}" [s!"{a} int marked_{n}(int v) \{ return v + 1; }"] [show1 ("{marked_" ++ n ++ "(5)}")] [("6", s!"`{a}` を付けた関数")]) ++ [
    case "attribute" "declaration_places" ["#[note] struct Spot { #[note(1)] int x; #[sv::pin(\"A1\")] int y; }", "#[note(a)] enum Hue { Red, Green }", "#[note] int marked_cell = 7;", "impl Spot { #[note] int total() { return self.x + self.y; } }"]
      ["Spot p = Spot{x: 2, y: 3};", "Hue h = Hue::Green;", show1 "{p.total()} {h as int} {marked_cell}"] [("5 1 7", "構造体、フィールド、enum、グローバル変数、メソッドの属性")],
    case "attribute" "declaration_target" ["#[target(native)] int chosen() { return 1; }", "#[target(!native)] int chosen() { return 2; }", "#[target(js, native)] int listed() { return 3; }", "#[target(js, wasm)] int listed() { return 4; }", "#[target(!js)] #[target(!wasm)] int refined() { return 5; }", "#[target(active)] int always_on() { return 6; }"]
      [show1 "{chosen()} {listed()} {refined()} {always_on()}"] [("1 3 5 6", "`#[target(…)]` が選ぶ宣言")],
    case "attribute" "declaration_test" ["int plain_value() { return 1; }", "#[test] void plain_value_is_one() { println(\"test\"); }"] [show1 "{plain_value()}"] [("1", "`#[test]` の関数は、`cm compile` では取り除かれる")] ]

/-- ポートの宣言と、メンバーの初めの値（SystemVerilogの属性は、nativeでは無視される） -/
def portCases : List ExecCase := [
  case "port" "global" ["#[input] bool port_clock;", "@[output] uint port_count;", "#[inout] int port_bus;", "#[output] uint port_start = 5;"] ["port_clock = true;", "port_count = 3;", "port_bus = -4;", show1 "{port_clock} {port_count} {port_bus} {port_start}"] [("true 3 -4 5", "ポートの変数へ書いた値と、初めの値")],
  case "port" "global_zero" ["#[input] bool idle_clock;", "#[output] long idle_count;"] [show1 "{idle_clock} {idle_count}"] [("false 0", "初めの値を省いたポートの変数")],
  case "port" "field" ["struct Pins { #[input] bool clock; #[output] int level; }"] ["Pins p = Pins{clock: true, level: 3};", show1 "{p.clock} {p.level}"] [("true 3", "ポートの属性を付けたフィールド")],
  case "port" "parameter" ["struct Unit { #[sv::param] int width = 8; #[verilog::param] int depth = 4; #[output] int level = 2; int rest; }"] ["Unit u = Unit{width: 16, depth: 5, level: 6, rest: 7};", show1 "{u.width} {u.depth} {u.level} {u.rest}"] [("16 5 6 7", "リテラルに書いた値は、宣言の初めの値より優先する")],
  case "port" "parameter_default" ["struct Bus { int rest; #[sv::param] default int width = 8; }"] ["Bus u = Bus{rest: 1, width: 16};", "u = 32;", "int w = u;", show1 "{u.rest} {u.width} {w}"] [("1 32 32", "初めの値を書いた `default` のメンバー")] ]

/-- 名前空間の名前に書ける基本の型 -/
def scopeNames : List String := ["void", "bool", "tiny", "short", "int", "long", "utiny", "ushort", "uint", "ulong", "float", "double", "char", "string", "isize", "usize", "cstring"]

def scopeCases : List ExecCase := [
  case "namespace" "all" ((List.range scopeNames.length).zip scopeNames |>.map fun (i, n) => s!"namespace {n} \{ int order() \{ return {i + 1}; } }") [show1 (" ".intercalate (scopeNames.map fun n => "{" ++ n ++ "::order()}"))]
    [(" ".intercalate ((List.range scopeNames.length).map fun i => toString (i + 1)), "基本の型の名前の、17個の名前空間の関数")],
  case "namespace" "use_type" ["namespace string { int width(string s) { int n = s.len() as int; return n * 2; } }", "namespace int { int twice(int n) { return n * 2; } const int LIMIT = 9; }"] ["string s = \"abc\";", "int n = int::twice(4);", show1 "{string::width(s)} {n} {int::LIMIT} {s.len()}"] [("6 8 9 3", "同じ名前の型と、名前空間の使い分け")] ]

def enumCases : List ExecCase := [
  case "enum" "char" ["enum Letter { A = 'a', B, Z = 'z', Zero = '0', Line = '\\n' }"] [show1 "{Letter::A as int} {Letter::B as int} {Letter::Z as int} {Letter::Zero as int} {Letter::Line as int}"] [("97 98 122 48 10", "文字で書いたenumの値")],
  case "enum" "char_switch" ["enum Initial { A = 'a', Z = 'z' }", "int order_of(Initial l) { switch (l) { case (Initial::A) { return 1; } case (Initial::Z) { return 26; } else { return 0; } } return -1; }"] [show1 "{order_of(Initial::A)} {order_of(Initial::Z)}"] [("1 26", "文字で書いた値での分岐")],
  case "declarator" "struct" ["struct Spot { int x; int y; } first_spot, second_spot;"] ["first_spot.x = 5;", "second_spot.y = 7;", "Spot p = first_spot;", show1 "{first_spot.x} {first_spot.y} {second_spot.x} {second_spot.y} {p.x}"] [("5 0 0 7 5", "構造体と一緒に宣言した2つの変数（0で始まる）")],
  case "declarator" "struct_anonymous" ["struct { int x; string s; } lone_spot;"] ["lone_spot.x = 5;", "lone_spot.s = \"ab\";", show1 "{lone_spot.x} {lone_spot.s}"] [("5 ab", "名前の無い構造体の変数")],
  case "declarator" "enum" ["enum Hue { Red, Green = 7 } first_hue, second_hue;"] ["second_hue = Hue::Green;", show1 "{first_hue as int} {second_hue as int}"] [("0 7", "enumと一緒に宣言した2つの変数")],
  case "declarator" "enum_anonymous" ["enum { SLOW, FAST } lone_mode, other_mode;"] [show1 "{lone_mode as int} {other_mode as int}"] [("0 0", "名前の無いenumの変数")],
  case "declarator" "nested" ["struct Frame { struct Inner { int depth; } a, b; enum { OFF, ON } mode; struct { int z; } tail; int last; }"] ["Frame f;", "f.a.depth = 1;", "f.b.depth = 2;", "f.tail.z = 3;", "f.last = 4;", show1 "{f.a.depth} {f.b.depth} {f.mode as int} {f.tail.z} {f.last}"] [("1 2 0 3 4", "構造体の中の、宣言と一緒に書いたフィールド")] ]

def literalCases : List ExecCase := [
  case "literal" "float" ["typedef Rate = 0.5 | 1.5 | 2.25;"] ["Rate r = 0.5;", show1 "{r}", "r = 2.25;", show1 "{r}"] [("0.5", "小数のリテラル型の、初めの値"), ("2.25", "代入した値")],
  case "literal" "float_parameter" ["typedef Scale = 0.5 | 1.5;", "double scaled(Scale r, double v) { double k = r; return k * v; }"] [show1 "{scaled(1.5, 4.0)}"] [("6", "小数のリテラル型の仮引数")],
  { (case "reject" "literal_float" ["typedef Rate = 0.5 | 1.5;"] ["Rate r = 0.75;", show1 "{r}"] []) with ending := .reject ["error: ", " --> "] } ]

def moduleCases : List ExecCase := [
  case "export" "names" ["int first_value() { return 1; }", "int second_value() { return 2; }", "export first_value, second_value;"] [show1 "{first_value()} {second_value()}"] [("1 2", "`export a, b;`")],
  case "export" "group" ["int third_value() { return 3; }", "namespace depot { int near() { return 4; } int far() { return 5; } }", "export { third_value, depot::near };", "export { depot::{near, far} };"] [show1 "{third_value()} {depot::near()} {depot::far()}"] [("3 4 5", "`export { a, n::b };` と `export { n::{b, c} };`")],
  case "export" "kinds" ["export int plus_one(int n) { return n + 1; }", "export int shared_cell = 5;", "export struct Spot { int x; }", "export enum Hue { Red, Green }", "export <T> T same(T v) { return v; }", "export const int LIMIT = 8;", "export typedef Other = Spot;", "export interface Sized { int size(); }", "export impl Spot for Sized { int size() { return self.x; } }"]
    ["Spot p = Spot{x: 3};", "Other o = Spot{x: 4};", show1 "{plus_one(1)} {shared_cell} {p.size()} {Hue::Green as int} {same(6)} {LIMIT} {o.x}"] [("2 5 3 1 6 8 4", "`export` を付けた宣言")],
  { (case "module" "scope" [] [] [("ok", "`module a::b;`")]) with whole := some "module area::part;\n\nimport std::io::println;\n\nint main() {\n    println(\"ok\");\n    return 0;\n}\n" },
  { (case "module" "dot" [] [] [("ok", "`module a.b;`")]) with whole := some "module area.part;\n\nimport std::io::println;\n\nint main() {\n    println(\"ok\");\n    return 0;\n}\n" },
  { (case "module" "import_dot" [] [] [("6", "`import std.math.gcd;`")]) with whole := some "import std.io.println;\nimport std.math.gcd;\n\nint main() {\n    println(\"{gcd(12, 18)}\");\n    return 0;\n}\n" },
  { (case "module" "import_slash" [] [] [("6", "`import std/math/gcd;`")]) with whole := some "import std/io/println;\nimport std/math/gcd;\n\nint main() {\n    println(\"{gcd(12, 18)}\");\n    return 0;\n}\n" },
  { (case "module" "import_directory" [] [] [("6", "`import std/math/ *;`")]) with whole := some "import std::io::println;\nimport std/math/ *;\n\nint main() {\n    println(\"{gcd(12, 18)}\");\n    return 0;\n}\n" },
  case "use" "empty" ["use libc;"] [show1 "ok"] [("ok", "中身の無い `use libc;`")],
  case "use" "package" ["use \"some-package\";", "use \"other-package\" as other;"] [show1 "ok"] [("ok", "中身の無い `use \"…\";` と、`as` で名前を付けた形")],
  case "use" "variadic" ["use libc { int snprintf(char* to, ulong size, cstring form, ...); int puts(...); }"] ["char[32] to;", "int n = snprintf(&to[0], 32 as ulong, \"%d-%s-%g\", 5, \"ab\", 1.5);", "println(\"{n} {to[0]}{to[1]}{to[2]}{to[3]}{to[4]}{to[5]}{to[6]}{to[7]}\");"] [("8 5-ab-1.5", "`...` の付いた関数の呼び出し（`...` だけの宣言も書ける）")] ]

/-- `extern` の構造体（nativeでは、ふつうの構造体と同じ） -/
def externCases : List ExecCase := [
  case "extern" "struct" ["extern struct Point { int x; int y; }"] ["Point p = Point{x: 1, y: 2};", "p.y = 7;", show1 "{p.x} {p.y}"] [("1 7", "`extern struct`")],
  case "extern" "struct_exported" ["export extern struct Shared { int x; int y; }"] ["Shared p = Shared{x: 1, y: 2};", "Shared q = p;", "q.y = 7;", show1 "{p.y} {q.y}"] [("2 7", "`export extern struct`")],
  case "extern" "struct_default" ["extern struct Level { int x; default int y; }"] ["Level p = Level{x: 1, y: 2};", "p = 7;", "int z = p;", show1 "{p.x} {p.y} {z}"] [("1 7 7", "`extern struct` の `default` のメンバー")] ]

/-- SystemVerilogだけの予約語は、nativeではふつうの名前になる（`docs/design/backend_support_matrix.md`） -/
def wordCases : List ExecCase :=
  ["posedge", "negedge", "wire", "reg", "always", "always_ff", "always_comb", "always_latch", "assign", "initial", "bit"].flatMap fun w => [
    case "word" s!"variable_{w}" [] [s!"int {w} = 5;", s!"{w} = {w} + 2;", show1 ("{" ++ w ++ "}")] [("7", s!"変数の名前の `{w}`")],
    case "word" s!"global_{w}" [s!"int {w} = 5;"] [s!"{w} = {w} + 2;", show1 ("{" ++ w ++ "}")] [("7", s!"グローバル変数の名前の `{w}`")],
    case "word" s!"function_{w}" [s!"int {w}(int v) \{ return v + 1; }"] [show1 ("{" ++ w ++ "(5)}")] [("6", s!"関数の名前の `{w}`")],
    case "word" s!"field_{w}" [s!"struct Word_{w} \{ int {w}; int rest; }"] [s!"Word_{w} s = Word_{w}\{{w}: 5, rest: 1};", s!"s.{w} = 7;", show1 ("{s." ++ w ++ "} {s.rest}")] [("7 1", s!"フィールドの名前の `{w}`")] ]

/-- 演算子の戻り値の型の書き方 -/
def operatorCases : List ExecCase :=
  let base := "struct Num { int n; }"
  let c := fun (tag : String) (decls body : List String) (lines : List (String × String)) => case "operator" tag (base :: decls) ("Num a = Num{n: 5};" :: "Num b = Num{n: 7};" :: body) lines
  [ c "const" ["impl Num { operator const Num +(Num o) { return Num{n: self.n + o.n}; } }"] ["Num r = a + b;", show1 "{r.n}"] [("12", "戻り値の型が `const Num`")],
    c "paren" ["impl Num { operator (Num) +(Num o) { return Num{n: self.n + o.n}; } }"] ["Num r = a + b;", show1 "{r.n}"] [("12", "戻り値の型が `(Num)`")],
    c "paren_union" ["typedef Id = int | string;", "impl Num { operator (int | string) +(Num o) { return self.n + o.n; } }"] ["Id r = a + b;", "println(\"{r as int}\");"] [("12", "戻り値の型が `(int | string)`")],
    c "slice" ["impl Num { operator [int] +(Num o) { int[] r = [self.n, o.n]; return r; } }"] ["int[] r = a + b;", show1 "{r.len()} {r[1]}"] [("2 7", "戻り値の型が `[int]`")],
    c "array" ["impl Num { operator [int; 2] +(Num o) { int[2] r = [self.n, o.n]; return r; } }"] ["int[2] r = a + b;", show1 "{r.len()} {r[1]}"] [("2 7", "戻り値の型が `[int; 2]`")],
    c "pointer" ["int shared_cell = 5;", "impl Num { operator int* +(Num o) { return &shared_cell; } }"] ["int* r = a + b;", "*r = 9;", show1 "{shared_cell}"] [("9", "戻り値の型が `int*`")],
    c "function" ["int step_up(int n) { return n + 1; }", "typedef Step = int*(int);", "impl Num { operator int*(int) +(Num o) { return step_up; } }"] ["Step r = a + b;", show1 "{r(5)}"] [("6", "戻り値の型が `int*(int)`")],
    c "generic" ["struct Box<T> { T v; }", "impl Num { operator Box<int> +(Num o) { return Box<int>{v: self.n + o.n}; } }"] ["Box<int> r = a + b;", show1 "{r.v}"] [("12", "戻り値の型が `Box<int>`")],
    c "generic_less" ["struct Box<T> { T v; }", "impl Num { operator Box<int> <(Num o) { return Box<int>{v: self.n + o.n}; } }"] ["Box<int> r = a < b;", show1 "{r.v}"] [("12", "`<` の戻り値の型が `Box<int>`")],
    c "generic_multiply" ["struct Box<T> { T v; }", "impl Num { operator Box<int> *(Num o) { return Box<int>{v: self.n * o.n}; } }"] ["Box<int> r = a * b;", show1 "{r.v}"] [("35", "`*` の戻り値の型が `Box<int>`")],
    c "paren_less" ["impl Num { operator (bool) <(Num o) { return self.n < o.n; } }"] [show1 "{a < b} {b < a}"] [("true false", "`<` の戻り値の型が `(bool)`")],
    c "paren_multiply" ["impl Num { operator (Num) *(Num o) { return Num{n: self.n * o.n}; } }"] ["Num r = a * b;", show1 "{r.n}"] [("35", "`*` の戻り値の型が `(Num)`")],
    c "interface_suffixed_less" ["interface Lister { operator Num[] <(Num o); }", "impl Num for Lister { operator [Num] <(Num o) { Num[] r = [self, o]; return r; } }"] ["Num[] r = a < b;", show1 "{r.len()} {r[1].n}"] [("2 7", "インターフェースの `operator Num[] <(…)`")] ]

/-- 文法は読むが、文書が「使えない」と書いている書き方 -/
def rejectCases : List ExecCase := [
  { (case "reject" "constant_parameter" ["<T, N: const int> T same_value(T v) { return v; }"] [show1 "{same_value(5)}"] []) with ending := .reject ["error: ", " --> "] },
  { (case "reject" "constant_parameter_struct" ["struct Buffer<T, N: const int> { T first; }"] [show1 "ok"] []) with ending := .reject ["error: ", " --> "] },
  { (case "reject" "unary_not" ["struct Num { int n; }", "impl Num { operator bool !() { return self.n == 0; } }"] ["Num a = Num{n: 0};", show1 "{!a}"] []) with ending := .reject ["error: ", " --> "] },
  { (case "reject" "edge_port" ["posedge clk;"] [show1 "ok"] []) with ending := .reject ["error: ", " --> "] },
  { (case "reject" "edge_port_falling" ["negedge clk;"] [show1 "ok"] []) with ending := .reject ["error: ", " --> "] },
  { (case "reject" "reference_argument" ["<T> T same(T v) { return v; }"] ["int x = 5;", "int y = same<&int>(x);", show1 "{y}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_argument_named" ["struct Spot { int x; }", "<T> T same(T v) { return v; }"] ["Spot p = Spot{x: 5};", "Spot q = same<Spot&>(p);", show1 "{q.x}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_pattern" ["typedef Id = int | string;"] ["Id u = 5;", "match (u) { &int n => { println(\"int\"); } string s => { println(\"text\"); } }"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_local" [] ["int x = 5;", "&int r = x;", show1 "{r}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_suffix" [] ["int x = 5;", "int& r = x;", show1 "{r}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_parameter" ["void change(&int r) { r = 7; }"] ["int x = 5;", "change(x);", show1 "{x}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_parameter_suffix" ["void change_suffix(int& r) { r = 7; }"] ["int x = 5;", "change_suffix(x);", show1 "{x}"] []) with ending := .reject ["error: "] },
  { (case "reject" "reference_named" ["struct Spot { int x; }", "void change_named(Spot& r) { r.x = 7; }"] ["Spot p = Spot{x: 5};", "change_named(p);", show1 "{p.x}"] []) with ending := .reject ["error: "] },
  { (case "reject" "constexpr_variable" [] ["constexpr int n = 5;", show1 "{n}"] []) with ending := .reject ["error: "] } ]

def declCases : List ExecCase :=
  varCases ++ modifierCases ++ attributeCases2 ++ portCases ++ scopeCases ++ enumCases ++ literalCases ++ moduleCases ++ externCases ++ wordCases ++ operatorCases ++ rejectCases

end CmVerify.Items.Cm.Syn01
