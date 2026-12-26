import CmVerify.Items.Cm.Builtin05.Order

/-!
# CM-BUILTIN-05 の、ジェネリックの本体と、文書の例

- `generic_`: ジェネリック関数と、ジェネリック構造体のメソッドの中で、型パラメータの値を出力する
- `example_`: 文書に書かれた例
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec

/-! ## ジェネリックの本体 -/

def genericDecls : List String := [
  "<T> void plain(T v) {\n    println(v);\n}", "<T> void loose(T v) {\n    print(v);\n    println(\"|\");\n}", "<T> T same(T v) { return v; }",
  "struct Box<T> { T v; int n; }", "impl<T> Box<T> {\n    void out() {\n        println(self.v);\n    }\n    T get() { return self.v; }\n}" ]

/-- 型パラメータの値を直接渡す検査（名前、型、値、出力） -/
def genericKinds : List (String × String × String × String) := [("int", "int", "-7", "-7"), ("long", "long", "9000000000", "9000000000"), ("uint", "uint", "4000000000", "4000000000"), ("tiny", "tiny", "(-5 as tiny)", "-5"), ("bool", "bool", "true", "true"), ("char", "char", "'A'", "A"), ("double", "double", "2.5", "2.5"), ("string", "string", "\"text\"", "text")]

/-- 本体で `println` へ直接渡すと、`int` として出力される型は、代表だけを確かめる -/
def genericSkips : List String := ["println_uint", "println_char", "field_uint", "field_bool", "field_char", "field_double"]

def genericCases : List ExecCase := (genericKinds.flatMap fun (tag, ty, e, v) => [
  written s!"generic_println_{tag}" genericDecls [s!"{ty} v = {e};", "plain(v);"] [v],
  written s!"generic_print_{tag}" genericDecls [s!"{ty} v = {e};", "loose(v);"] [v ++ "|"],
  written s!"generic_field_{tag}" genericDecls [s!"{ty} v = {e};", s!"Box<{ty}> b = Box<{ty}>\{v: v, n: 1};", "b.out();"] [v],
  -- 呼び出した側で出力する形
  written s!"generic_result_{tag}" genericDecls [s!"{ty} v = {e};", s!"Box<{ty}> b = Box<{ty}>\{v: v, n: 1};", "println(same(v));", "println(b.get());", "println(b.v);"] [v, v, v] ]).filter fun c => !genericSkips.any fun s => c.name == "generic_" ++ s

/-! ## 文書の例 -/

def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/basics/hello-world.md` と、`docs/tutorials/ja/stdlib/io.md`
  { name := "example_hello", whole := some "int main() {\n    println(\"Hello, World!\");\n    return 0;\n}\n", expect := exacts ["Hello, World!"] },
  { name := "example_answer", whole := some "int main() {\n    const int x = 42;  // 変更しない値はconstを使用\n    println(\"The answer is {x}\");\n\n    const string name = \"Alice\";  // 文字列もconstで不変に\n    const int age = 25;           // 年齢も変更しない\n    println(\"{name} is {age} years old\");\n    return 0;\n}\n", expect := exacts ["The answer is 42", "Alice is 25 years old"] },
  wholeCase "example_console" [] ["println(\"Hello, World!\");       // 改行付き出力", "print(\"no newline\");            // 改行なし出力", "eprintln(\"error message\");     // 標準エラー出力", "return 0;"] ["Hello, World!", "no newline"] .normal ["std::io::eprintln"],
  { name := "example_stderr", whole := some "import std::io::{eprint, eprintln};\n\nint main() {\n    int code = 42;\n    eprint(\"error: \");            // 改行なし\n    eprintln(\"code={code}\");      // 値は文字列補間で埋め込む\n    eprintln();                   // 改行だけを出力\n    return 0;\n}\n", expect := [], ending := .stop 0 },
  -- `docs/tutorials/ja/basics/modules.md`
  { name := "example_alias", whole := some "// std::io を io という名前でインポート\nimport std::io as io;\n\nint main() {\n    io::println(\"エイリアス経由で呼び出し\");\n    return 0;\n}\n", expect := exacts ["エイリアス経由で呼び出し"] },
  { name := "example_items", whole := some "// println と print のみをインポート\nimport std::io::{println, print};\n\nint main() {\n    print(\"選択的\");\n    println(\"インポート\");\n    return 0;\n}\n", expect := exacts ["選択的インポート"] },
  { name := "example_module", whole := some "import std::io;\n\nint main() {\n    int n = 4;\n    io::println(\"n={n}\");\n    io::print(\"end\");\n    return 0;\n}\n", expect := exacts ["n=4", "end"] },
  { name := "example_wildcard", whole := some "import std::io::*;\n\nint main() {\n    print(1);\n    println(2.5);\n    return 0;\n}\n", expect := exacts ["12.5"] },
  -- `docs/tutorials/ja/advanced/strings.md`
  written "example_lengths" [] ["string ascii = \"hello\";", "println(ascii.len());", "string blank = \"\";", "char tail = blank.last();", "println(tail as int);"] ["5", "0"] ]

def exampleBatches : List Batch := [{ name := "generic", cases := genericCases }, { name := "example", cases := exampleCases }]

end CmVerify.Items.Cm.Builtin05
