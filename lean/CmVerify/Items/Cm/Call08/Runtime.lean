import CmVerify.Items.Cm.Call08.Base

/-!
# CM-CALL-08 の、ランタイム、生成した名前、リンカの名前を付けた関数の検査

- `fn_cm_…`: ランタイムの関数の名前と、それに似た名前（アーキテクチャの文書に出てくる名前から選ぶ）
- `exact_cm_…`: ランタイムの関数と同じシグネチャの関数（今の `cm` で誤る名前。検査ごとに別のまとまりにするか、最後まで動くものだけをまとめる）
- `gen_…`: 生成される名前に似た名前の関数を、名前の元になる宣言と同じプログラムに置く
- `fn_…`: リンカとCランタイムの名前
- `pair_…`: 「関数名_」で始まる名前の関数を、同じプログラムに置く
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec.Names

/-- ランタイムの関数の名前と、それに似た名前 -/
def runtimeNames : String :=
  "cm_alloc cm_free cm_dealloc cm_realloc cm_value cm_reader cm_panic cm_write_stdout cm_slice_push cm_slice_grow cm_tcp_probe cm_mutex_probe cm_thread_probe cm_http_probe cm_spawn cm_now_ms cm_str_alloc cm_sb_append"

/-- リンカとCランタイムの名前と、その周りの名前 -/
def linkerNames : String := "start main0 main_ _main _exit _init _fini efi_main start_kernel init"

/-- ランタイムの接頭辞で始まる、ランタイムには無い名前（リンクできない） -/
def prefixCases : List ExecCase := intsCases .runtime "cm_io_port cm_file_count cm_read_reg"

/-- ランタイムの関数と同じ名前で、型の違う関数（`int cm_strlen(int a)`） -/
def strlenTypeCase : ExecCase :=
  featured "exact_cm_strlen_int" "cm_strlen" [countDecl, "int @N(int a) { callsOf@N = callsOf@N + 1; return a * 8 + 1000; }"]
    ["int r0 = @N(5);", "println(\"{r0} {callsOf@N}\");"] ["1040 1"]

/-- ランタイムの関数と同じシグネチャの関数の検査 -/
def exactCase (name : String) (decl : String) (body expect : List String) : ExecCase :=
  featured s!"exact_{name}" name [countDecl, decl] body expect

/-- 本体が生成されない名前（ランタイムの関数が呼ばれて、最後まで動く） -/
def skippedCases : List ExecCase := [
  exactCase "cm_string_concat" "string @N(string a, string b) { callsOf@N = callsOf@N + 1; return \"user\"; }"
    ["string r0 = @N(\"a\", \"b\");", "println(\"{r0} {callsOf@N}\");"] ["user 1"],
  exactCase "cm_int_to_string" "string @N(int a) { callsOf@N = callsOf@N + 1; return \"user\"; }"
    ["string r0 = @N(5);", "println(\"{r0} {callsOf@N}\");"] ["user 1"],
  exactCase "cm_println_string" "void @N(string a) { callsOf@N = callsOf@N + 1; }"
    ["@N(\"x\");", "println(\"{callsOf@N}\");"] ["1"],
  exactCase "cm_println_int" "void @N(int a) { callsOf@N = callsOf@N + 1; }"
    ["@N(5);", "println(\"{callsOf@N}\");"] ["1"] ]

/-- 組み込みの機能が使う名前（`==`、`len()`、添字、補間が、利用者の関数を呼ぶ） -/
def hijackCases : List ExecCase := [
  exactCase "cm_strcmp" "int @N(string a, string b) { callsOf@N = callsOf@N + 1; return 77; }"
    ["int r0 = @N(\"a\", \"a\");", "println(\"{r0}\");"] ["77"],
  exactCase "cm_slice_len" "long @N(void* s) { callsOf@N = callsOf@N + 1; return 77; }"
    ["int[1] x = [5];", "long r0 = @N(&x[0] as void*);", "println(\"{r0}\");"] ["77"],
  exactCase "cm_slice_get_i32" "int @N(void* s, long i) { callsOf@N = callsOf@N + 1; return 77; }"
    ["int[1] x = [5];", "int r0 = @N(&x[0] as void*, 0);", "println(\"{r0}\");"] ["77"],
  exactCase "cm_format_replace_int" "string @N(string f, int v) { callsOf@N = callsOf@N + 1; return \"user\"; }"
    ["string r0 = @N(\"a\", 5);", "println(r0);"] ["user"] ]

/-- 引数2つの整数の `cm_strcmp`（ランタイムの関数と型が違っても、`==` が利用者の関数を呼ぶ） -/
def strcmpIntsCase : ExecCase := intsCase .runtime "cm_strcmp"

/-- 生成される名前の元になる宣言（メソッド、コンストラクタ、vtable、静的な変数、ジェネリクス） -/
def genDecls : List String := [ r#"interface Named { int id(); }
struct Pt { int x; }
impl Pt { self(int v) { self.x = v; } int get() { return self.x; } }
impl Pt for Named { int id() { return self.x + 1; } }
struct Cell<T> { T v; }
impl<T> Cell<T> { T take() { return self.v; } }
<T> T same(T a) { return a; }
int tick() { static int n = 0; n = n + 1; return n; }"# ]

/-- 生成される名前から、`__` を `_` に縮めた名前と、`__` を含まない生成された名前 -/
def genNames : List String := [
  "Pt_get", "Pt_ctor", "Pt_ctor_1", "Pt_id", "Pt_Named_vtable", "Named_id", "Cell_int", "Cell_int_take", "Cell_take",
  "same_int", "tick_n", "main_tick", "lambda_0", "global_init", "cm_global_init", "strh", "empty_str", "panic_msg",
  "op_add", "ctor", "dtor", "vtable", "entry", "bb0", "llvm_memcpy" ]

/-- 生成される名前に似た名前の関数の検査（`static` の変数は、検査の間で状態を持ち越すので、2回の差だけを出力する） -/
def genCase (name : String) : ExecCase :=
  featured s!"gen_{name}" name (genDecls ++ [countDecl, "int @N(int a) { callsOf@N = callsOf@N + 1; return a * 3 + 1; }"])
    [ "Pt p(4);", "Named q = p;", "Cell<int> b = Cell<int>{v: 5};", "int*(int) h = (int a) => a + 1;",
      "int t0 = tick();", "int r0 = @N(5);", "int t1 = tick();", "int step = t1 - t0;",
      "println(\"{r0} {callsOf@N} {step}\");",
      "println(\"{p.get()} {q.id()} {b.take()} {same(3)} {h(2)}\");" ]
    ["16 1 1", "4 5 5 3 3"]

/-- 生成される名前に似た名前の関数の検査 -/
def genCases : List ExecCase := genNames.map genCase

/-- 静的な変数から作られる名前（`tick_n`）と同じ名前のグローバル変数 -/
def genGlobalCase : ExecCase :=
  featured "gen_global_static_name" "tock_n"
    ["int tock() { static int n = 0; n = n + 1; return n; }", "int @N = 40;"]
    [ "int t0 = tock();", "int t1 = tock();", "println(\"{t0} {t1} {@N}\");",
      "@N = 9;", "int t2 = tock();", "println(\"{t2} {@N}\");" ]
    ["1 2 40", "3 9"]

/-- 「関数名_」で始まる名前の関数の検査（呼ばれた関数の名前と値を出力する） -/
def pairCases : List ExecCase := [
  -- 整数の実引数の型が、仮引数の型と違う呼び出し
  featured "pair_integer_width" ""
    [ "void item(ulong a) { println(\"item({a})\"); }", "void item_array(ulong n) { println(\"item_array({n})\"); }",
      "void item_view(ulong n) { println(\"item_view({n})\"); }" ]
    ["ulong u = 3;", "item(u);", "item_array(u);", "item_view(u);", "item(5);", "item(7 as ulong);"]
    ["item(3)", "item_array(3)", "item_view(3)", "item(5)", "item(7)"],
  -- 仮引数の型が違う関数
  featured "pair_mixed_types" ""
    [ "void show(long v) { println(\"show {v}\"); }", "void show_text(string s) { println(\"show_text {s}\"); }",
      "void show_flag(bool b) { println(\"show_flag {b}\"); }" ]
    ["show_text(\"abc\");", "show_flag(true);", "long v = 7;", "show(v);", "show(7);"]
    ["show_text abc", "show_flag true", "show 7", "show 7"],
  -- 構造体を受け取る関数
  featured "pair_struct_param" ""
    [ "struct Spot { int x; int y; }", "void mark(ulong a) { println(\"mark({a})\"); }",
      "void mark_view(Spot p) { println(\"mark_view({p.x})\"); }" ]
    ["Spot p = Spot{x: 9, y: 8};", "mark_view(p);", "ulong u = 3;", "mark(u);", "mark(5);"]
    ["mark_view(9)", "mark(3)", "mark(5)"],
  -- どこからも呼ばれない関数
  featured "pair_uncalled" ""
    [ "void solo(ulong a) { println(\"solo({a})\"); }", "void solo_array(ulong n) { println(\"solo_array({n})\"); }" ]
    ["solo(5);"] ["solo(5)"],
  -- 型の名前を足した関数
  featured "pair_type_suffix" ""
    [ "int add(int a, int b) { return a + b; }", "long add_long(long a, long b) { return a + b + 1000; }",
      "int add_i(int a, int b) { return a + b + 2000; }", "int add_i32_i32(int a, int b) { return a + b + 3000; }" ]
    [ "short s = 4;", "int r0 = add(1, 2);", "int r1 = add(s, s);", "long r2 = add_long(1, 2);", "int r3 = add_i(1, 2);",
      "int r4 = add_i32_i32(1, 2);", "println(\"{r0} {r1} {r2} {r3} {r4}\");" ]
    ["3 8 1003 2003 3003"],
  -- メソッドと静的メソッド
  featured "pair_methods" ""
    [ r#"struct Dev { int id; }
impl Dev {
    void put(ulong a) { println("put({a})"); }
    void put_hex(ulong a) { println("put_hex({a})"); }
    static void make(ulong a) { println("make({a})"); }
    static void make_all(ulong a) { println("make_all({a})"); }
}"# ]
    [ "Dev d = Dev{id: 1};", "ulong u = 3;", "d.put(u);", "d.put_hex(u);", "d.put(5);",
      "Dev::make(u);", "Dev::make_all(u);", "Dev::make(5);" ]
    ["put(3)", "put_hex(3)", "put(5)", "make(3)", "make_all(3)", "make(5)"],
  -- インターフェースを通した呼び出し
  featured "pair_interface" ""
    [ r#"interface Sized { int size(); }
struct Bag { int n; }
impl Bag { int size_all() { return self.n * 100; } }
impl Bag for Sized { int size() { return self.n; } }"# ]
    ["Bag b = Bag{n: 3};", "Sized s = b;", "println(\"{b.size()} {b.size_all()} {s.size()}\");"] ["3 300 3"] ]

#guard ((runtimeNames.splitOn " ").length, (linkerNames.splitOn " ").length, genNames.length, pairCases.length) == (18, 10, 25, 7)

end CmVerify.Items.Cm.Call08
