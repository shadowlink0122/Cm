/-!
# `NAT-SYM-01` で動かすプログラム

利用者が付ける名前には、全て `zq` か `Zq` を入れる（ランタイムやCライブラリの名前と見分けるため）。

- `mains`: `main` の書き方
- `kinds`: 関数とグローバル変数の、いろいろな種類の定義
- `kept`: `main` のほかに、外から見えるまま残る名前を定義するもの
- `withC`: Cのソースと一緒にリンクするもの
- `refused`: リンクできないもの
- `sanitized`: サニタイザを付けてコンパイルするもの
-/

namespace CmVerify.Items.Nat.Sym01

/-- 動かすプログラム（`lines` は、期待する出力の行） -/
structure Program where
  tag : String
  source : String
  lines : List String := []
  code : UInt32 := 0
  /-- 一緒に置くモジュールのファイル（名前と内容） -/
  files : List (String × String) := []
  /-- 一緒にリンクするCのソース -/
  c : String := ""
  /-- コンパイルに足す指定 -/
  flags : List String := []
  /-- 実行ファイルの中だけで見えるシンボルになる名前（最適化で消えることがあるので、`-O0` のときだけ、あることを確かめる） -/
  hidden : List String := []
  /-- 外から見えるまま残る名前（`main` は、いつも確かめる。`__` で始まる名前は、一部だけを書いてもよい） -/
  shown : List String := []
  /-- リンクできないときに、見つからないと報告される名前（リンクできるプログラムでは空） -/
  missing : String := ""
  /-- リンクできることだけを確かめるか -/
  linkOnly : Bool := false
  /-- macOSだけで確かめるか -/
  macOnly : Bool := false
  deriving Inhabited

/-- 取り込み、宣言、`main` の本体から、プログラムの全体を作る -/
def source (imports decls body : List String) : String :=
  String.join (("std::io::println" :: imports).map fun i => s!"import {i};\n") ++ "\n" ++ String.join (decls.map (· ++ "\n\n")) ++ "int main() {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "    return 0;\n}\n"

/-- 値を並べて出す文 -/
def out (es : List String) : String := "println(\"" ++ " ".intercalate (es.map fun e => "{" ++ e ++ "}") ++ "\");"

/-! ## `main` の書き方 -/

def mains : List Program :=
  let io := "import std::io::println;\n\n"
  [{ tag := "main_int", source := io ++ "int main() {\n    println(\"ok\");\n    return 3;\n}\n", lines := ["ok"], code := 3 },
   { tag := "main_void", source := io ++ "void main() {\n    println(\"ok\");\n}\n", lines := ["ok"] },
   { tag := "main_bare", source := "int main() {\n    return 4;\n}\n", code := 4 }]

/-! ## 定義の種類 -/

def plain : String := "int zq_plain(int n) {\n    return n * 2;\n}"

def box : String := "struct ZqBox {\n    int v;\n}"

def kinds : List Program :=
  let make (tag : String) (decls body lines hidden : List String) : Program := { tag := s!"local_{tag}", source := source [] decls body, lines, hidden }
  [make "function" [plain] [out ["zq_plain(4)"]] ["8"] ["zq_plain"],
   make "export" ["export " ++ plain] [out ["zq_plain(4)"]] ["8"] ["zq_plain"],
   make "pointer" [plain, "int zq_next(int n) {\n    return n + 1;\n}", "int zq_apply(int*(int) f, int n) {\n    return f(n);\n}"]
     ["int*(int)[2] fs = [zq_plain, zq_next];", "for (int i = 0; i < 2; i++) {", "    int*(int) f = fs[i];", "    " ++ out ["zq_apply(f, 5)"], "}"] ["10", "6"] ["zq_plain", "zq_next", "zq_apply"],
   make "global" ["int zq_total = 3;"] ["zq_total += 2;", out ["zq_total"]] ["5"] ["zq_total"],
   make "string" ["string zq_text = \"abc\";"] [out ["zq_text"]] ["abc"] ["zq_text"],
   make "array" ["int[4] zq_cells = [1, 2, 3, 4];"] ["for (int i = 2; i < 4; i++) {", "    zq_cells[i] += i;", "    " ++ out ["zq_cells[i]"], "}"] ["5", "7"] ["zq_cells"],
   make "const" ["const int[3] zq_table = [7, 8, 9];"] ["for (int i = 1; i < 3; i++) {", "    " ++ out ["zq_table[i]"], "}"] ["8", "9"] ["zq_table"],
   make "late" ["int zq_make() {\n    return 5;\n}", "int zq_late = zq_make();"] [out ["zq_late"]] ["5"] ["zq_make", "zq_late"],
   make "static" ["int zq_count() {\n    static int zq_calls = 0;\n    zq_calls += 1;\n    return zq_calls;\n}"] ["int a = zq_count();", "int b = zq_count();", out ["a", "b"]] ["1 2"] ["zq_count", "zq_calls"],
   make "method" [box, "impl ZqBox {\n    int twice() {\n        return self.v * 2;\n    }\n}"] ["ZqBox b = ZqBox{v: 4};", out ["b.twice()"]] ["8"] ["ZqBox__twice"],
   make "constructor" [box, "impl ZqBox {\n    self(int v) {\n        self.v = v;\n    }\n    ~self() {\n        println(\"drop {self.v}\");\n    }\n}", "void zq_scope() {\n    ZqBox b(4);\n    println(\"in {b.v}\");\n}"] ["zq_scope();"] ["in 4", "drop 4"] ["ZqBox__", "zq_scope"],
   make "operator" [box, "impl ZqBox {\n    operator ZqBox +(ZqBox o) {\n        return ZqBox{v: self.v + o.v};\n    }\n}"] ["ZqBox a = ZqBox{v: 1};", "ZqBox b = ZqBox{v: 2};", "ZqBox c = a + b;", out ["c.v"]] ["3"] ["ZqBox__"],
   make "interface" ["interface ZqShape {\n    int area();\n}", box, "impl ZqBox for ZqShape {\n    int area() {\n        return self.v * self.v;\n    }\n}", "int zq_measure(ZqShape s) {\n    return s.area();\n}"] ["ZqBox b = ZqBox{v: 4};", out ["zq_measure(b)"]] ["16"] ["ZqBox__area", "zq_measure"],
   make "generic" ["<T> T zq_same(T v) {\n    return v;\n}", "struct ZqCell<T> {\n    T v;\n}", "impl<T> ZqCell<T> {\n    T get() {\n        return self.v;\n    }\n}"] ["string w = \"x\";", "ZqCell<long> c = ZqCell<long>{v: 6 as long};", out ["zq_same(3)", "zq_same(w)", "c.get()"]] ["3 x 6"] ["zq_same", "ZqCell"],
   make "derive" ["struct ZqPair with Eq, Debug {\n    int a;\n    int b;\n}"] ["ZqPair p = ZqPair{a: 1, b: 2};", "ZqPair q = ZqPair{a: 1, b: 3};", out ["p == q", "p == p"]] ["false true"] ["ZqPair__"],
   { tag := "local_thread", source := source ["native::thread::{spawn, join}"] ["void* zq_work(void* arg) {\n    return 7 as void*;\n}"] ["ulong t = spawn(zq_work as void*);", out ["join(t)"]], lines := ["7"], hidden := ["zq_work"] },
   { tag := "local_library", source := source ["std::collections::vector::Vector", "native::sync::AtomicInt", "native::net::{udp_create, udp_close}"] [] ["Vector<int> v();", "v.push(3);", "AtomicInt a = AtomicInt::new(3);", "a.fetch_add(4);", "long s = udp_create();", out ["v.len()", "a.load()", "s > 0"], "udp_close(s);"], lines := ["1 7 true"] },
   { tag := "local_module", source := source ["./own::{zq_ask, zq_shared}"] [] [out ["zq_ask()", "zq_shared"]], lines := ["6 5"], hidden := ["zq_ask", "zq_shared"]
     files := [("own.cm", "export int zq_shared = 5;\n\nexport int zq_ask() {\n    return zq_shared + 1;\n}\n")] }]

/-! ## Cのソースと一緒にリンクするプログラム -/

/-- 渡された関数を呼ぶCの関数（Cmの最適化から見えないので、渡した関数は消えずに残る） -/
def apply : String := "int cs_apply(int (*f)(int), int n) {\n    return f(n);\n}\n"

def applyDecl : String := "extern \"C\" int cs_apply(int*(int) f, int n);"

def kept : List Program :=
  [{ tag := "keep_lambda", c := apply, source := source [] [applyDecl] ["int*(int) f = (int n) => n + 1;", "int*(int) g = (int n) => n + 2;", out ["cs_apply(f, 5)", "cs_apply(g, 5)"]], lines := ["6 7"], shown := ["__lambda_0", "__lambda_1"] },
   { tag := "keep_private", c := apply, source := source ["./own::{zq_ask}"] [] [out ["zq_ask(5)"]], lines := ["6"], hidden := ["zq_ask"], shown := ["zq_inner"]
     files := [("own.cm", applyDecl ++ "\n\nint zq_inner(int n) {\n    return n + 1;\n}\n\nexport int zq_ask(int n) {\n    return cs_apply(zq_inner, n);\n}\n")] },
   -- Linuxでは、Cの起動の処理が同じ名前を定義しているので、利用者は定義できない
   { tag := "keep_start", c := apply, source := source [] [applyDecl, "int _start(int n) {\n    return n + 1;\n}"] [out ["cs_apply(_start, 5)"]], lines := ["6"], shown := ["_start"], macOnly := true }]

def withC : List Program :=
  let make (tag c : String) (decls body lines : List String) (hidden : List String := []) : Program := { tag := s!"c_{tag}", c, source := source [] decls body, lines, hidden }
  let add := "int cs_add(int a, int b) {\n    return a + b;\n}\n"
  let next := "int zq_next(int n) {\n    return n + 1;\n}"
  [make "declare" add ["extern \"C\" int cs_add(int a, int b);"] [out ["cs_add(3, 4)"]] ["7"],
   make "use" add ["use libc {\n    int cs_add(int a, int b);\n}"] [out ["cs_add(3, 4)"]] ["7"],
   make "pointer" add ["extern \"C\" int cs_add(int a, int b);", "int zq_apply(int*(int, int) f) {\n    return f(3, 4);\n}"] [out ["zq_apply(cs_add)"]] ["7"],
   make "callback" apply [applyDecl, next] [out ["cs_apply(zq_next, 5)"]] ["6"] ["zq_next"],
   make "keep" "static int (*kept)(int);\n\nvoid cs_keep(int (*f)(int)) {\n    kept = f;\n}\n\nint cs_call(int n) {\n    return kept(n);\n}\n" ["extern \"C\" void cs_keep(int*(int) f);", "extern \"C\" int cs_call(int n);", next] ["cs_keep(zq_next);", out ["cs_call(5)"]] ["6"] ["zq_next"],
   make "qsort" "" ["use libc {\n    void qsort(void* base, long n, long size, int*(void*, void*) cmp);\n}", "int zq_order(void* a, void* b) {\n    int* x = a as int*;\n    int* y = b as int*;\n    return *y - *x;\n}"] ["int[3] xs = [1, 3, 2];", "qsort(&xs[0] as void*, 3, 4, zq_order);", out ["xs[0]", "xs[1]", "xs[2]"]] ["3 2 1"] ["zq_order"],
   make "same_function" ("int zq_plain(int n) {\n    return n + 100;\n}\n\nint cs_ask(int n) {\n    return zq_plain(n);\n}\n") ["extern \"C\" int cs_ask(int n);", plain] [out ["zq_plain(4)", "cs_ask(4)"]] ["8 104"] ["zq_plain"],
   make "same_export" ("int zq_plain(int n) {\n    return n + 100;\n}\n\nint cs_ask(int n) {\n    return zq_plain(n);\n}\n") ["extern \"C\" int cs_ask(int n);", "export " ++ plain] [out ["zq_plain(4)", "cs_ask(4)"]] ["8 104"] ["zq_plain"],
   make "same_global" "int zq_total = 7;\n\nint cs_ask(void) {\n    return zq_total;\n}\n" ["extern \"C\" int cs_ask();", "int zq_total = 3;"] ["zq_total += 1;", out ["zq_total", "cs_ask()"]] ["4 7"] ["zq_total"],
   make "same_method" "int ZqBox__twice(void *b) {\n    (void)b;\n    return -1;\n}\n\nint cs_ask(void) {\n    return ZqBox__twice(0);\n}\n" ["extern \"C\" int cs_ask();", box, "impl ZqBox {\n    int twice() {\n        return self.v * 2;\n    }\n}"] ["ZqBox b = ZqBox{v: 4};", out ["b.twice()", "cs_ask()"]] ["8 -1"] ["ZqBox__twice"]]

/-! ## リンクできないプログラム -/

def refused : List Program :=
  let make (tag c missing : String) (decls body : List String) : Program := { tag := s!"refuse_{tag}", c, source := source [] decls body, missing }
  [make "absent" "" "cs_absent" ["extern \"C\" int cs_absent(int n);"] [out ["cs_absent(4)"]],
   make "function" "int zq_plain(int n);\n\nint cs_ask(int n) {\n    return zq_plain(n);\n}\n" "zq_plain" ["extern \"C\" int cs_ask(int n);", plain] [out ["zq_plain(4)", "cs_ask(4)"]],
   make "global" "extern int zq_total;\n\nint cs_ask(void) {\n    return zq_total;\n}\n" "zq_total" ["extern \"C\" int cs_ask();", "int zq_total = 3;"] ["zq_total += 1;", out ["zq_total", "cs_ask()"]]]

/-! ## サニタイザ -/

def sanitized : List Program :=
  let make (kind : String) (linkOnly : Bool) : Program :=
    { tag := s!"sanitize_{kind}", linkOnly, flags := [s!"--sanitize={kind}"], c := apply, source := source [] [applyDecl, "int zq_total = 3;", "int zq_plain(int n) {\n    zq_total += n;\n    return zq_total;\n}"] ["int*(int) f = (int n) => n + 1;", out ["cs_apply(zq_plain, 4)", "cs_apply(f, 4)"]], lines := ["7 5"], hidden := ["zq_plain", "zq_total"], shown := ["__lambda_0"] }
  [make "undefined" false, make "bounds" false, make "address" true, make "thread" true]

def programs : List Program := mains ++ kinds ++ kept ++ withC ++ refused ++ sanitized

end CmVerify.Items.Nat.Sym01
