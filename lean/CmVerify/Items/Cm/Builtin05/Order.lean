import CmVerify.Items.Cm.Builtin05.Values

/-!
# CM-BUILTIN-05 の、出力の順と、途中で終わるプログラム

- `order_`: 関数、再帰、ループ、`defer`、デストラクタ、`match`、関数の引数の中からの出力が、実行した順に並ぶこと
- `count_`: 多くの回数の出力が、欠けずに並ぶこと
- `end_`: 改行で終わらない出力の後や、0以外の戻り値で `main` が終わるときに、それまでの出力が残ること
- `stop_`: `exit`、ゼロ除算、`panic` などで止まるときに、それまでの出力が残ること
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Print (Out)

def fnOf (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 作成と破棄を出力する構造体 -/
def trackedDecl : String := "struct Track { int id; }\nimpl Track {\n    self(int id) {\n        self.id = id;\n        print(\"+\");\n        println(id);\n    }\n    ~self() {\n        print(\"-\");\n        println(self.id);\n    }\n}"

/-- 再帰の前と後に出力する関数の、出力の並び -/
def nested : Nat → List Out
  | 0 => [.text "0", .line "."]
  | n + 1 => [.text (toString (n + 1)), .text ">"] ++ nested n ++ [.text "<", .line (toString (n + 1))]

/-- フィボナッチの数列の木をたどる関数の、出力の並び -/
def tree : Nat → List Out
  | 0 => [.text "a"]
  | 1 => [.text "b"]
  | n + 2 => [.text "("] ++ tree (n + 1) ++ [.text (toString (n + 2))] ++ tree n ++ [.text ")"]

def orderCases : List ExecCase := [
  written "order_calls" [fnOf "void leaf(int n)" ["print(\"leaf \");", "println(n);"], fnOf "void branch(int n)" ["print(\"in \");", "println(n);", "leaf(n * 10);", "print(\"out \");", "println(n);"]] ["println(\"start\");", "branch(1);", "leaf(5);", "branch(2);", "println(\"end\");"] ["start", "in 1", "leaf 10", "out 1", "leaf 5", "in 2", "leaf 20", "out 2", "end"],
  written "order_recursion" [fnOf "void nested(int n)" ["if (n == 0) {", "    print(0);", "    println(\".\");", "    return;", "}", "print(n);", "print(\">\");", "nested(n - 1);", "print(\"<\");", "println(n);"]] ["nested(12);"] (Print.rows (nested 12)),
  written "order_tree" [fnOf "void tree(int n)" ["if (n < 2) {", "    print(n == 0 ? \"a\" : \"b\");", "    return;", "}", "print(\"(\");", "tree(n - 1);", "print(n);", "tree(n - 2);", "print(\")\");"]] ["tree(9);", "println(\"\");"] (Print.rows (tree 9)),
  written "order_defer" [fnOf "int deferred(int n)" ["defer println(\"first\");", "defer {", "    print(\"second \");", "    println(n);", "}", "println(\"body\");", "if (n > 2) {", "    println(\"early\");", "    return n;", "}", "println(\"late\");", "return 0;"]] ["println(deferred(1));", "println(deferred(3));"] ["body", "late", "second 1", "first", "0", "body", "early", "second 3", "first", "3"],
  written "order_destructor" [trackedDecl, fnOf "void owners(bool early)" ["Track a(1);", "{", "    Track b(2);", "    println(\"block\");", "}", "if (early) {", "    println(\"early\");", "    return;", "}", "Track c(3);", "println(\"last\");"]] ["owners(false);", "println(\"--\");", "owners(true);"] ["+1", "+2", "block", "-2", "+3", "last", "-3", "-1", "--", "+1", "+2", "block", "-2", "early", "-1"],
  written "order_loop" [] ["for (int i = 0; i < 4; i++) {", "    if (i == 1) {", "        continue;", "    }", "    print(i);", "    int j = 0;", "    while (true) {", "        if (j == i) {", "            break;", "        }", "        print(\"-\");", "        j++;", "    }", "    println(\";\");", "}"] ["0;", "2--;", "3---;"],
  -- 引数の式の中からの出力は、引数の値の出力より前に出る
  written "order_argument" [fnOf "int inner(int n)" ["print(\"inner \");", "println(n);", "return n + 1;"]] ["println(inner(5));", "print(inner(7));", "println(\"\");", "println(inner(inner(1)));"] ["inner 5", "6", "inner 7", "8", "inner 1", "inner 2", "3"],
  written "order_argument_text" [fnOf "string word(string s)" ["println(\"word\");", "return s + s;"]] ["println(word(\"ab\"));", "print(\"<\");", "print(word(\"c\"));", "println(\">\");"] ["word", "abab", "<word", "cc>"],
  written "order_condition" [fnOf "bool seen(string s, bool r)" ["print(s);", "return r;"]] ["if (seen(\"a\", false) && seen(\"b\", true)) {", "    println(\"yes\");", "} else {", "    println(\"no\");", "}", "if (seen(\"c\", true) || seen(\"d\", true)) {", "    println(\"yes\");", "}", "println(seen(\"e\", true));"] ["ano", "cyes", "etrue"],
  written "order_method" ["struct Log { int depth; }", "interface Speak { void speak(); }", "impl Log {\n    void step() {\n        self.depth = self.depth + 1;\n        print(\"step \");\n        println(self.depth);\n    }\n}", "impl Log for Speak {\n    void speak() {\n        print(\"speak \");\n        println(self.depth);\n    }\n}"] ["Log log = Log{depth: 0};", "log.step();", "log.step();", "log.speak();", "Speak voice = log;", "voice.speak();", "log.step();"] ["step 1", "step 2", "speak 2", "speak 2", "step 3"],
  written "order_types" ["enum Hue { RED, GREEN = 5, BLUE }"] ["int n = 1;", "long l = -2;", "bool b = false;", "char c = 'z';", "double d = 0.5;", "string s = \"t\";", "Hue hue = Hue::GREEN;", "print(n);", "print(l);", "print(b);", "print(c);", "print(d);", "print(s);", "print(hue);", "println(n);", "println(l);", "println(b);", "println(c);", "println(d);", "println(s);", "println(hue);", "print(\"{n}{s}\");", "println(\"{l}{c}\");"] ["1-2falsez0.5t51", "-2", "false", "z", "0.5", "t", "5", "1t-2z"],
  written "order_blank" [] ["println();", "println(\"a\");", "println();", "println(\"\");", "print(\"\");", "print(\"b\");", "println();", "print(\"c\");", "println(\"\");"] ["", "a", "", "", "b", "c"] ]

def countCases : List ExecCase := [
  written "count_lines" [] ["for (int i = 0; i < 3000; i++) {", "    println(i);", "}"] ((List.range 3000).map fun (i : Nat) => toString i),
  written "count_prints" [] ["for (int i = 0; i < 20000; i++) {", "    print(i % 10);", "}", "println(\"\");"] [String.join ((List.range 20000).map fun (i : Nat) => toString (i % 10))],
  written "count_mixed" [] ["for (int i = 0; i < 1500; i++) {", "    print(\"{i}:\");", "    print(i % 3 == 0);", "    print(' ' as char);", "    if (i % 7 == 6) {", "        println(i * 1000000);", "    }", "}", "println(\"\");"]
    (Print.rows ((List.range 1500).flatMap (fun (i : Nat) => [Out.text s!"{i}:", .text (toString (i % 3 == 0)), .text " "] ++ (if i % 7 == 6 then [.line (toString (i * 1000000))] else [])) ++ [.line ""])),
  written "count_empty" [] ["for (int i = 0; i < 500; i++) {", "    println();", "    print(\"\");", "}", "println(\"end\");"] (List.replicate 500 "" ++ ["end"]),
  written "count_long_lines" [] ["string base = \"0123456789\";", "for (int i = 1; i <= 40; i++) {", "    println(base.repeat(i * 50));", "}"] ((List.range 40).map fun (i : Nat) => String.join (List.replicate ((i + 1) * 50) "0123456789")) ]

/-! ## 途中で終わるプログラム -/

/-- プログラムの全体を書いた検査 -/
def wholeCase (name : String) (decls body : List String) (expect : List String) (ending : Ending := .normal) (imports : List String := []) : ExecCase :=
  { name, whole := some ("\n".intercalate (["std::io::println", "std::io::print"].map (s!"import {·};") ++ imports.map (s!"import {·};") ++ [""] ++ decls ++ (if decls.isEmpty then [] else [""]) ++ [fnOf "int main()" body, ""])), expect := exacts expect, ending }

def endCases : List ExecCase := [
  wholeCase "end_print" [] ["println(\"first\");", "print(\"last\");", "return 0;"] ["first", "last"],
  wholeCase "end_print_only" [] ["print(5);", "return 0;"] ["5"],
  wholeCase "end_nothing" [] ["return 0;"] [] (.stop 0),
  wholeCase "end_no_return" [] ["print(\"a\");", "print(true || false);"] ["atrue"],
  wholeCase "end_code" [] ["println(\"x\");", "print(\"partial\");", "return 3;"] ["x", "partial"] (.stop 3),
  wholeCase "end_early" [] ["println(\"x\");", "for (int i = 0; i < 10; i++) {", "    if (i == 4) {", "        return 7;", "    }", "    print(i);", "}", "println(\"never\");", "return 0;"] ["x", "0123"] (.stop 7),
  wholeCase "end_defer" [] ["defer print(\"deferred\");", "print(\"body \");", "return 2;"] ["body deferred"] (.stop 2),
  wholeCase "end_destructor" [trackedDecl] ["Track a(4);", "print(\"body \");", "return 0;"] ["+4", "body -4"],
  wholeCase "end_many" [] ["for (int i = 0; i < 9000; i++) {", "    print(i % 10);", "}", "return 1;"] [String.join ((List.range 9000).map fun (i : Nat) => toString (i % 10))] (.stop 1),
  wholeCase "end_long" [] ["string base = \"abcdefgh\";", "print(base.repeat(8192));", "return 0;"] [String.join (List.replicate 8192 "abcdefgh")] ]

def divideDecl : String := fnOf "int divide(int a, int b)" ["return a / b;"]
def exitDecl : String := "use libc { void exit(int code); }"

/-- 止まる前の改行していない出力（止まるときの文面が同じ行に続いてもよい） -/
def openLine (s : String) : Line := .unspec s!"「{s}」で始まる" (·.startsWith s) "止まる前の改行していない出力"

/-- 途中で止まるプログラム（最後の行だけを `last` で比べる） -/
def stopCase (name : String) (decls body : List String) (expect : List String) (last : Line) (ending : Ending) (imports : List String := []) : ExecCase :=
  { wholeCase name decls body [] ending imports with expect := exacts expect ++ [last] }

def stopCases : List ExecCase := [
  wholeCase "stop_exit" [exitDecl] ["println(\"before\");", "print(\"partial\");", "exit(4);", "println(\"never\");", "return 0;"] ["before", "partial"] (.stop 4),
  wholeCase "stop_exit_zero" [exitDecl] ["print(\"partial\");", "exit(0);", "return 1;"] ["partial"] (.stop 0),
  wholeCase "stop_exit_function" [exitDecl, fnOf "void leave(int n)" ["print(\"leave \");", "print(n);", "exit(n);"]] ["println(\"before\");", "leave(9);", "println(\"never\");", "return 0;"] ["before", "leave 9"] (.stop 9),
  wholeCase "stop_exit_many" [exitDecl] ["for (int i = 0; i < 9000; i++) {", "    print(i % 10);", "}", "exit(2);", "return 0;"] [String.join ((List.range 9000).map fun (i : Nat) => toString (i % 10))] (.stop 2),
  -- ゼロ除算は、文書の文面（`integer division by zero`）を出力して止まる
  stopCase "stop_divide" [divideDecl] ["println(divide(8, 2));", "print(\"a\");", "println(true || false);", "println(divide(1, 0));", "println(\"never\");", "return 0;"] ["4", "atrue"] (.exact Spec.divZeroMsg "ゼロ除算の文面") (.abort []),
  stopCase "stop_divide_open" [divideDecl] ["println(\"before\");", "print(\"partial\");", "print(divide(1, 0));", "return 0;"] ["before"] (openLine "partial") (.abort []),
  stopCase "stop_divide_many" [divideDecl] ["for (int i = 0; i < 5000; i++) {", "    print(i % 10);", "}", "println(\"\");", "for (int i = 0; i < 100; i++) {", "    println(divide(100, 50 - i));", "}", "return 0;"]
    ([String.join ((List.range 5000).map fun (i : Nat) => toString (i % 10))] ++ (List.range 50).map fun (i : Nat) => toString (100 / (50 - i))) (.exact Spec.divZeroMsg "ゼロ除算の文面") (.abort []),
  -- `panic` は、文面を出力して止まる（文面をどちらの出力へ書くかは、文書に書かれていない）
  stopCase "stop_panic" [] ["println(\"before\");", "print(\"partial\");", "panic(\"stopped\");", "println(\"never\");", "return 0;"] ["before"] (openLine "partial") (.abort []) ["std::debug::panic"] ]

def orderBatches : List Batch := [{ name := "order", cases := orderCases }, { name := "count", cases := countCases }, { name := "end", cases := endCases ++ stopCases }]

end CmVerify.Items.Cm.Builtin05
