/-!
# コンパイラの上限に達するプログラム

- `time_`、`option_`: コード生成の時間の上限と、出力の大きさの上限の指定
- `size_`: オブジェクトファイル、型、固定長配列の大きさ
- `depth_`: 文、式、型、条件付きコンパイルの入れ子の深さ
- `count_`: 1つのプログラムに並ぶ、文や宣言などの数
- `grow_`: 型の展開の深さ（終わりの無い展開を含む）
- `cut_`: コンパイラの内部の解析と比較の、打ち切りの上限

名前の最後に `_small` が付くものは、上限に達しない大きさの、同じ形のプログラムである。
-/

namespace CmVerify.Items.Nat.Limit01

/-- 期待する終わり方 -/
inductive Want where
  /-- 書かれたとおりに動くか、上限の診断で止まる -/
  | either
  /-- 上限の診断で止まる -/
  | stop
  /-- 書かれたとおりに動く -/
  | run
  deriving Inhabited, BEq

structure Program where
  tag : String
  source : String
  /-- 書かれたとおりに動いたときの、出力の行 -/
  lines : List String
  want : Want := .either
  env : List (String × String) := []
  flags : List String := []
  /-- 診断にあるはずの文字列のどれか（空なら、上限を表す一般の語） -/
  reason : List String := []
  /-- コンパイルに時間がかかる（先に始めて、待つ時間を減らす） -/
  slow : Bool := false
  deriving Inhabited

/-- 同じ文字列を並べる -/
def rep (n : Nat) (s : String) : String := String.join (List.replicate n s)

/-- 番号ごとの文字列を並べる -/
def each (n : Nat) (f : Nat → String) : String := String.join ((List.range n).map f)

/-- 宣言と `main` の本体から、プログラムの全体を作る -/
def source (decls : String) (body : List String) : String :=
  "import std::io::println;\n\n" ++ decls ++ (if decls.isEmpty then "" else "\n\n") ++ "int main() {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "    return 0;\n}\n"

/-- 値を1つ出す文 -/
def out (e : String) : String := "println(\"{" ++ e ++ "}\");"

/-! ## 時間と、出力の大きさの指定 -/

/--
どの最適化レベルでも、コード生成に1秒より長くかかるプログラム（`-O0` では長い直線のコード、`-O3` では大きい配列の値渡しに時間がかかる）。

別の上限（深い入れ子）に先に達しないように、入れ子は浅くする。
-/
def heavy : Program := {
  tag := "", lines := ["6000", "9"], slow := true
  source := source "int[32][32] step(int[32][32] g, int k) {\n    for (int i = 0; i < 32; i++) {\n        g[i][i] = g[i][i] + k;\n    }\n    return g;\n}"
    (["int x = 0;"] ++ List.replicate 6000 "x = x + 1;" ++ [out "x", "int[32][32] g;",
     "for (int i = 0; i < 32; i++) { for (int j = 0; j < 32; j++) { g[i][j] = i + j; } }",
     "for (int k = 0; k < 3; k++) { g = step(g, k); }", out "g[3][3]"]) }

def times : List Program :=
  let plain : Program := { tag := "", source := source "" ["println(\"done\");"], lines := ["done"] }
  let limit (n : String) : List (String × String) := [("CM_CODEGEN_TIMEOUT", n)]
  let size (n : String) : List String := [s!"--max-output-size={n}"]
  [{ plain with tag := "time_zero", env := limit "0", want := .stop, reason := ["timeout after 0 seconds"] },
   { heavy with tag := "time_one", env := limit "1", reason := ["timeout after 1 seconds"] },
   { plain with tag := "time_normal", env := limit "60", want := .run },
   { plain with tag := "time_long", env := limit "9999999999", want := .run },
   { plain with tag := "option_zero", flags := size "0", want := .stop, reason := ["range 1-1024"] },
   { plain with tag := "option_over", flags := size "1025", want := .stop, reason := ["range 1-1024"] },
   { plain with tag := "option_first", flags := size "1", want := .run },
   { plain with tag := "option_last", flags := size "1024", want := .run }]

/-! ## オブジェクトファイル、型、固定長配列の大きさ -/

/--
`n` メガバイトのデータの領域を持つ、呼ばれない関数を置く（条件は、実行するまで決まらない）。
命令の領域に置くと、x86-64の命令を変換して動かす環境（Rosetta）で、変換に20秒より長くかかる。
-/
def object (n : Nat) (tag : String) (want : Want) : Program :=
  { tag := s!"size_{tag}", lines := ["done"], want
    source := source ("use libc { int getpid(); }\n\nvoid blob() {\n    __asm__(\".data\\n.space " ++ toString (n * 1000000) ++ "\\n.previous\");\n}") ["if (getpid() == 0) {", "    blob();", "}", "println(\"done\");"] }

/-- 配列へのポインタから、要素の数を求める（配列の値は作らない） -/
def array (tag count : String) (n : Nat) : Program :=
  { tag := s!"size_{tag}", lines := [toString n]
    source := source ("struct Buf {\n    int[" ++ count ++ "] data;\n}\n\nulong count(Buf* p) {\n    return p->data.len() as ulong;\n}") [out "count(null as Buf*)"] }

def sizes : List Program := [
  object 400 "object" .either, object 50 "object_small" .run,
  { tag := "size_type", lines := ["4294967296"], source := source "" [out "__sizeof__(int[1073741824])"] },
  { tag := "size_type_small", lines := ["4294967292"], want := .run, source := source "" [out "__sizeof__(int[1073741823])"] },
  { array "array_small" "4294967295" 4294967295 with want := .run },
  array "array" "4294967296" 4294967296,
  array "array_wrap" "4294967298" 4294967298,
  array "array_sum" "4294967296 + 3" 4294967299,
  array "array_huge" "18446744073709551618" 18446744073709551618,
  { tag := "size_array_name", lines := ["4294967297"], reason := ["4294967297"]
    source := source "const long BIG = 4294967297;" ["int[BIG] data;", out "data.len()"] }]

/-! ## 入れ子の深さ -/

/-- 同じ形を `n` 段重ねる（`f` は、段の番号から、始まりと終わりを作る） -/
def nest (n : Nat) (f : Nat → String × String) (inner : String) : String :=
  each n (fun i => (f i).1) ++ inner ++ String.join ((List.range n).reverse.map fun i => (f i).2)

/-- 文の入れ子。`after` は、`n` 段のときの `x` の値 -/
def statements : List (String × (Nat → String × String) × String × (Nat → Nat)) := [
  ("block", (fun _ => ("{ x++; ", " }")), "x = x * 2;", (fun n => (n + 1) * 2)),
  ("if", (fun _ => ("if (x > 0) { ", " }")), "x = 5;", (fun _ => 5)),
  ("else", (fun _ => ("if (x == 0) { x = 9; } else { ", " }")), "x = 5;", (fun _ => 5)),
  ("while", (fun _ => ("while (x < 3) { ", " }")), "x++;", (fun _ => 3)),
  ("for", (fun i => (s!"for (int i{i} = 0; i{i} < 1; i{i}++) \{ ", " }")), "x++;", (fun _ => 2)),
  ("switch", (fun _ => ("switch (x) { case(1) { ", " } else { } }")), "x = 5;", (fun _ => 5)),
  ("match", (fun _ => ("match (x) { 1 => { ", " } _ => { } }")), "x = 5;", (fun _ => 5))]

/-- 式の入れ子。`value` は、`n` 段のときの値 -/
def expressions : List (String × String × (String × String) × String × (Nat → Nat)) := [
  ("paren", "", ("(", ")"), "a", (fun _ => 7)),
  ("minus", "", ("-(", ")"), "a", (fun _ => 7)),
  ("sum", "", ("(a + ", ")"), "0", (fun n => n * 7)),
  ("ternary", "", ("(a > 0 ? ", " : 1)"), "a", (fun _ => 7)),
  ("call", "int same(int v) {\n    return v;\n}", ("same(", ")"), "a", (fun _ => 7))]

def depths : List Program :=
  (statements.flatMap fun (tag, f, inner, value) =>
    let make (n : Nat) (tag : String) (want : Want) : Program :=
      { tag := s!"depth_{tag}", want, lines := [toString (value n)], source := source "" ["int x = 1;", nest n f inner, out "x"] }
    [make 600 tag .either, make 30 s!"{tag}_small" .run]) ++
  (expressions.flatMap fun (tag, decls, pair, inner, value) =>
    let make (n : Nat) (tag : String) (want : Want) : Program :=
      { tag := s!"depth_{tag}", want, lines := [toString (value n)], source := source decls ["int a = 7;", "int x = " ++ nest n (fun _ => pair) inner ++ ";", out "x"] }
    [make 200000 tag .either, make 30 s!"{tag}_small" .run]) ++
  [{ tag := "depth_pointer", lines := ["done"], source := source ("int read(int" ++ rep 3000 "*" ++ " p) {\n    return 4;\n}") ["println(\"done\");"] },
   { tag := "depth_generic", lines := ["done"], source := source ("int read(" ++ rep 3000 "Option<" ++ "int" ++ rep 3000 " >" ++ " p) {\n    return 4;\n}") ["println(\"done\");"] },
   { tag := "depth_ifdef", lines := ["6"], source := source (rep 20000 "#ifndef NOT_DEFINED\n" ++ "int value() {\n    return 6;\n}\n" ++ rep 20000 "#endif\n") [out "value()"] }]

/-! ## 並ぶ数 -/

def counts : List Program :=
  let make (tag : String) (decls : String) (body lines : List String) (want : Want := .either) : Program := { tag := s!"count_{tag}", lines, want, source := source decls body }
  let pick : List String := [out "pick(0)", out "pick(999)", out "pick(100000)"]
  let space (n : Nat) (tag : String) (want : Want) : Program :=
    make tag ("namespace big {\n" ++ each n (fun i => s!"    int f{i}(int x) \{\n        return x + {i};\n    }\n") ++ "}") [out "big::f0(1)", out s!"big::f{n - 1}(1)"] ["1", toString n] want
  let faces (n : Nat) (tag : String) (want : Want) : Program :=
    make tag (each n (fun i => s!"interface I{i} \{ int m{i}(); }\n") ++ "\nstruct P { int x; }\nimpl P for I0 {\n    int m0() {\n        return self.x;\n    }\n}") ["P p = P{x: 4};", out "p.m0()"] ["4"] want
  let same (n : Nat) (tag : String) (want : Want) : Program :=
    make tag "struct P {\n    int a;\n    int b;\n}" (["P p = P{a: 1, b: 2};"] ++ (List.range n).map (fun i => s!"p.a = {i};") ++ [out "p.a", out "p.b"]) [toString (n - 1), "2"] want
  [make "arms" ("int pick(int v) {\n    return match (v) {\n" ++ each 1000 (fun i => s!"        {i} => {i * 3},\n") ++ "        _ => -1,\n    };\n}") pick ["0", "2997", "-1"],
   make "arm_blocks" ("int pick(int v) {\n    int r = 0;\n    match (v) {\n" ++ each 1000 (fun i => s!"        {i} => \{ r = {i * 3}; }\n") ++ "        _ => { r = -1; }\n    }\n    return r;\n}") pick ["0", "2997", "-1"],
   space 5001 "namespace" .either, space 5000 "namespace_small" .run,
   faces 10001 "interfaces" .either, faces 10000 "interfaces_small" .run,
   same 1001 "same" .either, same 900 "same_small" .run,
   make "lines" "" (["int x = 1;"] ++ List.replicate 34000 "x = x + 1;" ++ [out "x"]) ["34001"],
   make "variants" ("enum Big {\n" ++ ",\n".intercalate ((List.range 6000).map fun i => s!"    V{i} = {i}") ++ "\n}") ["Big a = Big::V5999;", out "a as int"] ["5999"],
   make "fields" ("struct Wide {\n" ++ each 6000 (fun i => s!"    int f{i};\n") ++ "}") ["Wide w;", "w.f0 = 3;", "w.f5999 = 4;", out "w.f0", out "w.f5999"] ["3", "4"],
   make "methods" ("struct S { int n; }\nimpl S {\n" ++ each 5001 (fun i => s!"    int m{i}() \{\n        return self.n + {i};\n    }\n") ++ "}") ["S s = S{n: 1};", out "s.m0()", out "s.m5000()"] ["1", "5001"],
   make "parameters" ("int ends(" ++ ", ".intercalate ((List.range 2000).map fun i => s!"int a{i}") ++ ") {\n    return a0 + a1999;\n}") [out ("ends(" ++ ", ".intercalate ((List.range 2000).map fun i => toString (i + 1)) ++ ")")] ["2001"],
   make "holes" "" ["int a = 3;", "string s = \"" ++ rep 1000 "{a}" ++ "\";", out "s.len()"] ["1000"],
   make "text" "" ["string s = \"" ++ rep 100000 "abcdefghij" ++ "\";", out "s.len()"] ["1000000"]]

/-! ## 型の展開 -/

/-- 終わりの無い展開を断る診断にあるはずの語 -/
def endless : List String := ["limit", "exceed", "too deep", "recursive", "infinite size", "cycl", "circular", "itself"]

/-- 繰り返しの回数（いつも3）。範囲が分からない値も返しうる形にして、最適化で展開が消えないようにする -/
def rounds : String := "use libc { int getpid(); }\n\nint rounds() {\n    return getpid() > 0 ? 3 : getpid();\n}\n\n"

def grows : List Program :=
  let make (tag : String) (decls : String) (body lines : List String) (want : Want := .either) : Program := { tag := s!"grow_{tag}", lines, want, reason := endless, source := source decls body }
  let chain (n : Nat) : String := each (n - 1) (fun i => s!"<T> T step{i}(T v) \{\n    return step{i + 1}(v);\n}\n") ++ s!"<T> T step{n - 1}(T v) \{\n    return v;\n}"
  let box : String := rounds ++ "struct Box<T> {\n    T v;\n    int tag;\n}\n\n"
  let up (name next : String) : String := s!"<T> int {name}(T v, int n) \{\n    if (n == 0) \{\n        return __sizeof__(T) as int;\n    }\n    Box<T> b = Box<T>\{v: v, tag: n};\n    return {next}(b, n - 1);\n}"
  [{ make "call" (chain 65) [out "step0(7)"] ["7"] with reason := [] },
   make "call_small" (chain 40) [out "step0(7)"] ["7"] .run,
   make "self" (box ++ up "dig" "dig") [out "dig(7, 0)", out "dig(7, rounds())"] ["4", "16"],
   make "pair" (box ++ up "up" "down" ++ "\n" ++ up "down" "up") [out "up(7, 0)", out "up(7, rounds())"] ["4", "16"],
   make "method" (box ++ "impl<T> Box<T> {\n    int depth(int n) {\n        if (n == 0) {\n            return self.tag;\n        }\n        Box<Box<T>> up;\n        up.tag = self.tag + 1;\n        return up.depth(n - 1);\n    }\n}") ["Box<int> b = Box<int>{v: 1, tag: 1};", out "b.depth(0)", out "b.depth(rounds())"] ["1", "4"],
   { make "field" "struct P<T> {\n    int n;\n    P<P<T>>[] next;\n}" ["P<int> p;", "p.n = 3;", out "p.n"] ["3"] with slow := true },
   make "value" "struct A {\n    int x;\n    A a;\n}" ["println(\"done\");", out "__sizeof__(A)"] ["done"] .stop,
   make "values" "struct A {\n    int x;\n    B b;\n}\nstruct B {\n    int y;\n    A a;\n}" ["println(\"done\");", out "__sizeof__(A)"] ["done"] .stop,
   make "alias" "typedef A = B;\ntypedef B = A;" ["A x;", "println(\"done\");"] ["done"] .stop]

/-! ## 内部の解析の打ち切り -/

/-- `n` 段の入れ子の構造体の比較（一番内側だけが文字列を持つ） -/
def equal (n : Nat) (tag : String) (want : Want) : Program :=
  let path := rep n ".v" ++ ".s"
  { tag := s!"cut_{tag}", want, lines := ["true", "false"]
    source := source ("struct S0 { string s; }\n" ++ each (n - 1) (fun i => s!"struct S{i + 1} \{ S{i} v; }\n") ++ s!"struct S{n} with Eq \{ S{n - 1} v; }\n\nstring word(int k) \{\n    return \"w\{k}\";\n}")
      [s!"S{n} a;", s!"a{path} = word(1);", s!"S{n} b;", s!"b{path} = word(1);", s!"S{n} c;", s!"c{path} = word(2);", out "a == b", out "a == c"] }

def cuts : List Program := [
  equal 9 "equal" .either, equal 8 "equal_small" .run,
  { tag := "cut_match", lines := ["1", "2"], slow := true
    source := source ("int pick(int v) {\n    int r = 0;\n    match (v) {\n" ++ each 145 (fun i => s!"        {i} => \{ r = 1; }\n") ++ "        _ => { r = 2; }\n    }\n    return r;\n}") [out "pick(3)", out "pick(100000)"] },
  { tag := "cut_while", lines := ["3"], source := source "" ["int x = 1;", nest 60 (fun _ => ("while (x < 3) { ", " }")) "x++;", out "x"] },
  { tag := "cut_global", lines := ["300"], want := .run, source := source ("int seed = " ++ rep 300 "(1 + " ++ "0" ++ rep 300 ")" ++ ";") [out "seed"] }]

/-- 全てのプログラム（大きい文字列を持つので、動かすときにだけ作る） -/
def programs (_ : Unit) : List Program :=
  let all := times ++ sizes ++ depths ++ counts ++ grows ++ cuts
  all.filter (·.slow) ++ all.filter (!·.slow)

end CmVerify.Items.Nat.Limit01
