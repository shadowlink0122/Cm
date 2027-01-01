import CmVerify.Items.Cm.Call08.Base

/-!
# CM-CALL-08 の、組み込みとCライブラリの関数の名前を付けた関数の検査

- `fn_<名前>`: 引数2つの整数の関数（Cの関数と違うシグネチャ。`kill` のように、たまたま同じものもある）
- `const_<名前>` と `runtime_<名前>`: 数学の関数と同じシグネチャの関数を、リテラルの実引数で呼ぶ検査と、実行時に決まる実引数で呼ぶ検査
- `same_<名前>`: Cの関数と同じシグネチャの関数（本体は、Cの関数と違う計算にする）
- `compiler_<名前>`: コンパイラが、構造体の代入、ゼロ初期化、浮動小数の `%` のために呼ぶCの関数と、同じ名前の関数を定義する
- `print_`、`println_`、`panic_`: 組み込みの出力と異常終了の関数の名前を付けた関数
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec.Names

/-- 組み込みと、標準ライブラリの関数の名前 -/
def builtinNames : String :=
  "eprint eprintln assert unreachable len step input readln min max swap drop new clone hash eq get set push map filter format to_string size_of alloc spawn past"

/-- Cライブラリのメモリと文字列の関数の名前 -/
def memoryNames : String :=
  "malloc free calloc realloc memcpy memset memmove memcmp strlen strcmp strcpy strncpy strcat strchr strstr strtok strtol"

/-- Cライブラリの入出力の関数と、標準の変数の名前 -/
def stdioNames : String :=
  "printf fprintf sprintf puts putchar gets fopen fclose fread fwrite fflush fseek open read write close perror remove rename stdout stderr stdin errno environ timezone signgam"

/-- Cライブラリのプロセス、時刻、ソケットなどの関数の名前 -/
def processNames : String :=
  "abort atexit system fork execve pipe dup kill getpid signal raise setjmp longjmp sleep usleep time clock rand srand getenv select poll socket bind listen accept send recv qsort bsearch mmap isatty"

/-- 整数の引数を取る形で確かめる、数学などの関数の名前 -/
def mathNames : String := "sin cos tan floor ceil sqrt pow fabs exp log round fmod abs labs atoi gamma y0 j1"

/-- 数学の関数の名前（引数1つ） -/
def realNames : List String := ["sin", "cos", "tan", "floor", "ceil", "sqrt", "fabs", "exp", "log", "round"]

/-- 数学の関数の名前（引数2つ） -/
def realsNames : List String := ["pow", "fmod"]

/-- 数学の関数と同じシグネチャの関数を、リテラルの実引数で呼ぶ検査（`0.5` と、`2.0` と `4.0`） -/
def mathConstCases : List ExecCase :=
  (realNames.map fun n => entryCase { name := n, kind := .math, sig := .real } s!"const_{n}" [[2]] []) ++
  (realsNames.map fun n => entryCase { name := n, kind := .math, sig := .reals } s!"const_{n}" [[8, 16]] [])

/--
数学の関数と同じシグネチャの関数を、実行時に決まる実引数で呼ぶ検査（`0.5`、`0.25`、整数の `3` から変換した値と、`2.0` と `4.0` の組、`4.0` と `2.0` の組）。

`floor` などの丸めの関数の、`0.5` と `0.25` の呼び出しは、丸めの命令が無いCPU（x86-64の `generic`）では、呼び出しのまま残る。
整数から変換した値を丸める呼び出しは、Cライブラリの関数とみなすと、どのCPUでも最適化が消すので、取り違えると必ず値が変わる。
-/
def mathRuntimeCases : List ExecCase :=
  ((realNames ++ ["trunc", "log10"]).map fun n =>
    entryCase { name := n, kind := .math, sig := .real } s!"runtime_{n}" [] [[2], [1]] [3]) ++
  ((realsNames ++ ["fmin", "fmax", "atan2"]).map fun n =>
    entryCase { name := n, kind := .math, sig := .reals } s!"runtime_{n}" [] [[8, 16], [16, 8]])

/-- Cの関数と同じシグネチャの関数の検査（`@N` に関数の名前を当てはめる） -/
def sameCase (name : String) (decls body expect : List String) : ExecCase :=
  featured s!"same_{name}" name (countDecl :: decls) body expect

/-- 引数1つの整数の関数（本体は `a * 8 + 1000`。`-5` と `48` は `960` と `1384` になる） -/
def oneIntCase (name ty : String) : ExecCase :=
  sameCase name [s!"{ty} @N({ty} a) \{ callsOf@N = callsOf@N + 1; return a * 8 + 1000; }"]
    [ s!"{ty}[] src;", "src.push(-5);", "src.push(48);",
      s!"{ty} r0 = @N(-5);", s!"{ty} r1 = @N(src[0]);", s!"{ty} r2 = @N(src[1]);",
      "println(\"{r0} {r1} {r2} {callsOf@N}\");" ]
    ["960 960 1384 3"]

/-- 文字列を1つ受け取る関数（本体は `s.len() + 100`。`"12"` と `"345"` は `102` と `103` になる） -/
def oneTextCase (name ty : String) : ExecCase :=
  sameCase name [s!"{ty} @N(string s) \{ callsOf@N = callsOf@N + 1; return (s.len() as {ty}) + (100 as {ty}); }"]
    [ s!"{ty} r0 = @N(\"12\");", s!"{ty} r1 = @N(\"345\");", "println(\"{r0} {r1} {callsOf@N}\");" ]
    ["102 103 2"]

/-- 8バイトの領域の宣言 -/
def pool : String := "utiny[8] pool_@N = [1, 2, 3, 4, 5, 6, 7, 8];"

/-- Cの関数と同じシグネチャの関数の検査 -/
def sameCases : List ExecCase :=
  (["abs", "isdigit", "toupper", "putchar"].map (oneIntCase · "int")) ++
  [ oneIntCase "labs" "long", oneTextCase "strlen" "ulong", oneTextCase "atoi" "int",
    sameCase "strcmp"
      ["int @N(string s, string t) { callsOf@N = callsOf@N + 1; return (s.len() as int) * 10 + (t.len() as int) + 100; }"]
      ["int r0 = @N(\"12\", \"345\");", "println(\"{r0} {callsOf@N}\");"] ["123 1"],
    sameCase "puts" ["int @N(string s) { callsOf@N = callsOf@N + 1; return 7; }"]
      ["@N(\"\");", "int r0 = @N(\"hey\");", "println(\"{r0} {callsOf@N}\");"] ["7 2"],
    -- 位置 `n` を指すポインタを返す（2回呼ぶと、同じ位置を指す）
    sameCase "malloc" [pool, "void* @N(ulong n) { callsOf@N = callsOf@N + 1; return &pool_@N[n] as void*; }"]
      [ "ulong n = 3;", "utiny* p = @N(n) as utiny*;", "utiny* q = @N(n) as utiny*;", "*p = 50;",
        "println(\"{*p as int} {*q as int} {pool_@N[3] as int} {callsOf@N}\");" ] ["50 50 50 2"],
    sameCase "calloc" [pool, "void* @N(ulong n, ulong m) { callsOf@N = callsOf@N + 1; return &pool_@N[n + m] as void*; }"]
      ["utiny* p = @N(1, 2) as utiny*;", "println(\"{*p as int} {callsOf@N}\");"] ["4 1"],
    sameCase "free" ["void @N(void* p) { callsOf@N = callsOf@N + 1; }"]
      ["int[1] x = [5];", "@N(&x[0] as void*);", "@N(null as void*);", "println(\"{x[0]} {callsOf@N}\");"] ["5 2"],
    -- 書き込まずに、受け取ったポインタを返す
    sameCase "memset" [pool, "void* @N(void* d, int c, ulong n) { callsOf@N = callsOf@N + 1; return d; }"]
      -- コンパイラが挿入する呼び出しの分を数えないように、呼び出しの前後の差を出力する（挿入される呼び出しは `compiler_memset` で確かめる）
      [ "int before = callsOf@N;", "utiny* p = @N(&pool_@N[2] as void*, 9, 4) as utiny*;", "int own = callsOf@N - before;",
        "println(\"{*p as int} {pool_@N[3] as int} {own}\");" ] ["3 4 1"],
    sameCase "memcpy" [pool, "void* @N(void* d, void* s, ulong n) { callsOf@N = callsOf@N + 1; return s; }"]
      [ "utiny* p = @N(&pool_@N[0] as void*, &pool_@N[4] as void*, 4) as utiny*;",
        "println(\"{*p as int} {pool_@N[0] as int} {callsOf@N}\");" ] ["5 1 1"],
    sameCase "memcmp" [pool, "int @N(void* a, void* b, ulong n) { callsOf@N = callsOf@N + 1; return 77; }"]
      [ "int r0 = @N(&pool_@N[0] as void*, &pool_@N[0] as void*, 4);", "println(\"{r0} {callsOf@N}\");" ] ["77 1"],
    sameCase "exit" ["void @N(int code) { callsOf@N = callsOf@N + code; }"]
      ["@N(5);", "@N(6);", "println(\"{callsOf@N}\");"] ["11"],
    sameCase "abort" ["void @N() { callsOf@N = callsOf@N + 1; }"]
      ["@N();", "@N();", "println(\"{callsOf@N}\");"] ["2"],
    sameCase "write" ["long @N(int fd, void* p, ulong n) { callsOf@N = callsOf@N + 1; return 7; }"]
      ["int[1] x = [5];", "long r0 = @N(1, &x[0] as void*, 4);", "println(\"{r0} {callsOf@N}\");"] ["7 1"],
    sameCase "fwrite" ["ulong @N(void* p, ulong a, ulong b, void* f) { callsOf@N = callsOf@N + 1; return 7; }"]
      ["int[1] x = [5];", "ulong r0 = @N(&x[0] as void*, 4, 1, null as void*);", "println(\"{r0} {callsOf@N}\");"] ["7 1"],
    sameCase "time" ["long @N(long* p) { callsOf@N = callsOf@N + 1; return *p + 7; }"]
      ["long[1] x = [5];", "long r0 = @N(&x[0]);", "println(\"{r0} {x[0]} {callsOf@N}\");"] ["12 5 1"],
    sameCase "rand" ["int @N() { callsOf@N = callsOf@N + 1; return callsOf@N * 10; }"]
      ["int r0 = @N();", "int r1 = @N();", "println(\"{r0} {r1}\");"] ["10 20"] ]

/-- 引数2つの整数の関数の定義（1回も呼ばれない関数は出力されないので、検査の本体で1回呼ぶ） -/
def plainInts (name : String) : String := s!"int {name}(int a, int b) \{ return a * 7 + b * 3 + 1000; }"

/--
構造体の代入の検査（`memcpy` を定義しても、4000バイトの構造体が複製される）。

読む位置が前もって決まると、`-O3` では、OSとCPUの種類によって、複製が消えて正しい値になる（配列を埋めるループの変換のしかたが違うため）。
どの機械でも複製が残るように、実行するまで決まらない位置（`rand` は負の値を返さないので、`k` は `0` のままになる）を使う。
-/
def compilerCopy : ExecCase :=
  featured "compiler_memcpy" "" ["use libc { int rand(); }", plainInts "memcpy", "struct Block { int[1000] v; }", r#"int copy_block(int n) {
    Block a;
    Block b;
    int k = 0;
    for (int i = 0; i < 1000; i++) {
        if (rand() < 0) { k = i; }
        a.v[i] = n;
        b.v[i] = 1;
    }
    b = a;
    a.v[k] = 9;
    return b.v[k] * 10 + b.v[999 - k];
}"#]
    ["int own = memcpy(2, 5);", "int r = copy_block(3);", "println(\"{own} {r}\");"] ["1029 33"]

/-- ゼロ初期化と、同じ値で塗りつぶす繰り返しの検査（`memset` と `bzero` を定義しても、初期化子の無い固定長配列の要素は全て0になる。使われる関数は機械と最適化レベルで違うので、両方を定義する） -/
def compilerZero : ExecCase :=
  featured "compiler_memset" "" [plainInts "memset", plainInts "bzero",
    -- 使い終わったスタックの領域に、0でない値を残す
    r#"int fill_stack(int n) {
    int[3000] d;
    int* p = &d[0];
    for (int i = 0; i < 3000; i++) { p[i] = n; }
    return p[n];
}"#, r#"int sum_zeros(int n) {
    int[2000] z;
    int* p = &z[0];
    p[n] = 1;
    int s = 0;
    for (int i = 0; i < 2000; i++) { s = s + p[i]; }
    return s;
}"#,
    -- 最適化が、1回の塗りつぶしの呼び出しにまとめる繰り返し
    r#"int fill_bytes(int n) {
    utiny[2000] d;
    utiny* p = &d[0];
    for (int i = 0; i < 2000; i++) { p[i] = 7; }
    int s = 0;
    for (int i = 0; i < 2000; i++) { s = s + (p[i] as int); }
    return s + n;
}"#]
    [ "int own = memset(2, 5) + bzero(5, 9);", "int f = fill_stack(7);", "int r = sum_zeros(f);", "int b = fill_bytes(r);",
      "println(\"{own} {r} {b}\");" ]
    ["2091 1 14001"]

/-- 浮動小数の余りの検査（`fmod` を定義しても、`7.5 % 2.0` は `1.5` である） -/
def compilerRemainder : ExecCase :=
  featured "compiler_fmod" "" ["double fmod(double a, double b) { return 7.0; }"]
    [ "double[] q;", "q.push(7.5);", "q.push(2.0);", "double own = fmod(q[0], q[1]);", "double r = q[0] % q[1];",
      "println(\"{own as int} {(r * 2.0) as int}\");" ] ["7 3"]

/-- コンパイラが挿入する、Cの関数の呼び出しの検査 -/
def compilerCases : List ExecCase := [compilerCopy, compilerZero, compilerRemainder]

/-- 仕様書の1節の例（`print` の定義を、書かれたとおりに使う） -/
def printExample : ExecCase :=
  wholeCase "print_spec_example" r#"void print(string message) {
    println(message);
}

int main() {
    print("hello");
    println("end");
    return 0;
}"# ["hello", "end"]

/-- `println` という名前の関数（出力は、組み込みの `print` で行う） -/
def printlnCase : ExecCase :=
  wholeCase "println_message" r#"int calls = 0;
void println(string message) {
    calls = calls + 1;
    print("user {message}\n");
}

int main() {
    println("hello");
    print("{calls}\n");
    return 0;
}"# ["user hello", "1"]

/-- 組み込みと形の違う `print` -/
def printIntsCase : ExecCase := intsCase .builtin "print"

/-- `panic` という名前の、処理を続ける関数 -/
def panicMessageCase : ExecCase :=
  featured "panic_message" "panic" [countDecl, "void @N(string msg) { callsOf@N = callsOf@N + 1; println(\"handler: {msg}\"); }"]
    ["println(\"before\");", "@N(\"recoverable\");", "println(\"after {callsOf@N}\");"]
    ["before", "handler: recoverable", "after 1"]

/-- 組み込みと形の違う `panic` -/
def panicIntsCase : ExecCase := intsCase .builtin "panic"

/-- 型検査が組み込みとして扱う名前の関数（組み込みの形で検査されて、コンパイルできない。同じ形でも `past` は、組み込みの引数の個数と型に合うので動く） -/
def typedBuiltinCases : List ExecCase := intsCases .builtin "exit after reduce_or"

-- 名前の数
#guard ([builtinNames, memoryNames, stdioNames, processNames, mathNames].map fun s => (s.splitOn " ").length) ==
  [27, 17, 26, 32, 18]
#guard (mathConstCases.length, mathRuntimeCases.length, sameCases.length) == (12, 17, 21)
#guard mathConstCases.head?.map (fun c => (c.body, c.expect.map (·.text))) == some (
  ["double r0 = sin(0.5);", "println(\"{r0 as int}\");", "println(\"{callsOfsin}\");", "cv_features(3);"],
  ["104", "1", "abcd 4 true true", "2 7 -3", "plain"])

end CmVerify.Items.Cm.Call08
