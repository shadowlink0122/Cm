import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-11 のうち、`must` の中の文の結果

`must` で囲んでも、文の意味は変わらない。

- `put_*`: 代入先の種類と、値の型の組み合わせ
- `form_*`: `must` の中に書く文と、`must` を書く場所（`int` だけで書けるもの。期待値は、`CmVerify/Spec/Flow.lean` の評価器で求める）
-/

namespace CmVerify.Items.Cm.Flow11

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Head Kind Items)

/-! ## 代入先と型 -/

/-- 代入先の種類（`b` は、`must` を抜けた後に、代入していない部分が変わらないことを見るための値） -/
structure Place where
  name : String
  /-- 型ごとの宣言 -/
  decls : ValueType → List String := fun _ => []
  /-- 最初の値を入れる文 -/
  setup : ValueType → List String
  /-- 代入先の式 -/
  target : ValueType → String
  /-- 代入先のほかに出力する式と、その値（`0` 番目の値のままになる） -/
  others : ValueType → List String := fun _ => []

def places : List Place := [
  { name := "local", setup := fun t => [s!"{t.type} v = {t.source 0};"], target := fun _ => "v" },
  { name := "field", decls := fun t => [s!"struct Box_{t.name} \{ tiny head; {t.type} item; {t.type} rest; }"]
    setup := fun t => [s!"Box_{t.name} v = Box_{t.name} \{ head: 1, item: {t.source 0}, rest: {t.source 0} };"], target := fun _ => "v.item", others := fun _ => ["v.rest"] },
  { name := "element", setup := fun t => [s!"{t.type}[3] v = [{t.source 0}, {t.source 0}, {t.source 0}];"], target := fun _ => "v[1]", others := fun _ => ["v[0]", "v[2]"] },
  { name := "slice", setup := fun t => [s!"{t.type}[] v = [{t.source 0}, {t.source 0}, {t.source 0}];"], target := fun _ => "v[2]", others := fun _ => ["v[0]", "v[1]"] },
  { name := "pointer", setup := fun t => [s!"{t.type}[2] v = [{t.source 0}, {t.source 0}];", s!"{t.type}* p = &v[1];"], target := fun _ => "*p", others := fun _ => ["v[0]"] },
  { name := "global", decls := fun t => [s!"{t.type} g_{t.name} = {t.source 0};"], setup := fun t => [s!"g_{t.name} = {t.source 0};"], target := fun t => s!"g_{t.name}" } ]

/-- `must` の中で2回代入し、中と外の両方で読む検査 -/
def putCase (p : Place) (t : ValueType) : ExecCase :=
  let read := fun (e : String) => s!"{t.show}({e});"
  written s!"put_{p.name}_{t.name}"
    (p.setup t ++ [s!"must \{ {p.target t} = {t.source 1}; }", read (p.target t), "must {", s!"    {p.target t} = {t.source 2};", s!"    {read (p.target t)}", s!"    {p.target t} = {t.source 3};", "}", read (p.target t)] ++
      (p.others t).map read)
    ([t.line 1, t.line 2, t.line 3] ++ (p.others t).map fun _ => t.line 0) (t.decls ++ [t.showText] ++ p.decls t)

/--
使わない組み合わせ。

- スライスを要素とするスライスの要素への代入は、`must` が無くても、今のコンパイラでは無視される
- ジェネリックenumの型のグローバル変数は、今の文法では宣言できない
-/
def skipped : List (String × String) := [("slice", "slice"), ("global", "option")]

def putCases : List ExecCase := places.flatMap fun p => (valueTypes.filter fun t => !skipped.contains (p.name, t.name)).map (putCase p)

/-! ## `must` の中の文 -/

/-- `x` を受け取る関数の検査 -/
def form (name : String) (body : List Stmt) (inputs : List Int := [3, 0, -2]) (others : List Fn := []) (globals : List (String × Int) := []) : Prog :=
  { name := s!"form_{name}", globals, fns := others ++ [{ name := s!"form_{name}", params := ["x"], body }], entry := s!"form_{name}", inputs := inputs.map ([·]) }

def formProgs : List Prog :=
  let r : Stmt := .decl "r" 5
  let done : List Stmt := [.print "r" "r", back "r"]
  [ form "set" ([r, .must [.set "r" "x"]] ++ done), form "set_twice" ([r, .must [.set "r" "x", .print "r" "r", .set "r" ("r" + 1)]] ++ done),
    form "compound" ([r, .must [.update "r" .add "x", .update "r" .mul 3, .update "r" .sub 1, .update "r" .mod 7]] ++ done), form "step" ([r, .must [.step "r" true, .step "r" true, .step "r" false]] ++ done),
    form "from_itself" ([r, .must [.set "r" ("r" * "r" + "x")]] ++ done), form "print" [.must [.mark "in", .print "x" "x"], .mark "out", back "x"],
    form "local" ([r, .must [.decl "t" ("x" + 1), .set "r" ("t" * 2)], .must [.decl "u" ("x" + 2), .update "r" .add "u"]] ++ done),
    form "if" ([r, .must [ifElse (gt "x" 0) [.set "r" 1] [.set "r" 2]]] ++ done), form "chain" ([r, .must [.branch [(gt "x" 0, [.set "r" 1]), (eq "x" 0, [.set "r" 2])] (some [.set "r" 3])]] ++ done),
    form "in_if" ([r, ifElse (gt "x" 0) [.must [.set "r" 1]] [.must [.set "r" 2]]] ++ done),
    form "while" ([r, .must [.decl "i" 0, .whileLoop (lt "i" "x") [.update "r" .add "i", .step "i" true]]] ++ done), form "for" ([r, .must [countUp "i" "x" [.update "r" .add "i"]]] ++ done),
    form "in_for" ([r, countUp "i" "x" [.must [.update "r" .add "i"], .must [.update "r" .mul 2]]] ++ done), form "for_in" ([r, .must [.forIn "v" (.these .literal [4, 7]) [.update "r" .add ("v" * "x")]]] ++ done),
    form "break" ([r, countUp "i" 9 [.must [when (eq "i" "x") [.brk], .set "r" "i"]]] ++ done), form "continue" ([r, countUp "i" 5 [.must [when (eq "i" "x") [.cont], .update "r" .add "i"]]] ++ done),
    form "return" [.must [when (gt "x" 0) [back 1], .mark "later"], .mark "end", back 2], form "return_nested" [countUp "i" 4 [.must [.must [when (eq "i" "x") [back ("i" * 10)]], .print "i" "i"]], back (-1)],
    form "switch" ([r, .must [.switchOn "x" [([.one 3], [.set "r" 30]), ([.range 4 6], [.set "r" 31])] (some [.set "r" 32])]] ++ done) [3, 5, 0],
    form "match" ([r, .must [.matchOn "x" [(.pats [.one 3], none, [.set "r" 30]), (.bind "v", some (lt "v" 0), [.set "r" ("v" * 2)]), (.any, none, [.set "r" 32])]]] ++ done),
    form "select" ([r, .must [.set "r" (.select "x" [(.pats [.one 3], none, 30), (.bind "v", none, "v" - 1)])]] ++ done), form "ternary" ([r, .must [.set "r" (.cond (gt "x" 0) 7 ("x" * 2))]] ++ done),
    form "logic" ([r, .must [when (.or (.and (gt "x" 0) (gt (.call "say" [1, "x"]) 2)) (lt (.call "say" [2, "x"]) 0)) [.set "r" 1]]] ++ done) (others := [say]),
    form "call" ([r, .must [.set "r" (.call "say" [1, "x"]), .eval (.call "say" [2, "r"])]] ++ done) (others := [say]),
    form "nested" ([r, .must [.must [.must [.set "r" "x"], .print "r" "r"], .update "r" .add 1]] ++ done), form "block" ([r, .must [.block [.block [.set "r" "x"], .update "r" .add 1]]] ++ done),
    form "empty" ([r, .must []] ++ done), form "defer" ([r, .must [.defer (.mark "later"), .mark "in", .set "r" "x"], .mark "out"] ++ done), form "in_defer_block" ([r, .defer (.mark "last"), .must [.defer (.set "r" 9), .print "r" "r"]] ++ done),
    form "global" [.set "g_count" 2, .must [.update "g_count" .add "x"], countUp "i" 3 [.must [.update "g_count" .mul 2]], back "g_count"] (globals := [("g_count", 0)]),
    form "recursion" [when (gt "x" 0) [.decl "r" 0, .must [.set "r" (.call "form_recursion" ["x" - 1])], back ("r" + "x")], back 0] [5, 1, 0], form "end" [.must [.print "x" "x"]],
    form "many" ([.decl "r" "x"] ++ (List.range 60).map (fun (i : Nat) => Stmt.must [.update "r" .add (.lit i)]) ++ done) ]

/-! ## 文書の例と、表に入らないもの -/

/-- 関数をスレッドで動かし、戻り値を返すCのソース -/
def threadSource : String := "#include <pthread.h>

long on_thread(void *f) {
    pthread_t thread;
    void *result = 0;
    if (pthread_create(&thread, 0, (void *(*)(void *))f, 0) != 0) return -1;
    pthread_join(thread, &result);
    return (long)result;
}
"

def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/advanced/must.md` の「基本的な使い方」
  { name := "example_basic", expect := []
    whole := some "int main() {\n    int x = 0;\n    \n    // 通常の代入（最適化で削除される可能性あり）\n    x = 100;\n    \n    // must{}で囲むと削除されない\n    must { x = 200; }\n    \n    return 0;\n}\n" },
  -- 「ベンチマーク」
  { name := "example_benchmark", expect := []
    whole := some "import native::thread::sleep_ms;\n\nint main() {\n    int result = 0;\n    \n    // このループは最適化で削除される可能性あり\n    for (int i = 0; i < 1000000; i++) {\n        result = result + i;\n    }\n    \n    // must{}で囲むと確実に実行される\n    for (int i = 0; i < 1000000; i++) {\n        must { result = result + i; }\n    }\n    \n    return 0;\n}\n" },
  -- 「スレッドテスト」のループから、待つ呼び出しを除き、結果を出力するもの（スレッドは、標準ライブラリでなく `threadSource` の関数で作る）
  written "example_thread" ["long count = on_thread(count_up as void*);", "println(\"{count}\");"] ["99"]
    ["extern \"C\" {\n    long on_thread(void* f);\n}", "void* count_up(void* arg) {\n    int count = 0;\n    for (int i = 0; i < 100; i++) {\n        must { count = i; }\n    }\n    return count as void*;\n}"] ]

def otherCases : List ExecCase := [
  -- 関数の中の `static` 変数
  written "other_static" ["int a = next_id();", "int b = next_id();", "int c = next_id();", "println(\"{a} {b} {c}\");"] ["1 2 3"] ["int next_id() {\n    static int count = 0;\n    must { count = count + 1; }\n    return count;\n}"],
  -- 1000000回の書き込み（最後の値は、`int` の幅で折り返した和になる）
  written "other_long_loop" ["int sum = 0;", "for (int i = 0; i < 1000000; i++) {", "    must { sum = sum + i; }", "}", "println(\"{sum}\");"] ["1783293664"],
  written "other_member" ["Counter c = Counter { n: 1, step: 4 };", "c.advance();", "c.advance();", "println(\"{c.n} {c.step}\");"] ["9 4"]
    ["struct Counter { int n; int step; }", "impl Counter {\n    void advance() {\n        must { self.n = self.n + self.step; }\n    }\n}"],
  written "other_generic" ["int[2] xs = [1, 2];", "string[2] ws = [\"a\", \"b\"];", "swap_any(&xs[0], &xs[1]);", "swap_any(&ws[0], &ws[1]);", "println(\"{xs[0]} {xs[1]} {ws[0]} {ws[1]}\");"] ["2 1 b a"]
    ["<T> void swap_any(T* p, T* q) {\n    T t = *p;\n    must { *p = *q; }\n    must { *q = t; }\n}"],
  written "other_lambda" ["int*(int) f = (int v) => { int r = 0; must { r = v * 3; } return r; };", "println(\"{f(5)} {f(-2)}\");"] ["15 -6"],
  written "other_push" ["int[] xs = [];", "for (int i = 0; i < 5; i++) {", "    must { xs.push(i * i); }", "}", "must { xs.pop(); }", "println(\"{xs.len()} {xs[3]}\");"] ["4 9"],
  written "other_destructor" ["{", "    must {", "        Owned a(1);", "        println(\"in {a.id}\");", "    }", "    println(\"out\");", "}"] ["in 1", "drop 1", "out"]
    ["struct Owned { int id; }", "impl Owned {\n    self(int id) {\n        self.id = id;\n    }\n    ~self() {\n        println(\"drop {self.id}\");\n    }\n}"] ]

end CmVerify.Items.Cm.Flow11
