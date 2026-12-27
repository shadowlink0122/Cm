import CmVerify.Items.Nat.Panic01.Sanitize

/-!
# NAT-PANIC-01 の、プログラムの単位の検査

- `merged_`: 標準エラー出力を標準出力へつなぎ、出力の順を確かめる
- `message_`: `panic` と `expect` の文面
- `import_core_`、`value_`: `std::core::panic` の取り込み方と、関数の値として呼ぶ `panic`
- `bounds_`、`both_`: `--sanitize=bounds` と、2つのオプションの組
- `unused_`: 使わない変数に入れる値
- `operator_direct`: 演算子の本体に書いた `unwrap()`
- `global_`: グローバル変数の初期化子
- `pass_`、`end_`: 止まらないプログラムと、`exit` と `main` の戻り値
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Stop (Act Cause)

def mergedCases (ks : List Kind) : List ExecCase := ks.map fun k => k.child s!"merged_{k.tag}" true

/-- 文面（`string` の式と、その値） -/
def messages : List (String × List String × String × String) := [
  ("empty", [], "\"\"", ""), ("percent", [], "\"100%d %s %n %%\"", "100%d %s %n %%"), ("braces", [], "\"{{x}} } {{\"", "{x} } {"), ("quotes", [], "\"say \\\"no\\\" \\\\ 'x'\"", "say \"no\" \\ 'x'"), ("lines", [], "\"first\\nsecond\\n\\nlast\"", "first\nsecond\n\nlast"),
  ("japanese", [], "\"値がありません: 𠮷野家 🍣\"", "値がありません: 𠮷野家 🍣"), ("values", ["int n = -7;", "double d = 2.5;"], "\"n={n} {n:05} d={d} {true}\"", "n=-7 -0007 d=2.5 true"), ("built", ["int n = 12;", "string s = \"n=\";", "s = s + n;"], "s + \"!\"", "n=12!"),
  ("long", ["string s = \"\";", "for (int i = 0; i < 1500; i++) {", "    s = s + \"abcd\";", "}"], "s", String.join (List.replicate 1500 "abcd")) ]

def messageCases : List ExecCase := messages.flatMap fun (tag, setup, e, value) => [
  forked s!"message_panic_{tag}" ["std::debug::panic"] [] (setup ++ ["println(\"start\");", s!"panic({e});", "println(\"after\");"]) [.out "start\n", .stop (.panic value)],
  forked s!"message_expect_{tag}" [] [] (setup ++ ["Option<int> r = Option::None;", s!"string m = {e};", "println(\"start\");", "int v = r.expect(m);", "println(\"after {v}\");"]) [.out "start\n", .stop (.expect value)] ]

/-- `std::core::panic` の取り込み方と、呼び方 -/
def importCases : List ExecCase :=
  ([("each", ["std::core::panic"], "panic"), ("braces", ["std::core::{panic}"], "panic"), ("with_max", ["std::core::{panic, max}"], "panic"), ("all", ["std::core::*"], "panic"), ("module", ["std::core"], "core::panic"), ("alias", ["std::core::{panic as halt}"], "halt"), ("module_alias", ["std::core as base"], "base::panic")]).map
    fun (tag, imports, f) => script s!"import_core_{tag}" imports [] ["println(\"start\");", s!"{f}(\"stop\");", "println(\"after\");"] [.out "start\n", .stop (.panic "stop"), .out "after\n"]

/-- 関数の値にした `panic` -/
def valueCases : List ExecCase :=
  let callDecl := "void call_it(void*(string) f) { f(\"stop\"); }"
  let hookDecl := "struct Hooks { void*(string) fail; }"
  let one (name module : String) (decls body : List String) : ExecCase := script s!"value_{name}" [module ++ "::panic"] decls (["println(\"start\");"] ++ body ++ ["println(\"after\");"]) [.out "start\n", .stop (.panic "stop"), .out "after\n"]
  [ one "local" "std::debug" [] ["void*(string) f = panic;", "f(\"stop\");"], one "argument" "std::debug" [callDecl] ["call_it(panic);"], one "field" "std::debug" [hookDecl] ["Hooks h = Hooks{fail: panic};", "h.fail(\"stop\");"], one "core_argument" "std::core" [callDecl] ["call_it(panic);"] ]

/-- `--sanitize=bounds` が見つける、スライスの範囲の外の添字 -/
def boundsKinds : List Kind := [
  { tag := "read", decls := [fnOf "int read_at(int k)" ["int[] xs = [40, 41, 42, 43];", "return xs[k - 1];"]], expr := fun k => s!"read_at({k})", value := (· + 39), cause := .checkedIndex (-1) 4 },
  { tag := "store", decls := [fnOf "int store_at(int k)" ["int[] xs = [40, 41, 42, 43];", "xs[4 - k] = 9;", "return xs[3] + xs[1];"]], expr := fun k => s!"store_at({k})", value := fun k => (if k == 1 then 9 else 43) + (if k == 3 then 9 else 41), cause := .checkedIndex 4 4 },
  { tag := "remove", decls := [fnOf "int remove_at(int k)" ["int[] xs = [40, 41, 42];", "xs.remove(3 - k);", "return xs.len() as int;"]], expr := fun k => s!"remove_at({k})", value := fun _ => 2, cause := .checkedIndex 3 3 } ]

/-- 使わない変数に入れる値の検査 -/
def unusedCases : List ExecCase := kinds.map fun k =>
  let name := s!"unused_{k.tag}"
  forked name k.imports (k.decls ++ [fnOf s!"void {name}(int k)" ["println(\"in {k}\");", s!"int v = {k.expr "k"};", "println(\"out\");"]]) [s!"{name}(2);", s!"{name}(0);"] [.out "in 2\nout\nin 0\n", .stop k.cause, .out "out\n"]

/-- 演算子の本体に直接書いた `unwrap()` -/
def operatorCase : ExecCase :=
  script "operator_direct" [] [optionDecl, "struct Bal { int n; }", fnOf "impl Bal" ["operator Bal +(Bal o) {", "    int v = find_it(o.n).unwrap();", "    return Bal{n: self.n + v};", "}"]] ["Bal a = Bal{n: 1};", "Bal b = a + a;", "println(\"{b.n}\");", "Bal c = b + Bal{n: 0};", "println(\"{c.n}\");"] [.out "42\n", .stop .unwrapNone, .out "after\n"]

/-- プログラムの全体を書いた検査 -/
def whole (name : String) (uses decls main : List String) (acts : List Act) (code : Nat := 0) : ExecCase :=
  { name, whole := some (text (["import std::io::println;", "import std::io::print;"] ++ uses.map (s!"import {·};") ++ [""] ++ decls ++ [""] ++ main ++ [""])), expect := expected acts, ending := if (Stop.run acts).2.isSome then ending acts else .stop code }

/-- グローバル変数の初期化子で止まるプログラム（`main` より前の出力だけが残る） -/
def globalCases (ks : List Kind) : List ExecCase := ks.map fun k =>
  let k := k.wrapped
  whole s!"global_{k.tag}" k.imports (k.decls ++ [fnOf "int tell(int v)" ["println(\"init {v}\");", "return v;"], "int first = tell(1);", s!"int good = tell({k.expr "3"});", s!"int bad = tell({k.expr "0"});", "int later = tell(2);"])
    [fnOf "int main()" ["println(\"main {first} {good} {bad} {later}\");", "return 0;"]] [.out s!"init 1\ninit {k.value 3}\n", .stop k.cause, .out "init 2\n"]

/-- 止まらない値だけを使う検査 -/
def passCases : List ExecCase := kinds.map fun k =>
  script s!"pass_{k.tag}" k.imports (k.decls ++ [fnOf s!"int pass_{k.tag}(int k)" [s!"return {k.expr "k"};"]]) ["for (int i = 1; i < 6; i++) {", s!"    println(\"\{pass_{k.tag}(i)}\");", "}"] (outs ((List.range 5).map fun (i : Nat) => s!"{k.value (i + 1)}\n"))

def exitDecl : String := "use libc { void exit(int code); }"
def endCases : List ExecCase :=
  ([0, 1, 7, 125].map fun (n : Nat) => whole s!"end_main_{n}" [] [] [fnOf "int main()" ["print(\"tail\");", s!"return {n};"]] [.out "tail"] n) ++
  ([0, 3, 125].map fun (n : Nat) => whole s!"end_exit_{n}" [] [exitDecl, fnOf "int leave(int code)" ["print(\"tail\");", "exit(code);", "return 1;"]] [fnOf "int main()" [s!"println(\"\{leave({n})}\");", "return 2;"]] [.out "tail"] n)

#guard (messages.map (·.1)).length == 9 && messageCases.all fun c => c.expect.length ≥ 2
#guard boundsKinds.all fun k => k.value 1 ≥ 0 && k.cause.text.1.startsWith "error: index out of bounds"
#guard (globalCases kinds).all (·.alone) && passCases.all (!·.alone)

end CmVerify.Items.Nat.Panic01
