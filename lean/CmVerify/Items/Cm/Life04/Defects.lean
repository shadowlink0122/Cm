import CmVerify.Items.Cm.Life04.Context

/-!
# `CM-LIFE-04` の、今の `cm` で誤る形

ポインタを通した呼び出しで `self` のアドレスか別名を使う形、型パラメータの値をレシーバにした呼び出し、`self` の全体を読み書きする文を、1件ずつ確かめる。
正しく動く形との違いが分かるように、同じメソッドを変数で呼び出す検査を `Context.lean` に置いている。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (fn)
open CmVerify.Spec.Receiver

/-! ## ポインタを通した呼び出し -/

/-- `a` を指すポインタ `p` を作る -/
def pointed : Part := { lines := ["Dot* p = &a;"] }

/-- ポインタを通した呼び出しで、メソッドの中か、メソッドの後で、同じ場所を別の経路から使う -/
def arrowCases : List ExecCase := [
  dotCase "arrow_kept_pointer" "`p->` で呼んだメソッドが残した `self` のアドレスへ書いた後の値" [pointed, { lines := ["p->keep();", "g_marks.whole->x = 61;", "*g_marks.field = 62;"], acts := [write [0, 0] 61, write [0, 1] 62], reads := ab }],
  dotCase "arrow_returned_pointer" "`p->` で呼んだメソッドが返した `self` のアドレスを通した呼び出しの後の値" [pointed, { lines := ["Marks h = p->marks();", "h.whole->go(1);"], acts := [goA 1], reads := ab }],
  dotCase "arrow_field_address" "`p->` で呼んだメソッドが返した `&self.x` へ書いた後の値" [pointed, { lines := ["int* q = p->x_at();", "*q = 63;"], acts := [write [0, 0] 63], reads := ab }],
  dotCase "arrow_global" "`p->` で呼んだメソッドが、`self` と、同じグローバル変数の両方へ書いた後の値" (extra := [dot.val 2])
    [{ lines := ["g_dot.x = 50;", "g_dot.y = 7;", "Dot* p = &g_dot;", "p->with_global();"], acts := [.call [2] [upd [0] (· + 111)]], reads := ab ++ [.whole "g_dot" [2]] }],
  dotCase "arrow_alias_write" "`p->` で呼んだメソッドが、実引数のポインタ `p` へ書いた後の値" [pointed, { lines := [noteNum "p->write_other(p)"], acts := [write [0, 0] 2000, .see [0, 0]], reads := ab }],
  dotCase "arrow_alias_take" "`p->` で呼んだメソッドが、`self` と実引数のポインタ `p` の両方へ書いた後の値"
    [pointed, { lines := ["p->take(p);"], acts := [.call [0] [upd [0] (· * 2), from_ [1] [0]]], reads := ab }],
  dotCase "arrow_own_argument" "`p->` の呼び出しの実引数に、同じ `p->` の呼び出しを書いた後の値"
    [pointed, { lines := ["p->digits(p->next(), 5);"], acts := [nextA, .call [0] [upd [0] (· * 10 + 11), upd [1] (· * 10 + 5)]], reads := ab }],
  dotCase "deref_own_argument" "`(*p).` の呼び出しの実引数に、同じ `(*p).` の呼び出しを書いた後の値"
    [pointed, { lines := ["(*p).digits((*p).next(), 5);"], acts := [nextA, .call [0] [upd [0] (· * 10 + 11), upd [1] (· * 10 + 5)]], reads := ab }],
  -- レシーバのポインタの変数を、メソッドの中で次の節へ進める
  plainCase "arrow_advance" "メソッドの中で、レシーバのポインタの変数を次の節へ進めた後の、全ての節の値"
    ["struct Ring { int n; Ring* next; }", "typedef RingRef = Ring*;", fn "impl Ring" ["void visit(RingRef* at) { self.n += 100; *at = self.next; }"]]
    ["Ring c = Ring { n: 3, next: null };", "Ring b = Ring { n: 2, next: &c };", "Ring a = Ring { n: 1, next: &b };", "RingRef cur = &a;", "cur->visit(&cur);", "r = \"{a.n} {b.n} {c.n} {cur == &b} {b.next == &c}\";"] "101 2 3 true true" ]

/-! ## 型パラメータの値 -/

/-- 型パラメータの値をレシーバにする関数とメソッドの宣言 -/
def climbDecls : List String :=
  [ "interface Climb { void up(int d); int at(); }", "struct Score { int n; int m; }",
    fn "impl Score for Climb" ["void up(int d) { self.n += d; self.m = self.n * 2; }", "int at() { return self.n * 100 + self.m; }"],
    "<T: Climb> int climb_value(T t) { t.up(1); t.up(2); return t.at(); }", "<T: Climb> int climb_local(T t) { T u = t; u.up(1); u.up(2); return u.at(); }",
    "<T: Climb> void climb_pointer(T* p, int d) { (*p).up(d); }", "<T: Climb> int climb_element(T t) { T[2] xs; xs[0] = t; xs[1] = t; xs[1].up(1); xs[1].up(2); return xs[1].at(); }",
    "struct Rope<T> { int k; T v; }", "impl<T: Climb> Rope<T> { void pull(int d) { self.v.up(d); self.k += d; } }" ]

/-- `Score { n: 1, m: 2 }` に `up(1)` と `up(2)` を続けて行うと、`n` は `4`、`m` は `8` になる -/
def climbCase (name what : String) (lines : List String) (expect : String) : ExecCase := plainCase name what climbDecls (["Score s = Score { n: 1, m: 2 };"] ++ lines) expect

def genericCases : List ExecCase := [
  climbCase "generic_value" "ジェネリック関数の、型パラメータの仮引数をレシーバにした呼び出しの後の値" ["r = \"{climb_value(s)} {s.n} {s.m}\";"] "408 1 2",
  climbCase "generic_local" "ジェネリック関数の、型パラメータの変数をレシーバにした呼び出しの後の値" ["r = \"{climb_local(s)} {s.n} {s.m}\";"] "408 1 2",
  climbCase "generic_pointer" "ジェネリック関数の、型パラメータへのポインタを通した呼び出しの後の、元の変数の値" ["climb_pointer(&s, 1);", "climb_pointer(&s, 2);", "r = \"{s.n} {s.m}\";"] "4 8",
  climbCase "generic_element" "ジェネリック関数の、型パラメータの配列の要素をレシーバにした呼び出しの後の値" ["r = \"{climb_element(s)} {s.n} {s.m}\";"] "408 1 2",
  climbCase "generic_field" "ジェネリック構造体のメソッドの中で、型パラメータのフィールドをレシーバにした呼び出しの後の値" ["Rope<Score> w = Rope<Score> { k: 5, v: s };", "w.pull(1);", "w.pull(2);", "r = \"{w.k} {w.v.n} {w.v.m}\";"] "8 4 8" ]

/-- 同じ呼び出しを、ジェネリックでない関数の中に書いた形（正しく動く） -/
def genericControl : ExecCase :=
  climbCase "generic_outside" "ジェネリックでない関数の中で、具体化したフィールドをレシーバにした呼び出しの後の値" ["Rope<Score> w = Rope<Score> { k: 5, v: s };", "w.v.up(1);", "w.v.up(2);", "r = \"{w.k} {w.v.n} {w.v.m} {s.n} {s.m}\";"] "5 4 8 1 2"

/-! ## `self` の全体 -/

/-- `self` の全体への代入と、`self` の全体の複製 -/
def wholeCases : List ExecCase := [
  plainCase "assign_struct" "構造体の `self` へ代入するメソッドの後の、レシーバの値" ["struct Reset { int x; int y; }", fn "impl Reset" ["void to(int x, int y) { self = Reset { x: x, y: y }; }"]]
    ["Reset p = Reset { x: 1, y: 2 };", "p.to(8, 9);", "r = \"{p.x} {p.y}\";"] "8 9",
  plainCase "assign_enum" "ペイロード付きenumの `self` へ代入するメソッドの後の、レシーバの値"
    ["enum Stage { Idle, Running(int) }", fn "impl Stage" ["void start(int n) { self = Stage::Running(n); }", "int code() { return match (self) { Stage::Idle => -1, Stage::Running(n) => n }; }"]]
    ["Stage s = Stage::Idle;", "s.start(42);", "r = \"{s.code()}\";"] "42",
  -- 今の `cm` では、`y` がレシーバのアドレスの下位32ビットになる
  plainCase "copy_self" "`self` を変数へ複製してから、フィールドを入れ替えた後の値" ["struct Turn { int x; int y; }", fn "impl Turn" ["void turn() { Turn old = self; self.x = old.y; self.y = old.x; }"]]
    ["Turn p = Turn { x: 10, y: 5 };", "p.turn();", "r = \"{p.x} {p.y}\";"] "5 10" ]

/-- プリミティブ型の `self` へ代入した後で、`self` を読む -/
def primitiveCase : ExecCase :=
  plainCase "assign_primitive" "プリミティブ型の `self` へ代入した後で読んだ `self` と、呼び出しの後の変数の値"
    ["interface Lift { int lift(int d); }", fn "impl int for Lift" ["int lift(int d) { self = self + d; return self; }"]] ["int k = 5;", "r = \"{k.lift(4)} {k}\";"] "9 5"

/-! ## `const` のグローバル変数 -/

/-- `const` のグローバル変数を書き換える文（コンパイルエラーになる） -/
def constCases : List ExecCase :=
  let mk (name line : String) : ExecCase :=
    { name := s!"reject_const_{name}"
      decls := ["struct Pin { int x; int y; }", fn "impl Pin" ["void move_by(int d) { self.x += d; self.y += d; }"], "const Pin ORIGIN = Pin { x: 1, y: 2 };", "const int[3] STEPS = [1, 2, 3];"]
      body := [line, "println(\"{ORIGIN.x} {STEPS[1]}\");"], expect := [], ending := .reject ["error: ", " --> "] }
  [mk "method" "ORIGIN.move_by(9);", mk "field" "ORIGIN.x = 10;", mk "element" "STEPS[1] = 20;"]

end CmVerify.Items.Cm.Life04
