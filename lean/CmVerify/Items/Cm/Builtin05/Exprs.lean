import CmVerify.Items.Cm.Builtin05.Values

/-!
# CM-BUILTIN-05 の、引数に書く式

- `literal_`: 引数に直接書いたリテラルと、コンパイルの時に計算される式
- `expr_`: 変数を使う式（演算子、変換、呼び出し、要素など）
- `call_`: 出力する関数の呼び出しを、書ける場所（ラムダの本体、`match` の腕、三項演算子の代わりの分岐など）に置く

`println` と `print` の両方へ、同じ式を渡す。
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec

/-- 引数にする式（名前、式、出力される文字列） -/
abbrev Arg := String × String × String

/-- 引数に直接書くリテラル -/
def literals : List Arg := [
  ("int", "42", "42"), ("negative", "-5", "-5"), ("zero", "0", "0"), ("hex", "0x1F", "31"), ("binary", "0b101", "5"), ("max", "2147483647", "2147483647"), ("long", "5000000000", "5000000000"), ("double", "2.5", "2.5"), ("double_negative", "-0.5", "-0.5"), ("double_whole", "3.0", "3"),
  ("text", "\"abc\"", "abc"), ("text_empty", "\"\"", ""), ("text_wide", "\"aé😀\"", "aé😀"), ("text_escape", "\"\\\"q\\\" \\\\ \\{x\\} {{y}}\"", "\"q\" \\ {x} {y}"), ("text_raw", "`C:\\new {x}`", "C:\\new {x}"), ("text_percent", "\"%d %s 100%\"", "%d %s 100%"),
  ("bool", "true", "true"), ("char", "'A'", "A"),
  ("fold_int", "2 + 3 * 4", "14"), ("fold_double", "7.0 / 2.0", "3.5"), ("fold_compare", "3 > 2", "true"), ("fold_not", "!true", "false"), ("fold_text", "\"a\" + \"b\"", "ab"), ("fold_cast", "65 as char", "A"), ("fold_long", "(1 as long) << 40", "1099511627776"), ("fold_ulong", "(0 as ulong) - (1 as ulong)", "18446744073709551615"),
  ("enum", "Hue::BLUE", "6"), ("const", "LIMIT", "77"), ("const_text", "TITLE", "Cm é"), ("group", "(7)", "7"), ("group_text", "(\"x\")", "x") ]

/-- 式が使う宣言 -/
def argDecls : List String := [
  "struct Spot { int x; long y; }", "struct Bag { int[] items; string name; }", "enum Hue { RED, GREEN = 5, BLUE }", "typedef Either = int | string;",
  "impl Spot {\n    long sum() { return self.y + (self.x as long); }\n    string text() { return \"<{self.x}>\"; }\n    static Spot made(int v) { return Spot{x: v, y: v as long}; }\n}",
  "const int LIMIT = 77;", "const string TITLE = \"Cm é\";", "int total = 31;", "namespace shop {\n    const int RATE = 12;\n    long price(int v) { return (v as long) * 3000000000; }\n}",
  "int twice(int v) { return v * 2; }", "bool large(int v) { return v > 8; }", "char next(char c) { return ((c as int) + 1) as char; }", "string glue(string a, string b) { return a + b; }", "double half(int v) { return (v as double) / 2.0; }", "ulong wide(ulong v) { return v * (2 as ulong); }",
  "Spot flip(Spot p) { return Spot{x: p.y as int, y: p.x as long}; }", "<T> T keep(T v) { return v; }" ]

def argScope : List String := [
  "int n = 4;", "int m = -3;", "long far = 5000000000;", "ulong big = (9223372036854775808 as ulong);", "uint wide32 = (4000000000 as uint);", "utiny small = (200 as utiny);", "tiny low = (-100 as tiny);", "bool ok = true;", "double d = 2.5;", "float f = 0.1;", "char c = 'x';", "string s = \"ab\";", "string t = \"cd\";",
  "int[3] xs = [7, 8, 9];", "int[] ys = [1, 2, 3, 4];", "string[] words = [\"p\", \"qr\"];", "Spot p = Spot{x: 3, y: -4000000000};", "Bag bag = Bag{items: [21, 22, 23], name: \"sack\"};", "int target = 11;", "int* r = &target;", "Option<int> o = Option::Some(5);", "Either e = \"text\" as Either;" ]

/-- 変数を使う式 -/
def args : List Arg := [
  ("add", "n + 1", "5"), ("chain", "n * 2 + m", "5"), ("div", "n / m", "-1"), ("rem", "m % 2", "-1"), ("minus", "-n", "-4"), ("invert", "~n", "-5"), ("shift", "n << 28", "1073741824"), ("bits", "n & 6 | 1", "5"),
  ("less", "n < m", "false"), ("equal", "n == 4", "true"), ("both", "ok && n > 5", "false"), ("not", "!ok", "false"), ("text_equal", "s == t", "false"), ("text_less", "s < t", "true"), ("concat", "s + t", "abcd"), ("concat_number", "s + n", "ab4"),
  ("long", "far * 2", "10000000000"), ("long_minus", "0 - far", "-5000000000"), ("ulong", "big + (1 as ulong)", "9223372036854775809"), ("uint", "wide32 + (1 as uint)", "4000000001"), ("double", "d * 3.0", "7.5"), ("float", "f + (0.4 as float)", "0.5"), ("mixed", "d + (n as double)", "6.5"),
  ("cast_int", "d as int", "2"), ("cast_long", "wide32 as long", "4000000000"), ("cast_char", "(n + 65) as char", "E"), ("cast_code", "c as int", "120"), ("cast_small", "small as int", "200"), ("cast_low", "low as int", "-100"), ("cast_bool", "n as bool", "true"), ("cast_double", "n as double", "4"), ("cast_float", "f as double", "0.10000000149011612"),
  ("ternary", "ok ? n : m", "4"), ("ternary_text", "n > 5 ? s : t", "cd"), ("ternary_char", "ok ? 'y' : 'n'", "y"), ("is", "e is string", "true"),
  ("index", "xs[1]", "8"), ("index_slice", "ys[n - 1]", "4"), ("index_text", "words[1]", "qr"), ("index_char", "s[1]", "b"), ("field", "p.y", "-4000000000"), ("field_index", "bag.items[2]", "23"), ("field_text", "bag.name", "sack"), ("deref", "*r + 1", "12"), ("global", "total", "31"), ("namespace", "shop::RATE", "12"),
  ("call", "twice(n)", "8"), ("call_bool", "large(n)", "false"), ("call_char", "next(c)", "y"), ("call_text", "glue(s, \"-\" + t)", "ab-cd"), ("call_double", "half(5)", "2.5"), ("call_ulong", "wide(big - (1 as ulong))", "18446744073709551614"), ("call_field", "flip(Spot{x: 9, y: 8}).y", "9"), ("call_space", "shop::price(3)", "9000000000"), ("call_nested", "twice(twice(n))", "16"), ("generic", "keep(n)", "4"),
  ("method", "p.sum()", "-3999999997"), ("method_text", "p.text()", "<3>"), ("static", "Spot::made(6).sum()", "12"), ("length", "s.len()", "2"), ("length_slice", "ys.len()", "4"), ("text_upper", "s.toUpperCase()", "AB"), ("text_part", "s[1:]", "b"), ("option", "o.unwrap_or(-1)", "5"), ("reduce", "ys.reduce((int acc, int v) => acc + v, 0)", "10"), ("map_length", "ys.map((int v) => v * 3).len()", "4"),
  ("some", "xs.some(large)", "true"), ("interpolated", "\"{n}|{s}|{d:.2}\"", "4|ab|2.50"), ("match", "match (n) { 4 => \"four\", _ => \"other\" }", "four") ]

/-- 1つの式を、`println` と `print` へ渡す検査 -/
def argCase (group : String) (scope : List String) (a : Arg) : ExecCase :=
  let (tag, e, v) := a
  written s!"{group}_{tag}" argDecls (scope ++ [s!"println({e});", s!"print({e});", "println(\"|\");"]) [v, v ++ "|"]

/-- 出力する関数の呼び出しを置く場所 -/
def callCases : List ExecCase := [
  written "call_lambda" [] ["auto show = (int v) => {", "    print(\"v=\");", "    println(v);", "};", "show(5);", "show(-6);"] ["v=5", "v=-6"],
  written "call_each" [] ["int[] row = [3, 4];", "row.forEach((int v) => {", "    print(v);", "    print(\",\");", "});", "println(\"\");"] ["3,4,"],
  written "call_match" [] ["for (int i = 0; i < 3; i++) {", "    match (i) {", "        0 => println(\"zero\"),", "        1 => { print(\"one\"); println(i); }", "        _ => println(i),", "    }", "}"] ["zero", "one1", "2"],
  written "call_switch" [] ["for (int i = 0; i < 3; i++) {", "    switch (i) {", "        case (0) { println(\"zero\"); }", "        case (1 | 2) { print(i); println(\"!\"); }", "    }", "}"] ["zero", "1!", "2!"],
  written "call_while" [] ["int k = 3;", "while (k > 0) {", "    k--;", "    print(k);", "}", "println(\"\");"] ["210"],
  written "call_if" [] ["int n = 4;", "if (n > 3) { println(\"big\"); } else { println(\"small\"); }", "if (n > 5) { println(\"big\"); } else if (n > 2) { println(\"middle\"); } else { println(\"small\"); }"] ["big", "middle"],
  written "call_defer" ["void leave(int n) {\n    defer println(n);\n    print(\"in \");\n}"] ["leave(3);", "leave(4);"] ["in 3", "in 4"],
  -- 取り込む名前に別名を付ける形（`docs/tutorials/ja/stdlib/os.md` の `import std::env::{get as env_get, …};` と同じ書き方）
  written "call_renamed" [] ["put(\"a\");", "say(5);"] ["a5"] ["std::io::{println as say, print as put}"],
  written "call_qualified" [] ["int n = 4;", "string s = \"q\";", "io::println(\"n={n}\");", "io::print(s);", "io::println(\"!\");"] ["n=4", "q!"] ["std::io"] ]

def argBatches : List Batch := [{ name := "literal", cases := literals.map (argCase "literal" []) }, { name := "expr", cases := args.map (argCase "expr" argScope) }, { name := "call", cases := callCases }]

end CmVerify.Items.Cm.Builtin05
