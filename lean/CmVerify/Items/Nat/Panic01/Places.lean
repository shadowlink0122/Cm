import CmVerify.Items.Nat.Panic01.Kinds

/-!
# NAT-PANIC-01 の、止まる場所の検査

止まる式を、いろいろな場所に書く。
どの場所でも、先に、止まらない値で動かした結果を出力し、その後で、止まる値で動かす。

- 止まらない道（`&&` の右側など、評価されない式）では、止まる値でも止まらない
- 止まる前の出力が残り、止まった後の文は実行されない
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Stop (Act Cause)

/-- 止まる式を書く場所（`e` は、変数の名前から式を作る関数、`v` は、式の値の関数） -/
structure Place where
  tag : String
  decls : (String → String) → List String := fun _ => []
  body : (String → String) → List String
  /-- 止まる前の出力の行 -/
  before : (Int → Int) → List String
  /-- 関数を呼ぶ式を書けない場所かどうか -/
  plain : Bool := false
  /-- 評価されないことや、何度も評価されることがある場所かどうか（`Option` と `Result` のメソッドは、関数で包んで書く） -/
  lazily : Bool := false
  deriving Inhabited

/-- 関数の本体に書く場所（`body` は、`k` を受け取る関数の本体。`1` 以上の値の後で、`0` を渡す） -/
def inside (tag : String) (body : (String → String) → List String) (lines : (Int → Int) → Int → List String) (last : List String := []) (lazily : Bool := false) (good : Int := 3) : Place :=
  { tag, lazily, decls := fun e => [fnOf s!"void place_{tag}(int k)" (body e)], body := fun _ => [s!"place_{tag}({good});", s!"place_{tag}(0);", "println(\"after\");"], before := fun v => lines v good ++ last }

def places : List Place := [
  inside "local" (fun e => ["println(\"in {k}\");", s!"int v = {e "k"};", "println(\"v {v}\");"]) (fun v k => [s!"in {k}", s!"v {v k}"]) ["in 0"],
  { tag := "argument", decls := fun _ => ["void show(int v) { println(\"show {v}\"); }"], body := fun e => ["int a = 2;", "int z = 0;", s!"show({e "a"});", s!"show({e "z"});", "println(\"after\");"], before := fun v => [s!"show {v 2}"] },
  { tag := "return", decls := fun e => [fnOf "int give(int k)" ["println(\"give {k}\");", s!"return {e "k"};"]], body := fun _ => ["int a = give(4);", "println(\"{a}\");", "int b = give(0);", "println(\"{b}\");"], before := fun v => ["give 4", s!"{v 4}", "give 0"] },
  { tag := "recursion", decls := fun e => [fnOf "int down(int n)" ["println(\"down {n}\");", "int r = 0;", "if (n > 0) {", "    r = down(n - 1);", "}", s!"return r + {e "n"};"]], body := fun _ => ["println(\"{down(3)}\");"], before := fun _ => ["down 3", "down 2", "down 1", "down 0"] },
  { tag := "method", decls := fun e => ["struct Meter { int k; int reads; }", fnOf "impl Meter" ["int read() {", "    self.reads = self.reads + 1;", "    println(\"read {self.reads}\");", s!"    return {e "self.k"};", "}"]], body := fun _ => ["Meter m = Meter{k: 5, reads: 0};", "println(\"{m.read()}\");", "m.k = 0;", "println(\"{m.read()}\");"], before := fun v => ["read 1", s!"{v 5}", "read 2"] },
  { tag := "operator", decls := fun e => ["struct Bal { int n; }", fnOf "impl Bal" ["operator Bal +(Bal o) {", "    println(\"add {o.n}\");", s!"    int v = {e "o.n"};", "    return Bal{n: self.n + v};", "}"]], body := fun _ => ["Bal a = Bal{n: 1};", "Bal z = Bal{n: 0};", "Bal b = a + a;", "println(\"{b.n}\");", "Bal c = b + z;", "println(\"{c.n}\");"], before := fun v => ["add 1", s!"{1 + v 1}", "add 0"], lazily := true },
  { tag := "interface", decls := fun e => ["interface Reads { int read(); }", "struct Fixed { int k; }", "struct Risky { int k; }", fnOf "impl Fixed for Reads" ["int read() { return self.k; }"], fnOf "impl Risky for Reads" ["int read() {", "    println(\"risky {self.k}\");", s!"    return {e "self.k"};", "}"], "int ask(Reads r) { return r.read(); }"],
    body := fun _ => ["Fixed f = Fixed{k: 0};", "Risky g = Risky{k: 6};", "Risky b = Risky{k: 0};", "println(\"{ask(f)}\");", "println(\"{ask(g)}\");", "println(\"{ask(b)}\");"], before := fun v => ["0", "risky 6", s!"{v 6}", "risky 0"] },
  { tag := "generic", decls := fun e => [fnOf "<T> T keep(T v, int k)" ["println(\"keep {k}\");", s!"int n = {e "k"};", "println(\"kept {n}\");", "return v;"]], body := fun _ => ["string s = keep(\"ab\", 2);", "println(s);", "string t = keep(\"cd\", 0);", "println(t);"], before := fun v => ["keep 2", s!"kept {v 2}", "ab", "keep 0"] },
  { tag := "lambda", body := fun e => [s!"int*(int) f = (int k) => {e "k"};", "println(\"{f(7)}\");", "println(\"{f(0)}\");"], before := fun v => [s!"{v 7}"], plain := true },
  { tag := "closure", body := fun e => ["int base = 100;", s!"auto f = (int k) => base + {e "k"};", "println(\"{f(7)}\");", "println(\"{f(0)}\");"], before := fun v => [s!"{100 + v 7}"], plain := true },
  { tag := "pointer", decls := fun e => [fnOf "int probe(int k)" ["println(\"probe {k}\");", s!"return {e "k"};"]], body := fun _ => ["int*(int) f = probe;", "println(\"{f(2)}\");", "println(\"{f(0)}\");"], before := fun v => ["probe 2", s!"{v 2}", "probe 0"] },
  { tag := "map", decls := fun e => [fnOf "int each(int x)" ["println(\"each {x}\");", s!"return {e "x"};"]], body := fun _ => ["int[] xs = [3, 0, 2];", "int[] ys = xs.map(each);", "println(\"{ys.len()}\");"], before := fun _ => ["each 3", "each 0"] },
  { tag := "for_each", decls := fun e => [fnOf "void tell(int x)" [s!"int v = {e "x"};", "println(\"tell {v}\");"]], body := fun _ => ["int[] xs = [1, 2, 0, 3];", "xs.forEach(tell);", "println(\"after\");"], before := fun v => [s!"tell {v 1}", s!"tell {v 2}"] },
  { tag := "reduce", decls := fun e => [fnOf "int fold(int acc, int x)" ["println(\"fold {x}\");", s!"return acc + {e "x"};"]], body := fun _ => ["int[] xs = [4, 0, 5];", "println(\"{xs.reduce(fold, 1)}\");"], before := fun _ => ["fold 4", "fold 0"] },
  { tag := "for", body := fun e => ["for (int i = 2; i > -3; i--) {", "    println(\"i {i}\");", s!"    int v = {e "i"};", "    println(\"v {v}\");", "}", "println(\"after\");"], before := fun v => ["i 2", s!"v {v 2}", "i 1", s!"v {v 1}", "i 0"] },
  { tag := "for_in", body := fun e => ["int[] xs = [4, 1, 0, 2];", "for (int x in xs) {", s!"    println(\"v \{{e "x"}}\");", "}", "println(\"after\");"], before := fun v => [s!"v {v 4}", s!"v {v 1}"] },
  { tag := "while", body := fun e => ["int n = 2;", s!"while ({e "n"} >= 0) \{", "    println(\"n {n}\");", "    n = n - 1;", "}", "println(\"after\");"], before := fun _ => ["n 2", "n 1"], lazily := true },
  inside "if" (fun e => [s!"if ({e "k"} >= 0) \{", "    println(\"yes\");", "} else {", "    println(\"no\");", "}"]) (fun _ _ => ["yes"]),
  inside "and" (fun e => ["println(\"in {k}\");", s!"if (k != 0 && {e "k"} >= 0) \{", "    println(\"both\");", "}", "println(\"next\");", s!"if (k == 0 && {e "k"} >= 0) \{", "    println(\"never\");", "}", "println(\"out\");"]) (fun _ k => [s!"in {k}", "both", "next", "out"]) ["in 0", "next"] true,
  inside "or" (fun e => ["println(\"in {k}\");", s!"if (k == 0 || {e "k"} >= 0) \{", "    println(\"either\");", "}", s!"if (k != 0 || {e "k"} >= 0) \{", "    println(\"other\");", "}", "println(\"out\");"]) (fun _ k => [s!"in {k}", "either", "other", "out"]) ["in 0", "either"] true,
  inside "ternary" (fun e => [s!"int a = k == 0 ? -1 : {e "k"};", "println(\"a {a}\");", s!"int b = k == 0 ? {e "k"} : -2;", "println(\"b {b}\");"]) (fun v k => [s!"a {v k}", "b -2"]) ["a -1"] true,
  inside "match_arm" (fun e => [s!"int a = match (k) \{ 0 => -1, _ => {e "k"} };", "println(\"a {a}\");", s!"int b = match (k) \{ 0 => {e "k"}, _ => -2 };", "println(\"b {b}\");"]) (fun v k => [s!"a {v k}", "b -2"]) ["a -1"] true,
  inside "switch" (fun e => ["println(\"in {k}\");", s!"switch ({e "k"}) \{", "    case(999) {", "        println(\"big\");", "    }", "    else {", "        println(\"other\");", "    }", "}"]) (fun _ k => [s!"in {k}", "other"]) ["in 0"],
  inside "interpolation" (fun e => ["println(\"in {k}\");", s!"println(\"k=\{k} v=\{{e "k"}}.\");"]) (fun v k => [s!"in {k}", s!"k={k} v={v k}."]) ["in 0"],
  inside "text" (fun e => [s!"int v = {e "k"};", "string s = \"v=\" + v;", "println(s);", "println(\"len {s.len() > 2}\");"]) (fun v k => [s!"v={v k}", "len true"]),
  inside "index" (fun e => ["int[] xs = [10, 20, 30];", s!"int v = xs[{e "k"} % 3];", "println(\"x {v}\");"]) (fun v k => [s!"x {(v k % 3 + 1) * 10}"]),
  inside "slice_literal" (fun e => [s!"int[] xs = [1, {e "k"}, 3];", "println(\"{xs.len()} {xs[1]}\");"]) (fun v k => [s!"3 {v k}"]),
  { tag := "struct_literal", decls := fun e => ["struct Pair { int a; int b; }", fnOf "Pair pair_of(int k)" ["println(\"pair {k}\");", s!"return Pair\{a: k, b: {e "k"}};"]], body := fun _ => ["Pair p = pair_of(2);", "println(\"{p.a} {p.b}\");", "Pair q = pair_of(0);", "println(\"{q.a} {q.b}\");"], before := fun v => ["pair 2", s!"2 {v 2}", "pair 0"] },
  { tag := "field", decls := fun _ => ["struct Pair { int a; int b; }"], body := fun e => ["Pair p = Pair{a: 1, b: 0};", s!"p.b = {e "p.a"};", "println(\"{p.a} {p.b}\");", "p.a = 0;", s!"p.b = {e "p.a"};", "println(\"{p.a} {p.b}\");"], before := fun v => [s!"1 {v 1}"] },
  { tag := "element", body := fun e => ["int[3] xs = [2, 0, 9];", s!"xs[2] = {e "xs[0]"};", "println(\"{xs[2]}\");", s!"xs[2] = {e "xs[1]"};", "println(\"{xs[2]}\");"], before := fun v => [s!"{v 2}"] },
  inside "compound" (fun e => ["int t = 1000;", s!"t += {e "k"};", "println(\"t {t}\");"]) (fun v k => [s!"t {1000 + v k}"]),
  { tag := "push", body := fun e => ["int[] xs = [];", "for (int i = 3; i >= 0; i--) {", s!"    xs.push({e "i"});", "    println(\"{xs.len()} {xs[xs.len() - 1]}\");", "}", "println(\"after\");"], before := fun v => [s!"1 {v 3}", s!"2 {v 2}", s!"3 {v 1}"] },
  { tag := "nested_call", decls := fun _ => ["int twice(int x) { println(\"twice {x}\"); return x * 2; }"], body := fun e => ["int a = 1;", "int z = 0;", s!"println(\"\{twice(twice({e "a"}))}\");", s!"println(\"\{twice(twice({e "z"}))}\");"], before := fun v => [s!"twice {v 1}", s!"twice {v 1 * 2}", s!"{v 1 * 4}"] },
  { tag := "constructor", decls := fun e => ["struct Gate { int v; }", fnOf "impl Gate" ["self(int k) {", "    println(\"open {k}\");", s!"    self.v = {e "k"};", "}"]], body := fun _ => ["Gate a(2);", "println(\"{a.v}\");", "Gate b(0);", "println(\"{b.v}\");"], before := fun v => ["open 2", s!"{v 2}", "open 0"] },
  { tag := "destructor", decls := fun e => ["struct Res { int k; }", fnOf "impl Res" ["self(int k) { self.k = k; }", "~self() {", "    println(\"drop {self.k}\");", s!"    int v = {e "self.k"};", "    println(\"v {v}\");", "}"]], body := fun _ => ["{", "    Res a(2);", "    println(\"use\");", "}", "{", "    Res b(0);", "    println(\"use\");", "}", "println(\"after\");"], before := fun v => ["use", "drop 2", s!"v {v 2}", "use", "drop 0"] },
  { tag := "defer", decls := fun e => [fnOf "void work(int k)" ["defer {", "    println(\"later {k}\");", s!"    int v = {e "k"};", "    println(\"v {v}\");", "}", "println(\"work {k}\");"]], body := fun _ => ["work(2);", "work(0);", "println(\"after\");"], before := fun v => ["work 2", "later 2", s!"v {v 2}", "work 0", "later 0"] },
  { tag := "namespace", decls := fun e => [fnOf "namespace gate" ["int pass(int k) {", "    println(\"gate {k}\");", s!"    return {e "k"};", "}"]], body := fun _ => ["println(\"{gate::pass(3)}\");", "println(\"{gate::pass(0)}\");"], before := fun v => ["gate 3", s!"{v 3}", "gate 0"] },
  { tag := "static", decls := fun e => [fnOf "int first_of(int k)" ["println(\"first {k}\");", s!"return {e "k"};"], fnOf "int cached(int add)" ["static int kept = first_of(4);", "return kept + add;"], fnOf "int broken(int add)" ["static int kept = first_of(0);", "return kept + add;"]], body := fun _ => ["println(\"{cached(1)}\");", "println(\"{cached(2)}\");", "println(\"{broken(1)}\");"], before := fun v => ["first 4", s!"{v 4 + 1}", s!"{v 4 + 2}", "first 0"] },
  { tag := "many_lines", body := fun e => ["int z = 0;", "for (int i = 0; i < 2500; i++) {", "    println(\"{i}\");", "}", s!"println(\"\{{e "z"}}\");"], before := fun _ => (List.range 2500).map fun (i : Nat) => s!"{i}" } ]

/-- 式を、関数の呼び出しで包む -/
def Kind.wrapped (k : Kind) : Kind := { k with decls := k.decls ++ [fnOf "int value_of(int k)" [s!"return {k.expr "k"};"]], expr := fun v => s!"value_of({v})" }

/-- 1つの場所と、1つの原因の検査 -/
def placeCase (p : Place) (k : Kind) : ExecCase :=
  let k := if p.lazily && !k.plain then k.wrapped else k
  let name := s!"at_{p.tag}_{k.tag}"
  forked name k.imports (k.decls ++ p.decls k.expr) (p.body k.expr) (outs ((p.before k.value).map (· ++ "\n")) ++ [.stop k.cause, .out "after\n"])

/-- 1つの原因と、全ての場所の組 -/
def placeCases (k : Kind) : List ExecCase := (places.filter fun p => k.plain || !p.plain).map (placeCase · k)

#guard (dedup (places.map (·.tag))).length == places.length

end CmVerify.Items.Nat.Panic01
