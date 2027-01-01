import CmVerify.Item

/-!
# CM-CALL-08 への追加: 同じCの関数の、2つの宣言

`docs/design/CANONICAL_SPEC.md` の3.0節は、同じ外部の関数を2回宣言する書き方を受理すると定めている。
`docs/architecture/codegen-native/mir-to-llvm.md` は、2つの宣言の型が食い違うときは、最初の宣言を使うと定めている。
`docs/architecture/codegen/pointers-ffi/ffi-calls.md` は、宣言された型のとおりに実引数を渡すと定めている。

| 名前の始まり | 形 |
|---|---|
| `again_` | 同じ型の宣言を2回書く（宣言の4つの書き方の、全ての組） |
| `types_` | 型の違う宣言を2回書く（最初の宣言のとおりに、実引数と戻り値を受け渡す） |
| `library_` | 標準ライブラリの中でも宣言されているCの関数を、利用者のプログラムで宣言する |
| `plain_exit` | 宣言を書かずに `exit` を呼ぶ |

相手のCの関数は、一緒にリンクするCのソースに書く（`library_` はCライブラリの関数を使う）。
-/

namespace CmVerify.Items.Cm.Call08Extern

/-- 宣言の4つの書き方（名前と、宣言の文） -/
def forms : List (String × (String → String)) := [
  ("prefix", fun d => s!"extern \"C\" {d};"),
  ("block", fun d => s!"extern \"C\" \{ {d}; }"),
  ("use", fun d => s!"use libc \{ {d}; }"),
  ("bare", fun d => s!"extern {d};") ]

/-- Cの関数の仮引数と戻り値の形（`@` は関数の名前になる） -/
structure Shape where
  cm : String
  c : String
  call : String
  want : String
  deriving Inhabited

def shapes : List Shape := [
  { cm := "int @(int a, int b)", c := "int @(int a, int b) { return a * 10 + b; }", call := "@(3, 4)", want := "34" },
  { cm := "double @(double a, double b)", c := "double @(double a, double b) { return a * 10.0 + b; }", call := "@(0.5, 0.25)", want := "5.25" },
  { cm := "long @(long a, utiny b)", c := "long @(long a, unsigned char b) { return a * 10 + b; }", call := "@(4294967298, 200)", want := "42949673180" },
  { cm := "string @(string a, int b)", c := "const char* @(const char* a, int b) { return a + b; }", call := "@(text, 2)", want := "cdef" } ]

def named (n s : String) : String := s.replace "@" n

/-- 文字列を渡す呼び出しで使う変数 -/
def text : String := "string text = \"abcdef\";"

/-- 検査と、相手のCの関数 -/
abbrev Pair := ExecCase × String

/-- 同じ型の宣言を2回書く検査 -/
def again : List Pair :=
  (forms.zipIdx.flatMap fun (f, i) => forms.zipIdx.map fun (g, j) => (f, g, (i + j) % shapes.length)).map fun ((n, f), (m, g), k) =>
    let s := shapes[k]!
    let fn := s!"again_{n}_{m}"
    ({ name := fn, decls := [f (named fn s.cm), g (named fn s.cm)], body := [text, s!"println(\"\{{named fn s.call}}\");"], expect := [.exact s.want s!"{named fn s.call}"] }, named fn s.c)

/-- 型の違う2つの宣言（名前、最初の宣言、2つ目の宣言、Cの関数、呼び出し、期待する値） -/
def differing : List (String × String × String × String × String × String) := [
  ("double_int", "double @(double a, double b)", "double @(double a, int b)", "double @(double a, double b) { return a * 10.0 + b; }", "@(4.0, 0.5)", "40.5"),
  ("double_float", "double @(double a)", "float @(float a)", "double @(double a) { return a * 10.0; }", "@(1.1) == 11.0", "true"),
  ("long_int", "long @(long a)", "long @(int a)", "long @(long a) { return a + 1; }", "@(4294967298)", "4294967299"),
  ("int_utiny", "int @(int a)", "int @(utiny a)", "int @(int a) { return a + 1; }", "@(300)", "301"),
  ("int_long", "int @(int a)", "int @(long a)", "int @(int a) { return a + 1; }", "@(7)", "8"),
  ("int_double", "double @(double a, int b)", "double @(double a, double b)", "double @(double a, int b) { return a * 10.0 + b; }", "@(4.0, 3)", "43"),
  ("return_double_int", "double @(int a)", "int @(int a)", "double @(int a) { return a + 0.5; }", "@(7)", "7.5"),
  ("return_int_double", "int @(int a)", "double @(int a)", "int @(int a) { return a + 1; }", "@(7)", "8"),
  ("return_long_int", "long @(int a)", "int @(int a)", "long @(int a) { return (long)a << 33; }", "@(1)", "8589934592"),
  ("count_less", "int @(int a, int b)", "int @(int a)", "int @(int a, int b) { return a * 10 + b; }", "@(3, 4)", "34"),
  ("count_more", "int @(int a)", "int @(int a, int b)", "int @(int a) { return a + 1; }", "@(7)", "8"),
  ("string_pointer", "long @(string s)", "long @(void* s)", "#include <string.h>\nlong @(const char* s) { return (long)strlen(s); }", "@(text)", "6") ]

def types : List Pair :=
  differing.map fun (n, first, second, c, call, want) =>
    let fn := s!"types_{n}"
    ({ name := fn, decls := [s!"extern \"C\" {named fn first};", s!"extern \"C\" {named fn second};"], body := [text, s!"println(\"\{{named fn call}}\");"]
       expect := [.exact want s!"最初の宣言 `{named fn first}` のとおりの `{named fn call}`"] }, named fn c)

/-- 標準ライブラリの中でも宣言されている、Cの関数 -/
def library : List ExecCase := [
  { name := "library_getenv", imports := ["std::env::args"], decls := ["use libc { string getenv(string name); }"]
    body := ["string home = getenv(\"PATH\");", "println(\"{home.len() > 0}\");"], expect := [.exact "true" "文字列で受け取った `getenv(\"PATH\")`"] },
  { name := "library_write", decls := ["use libc { long write(int fd, string text, long n); }"]
    body := ["long n = write(1, \"abc\", 0);", "println(\"{n}\");"], expect := [.exact "0" "文字列を渡した `write`"] },
  { name := "library_strlen", decls := ["use libc { ulong strlen(cstring text); }"]
    body := ["cstring text = \"abcd\";", "ulong n = strlen(text);", "println(\"{n}\");"], expect := [.exact "4" "`cstring` を渡した `strlen`"] },
  -- 確保できない大きさなので `null` になる（下位の32ビットだけを渡すと、16バイトの確保に成功する）
  { name := "library_malloc", decls := ["use libc { void* malloc(ulong size); void free(void* p); }", "extern \"C\" int probe_empty(void* p);"]
    body := ["ulong size = 1152921504606846992;", "void* raw = malloc(size);", "println(\"{probe_empty(raw)}\");", "free(raw);"]
    expect := [.exact "1" "2の60乗バイトを超える `malloc`"] },
  { name := "library_memcpy", imports := ["std::collections::vector::Vector"], decls := ["use libc { void* memcpy(void* dest, void* source, ulong n); }"]
    body := ["int[4] a = [1, 2, 3, 4];", "int[4] b = [0, 0, 0, 0];", "ulong n = 12;", "memcpy(&b[0] as void*, &a[0] as void*, n);", "println(\"{b[0]} {b[2]} {b[3]}\");"]
    expect := [.exact "1 3 0" "12バイトの `memcpy`"] } ]

/-- 宣言を書かない `exit` -/
def plainExit : ExecCase :=
  { name := "plain_exit", body := ["println(\"before\");", "exit(3);", "println(\"after\");"], expect := [.exact "before" "`exit` の前の出力"], ending := .stop 3 }

/-- 1つのまとまりにする（Cのソースは、まとまりに1つ） -/
def batch (name : String) (ps : List Pair) : Batch := { name, cases := ps.map (·.1), cSources := [("pair.c", "\n".intercalate (ps.map (·.2)) ++ "\n")] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  [batch "extern-again" again] ++ types.map (fun p => batch s!"extern-{p.1.name}" [p]) ++ library.map (fun c => batch s!"extern-{c.name}" [(c, "int probe_empty(void *p) { return p == 0; }")]) ++
  [{ name := "extern-exit", cases := [plainExit] }]

def item : Item := { id := "CM-CALL-08", minCases := 34, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call08Extern
