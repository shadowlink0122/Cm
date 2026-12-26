import CmVerify.Items.Cm.Builtin05.Values
import CmVerify.Items.Cm.Op12.Values

/-!
# CM-BUILTIN-05 の、書かれたバイトの確認

枠組みは標準出力を行ごとに比べるので、改行、制御文字、埋め込みのNUL、最後の改行の有無、標準エラー出力は、そのままでは確かめられない。
そこで、出力先を一時ファイルに替えて読み返すCの関数を使い、書かれた全てのバイトを確かめる。

- `bytes_`: 標準出力へ書かれたバイト
- `stderr_`: 標準エラー出力へ書かれたバイトと、同時に標準出力へ書かれたバイト

NULを含む文字列リテラルは、実行ファイルの中で置かれる番地によって途中で切れることがある（`CM-OP-12` で確かめる）。
結果が番地で変わらないように、NULを含む文字列は実行時に作り、リテラルは `bytes_nul_literal` だけで確かめる。
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Print (Out)

/-- 出力先（1か2）を一時ファイルに替える関数、元に戻してバイト数を返す関数、書かれたバイトを読む関数 -/
def captureSource : String := "#include <stdio.h>
#include <unistd.h>

static FILE* capture_file[3];
static int capture_saved[3];

void capture_open(int fd) {
    fflush(NULL);
    capture_file[fd] = tmpfile();
    capture_saved[fd] = dup(fd);
    dup2(fileno(capture_file[fd]), fd);
}

int capture_close(int fd) {
    fflush(NULL);
    int n = (int)lseek(fd, 0, SEEK_END);
    dup2(capture_saved[fd], fd);
    close(capture_saved[fd]);
    return n;
}

int capture_byte(int fd, int i) {
    unsigned char b = 0;
    return pread(fileno(capture_file[fd]), &b, 1, i) == 1 ? b : -1;
}
"

/-- バイトの数、全てのバイトから計算した検査値、先頭の64バイトを出力する関数 -/
def captureDecls : List String := [
  "extern \"C\" {\n    void capture_open(int fd);\n    int capture_close(int fd);\n    int capture_byte(int fd, int i);\n}",
  "void report(int fd, int n) {\n    int sum = 7;\n    string head = \"\";\n    for (int i = 0; i < n; i++) {\n        int b = capture_byte(fd, i);\n        sum = (sum * 31 + b) % 1000003;\n        if (i < 64) {\n            head = head + \" \" + b;\n        }\n    }\n    println(\"fd {fd}: {n} bytes, sum {sum}\");\n    println(\"head{head}\");\n}" ]

/-- `report` が出力する行 -/
def reportLines (fd : Nat) (bs : List Nat) : List String :=
  [s!"fd {fd}: {bs.length} bytes, sum {bs.foldl (fun a b => (a * 31 + b) % 1000003) 7}", "head" ++ String.join ((bs.take 64).map (s!" {·}"))]

/-- 1つの文と、標準出力と標準エラー出力へ書くバイト -/
structure Step where
  code : String
  out : List Nat := []
  err : List Nat := []
  deriving Inhabited

/-- 出力しない文 -/
def quietly (code : String) : Step := { code }
/-- 標準出力へ書く文 -/
def emits (code : String) (os : List Out) : Step := { code, out := Print.bytes os }
/-- 標準エラー出力へ書く文 -/
def warns (code : String) (os : List Out) : Step := { code, err := Print.bytes os }
/-- `print` と `println` へ、文字列のリテラルを渡す文 -/
def prints (l v : String) : Step := emits s!"print({l});" [.text v]
def printlns (l v : String) : Step := emits s!"println({l});" [.line v]

/-- NULを含む文字列を、実行時に作って変数へ入れる文 -/
def built (name v : String) : Step := quietly s!"utiny[] {name}_bytes = [{", ".intercalate ((Text.utf8 v).map toString)}]; string {name} = from_bytes({name}_bytes);"

/-- 標準出力だけを捕まえる検査 -/
def bytesCase (name : String) (steps : List Step) (decls : List String := []) (imports : List String := []) : ExecCase :=
  written s!"bytes_{name}" (captureDecls ++ decls) (["capture_open(1);"] ++ steps.map (·.code) ++ ["report(1, capture_close(1));"]) (reportLines 1 (steps.flatMap (·.out))) imports

/-- 標準出力と標準エラー出力を捕まえる検査 -/
def stderrCase (name : String) (steps : List Step) (decls : List String := []) (imports : List String := []) : ExecCase :=
  written s!"stderr_{name}" (captureDecls ++ decls) (["capture_open(1);", "capture_open(2);"] ++ steps.map (·.code) ++ ["int errors = capture_close(2);", "int outputs = capture_close(1);", "report(1, outputs);", "report(2, errors);"])
    (reportLines 1 (steps.flatMap (·.out)) ++ reportLines 2 (steps.flatMap (·.err))) (["std::io::eprint", "std::io::eprintln"] ++ imports)

def bytesCases : List ExecCase := [
  bytesCase "newline" [printlns "\"a\"" "a", emits "println();" [.blank], printlns "\"\"" "", prints "\"\"" "", prints "\"b\"" "b"],
  bytesCase "nothing" [prints "\"\"" "", quietly "string none = \"\";", prints "none" ""],
  bytesCase "no_last_newline" [printlns "\"first\"" "first", prints "\"second\"" "second"],
  bytesCase "inner_newline" [prints "\"a\\nb\\n\"" "a\nb\n", printlns "\"\\n\\n\"" "\n\n", prints "\"c\\r\\nd\"" "c\r\nd"],
  bytesCase "nul" [built "a" "A\x00B", prints "a" "A\x00B", built "c" "C\x00", printlns "c" "C\x00", built "s" "\x00x\x00\x00", printlns "s" "\x00x\x00\x00", prints "s" "\x00x\x00\x00", built "z" "\x00", prints "z" "\x00"] [] [Op12.fromBytesImport],
  -- 内容の違う2つのリテラルのうち、少なくとも片方は、NULの後ろまで出力される
  written "bytes_nul_literal" captureDecls ["capture_open(1);", "print(\"A\\0B\");", "print(\"C\\0D\");", "int n = capture_close(1);", "bool head = capture_byte(1, 0) == 65 && capture_byte(1, 1) == 0 && capture_byte(1, 2) == 66;",
    "bool tail = capture_byte(1, n - 3) == 67 && capture_byte(1, n - 2) == 0 && capture_byte(1, n - 1) == 68;", "println(head || tail);"] ["true"],
  bytesCase "nul_global" [printlns "zeros" "a\x00b"] ["string zeros = \"a\\0b\";"],
  bytesCase "nul_joined" [built "s" "a\x00b", printlns "s + s" "a\x00ba\x00b", printlns "s.repeat(3)" "a\x00ba\x00ba\x00b", printlns "s.toUpperCase()" "A\x00B", printlns "\"<{s}|{s}>\"" "<a\x00b|a\x00b>"] [] [Op12.fromBytesImport],
  bytesCase "control" [printlns "\"\\x01\\x02\\x1b[0m\\x7f\\t\\r\\a\\b\\f\\v\"" "\x01\x02\x1b[0m\x7f\t\r\x07\x08\x0c\x0b"],
  bytesCase "every_char" [emits "for (int i = 0; i < 128; i++) { print(i as char); }" ((List.range 128).map fun i => .text (Char.ofNat i).toString), emits "for (int i = 0; i < 40; i++) { println(i as char); }" ((List.range 40).map fun i => .line (Char.ofNat i).toString)],
  bytesCase "char_variables" [quietly "char zero = '\\0';", quietly "char line = '\\n';", quietly "char back = '\\\\';", prints "zero" "\x00", printlns "zero" "\x00", prints "line" "\n", printlns "line" "\n", prints "back" "\\"],
  bytesCase "wide" [printlns "\"é日😀\"" "é日😀", prints "\"\\u00ff\\u0100\\uffff\\U0010FFFF\"" (String.ofList [Char.ofNat 0xff, Char.ofNat 0x100, Char.ofNat 0xffff, Char.ofNat 0x10ffff])],
  -- 文字にならないバイトも、書いたとおりに出力する
  bytesCase "raw_bytes" [{ code := "print(\"\\xff\\x80a\\xc3\");", out := [255, 128, 97, 195] }, { code := "println(\"\\xfe\");", out := [254, 10] }],
  bytesCase "numbers" [prints "42" "42", prints "(-7 as long)" "-7", prints "(3000000000 as uint)" "3000000000", prints "(200 as utiny)" "200", prints "2.5" "2.5", printlns "(0.1 as float)" "0.1", quietly "bool yes = true;", prints "yes" "true", printlns "yes" "true"],
  bytesCase "types" [quietly "int n = -5;", quietly "ulong u = (18446744073709551615 as ulong);", quietly "double d = 0.25;", quietly "Hue hue = Hue::BLUE;", prints "n" "-5", printlns "n" "-5", prints "u" "18446744073709551615", printlns "u" "18446744073709551615", prints "d" "0.25", printlns "d" "0.25", prints "hue" "6", printlns "hue" "6"] ["enum Hue { RED, GREEN = 5, BLUE }"],
  bytesCase "interpolated" [quietly "int n = 9;", prints "\"{n}\"" "9", printlns "\"[{n:4}]\\t{n}\"" "[   9]\t9", prints "\"{{{n}}}\"" "{9}"],
  bytesCase "long" [quietly "string base = \"0123456789abcdef\";", printlns "base.repeat(5000)" (String.join (List.replicate 5000 "0123456789abcdef")), prints "base.repeat(4097)" (String.join (List.replicate 4097 "0123456789abcdef"))],
  bytesCase "many_calls" [emits "for (int i = 0; i < 6000; i++) { print(i % 10); }" ((List.range 6000).map fun i => .text (toString (i % 10))), emits "for (int i = 0; i < 3000; i++) { println(i); }" ((List.range 3000).map fun i => .line (toString i))] ]

def stderrCases : List ExecCase := [
  stderrCase "text" [warns "eprint(\"e1\");" [.text "e1"], prints "\"o1\"" "o1", warns "eprintln(\"e2\");" [.line "e2"], printlns "\"o2\"" "o2", warns "eprintln();" [.blank], warns "eprint(\"\");" [.text ""], warns "eprint(\"e3\");" [.text "e3"]],
  stderrCase "interpolated" [quietly "int code = 42;", warns "eprint(\"error: \");" [.text "error: "], warns "eprintln(\"code={code}\");" [.line "code=42"], warns "eprintln(\"{code:x}|{code + 1}\");" [.line "2a|43"]],
  stderrCase "stdout_only" [printlns "\"o\"" "o", prints "5" "5"],
  stderrCase "bytes" [warns "eprintln(\"A\\x01é\\x7f\");" [.line "A\x01é\x7f"], built "a" "A\x00B", warns "eprintln(a);" [.line "A\x00B"], built "s" "\x00\x00", warns "eprint(s);" [.text "\x00\x00"], warns "eprintln(s);" [.line "\x00\x00"]] [] [Op12.fromBytesImport],
  stderrCase "long" [quietly "string base = \"abcdefgh\";", warns "eprintln(base.repeat(9000));" [.line (String.join (List.replicate 9000 "abcdefgh"))], warns "for (int i = 0; i < 500; i++) { eprint(\"{i},\"); }" ((List.range 500).map fun i => .text s!"{i},")],
  stderrCase "function" [warns "warn(\"x\", 3);" [.text "x", .line " 3"], warns "eprintln(tag(7));" [.line "<7>"]] ["void warn(string what, int n) {\n    eprint(what);\n    eprintln(\" {n}\");\n}", "string tag(int n) { return \"<{n}>\"; }"] ]

def byteBatches : List Batch := [{ name := "bytes", cases := bytesCases ++ stderrCases, cSources := [("capture.c", captureSource)] }]

end CmVerify.Items.Cm.Builtin05
