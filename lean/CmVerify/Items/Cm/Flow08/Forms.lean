import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-08 のうち、文書の例と、`defer` に書く文と、戻り値の型

`defer` に書く文の種類、`defer` を書く関数の種類、戻り値の型を変えて、実行する時機を確かめる。
デストラクタとの順序と、`defer` が参照する変数の `move` を拒否することも確かめる。
-/

namespace CmVerify.Items.Cm.Flow08

open CmVerify.Gen.Flow

/-! ## 文書の例 -/

/-- 標準の `main` を持つ、プログラムの全体 -/
def program (name : String) (decls body lines : List String) : ExecCase :=
  { name, whole := some ("\n\n".intercalate (["import std::io::println;"] ++ decls ++ [s!"int main() \{\n{"\n".intercalate (body.map ("    " ++ ·))}\n}"]) ++ "\n"), expect := lines.map (Line.exact · name) }

def exampleCases : List ExecCase :=
  [ -- `control-flow.md` の「defer文」
    written "example_order" ["order();"] ["Start", "1st", "2nd", "3rd"]
      ["void order() {\n    defer println(\"3rd\");\n    defer println(\"2nd\");\n    defer println(\"1st\");\n    println(\"Start\");\n}"],
    written "example_branch" ["branch_example(1);", "branch_example(-1);"] ["positive", "positive done", "end", "end"]
      ["void branch_example(int x) {\n    if (x > 0) {\n        defer println(\"positive done\");\n        println(\"positive\");\n    }\n    println(\"end\");\n}"],
    written "example_resource" ["process_file();"] ["Opening file", "Processing...", "Closing file"]
      ["void process_file() {\n    println(\"Opening file\");\n    defer println(\"Closing file\");\n    println(\"Processing...\");\n}"],
    written "example_error" ["println(\"{divide(7, 2)}\");", "println(\"{divide(7, 0)}\");"] ["divide() finished", "3", "Error: division by zero", "divide() finished", "-1"]
      ["int divide(int a, int b) {\n    defer println(\"divide() finished\");\n    if (b == 0) {\n        println(\"Error: division by zero\");\n        return -1;\n    }\n    return a / b;\n}"],
    -- 10.5節（`main` の本体の `defer`）
    program "example_main" [] ["int n = 1;", "defer println(\"last\");", "if (n > 100) {", "    defer println(\"never\");", "}", "println(\"end\");", "return 0;"] ["end", "last"],
    program "example_main_early" [] ["defer println(\"last\");", "for (int i = 0; i < 3; i++) {", "    defer println(\"loop {i}\");", "    if (i == 1) { return 0; }", "}", "println(\"never\");", "return 1;"]
      ["loop 0", "loop 1", "last"],
    -- `control-flow.md` の「deferが参照する変数のmove（v0.18.0）」
    written "example_move" ["Buf a = Buf { id: 1 };", "{", "    defer println(\"defer sees {a.id}\");", "    println(\"working\");", "}", "consume(move a);"] ["working", "defer sees 1", "consume 1"]
      ["struct Buf { int id; }", "void consume(Buf b) {\n    println(\"consume {b.id}\");\n}"] ]

/-! ## `defer` に書く文 -/

/-- ブロックの中で `defer` を登録し、ブロックの中と外で、行を出す検査 -/
def formCase (name : String) (before : List String) (deferred : List String) (inside after : List String) (lines : List String) (decls : List String := []) : ExecCase :=
  written s!"form_{name}" (before ++ ["{"] ++ (deferred ++ inside).map ("    " ++ ·) ++ ["}"] ++ after) lines decls

def formCases : List ExecCase :=
  [ formCase "step" ["int i = 5;"] ["defer i++;"] ["println(\"in {i}\");"] ["println(\"out {i}\");"] ["in 5", "out 6"],
    formCase "assign" ["int i = 5;"] ["defer i = 9;"] ["println(\"in {i}\");"] ["println(\"out {i}\");"] ["in 5", "out 9"],
    formCase "compound" ["int i = 5;"] ["defer i *= 3;", "defer i += 2;"] ["println(\"in {i}\");"] ["println(\"out {i}\");"] ["in 5", "out 21"],
    formCase "push" ["int[] xs = [1];"] ["defer xs.push(2);"] ["println(\"in {xs.len()}\");"] ["println(\"out {xs.len()} {xs[1]}\");"] ["in 1", "out 2 2"],
    formCase "element" ["int[3] xs = [1, 2, 3];", "int k = 1;"] ["defer xs[k] = 20;"] ["k = 2;", "println(\"in {xs[1]} {xs[2]}\");"] ["println(\"out {xs[1]} {xs[2]}\");"] ["in 2 3", "out 2 20"],
    formCase "field" ["Duo d = Duo { left: 1, right: 2 };"] ["defer d.right = d.left + 40;"] ["d.left = 5;", "println(\"in {d.right}\");"] ["println(\"out {d.right}\");"] ["in 2", "out 45"]
      ["struct Duo { int left; int right; }"],
    formCase "pointer" ["int v = 1;", "int* p = &v;"] ["defer *p = 8;"] ["println(\"in {v}\");"] ["println(\"out {v}\");"] ["in 1", "out 8"],
    formCase "method" ["Meter m = Meter { n: 3 };"] ["defer m.add(4);"] ["println(\"in {m.n}\");"] ["println(\"out {m.n}\");"] ["in 3", "add 4", "out 7"]
      ["struct Meter { int n; }", "impl Meter {\n    void add(int d) {\n        println(\"add {d}\");\n        self.n += d;\n    }\n}"],
    -- 実引数は、登録したときではなく、実行したときに評価する
    formCase "argument" ["int i = 5;"] ["defer note(i * 2);"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "note 12", "out"] ["void note(int v) {\n    println(\"note {v}\");\n}"],
    formCase "if" ["int i = 5;"] ["defer if (i > 5) { println(\"big\"); } else { println(\"small\"); }"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "big", "out"],
    formCase "loop" [] ["defer {", "    for (int i = 0; i < 6; i++) {", "        if (i == 1) { continue; }", "        if (i == 4) { break; }", "        println(\"i {i}\");", "    }", "}"] ["println(\"in\");"]
      ["println(\"out\");"] ["in", "i 0", "i 2", "i 3", "out"],
    -- `defer` の本体の変数は、囲むブロックの、後で宣言した変数と名前が重なってもよい
    formCase "local" [] ["defer {", "    int t = 3;", "    t += 4;", "    println(\"t {t}\");", "}"] ["println(\"in\");"] ["println(\"out\");"] ["in", "t 7", "out"],
    formCase "nested" [] ["defer {", "    defer println(\"inner\");", "    println(\"body\");", "}"] ["println(\"in\");"] ["println(\"out\");"] ["in", "body", "inner", "out"],
    formCase "match" ["int i = 5;"] ["defer match (i) { 5 => { println(\"five\"); } _ => { println(\"other\"); } }"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "other", "out"],
    formCase "match_value" ["int i = 5;"] ["defer println(match (i) { 5 => \"five\", _ => \"other\" });"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "other", "out"],
    formCase "switch" ["int i = 5;"] ["defer switch (i) { case(5) { println(\"five\"); } else { println(\"other\"); } }"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "other", "out"],
    formCase "while" ["int i = 1;"] ["defer while (i < 3) { println(\"i {i}\"); i++; }"] ["println(\"in\");"] ["println(\"out {i}\");"] ["in", "i 1", "i 2", "out 3"],
    formCase "ternary" ["int i = 5;"] ["defer println(i > 5 ? \"big\" : \"small\");"] ["i = 6;", "println(\"in\");"] ["println(\"out\");"] ["in", "big", "out"],
    formCase "text" ["string s = \"a\";"] ["defer println(s + \"!\");"] ["s = s + \"b\";", "println(\"in\");"] ["println(\"out\");"] ["in", "ab!", "out"] ]

/-! ## `defer` を書く関数 -/

def ownerCases : List ExecCase :=
  [ written "owner_method" ["Meter m = Meter { n: 3 };", "println(\"{m.twice()}\");", "println(\"{m.n}\");"] ["body 3", "leave 3", "6", "4"]
      ["struct Meter { int n; }", "impl Meter {\n    int twice() {\n        defer {\n            println(\"leave {self.n}\");\n            self.n += 1;\n        }\n        println(\"body {self.n}\");\n        return self.n * 2;\n    }\n}"],
    written "owner_static" ["println(\"{Maker::make(4)}\");"] ["body", "leave 4", "40"]
      ["struct Maker { int n; }", "impl Maker {\n    static int make(int k) {\n        defer println(\"leave {k}\");\n        println(\"body\");\n        return k * 10;\n    }\n}"],
    written "owner_constructor" ["Meter m(5);", "println(\"n {m.n}\");"] ["body 5", "leave 5", "n 5"]
      ["struct Meter { int n; }", "impl Meter {\n    self(int k) {\n        defer println(\"leave {self.n}\");\n        self.n = k;\n        println(\"body {self.n}\");\n    }\n}"],
    written "owner_generic" ["println(\"{pass(7)}\");", "string s = \"abc\";", "println(\"{pass(s)}\");"] ["body", "leave", "7", "body", "leave", "abc"]
      ["<T> T pass(T v) {\n    defer println(\"leave\");\n    println(\"body\");\n    return v;\n}"],
    written "owner_lambda" ["int[] xs = [1, 2];", "int[] ys = xs.map((int v) => {", "    defer println(\"leave {v}\");", "    println(\"body {v}\");", "    return v * 2;", "});", "println(\"{ys[0]} {ys[1]}\");"]
      ["body 1", "leave 1", "body 2", "leave 2", "2 4"],
    written "owner_interface" ["Named n = Named { id: 3 };", "Speaker* p = &n;", "println(\"{p->speak(2)}\");"] ["body", "leave 3 2", "5"]
      ["interface Speaker { int speak(int k); }", "struct Named { int id; }",
        "impl Named for Speaker {\n    int speak(int k) {\n        defer println(\"leave {self.id} {k}\");\n        println(\"body\");\n        return self.id + k;\n    }\n}"] ]

/-! ## 戻り値の型 -/

/-- 戻り値にした変数を、`defer` が書き換える検査（「deferが変数を書き換えても返却値には影響しない」） -/
def valueCase (t : ValueType) : ExecCase :=
  let fn := s!"value_{t.name}"
  { written fn ["for (int x = 0; x < 2; x++) {", s!"    {t.show}({fn}(x));", "}"] []
      (t.decls ++ [t.showText, s!"{t.type} {fn}(int x) \{\n    {t.type} v = {t.source 0};\n    if (x > 0) \{ v = {t.source 1}; }\n    defer v = {t.source 2};\n    return v;\n}"]) with
    expect := [.exact (t.line 0) s!"{fn}(0)", .exact (t.line 1) s!"{fn}(1)"] }

/-- スライスの中身を、変数の間で共有するか複製するかは、文書が定めていないので除く -/
def valueCases : List ExecCase := (valueTypes.filter (·.name != "slice")).map valueCase

/-! ## デストラクタとの順序 -/

/-- 番号を持ち、破棄するときに行を出す構造体 -/
def trackedDecls : List String :=
  ["struct Tracked { int id; }", "impl Tracked {\n    self(int id) {\n        self.id = id;\n    }\n    ~self() {\n        println(\"drop {self.id}\");\n    }\n}"]

/-- 奇数なら失敗を返す関数 -/
def oddFails : String := "Option<int> even_only(int x) {\n    if (x % 2 != 0) { return Option::None; }\n    return Option::Some(x);\n}"

/-- ブロックから抜ける文（名前、抜ける文、抜けないときと抜けるときの `x`、関数の戻り値の型、関数の最後の文） -/
def leaves : List (String × String × String × String) :=
  [ ("return", "if (x > 0) { return 10; }", "int", "return 20;"),
    ("break", "if (x > 0) { break; }", "int", "return 20;"),
    ("continue", "if (x > 0) { continue; }", "int", "return 20;"),
    ("attempt", "int v = even_only(x)?;", "Option<int>", "return Option::Some(20 + x);") ]

/-- 1回だけ反復するループの中のブロックを、最後まで進む呼び出しと、途中で抜ける呼び出しで通す検査 -/
def leaveCase (name leave type last : String) (outer inner : List String) (whole early : List String) : ExecCase :=
  let after := if name.endsWith "return" || name.endsWith "attempt" then [] else ["after"]
  written s!"drop_{name}" [s!"{name}(0);", "println(\"---\");", s!"{name}(1);"] (whole ++ ["after", "---"] ++ early ++ after)
    (trackedDecls ++ [oddFails, s!"{type} {name}(int x) \{\n    for (int i = 0; i < 1; i++) \{\n" ++ "\n".intercalate (outer.map ("        " ++ ·) ++ ["        {"] ++ (inner ++ [leave, "println(\"body\");"]).map ("            " ++ ·) ++
      ["        }", "        println(\"rest\");", "    }", "    println(\"after\");", s!"    {last}", "}"])])

/-- 抜けるブロックが1つだけのもの -/
def singleLeaveCases : List ExecCase :=
  leaves.map fun (name, leave, type, last) =>
    leaveCase s!"one_{name}" leave type last [] ["Tracked a(1);", "defer println(\"first {a.id}\");", "Tracked b(2);", "defer println(\"second {b.id}\");"]
      ["body", "second 2", "first 1", "drop 2", "drop 1", "rest"] ["second 2", "first 1", "drop 2", "drop 1"]

/-- 2つのブロックから一度に抜けるもの（内側のブロックの `defer` とデストラクタの後に、外側のブロックの `defer` とデストラクタを実行する） -/
def doubleLeaveCases : List ExecCase :=
  leaves.map fun (name, leave, type, last) =>
    leaveCase s!"two_{name}" leave type last ["Tracked a(1);", "defer println(\"outer {a.id}\");"] ["Tracked b(2);", "defer println(\"inner {b.id}\");"]
      ["body", "inner 2", "drop 2", "rest", "outer 1", "drop 1"] ["inner 2", "drop 2", "outer 1", "drop 1"]

def dropCases : List ExecCase :=
  singleLeaveCases ++ doubleLeaveCases ++
  [ -- 破棄されるときに、外側の変数へ書く値（鍵を持つ間だけ1になる）
    written "drop_guard" ["println(\"{use_lock(0)}\");", "println(\"{use_lock(1)}\");"] ["inner 1", "end 0", "outer 0", "0", "inner 1", "outer 0", "1"]
      ["struct Lock { int held; }", "struct Guard { Lock* target; }",
        "impl Guard {\n    self(Lock* t) {\n        self.target = t;\n        t->held = 1;\n    }\n    ~self() {\n        self.target->held = 0;\n    }\n}",
        "int use_lock(int x) {\n    Lock lock = Lock { held: 0 };\n    defer println(\"outer {lock.held}\");\n    {\n        Guard g(&lock);\n        defer println(\"inner {lock.held}\");\n        if (x > 0) { return 1; }\n    }\n    println(\"end {lock.held}\");\n    return 0;\n}"] ]

/-! ## `defer` が参照する変数の `move` -/

def moveCase (name : String) (body : List String) (decls : List String := []) : ExecCase :=
  { name := s!"refused_{name}", decls := ["struct R { int id; }", "void sink(R r) {\n    println(\"sink {r.id}\");\n}"] ++ decls, body, expect := []
    ending := .reject ["Cannot move variable 'a' while a registered defer uses it"] }

def moveCases : List ExecCase :=
  [ moveCase "move" ["R a = {id: 1};", "defer println(\"defer sees {a.id}\");", "sink(move a);"],
    moveCase "move_inner" ["R a = {id: 1};", "defer println(\"defer sees {a.id}\");", "if (a.id > 0) {", "    sink(move a);", "}"],
    moveCase "move_return" ["R b = giving();", "println(\"{b.id}\");"] ["R giving() {\n    R a = {id: 1};\n    defer println(\"defer sees {a.id}\");\n    return move a;\n}"],
    written "accepted_move" ["R a = {id: 1};", "R b = {id: 2};", "{", "    defer println(\"inner defer sees {b.id}\");", "}", "sink(move b);", "defer println(\"defer sees {a.id}\");", "println(\"end\");"]
      ["inner defer sees 2", "sink 2", "end", "defer sees 1"] ["struct R { int id; }", "void sink(R r) {\n    println(\"sink {r.id}\");\n}"] ]

end CmVerify.Items.Cm.Flow08
