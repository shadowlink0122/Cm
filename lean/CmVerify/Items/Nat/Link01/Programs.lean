/-!
# `NAT-LINK-01` で動かすプログラム

- `nameProgram`: ランタイムの関数を1つだけ呼ぶプログラム（関数の名前は、動かすときに、ランタイムのライブラリから取り出す）
- `ways`: ランタイムの関数に、いろいろな書き方で届くプログラム
- `uses`: 標準ライブラリを通して、ランタイムを使うプログラム
-/

namespace CmVerify.Items.Nat.Link01

/-- 動かすプログラム（`lines` は、期待する出力の行） -/
structure Program where
  tag : String
  source : String
  lines : List String
  /-- 一緒に置くモジュールのファイル（名前と内容） -/
  files : List (String × String) := []
  /-- macOSにだけあるランタイムを使うか -/
  macOnly : Bool := false
  deriving Inhabited

/-- 取り込み、宣言、`main` の本体から、プログラムの全体を作る -/
def source (imports : List String) (decls : String) (body : List String) : String :=
  String.join (("std::io::println" :: imports).map fun i => s!"import {i};\n") ++ "\n" ++ decls ++ (if decls.isEmpty then "" else "\n\n") ++ "int main() {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "    return 0;\n}\n"

/-- 値を1つ出す文 -/
def out (e : String) : String := "println(\"{" ++ e ++ "}\");"

/-! ## ランタイムの関数を1つだけ呼ぶプログラム -/

/--
`name` を外部関数として宣言し、実行するときにだけ偽と分かる条件の下で呼ぶ（最適化で呼び出しが消えず、実際には呼ばれない）。
リンクに関係するのは名前だけなので、引数と戻り値の型は `int` にする。
-/
def nameProgram (name : String) (arity : Nat) : String :=
  let params := ", ".intercalate ((List.range arity).map fun i => s!"int a{i}")
  let args := ", ".intercalate (List.replicate arity "1")
  source [] ("extern \"C\" {\n    int " ++ name ++ "(" ++ params ++ ");\n    int getpid();\n}") ["if (getpid() < 0) {", s!"    int r = {name}({args});", "    " ++ out "r", "}", "println(\"done\");"]

/-! ## 呼び出しに届く書き方 -/

def ways : List Program :=
  let ext := "extern \"C\" ulong cm_thread_self();"
  let make (tag : String) (decls : List String) (body lines : List String) : Program := { tag := s!"way_{tag}", source := source [] ("\n\n".intercalate decls) body, lines }
  let p := "struct P {\n    int x;\n}"
  let ask := ["ulong a = ask();", out "a != 0"]
  [make "direct" [ext] ["ulong a = cm_thread_self();", out "a != 0"] ["true"],
   make "block" ["extern \"C\" {\n    ulong cm_thread_self();\n}"] ["ulong a = cm_thread_self();", out "a != 0"] ["true"],
   make "use" ["use libc {\n    ulong cm_thread_self();\n}"] ["ulong a = cm_thread_self();", out "a != 0"] ["true"],
   make "unused" [ext] ["println(\"done\");"] ["done"],
   make "pointer" [ext] ["ulong*() f = cm_thread_self;", "ulong a = f();", out "a != 0"] ["true"],
   make "argument" [ext, "ulong call(ulong*() f) {\n    return f();\n}"] ["ulong a = call(cm_thread_self);", out "a != 0"] ["true"],
   make "field" [ext, "struct Job {\n    ulong*() run;\n}"] ["Job j = Job{run: cm_thread_self};", "ulong*() f = j.run;", "ulong a = f();", out "a != 0"] ["true"],
   make "generic" [ext, "<T> T pick(T v, T other) {\n    return cm_thread_self() != 0 ? v : other;\n}"] ["int n = pick(7, 8);", out "n"] ["7"],
   make "method" [ext, p, "impl P {\n    ulong ask() {\n        return cm_thread_self();\n    }\n}"] ["P p = P{x: 1};", "ulong a = p.ask();", out "a != 0"] ["true"],
   make "interface" [ext, "interface Ask {\n    ulong ask();\n}", p, "impl P for Ask {\n    ulong ask() {\n        return cm_thread_self();\n    }\n}", "ulong through(Ask v) {\n    return v.ask();\n}"] ["P p = P{x: 1};", "ulong a = through(p);", out "a != 0"] ["true"],
   make "operator" [ext, p, "impl P {\n    operator P +(P o) {\n        return cm_thread_self() != 0 ? P{x: self.x + o.x} : P{x: 0};\n    }\n}"] ["P a = P{x: 1};", "P b = P{x: 2};", "P c = a + b;", out "c.x"] ["3"],
   make "destructor" [ext, p, "impl P {\n    self() {\n        self.x = 1;\n    }\n    ~self() {\n        println(\"drop {cm_thread_self() != 0}\");\n    }\n}", "void scope() {\n    P p();\n    println(\"in\");\n}"] ["scope();"] ["in", "drop true"],
   make "defer" [ext, "void scope() {\n    defer println(\"{cm_thread_self() != 0}\");\n    println(\"in\");\n}"] ["scope();"] ["in", "true"],
   make "global" [ext, "ulong kept = cm_thread_self();"] [out "kept != 0"] ["true"],
   make "static" [ext, "ulong ask() {\n    static ulong kept = cm_thread_self();\n    return kept;\n}"] ask ["true"],
   make "default" [ext, "ulong ask(ulong v = cm_thread_self()) {\n    return v;\n}"] ask ["true"],
   make "ternary" [ext, "ulong ask() {\n    int n = 1;\n    return n == 1 ? cm_thread_self() : 0;\n}"] ask ["true"],
   { tag := "way_module", lines := ["true"], source := source ["./own::{ask}"] "" ask
     files := [("own.cm", ext ++ "\n\nexport ulong ask() {\n    return cm_thread_self();\n}\n")] }]

/-! ## 標準ライブラリの使い方 -/

def uses : List Program :=
  let make (tag : String) (imports decls body lines : List String) : Program := { tag := s!"use_{tag}", source := source imports ("\n\n".intercalate decls) body, lines }
  let pid := "use libc {\n    int getpid();\n}"
  let work (body : List String) : String := "void* work(void* arg) {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "}"
  let buffer (at_ : String) : List String := [s!"long b = {at_}buf_create(4);", s!"{at_}buf_set(b, 1, 65);", out s!"{at_}buf_get(b, 1)", s!"{at_}buf_destroy(b);"]
  let spawned := ["ulong t = spawn(work as void*);", out "join(t)"]
  let channel := ["Channel c = Channel::new(2);", "c.send(7);", out "c.recv()", "c.close();", "c.destroy();"]
  let poll := ["long p = poll_create();", out "p != 0", "poll_destroy(p);"]
  let request := ["HttpRequest r;", "r.init();", "r.set_method(1);", "r.set_body(\"text\");", "if (getpid() < 0) {", "    r.execute();", "}", "println(\"ready\");"]
  let bits := ["long f = float_to_bits(1.5);", out "bits_to_float(f)"]
  let spawnImport := "native::thread::{spawn, join}"
  let pollImport := "native::net::{poll_create, poll_destroy}"
  let requestImport := "native::http::HttpRequest"
  let bitsImport := "native::gpu::{float_to_bits, bits_to_float}"
  let five := [work ["return 5 as void*;"], pid]
  [make "none" [] [] ["println(\"done\");"] ["done"],
   make "atomic" ["native::sync::AtomicInt"] [] ["AtomicInt a = AtomicInt::new(3);", "a.fetch_add(4);", out "a.load()"] ["7"],
   make "atomic_function" ["native::sync::{atomic_load_i32, atomic_store_i32}"] [] ["int v = 1;", "atomic_store_i32(&v, 5);", out "atomic_load_i32(&v)"] ["5"],
   make "atomic_module" ["native::sync::atomic::{load_i64, store_i64}"] [] ["long v = 1;", "store_i64(&v, 5);", out "load_i64(&v)"] ["5"],
   make "mutex" ["native::sync::{Mutex, MutexGuard}"] [] ["Mutex<int> m = Mutex<int>::new(3);", "MutexGuard<int> g = m.lock();", "*g.get() = 8;", "g.unlock();", out "m.value"] ["8"],
   make "channel" ["native::sync::Channel"] [] channel ["7"],
   make "channel_module" ["native::sync::channel::{create, send, len, destroy}"] [] ["long c = create(2);", "send(c, 7);", out "len(c)", "destroy(c);"] ["1"],
   make "thread" [spawnImport] [work ["return 5 as void*;"]] spawned ["5"],
   make "thread_atomic" [spawnImport, "native::sync::{atomic_fetch_add_i32, atomic_load_i32}"] ["int total = 0;", work ["atomic_fetch_add_i32(&total, 2);", "return null as void*;"]] ["ulong a = spawn(work as void*);", "ulong b = spawn(work as void*);", "join(a);", "join(b);", out "atomic_load_i32(&total)"] ["4"],
   make "net_buffer" ["native::net::{buf_create, buf_set, buf_get, buf_destroy}"] [] (buffer "") ["65"],
   make "net_star" ["native::net::*"] [] (buffer "") ["65"],
   make "net_module" ["native::net"] [] (buffer "net::") ["65"],
   make "net_poll" [pollImport] [] poll ["true"],
   make "net_udp" ["native::net::{udp_create, udp_close}"] [] ["long s = udp_create();", out "s > 0", "udp_close(s);"] ["true"],
   make "http" [requestImport] [pid] request ["ready"],
   make "four" [spawnImport, "native::sync::Channel", pollImport, requestImport] five (spawned ++ channel ++ poll ++ request) ["5", "7", "true", "ready"],
   { make "gpu" [bitsImport] [] bits ["1.5"] with macOnly := true },
   { make "gpu_device" ["native::gpu::{device_create, device_destroy}"] [pid] ["if (getpid() < 0) {", "    long d = device_create();", "    device_destroy(d);", "}", "println(\"ready\");"] ["ready"] with macOnly := true },
   { make "five" [spawnImport, "native::sync::Channel", pollImport, requestImport, bitsImport] five (spawned ++ channel ++ poll ++ request ++ bits) ["5", "7", "true", "ready", "1.5"] with macOnly := true }]

end CmVerify.Items.Nat.Link01
