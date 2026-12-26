import CmVerify.Items.Cm.Builtin04.Script

/-!
# CM-BUILTIN-04 の、文書の例

`docs/tutorials/ja/basics/string-interpolation.md` と `docs/tutorials/ja/advanced/strings.md` の例を、書かれた値と照合する（`example_`）。
複数行のraw文字列の例は、`Literals.lean` の `raw_block_tutorial` と `raw_block_items` にある。
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen

def exampleCases : List ExecCase := [
  written "example_variable" [] ["string name = \"Alice\";", "int age = 25;", "println(\"Hello, {name}! You are {age} years old.\");"] ["Hello, Alice! You are 25 years old."],
  written "example_member" ["struct Point { int x; int y; }"] ["Point p;", "p.x = 3;", "p.y = 4;", "int[3] arr = [10, 20, 30];", "println(\"p = ({p.x}, {p.y}), arr[1] = {arr[1]}\");"] ["p = (3, 4), arr[1] = 20"],
  written "example_expression" [] ["bool ok = true;", "println(\"{2 + 3}\");", "println(\"{[1, 2, 3].len()}\");", "println(\"{ok ? 1 : 0}\");"] ["5", "3", "1"],
  written "example_call" ["int add3(int a, int b, int c) {\n    return a + b + c;\n}", "int is_big(int status) {\n    if (status >= 500) { return 1; }\n    return 0;\n}"] ["int s = 503;", "int x = 10;", "println(\"check: {is_big(s)}\");", "println(\"sum: {add3(x, 20, -1)}\");"] ["check: 1", "sum: 29"],
  written "example_method" [] ["Option<int> o = Option::Some(5);", "int a = 3;", "int b = 4;", "println(\"sum: {a + b}\");", "println(\"value: {o.unwrap_or(-1)}\");"] ["sum: 7", "value: 5"],
  written "example_debug" ["#[derive(Debug)]\nstruct P { int x; int y; }"] ["int[3] a = [1, 2, 3];", "println(\"{a[0]}, len={a.len()}\");", "P p = P{x: 1, y: 2};", "println(\"{p.debug()}\");"] ["1, len=3", "P { x: 1, y: 2 }"],
  written "example_radix" [] ["int value = 255;", "println(\"hex: {value:x}\");", "println(\"HEX: {value:X}\");", "println(\"bin: {value:b}\");", "println(\"oct: {value:o}\");", "double pi = 3.14159;", "println(\"pi: {pi:.2}\");"] ["hex: ff", "HEX: FF", "bin: 11111111", "oct: 377", "pi: 3.14"],
  written "example_width" [] ["int n = 255;", "double pi = 3.14159265;", "println(\"[{n:6}]\");", "println(\"[{n:<6}]\");", "println(\"[{n:^6}]\");", "println(\"[{n:06}]\");", "println(\"[{n:*>6}]\");", "println(\"[{n:8x}]\");", "println(\"{pi:.2e}\");", "println(\"{pi:e}\");"]
    ["[   255]", "[255   ]", "[ 255  ]", "[000255]", "[***255]", "[      ff]", "3.14e+00", "3.141593e+00"],
  written "example_code" [] ["int code = 65;", "println(\"{code:c}\");"] ["A"],
  written "example_rounding" [] ["println(\"{2.675:.2}\");", "println(\"{9.9999:.0}\");"] ["2.67", "10"],
  written "example_escape" [] ["int val = 42;", "string name = \"cm\";", "println(\"{{text {val} ...}}\");", "println(\"{{{val}}}\");", "println(\"json: {{\\\"key\\\": {val}, \\\"name\\\": \\\"{name}\\\"}}\");", "string css = \"css {{ width: {val}px; }}\";", "println(css);"]
    ["{text 42 ...}", "{42}", "json: {\"key\": 42, \"name\": \"cm\"}", "css { width: 42px; }"],
  written "example_everywhere" [] ["int x = 7;", "string s = \"sum: {x + 1}\";", "println(s);", "string braces = \"{{x}}\";", "println(braces);", "string dollar = \"\\${x}\";", "println(dollar);"] ["sum: 8", "{x}", "${x}"],
  written "example_sequences" [] ["string a = \"\\x41\";", "println(\"{a} {a.len()}\");", "string e = \"\\u00e9\";", "println(\"{e} {e.len()} {e.byte_len()}\");", "string g = \"\\U0001F600\";", "println(g);", "char c = '\\x41';", "println(c);"] ["A 1", "é 1 2", "😀", "A"],
  written "example_raw" [] ["string path = `C:\\path\\n`;", "println(path);", "println(path.len());", "string tick = `a\\`b`;", "println(tick);"] ["C:\\path\\n", "9", "a`b"] ]

def exampleBatches : List Batch := [{ name := "example", cases := exampleCases }]

end CmVerify.Items.Cm.Builtin04
