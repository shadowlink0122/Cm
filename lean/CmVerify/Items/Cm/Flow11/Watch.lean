import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-11 のうち、`must` の中の書き込みが実際に行われたことの確認

結果を使わない書き込みは、プログラムの出力だけでは、行われたかどうかが分からない。
一緒にリンクするCの補助が、次の2つの方法で、書き込みを外から調べる。

- 書き込みのたびに記録するページ（`order_*`、`count_*`）
  - 書き込みを禁止したページのアドレスを、Cmの関数に渡す
  - 書き込みで起きるシグナルの処理の中で、ページの番号を記録し、そのページだけに書き込みを許可して、同じ命令からやり直す
  - 違うページへ続けて書き込むと、書き込みごとに番号が1つ記録される
- 専用のスタック（`keep_*`、`clear_*`）
  - 自分で確保した領域を、スレッドのスタックにして、Cmの関数を動かす
  - 関数が終わった後に、領域に残っている値を調べる（ローカル変数への書き込みが、関数の終わりまでに行われたかどうかが分かる）
  - 調べるのは、スレッドが終わる前に取った、領域の写しである
-/

namespace CmVerify.Items.Cm.Flow11

open CmVerify.Gen.Flow (written)

/-- 一緒にリンクするCのソース -/
def watchSource : String := "#define _GNU_SOURCE
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

/* 書き込みを記録するページ（番号は1から） */
enum { PAGES = 3 };
static char *pages;
static size_t page_size;
static volatile long page_log;
static volatile int open_page;

static void on_write(int sig, siginfo_t *info, void *context) {
    (void)context;
    char *at = (char *)info->si_addr;
    if (at < pages || at >= pages + page_size * PAGES) {
        signal(sig, SIG_DFL);
        return;
    }
    int k = (int)((size_t)(at - pages) / page_size);
    page_log = page_log * 10 + k + 1;
    if (open_page >= 0) mprotect(pages + page_size * (size_t)open_page, page_size, PROT_READ);
    open_page = k;
    mprotect(pages + page_size * (size_t)k, page_size, PROT_READ | PROT_WRITE);
}

void watch_start(void) {
    if (pages == 0) {
        page_size = (size_t)sysconf(_SC_PAGESIZE);
        pages = mmap(0, page_size * PAGES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        struct sigaction action;
        memset(&action, 0, sizeof action);
        action.sa_sigaction = on_write;
        action.sa_flags = SA_SIGINFO;
        sigaction(SIGSEGV, &action, 0);
        sigaction(SIGBUS, &action, 0);
    }
    mprotect(pages, page_size * PAGES, PROT_READ | PROT_WRITE);
    memset(pages, 0, page_size * PAGES);
    mprotect(pages, page_size * PAGES, PROT_READ);
    open_page = -1;
    page_log = 0;
}

void *watch_page(int k) { return pages + page_size * (size_t)(k - 1); }

long watch_log(void) { return page_log; }

/* 専用のスタック */
enum { STACK_SIZE = 1 << 20 };
static char *stack_area;
static char *stack_copy;
static void (*job)(void);
static char *volatile kept;

/* 後で呼び出す関数がスタックを書き換えても、動かす関数の使った場所に届かないように、間を空ける */
static __attribute__((noinline)) void run_deep(void) {
    char gap[65536];
    kept = gap;
    job();
    kept = gap;
}

/* スレッドが終わるときの処理は、スタックの内容を残すとは限らないので、その前に写しを取る */
static void *run_job(void *arg) {
    run_deep();
    memcpy(stack_copy, stack_area, STACK_SIZE);
    return arg;
}

void on_own_stack(void *f) {
    pthread_attr_t attr;
    pthread_t thread;
    if (stack_area == 0) {
        stack_area = mmap(0, STACK_SIZE * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        stack_copy = stack_area + STACK_SIZE;
    }
    memset(stack_area, 0, STACK_SIZE);
    job = (void (*)(void))f;
    pthread_attr_init(&attr);
    if (pthread_attr_setstack(&attr, stack_area, STACK_SIZE) != 0 || pthread_create(&thread, &attr, run_job, 0) != 0) {
        puts(\"cannot start a thread\");
        return;
    }
    pthread_join(thread, 0);
    pthread_attr_destroy(&attr);
}

/* 専用のスタックの写しに、key から n バイトと同じ並びがあるかどうか */
int stack_has(void *key, int n) {
    for (size_t i = 0; i + (size_t)n <= STACK_SIZE; i++) {
        if (memcmp(stack_copy + i, key, (size_t)n) == 0) return 1;
    }
    return 0;
}

/* 消すはずのデータ（4バイトずつの、どれも違う並び） */
static unsigned secret_word(int i) { return 0x5ec1a37bu + (unsigned)i * 0x01030507u; }

void fill_secret(void *p, int words) {
    for (int i = 0; i < words; i++) {
        unsigned w = secret_word(i);
        memcpy((char *)p + i * 4, &w, 4);
    }
}

/* 専用のスタックの写しに残っている、消すはずのデータの数（4バイトを1つと数える） */
int secret_left(int words) {
    int n = 0;
    for (int i = 0; i < words; i++) {
        unsigned w = secret_word(i);
        n += stack_has(&w, 4);
    }
    return n;
}
"

/-- Cの関数の宣言 -/
def watchDecl : String := "extern \"C\" {
    void watch_start();
    void* watch_page(int k);
    long watch_log();
    void on_own_stack(void* f);
    int stack_has(void* key, int n);
    void fill_secret(void* p, int words);
    int secret_left(int words);
}"

/-- 関数の定義 -/
def defined (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-! ## 書き込みを記録するページ -/

/-- 2つのページを受け取る関数の検査（`log` は、書き込んだページの番号を順に並べた数） -/
def paged (name : String) (body : List String) (log : String) (type : String := "int") (decls : List String := []) (shown : Option (String × String) := none) : ExecCase :=
  let call := [s!"watch_start();", s!"{type}* a = watch_page(1) as {type}*;", s!"{type}* b = watch_page(2) as {type}*;", s!"{name}(a, b);", "long log = watch_log();"]
  match shown with
  | none => written name (call ++ ["println(\"{log}\");"]) [log] (watchDecl :: decls ++ [defined s!"void {name}({type}* p, {type}* q)" body])
  | some (text, line) => written name (call ++ [s!"println(\"\{log} {text}\");"]) [s!"{log} {line}"] (watchDecl :: decls ++ [defined s!"void {name}({type}* p, {type}* q)" body])

/-- 後の書き込みで上書きされる書き込み（間に、別のページへの書き込みを挟む） -/
def orderCases : List ExecCase :=
  let typed := fun (tag type a b c : String) (decls : List String) =>
    paged s!"order_{tag}" [s!"must \{ *p = {a}; }", s!"*q = {b};", s!"must \{ *p = {c}; }"] "121" type decls
  [ -- 補助の確認（間にCの関数を呼ぶと、書き込みは消せないので、`must` が無くても記録される）
    paged "order_recorder" ["*p = 1;", "long one = watch_log();", "*q = 5;", "long two = watch_log();", "*p = 2;", "println(\"{one} {two}\");"] "121" |> fun c =>
      { c with expect := [Line.exact "1 12" "order_recorder"] ++ c.expect },
    typed "int" "int" "1" "5" "2" [], typed "tiny" "tiny" "1" "5" "2" [], typed "ushort" "ushort" "1" "5" "2" [], typed "long" "long" "1" "5" "2" [], typed "ulong" "ulong" "1" "5" "2" [],
    typed "bool" "bool" "true" "true" "false" [], typed "char" "char" "'a'" "'b'" "'c'" [], typed "double" "double" "1.5" "2.5" "3.5" [], typed "string" "string" "\"a\"" "\"b\"" "\"c\"" [],
    typed "struct" "Pair" "Pair { x: 1, y: 2 }" "Pair { x: 3, y: 4 }" "Pair { x: 5, y: 6 }" ["struct Pair { int x; int y; }"],
    typed "enum" "Level" "Level::Mid" "Level::Mid" "Level::High" ["enum Level { Low = 3, Mid = 10, High }"],
    paged "order_index" ["must { p[3] = 1; }", "q[3] = 5;", "must { p[3] = 2; }"] "121",
    paged "order_index_variable" ["for (int i = 0; i < 1; i++) {", "    must { p[i + 2] = 1; }", "    q[i] = 5;", "    must { p[i + 2] = 2; }", "}"] "121",
    paged "order_field" ["must { p->y = 1; }", "q->x = 5;", "must { p->y = 2; }"] "121" "Pair" ["struct Pair { int x; int y; }"],
    -- 同じ値を続けて書き込む
    paged "order_same_value" ["must { *p = 7; }", "*q = 5;", "must { *p = 7; }"] "121",
    paged "order_first_only" ["must { *p = 1; }", "*q = 5;", "*p = 2;"] "121",
    paged "order_compound" ["must { *p = 1; }", "must { *q = 4; }", "must { *p = 2; }", "must { *q = 5; }", "*p = 6;"] "12121" (shown := some ("{a[0]} {b[0]}", "6 5")),
    paged "order_one_block" ["must {", "    *p = 1;", "    *q = 5;", "    *p = 2;", "}"] "121",
    paged "order_nested_block" ["must { must { *p = 1; } }", "*q = 5;", "must { { *p = 2; } }"] "121",
    paged "order_condition" ["int k = 3;", "must { if (k > 2) { *p = 1; } else { *p = 9; } }", "*q = 5;", "*p = 2;"] "121",
    paged "order_early_return" ["int k = 3;", "must { *p = 1; }", "*q = 5;", "if (k > 2) {", "    must { *p = 2; }", "    return;", "}", "*p = 3;"] "121" (shown := some ("{a[0]}", "2")),
    paged "order_same_page" ["must { p[0] = 1; }", "must { p[1] = 2; }", "*q = 5;", "p[0] = 3;", "p[1] = 4;"] "121" ]

/-- ループの中の書き込み（反復ごとに、2つのページへ1回ずつ書き込む） -/
def countCases : List ExecCase := [
  paged "count_for" ["for (int i = 0; i < 4; i++) {", "    must { *p = i; }", "    must { *q = i; }", "}"] "12121212" (shown := some ("{a[0]} {b[0]}", "3 3")),
  paged "count_while" ["int i = 0;", "while (i < 3) {", "    must { *p = i; }", "    must { *q = i; }", "    i++;", "}"] "121212",
  paged "count_for_in" ["int[3] xs = [4, 5, 6];", "for (int x in xs) {", "    must { *p = x; }", "    must { *q = x; }", "}"] "121212" (shown := some ("{a[0]}", "6")),
  paged "count_nested" ["for (int i = 0; i < 2; i++) {", "    for (int j = 0; j < 2; j++) {", "        must { *p = i * 2 + j; }", "        must { *q = j; }", "    }", "}"] "12121212" (shown := some ("{a[0]}", "3")),
  -- 反復で変わらない値
  paged "count_same_value" ["for (int i = 0; i < 4; i++) {", "    must { *p = 7; }", "    must { *q = 8; }", "}"] "12121212" (shown := some ("{a[0]} {b[0]}", "7 8")),
  paged "count_accumulate" ["int sum = 0;", "for (int i = 1; i < 5; i++) {", "    sum += i;", "    must { *p = sum; }", "    must { *q = i; }", "}"] "12121212" (shown := some ("{a[0]} {b[0]}", "10 4")),
  paged "count_break" ["for (int i = 0; i < 9; i++) {", "    must { *p = i; }", "    must { *q = i; }", "    if (i == 2) { break; }", "}"] "121212" (shown := some ("{a[0]}", "2")),
  paged "count_block" ["must {", "    for (int i = 0; i < 3; i++) {", "        *p = i;", "        *q = i;", "    }", "}"] "121212" ]

/-- `must` を書く関数の種類 -/
def ownerCases : List ExecCase :=
  let body := ["must { *p = v; }", "*q = v;", "must { *p = w; }"]
  let check := fun (name : String) (decls setup : List String) (call : String) =>
    written s!"owner_{name}" (["watch_start();", "int* a = watch_page(1) as int*;", "int* b = watch_page(2) as int*;"] ++ setup ++ [call, "long log = watch_log();", "println(\"{log} {a[0]} {b[0]}\");"]) ["121 6 5"] (watchDecl :: decls)
  [ check "function" [defined "void store_twice(int* p, int* q, int v, int w)" body] [] "store_twice(a, b, 5, 6);",
    check "generic" [defined "<T> void store_any(T* p, T* q, T v, T w)" body] [] "store_any(a, b, 5, 6);",
    check "method" ["struct Writer { int v; }", defined "impl Writer" (["void put(int* p, int* q, int w) {"] ++ ["must { *p = self.v; }", "*q = self.v;", "must { *p = w; }"].map ("    " ++ ·) ++ ["}"])] ["Writer w = Writer { v: 5 };"] "w.put(a, b, 6);",
    check "static_method" ["struct Maker { int v; }", defined "impl Maker" (["static void put(int* p, int* q, int v, int w) {"] ++ body.map ("    " ++ ·) ++ ["}"])] [] "Maker::put(a, b, 5, 6);",
    check "generic_method" ["struct Keeper<T> { T v; }", defined "impl<T> Keeper<T>" (["void put(T* p, T* q, T w) {"] ++ ["must { *p = self.v; }", "*q = self.v;", "must { *p = w; }"].map ("    " ++ ·) ++ ["}"])]
      ["Keeper<int> k = {v: 5};"] "k.put(a, b, 6);",
    check "lambda" [] [s!"void*(int*, int*) f = (int* p, int* q) => \{ must \{ *p = 5; } *q = 5; must \{ *p = 6; } };"] "f(a, b);",
    check "interface" ["interface Putter { void put(int* p, int* q, int w); }", "struct Poster { int v; }",
      defined "impl Poster for Putter" (["void put(int* p, int* q, int w) {"] ++ ["must { *p = self.v; }", "*q = self.v;", "must { *p = w; }"].map ("    " ++ ·) ++ ["}"])]
      ["Poster s = Poster { v: 5 };", "Putter t = s as Putter;"] "t.put(a, b, 6);" ]

/-! ## 専用のスタック -/

/-- 専用のスタックで動かした関数の、ローカル変数へ書き込んだ値が残っていること -/
def keep (name type value : String) (size : Nat) (body : List String) (decls : List String := []) : ExecCase :=
  written s!"keep_{name}" [s!"on_own_stack(keep_{name} as void*);", s!"{type} key = {value};", s!"int found = stack_has((&key) as void*, {size});", "println(\"{found}\");"] ["1"]
    (watchDecl :: decls ++ [defined s!"void keep_{name}()" body])

def keepCases : List ExecCase := [
  -- `docs/tutorials/ja/advanced/must.md` の「基本的な使い方」
  keep "int" "int" "1526600244" 4 ["int x = 0;", "x = 100;", "must { x = 1526600244; }"],
  keep "uint" "uint" "4026600244" 4 ["uint x = 0;", "must { x = 4026600244; }"],
  keep "long" "long" "-5026600244123" 8 ["long x = 0;", "must { x = -5026600244123; }"],
  keep "ulong" "ulong" "17026600244123456789" 8 ["ulong x = 0;", "must { x = 17026600244123456789; }"],
  keep "float" "float" "1234.5677" 4 ["float x = 0.0;", "must { x = 1234.5677; }"],
  keep "double" "double" "-98765.4321" 8 ["double x = 0.0;", "must { x = -98765.4321; }"],
  keep "struct" "Trio" "Trio { x: 1526600245, y: 1526600246, z: 1526600247 }" 12 ["Trio t = Trio { x: 0, y: 0, z: 0 };", "must { t = Trio { x: 1526600245, y: 1526600246, z: 1526600247 }; }"] ["struct Trio { int x; int y; int z; }"],
  keep "field" "int" "1526600248" 4 ["Trio t = Trio { x: 0, y: 0, z: 0 };", "must { t.y = 1526600248; }"] ["struct Trio { int x; int y; int z; }"],
  keep "array" "int[4]" "[1526600249, 1526600250, 1526600251, 1526600252]" 16 ["int[4] xs = [0, 0, 0, 0];", "must { xs = [1526600249, 1526600250, 1526600251, 1526600252]; }"],
  keep "element" "int" "1526600253" 4 ["int[4] xs = [0, 0, 0, 0];", "must { xs[2] = 1526600253; }"],
  keep "loop" "int[4]" "[1526600254, 1526600255, 1526600256, 1526600257]" 16 ["int[4] xs = [0, 0, 0, 0];", "for (int i = 0; i < 4; i++) {", "    must { xs[i] = 1526600254 + i; }", "}"],
  keep "chars" "char[8]" "['k', 'e', 'e', 'p', 'T', 'h', 'i', 's']" 8 ["char[8] cs = ['.', '.', '.', '.', '.', '.', '.', '.'];", "must { cs = ['k', 'e', 'e', 'p', 'T', 'h', 'i', 's']; }"],
  -- 実行のときに決まる値
  keep "computed" "int" "1526600258" 4 ["int x = 0;", "must { x = g_seed + 258; }"] ["int g_seed = 1526600000;"],
  keep "compound" "int" "1526600259" 4 ["int x = g_seed;", "must { x += 259; }"] ["int g_seed = 1526600000;"],
  keep "accumulate" "int" "1526600299" 4 ["int x = g_seed;", "for (int i = 0; i < 13; i++) {", "    must { x = x + 23; }", "}"] ["int g_seed = 1526600000;"],
  keep "block" "int" "1526600260" 4 ["int x = 0;", "if (g_seed > 0) {", "    int y = 0;", "    must { y = 1526600260; }", "}"] ["int g_seed = 1526600000;"],
  keep "pointer" "int" "1526600261" 4 ["int x = 0;", "int* p = &x;", "must { *p = 1526600261; }"] ]

/-- `docs/tutorials/ja/advanced/must.md` の「メモリクリア」の関数（`0` は `char` に代入できないので、文字のリテラルにする） -/
def clearText : String := "void clear_password(char* buffer, int size) {
    for (int i = 0; i < size; i++) {
        must { buffer[i] = '\\0'; }
    }
}"

/-- 専用のスタックで動かした関数の、ローカル変数のデータを消す書き込みが、行われたこと（`left` は、残っているはずの数） -/
def clear (name : String) (body : List String) (words : Nat := 8) (left : Nat := 0) (decls : List String := []) : ExecCase :=
  written s!"clear_{name}" [s!"on_own_stack(clear_{name} as void*);", s!"int left = secret_left({words});", "println(\"{left}\");"] [toString left] (watchDecl :: decls ++ [defined s!"void clear_{name}()" body])

def clearCases : List ExecCase := [
  -- 補助の確認（消さなければ、全て残っている）
  clear "nothing" ["char[32] secret;", "fill_secret((&secret[0]) as void*, 8);"] (left := 8),
  clear "half" ["char[32] secret;", "fill_secret((&secret[0]) as void*, 8);", "for (int i = 0; i < 16; i++) {", "    must { secret[i] = '\\0'; }", "}"] (left := 4),
  clear "chars" ["char[32] secret;", "fill_secret((&secret[0]) as void*, 8);", "for (int i = 0; i < 32; i++) {", "    must { secret[i] = '\\0'; }", "}"],
  clear "function" ["char[32] secret;", "fill_secret((&secret[0]) as void*, 8);", "clear_password(&secret[0], 32);"] (decls := [clearText]),
  clear "ints" ["int[8] secret;", "fill_secret((&secret[0]) as void*, 8);", "for (int i = 0; i < 8; i++) {", "    must { secret[i] = 0; }", "}"],
  clear "longs" ["long[4] secret;", "fill_secret((&secret[0]) as void*, 8);", "int i = 4;", "while (i > 0) {", "    i--;", "    must { secret[i] = 0; }", "}"],
  -- アドレスを取った変数には代入できないので、ポインタを通して消す
  clear "scalar" ["int secret = 0;", "int* p = &secret;", "fill_secret(p as void*, 1);", "must { *p = 0; }"] 1,
  clear "struct" ["Key key = Key { a: 0, b: 0, c: 0 };", "Key* p = &key;", "fill_secret(p as void*, 6);", "must { *p = Key { a: 0, b: 0, c: 0 }; }"] 6 (decls := ["struct Key { long a; long b; long c; }"]),
  clear "fields" ["Key key = Key { a: 0, b: 0, c: 0 };", "fill_secret((&key) as void*, 6);", "must {", "    key.a = 0;", "    key.b = 0;", "    key.c = 0;", "}"] 6 (decls := ["struct Key { long a; long b; long c; }"]),
  clear "array" ["int[8] secret;", "fill_secret((&secret[0]) as void*, 8);", "must { secret = [0, 0, 0, 0, 0, 0, 0, 0]; }"] ]

end CmVerify.Items.Cm.Flow11
