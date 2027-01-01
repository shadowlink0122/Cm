import CmVerify.Items.Cm.Life04.Extras

/-!
# `CM-LIFE-04` の、呼び出しを書く位置と、別名

条件、添字、実引数、`defer` などに書いた呼び出し、同じ場所を2つの名前で指す呼び出し、`self` のアドレスを残すメソッドを、1つの構造体で確かめる。
評価の順序を定めた文書が無いので、部分式の順序で結果が変わる式は使わない。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (fn twice)
open CmVerify.Spec.Receiver

/-- 位置と別名の検査で使う構造体 -/
def dot : Subject :=
  { tag := "dot", type := "Dot"
    decls := ["struct Dot { int x; int y; }", "struct Marks { Dot* whole; int* field; }", "typedef DotRef = Dot*;", "Dot g_dot = Dot { x: 1, y: 2 };", "Marks g_marks = Marks { whole: &g_dot, field: &g_dot.y };"]
    view := ["return \"({v.x} {v.y})\";"]
    make := fun i => (s!"Dot \{ x: {10 + 20 * i}, y: {5 + i} }", point (10 + 20 * i) (5 + i))
    go := { name := "go", code := ["self.x += d;", "self.y -= d * 10;"], body := fun d => [upd [0] (· + d), upd [1] (· - d * 10)] }
    part := { name := "part", code := ["self.y = d;"], body := fun d => [set [1] (.num d)] }
    helpers := [
      "int next() { self.x++; return self.x; }",
      "bool more(int limit) { self.x++; return self.x < limit; }",
      "void each(Dot* o, int d) { self.go(d); o->go(d + 1); }",
      "void digits(int d, int e) { self.x = self.x * 10 + d; self.y = self.y * 10 + e; }",
      "void twist(Dot o) { self.x = o.y; self.y = o.x; }",
      "void take(Dot* o) { self.x += o->x; o->y = self.x; }",
      "int read_after(Dot* o) { self.x = 1000; return o->x; }",
      "int write_other(Dot* o) { o->x = 2000; return self.x; }",
      "void swap_with(Dot* o) { int t = self.x; self.x = o->x; o->x = t; t = self.y; self.y = (*o).y; (*o).y = t; }",
      "void with_global() { self.x += 1; g_dot.x += 10; self.x += 100; }",
      "void keep() { g_marks.whole = &self; g_marks.field = &self.y; }",
      "Marks marks() { Marks h; h.whole = &self; h.field = &self.y; return h; }",
      "int* x_at() { return &self.x; }",
      "private void hidden(int d) { self.y -= d; }",
      "void open(int d) { self.hidden(d); self.hidden(d + 1); }" ] }

/-- `next()` の本体の効果 -/
def nextBody : List Step := [upd [0] (· + 1)]

/-- `a` と `b` の値から始める検査（`acts` の場所は、`[0]` が `a`、`[1]` が `b`、`[2]` から後が `extra`） -/
def dotCase (name what : String) (parts : List Part) (extra : List Value := []) (decls : List String := []) : ExecCase :=
  scripted name what dot decls ([dot.val 0, dot.val 1] ++ extra) (({ lines := [var dot "a" 0, var dot "b" 1] } : Part) :: parts)

def ab : List Seen := [.whole "a" [0], .whole "b" [1]]

/-- 呼び出しの効果の略記 -/
def goA (d : Int) : Act := act [0] dot.go d
def goB (d : Int) : Act := act [1] dot.go d
def nextA : Act := .call [0] nextBody
def nextB : Act := .call [1] nextBody
/-- レシーバでない場所への書き込み -/
def write (p : Path) (n : Int) : Act := .call [] [set p (.num n)]
/-- 「`expr` の値」を結果の文字列へ足す文（`expr` は、呼び出しを含む） -/
def noteNum (e : String) : String := s!"r = r + \"\{{e}} \";"

/-! ## 呼び出しを書く位置 -/

def positionCases : List ExecCase := [
  dotCase "if_true" "`if` の条件に書いた呼び出しの後の値" [{ lines := ["if (a.next() == 11) { a.go(1); } else { b.go(1); }"], acts := [nextA, goA 1], reads := ab }],
  dotCase "if_false" "`if` の条件に書いた呼び出しの後の値" [{ lines := ["if (a.next() == 999) { a.go(1); } else { b.go(1); }"], acts := [nextA, goB 1], reads := ab }],
  dotCase "while_condition" "`while` の条件に書いた呼び出しの後の値" [{ lines := ["while (a.more(13)) { b.go(1); }"], acts := [nextA, goB 1, nextA, goB 1, nextA], reads := ab }],
  dotCase "for_condition" "`for` の条件に書いた呼び出しの後の値" [{ lines := ["for (int i = 0; a.more(14); i++) { b.go(i); }"], acts := [nextA, goB 0, nextA, goB 1, nextA, goB 2, nextA], reads := ab }],
  dotCase "for_update" "`for` の更新式に書いた呼び出しの後の値" [{ lines := ["for (int i = 0; i < 3; a.go(1)) { i++; }"], acts := [goA 1, goA 1, goA 1], reads := ab }],
  dotCase "switch_subject" "`switch` の対象に書いた呼び出しの後の値" [{ lines := ["switch (a.next()) {", "    case(11) { b.go(1); }", "    else { b.go(2); }", "}"], acts := [nextA, goB 1], reads := ab }],
  dotCase "match_subject" "`match` の対象に書いた呼び出しの後の値" [{ lines := ["match (a.next()) {", "    11 => { b.go(1); }", "    _ => { b.go(2); }", "}"], acts := [nextA, goB 1], reads := ab }],
  dotCase "match_arm" "`match` の式のアームに書いた呼び出しの後の値" [{ lines := ["int m = match (a.next()) { 11 => a.next(), _ => b.next() };", noteNum "m"], acts := [nextA, nextA, .see [0, 0]], reads := ab }],
  dotCase "and_stops" "左辺が偽の `&&` の右辺に書いた呼び出しの後の値（実行されない）" [{ lines := ["bool c = a.next() > 1000 && b.next() > 0;"], acts := [nextA], reads := ab }],
  dotCase "and_both" "左辺が真の `&&` の右辺に書いた呼び出しの後の値" [{ lines := ["bool c = a.next() > 0 && b.next() > 0;"], acts := [nextA, nextB], reads := ab }],
  dotCase "or_stops" "左辺が真の `||` の右辺に書いた呼び出しの後の値（実行されない）" [{ lines := ["bool c = a.next() > 0 || b.next() > 0;"], acts := [nextA], reads := ab }],
  dotCase "or_both" "左辺が偽の `||` の右辺に書いた呼び出しの後の値" [{ lines := ["bool c = a.next() > 1000 || b.next() > 0;"], acts := [nextA, nextB], reads := ab }],
  dotCase "ternary_first" "三項演算子の条件と、選ばれた枝に書いた呼び出しの後の値" [{ lines := ["int m = a.next() == 11 ? a.next() : b.next();", noteNum "m"], acts := [nextA, nextA, .see [0, 0]], reads := ab }],
  dotCase "ternary_second" "三項演算子の条件と、選ばれた枝に書いた呼び出しの後の値" [{ lines := ["int m = a.next() == 999 ? a.next() : b.next();", noteNum "m"], acts := [nextA, nextB, .see [1, 0]], reads := ab }],
  dotCase "index_read" "読み出しの添字に書いた呼び出しの後の値" [{ lines := ["int[16] xs;", "for (int i = 0; i < 16; i++) { xs[i] = i; }", noteNum "xs[a.next()]"], acts := [nextA, .see [0, 0]], reads := ab }],
  dotCase "index_write" "代入の左辺の添字に書いた呼び出しの後の値" (extra := [.num 11])
    [{ lines := ["int[16] xs;", "for (int i = 0; i < 16; i++) { xs[i] = i; }", "xs[a.next()] = 100;"], acts := [nextA, write [2] 100], reads := ab ++ [.num "xs[11]" [2]] }],
  dotCase "interpolation" "文字列の補間に書いた呼び出しの値と、その後の値" [{ lines := [noteNum "a.next()", noteNum "a.next()"], acts := [nextA, .see [0, 0], nextA, .see [0, 0]], reads := ab }],
  dotCase "initializer" "初期化子と、代入の右辺に書いた呼び出しの後の値" [{ lines := ["int m = a.next();", noteNum "m", "m = b.next();", noteNum "m"], acts := [nextA, .see [0, 0], nextB, .see [1, 0]], reads := ab }],
  dotCase "operand" "演算の被演算子に書いた呼び出しの後の値" (extra := [.num 0])
    [{ lines := ["int m = a.next() * 3 - b.y;"], acts := [nextA, .call [] [eval [2] fun v => numAt v [0, 0] * 3 - numAt v [1, 1]]], reads := ab ++ [.num "m" [2]] }],
  dotCase "compound" "複合代入の右辺に書いた呼び出しの後の値" (extra := [.num 1000])
    [{ lines := ["int m = 1000;", "m -= a.next();"], acts := [nextA, .call [] [eval [2] fun v => numAt v [2] - numAt v [0, 0]]], reads := ab ++ [.num "m" [2]] }],
  dotCase "discarded" "戻り値を捨てた呼び出しの後の値" [{ lines := ["a.next();", "b.next();", "a.next();"], acts := [nextA, nextB, nextA], reads := ab }],
  dotCase "argument" "関数の実引数に書いた呼び出しの後の値" (decls := ["int first_of(int n, Dot o) { return n; }"]) [{ lines := [noteNum "first_of(a.next(), b)"], acts := [nextA, .see [0, 0]], reads := ab }],
  dotCase "method_argument" "別の変数のメソッドの実引数に書いた呼び出しの後の値" [{ lines := ["a.go(b.next() - 30);"], acts := [nextB, goA 1], reads := ab }],
  dotCase "own_argument" "同じ変数のメソッドの実引数に書いた呼び出しの後の値" [{ lines := ["a.digits(a.next(), 5);"], acts := [nextA, .call [0] [upd [0] (· * 10 + 11), upd [1] (· * 10 + 5)]], reads := ab }],
  dotCase "return_value" "`return` の式に書いた呼び出しの後の値" (extra := [.num 60]) (decls := ["int next_of(Dot* p) { return p->next(); }", "int next_local(int n) { Dot v = Dot { x: n, y: 0 }; v.go(1); return v.next() * 2; }"])
    [{ lines := [noteNum "next_of(&a)", noteNum "next_local(28)"], acts := [nextA, .see [0, 0], .see [2]], reads := ab }],
  dotCase "receiver_index" "レシーバの添字に書いた呼び出しが、1回だけ実行された後の値" (extra := [.parts [dot.val 2, dot.val 3]])
    [{ lines := [s!"Dot[2] ds = [{dot.src 2}, {dot.src 3}];", "ds[b.next() - 30].go(1);"], acts := [nextB, act [2, 1] dot.go 1], reads := ab ++ [.whole "ds[0]" [2, 0], .whole "ds[1]" [2, 1]] }],
  dotCase "receiver_call" "レシーバのポインタを返す関数が、1回だけ呼ばれた後の値" (extra := [.num 0]) (decls := ["Dot* counted(Dot* p, int* n) { *n = *n + 1; return p; }"])
    [{ lines := ["int n = 0;", "counted(&a, &n)->go(1);"], acts := [goA 1, write [2] 1], reads := ab ++ [.num "n" [2]] },
      { lines := ["(*counted(&b, &n)).go(2);"], acts := [goB 2, write [2] 2], reads := ab ++ [.num "n" [2]] }],
  dotCase "defer_block" "ブロックの `defer` に書いた呼び出しの後の値" [{ lines := ["{", "    defer a.go(1);", "    a.part(7);", "}"], acts := [act [0] dot.part 7, goA 1], reads := ab }],
  dotCase "defer_arrow" "関数の `defer` に書いた、ポインタを通した呼び出しの後の値" (decls := [fn "void later(Dot* p)" ["defer p->go(1);", "p->part(7);"]]) [{ lines := ["later(&a);"], acts := [act [0] dot.part 7, goA 1], reads := ab }],
  dotCase "pointer_choice" "三項演算子で選んだポインタを通した呼び出しの後の値" [{ lines := ["bool c = a.x == 10;", "DotRef p = c ? (&a) : (&b);", "p->go(1);", "p = c ? (&b) : (&a);", "p->go(2);"], acts := [goA 1, goB 2], reads := ab }],
  dotCase "alias_type" "型の別名で宣言した変数をレシーバにした呼び出しの後の値" (extra := [dot.val 2]) (decls := ["typedef Spot = Dot;"])
    [{ lines := [s!"Spot c = {dot.src 2};", "c.go(1);", "c.go(2);"], acts := [act [2] dot.go 1, act [2] dot.go 2], reads := ab ++ [.whole "c" [2]] }],
  dotCase "private_method" "メソッドの中から `private` のメソッドを呼び出した後の値" [{ lines := ["a.open(3);"], acts := [.call [0] [upd [1] (· - 7)]], reads := ab }] ]

/-! ## 別名 -/

/-- 同じ場所を、レシーバと、実引数や別のポインタの両方で指す呼び出し -/
def aliasCases : List ExecCase :=
  let twist (o : Path) : List Act := [.copy o]
  let twisted (self : Path) (copy : Nat) : Act := .call [] [⟨self ++ [0], fun m => (get m [copy, 1]).getD default⟩, ⟨self ++ [1], fun m => (get m [copy, 0]).getD default⟩]
  let take (o : Path) : Act := .call [] [eval [0, 0] fun m => numAt m [0, 0] + numAt m (o ++ [0]), ⟨o ++ [1], fun m => (get m [0, 0]).getD default⟩]
  [ dotCase "alias_value" "レシーバ自身と、別の変数を、値で渡した呼び出しの後の値" [{ lines := ["a.twist(a);"], acts := twist [0] ++ [twisted [0] 2], reads := ab }, { lines := ["a.twist(b);"], acts := twist [1] ++ [twisted [0] 3], reads := ab }],
    dotCase "alias_element" "配列の要素をレシーバと実引数にした呼び出しの後の値" (extra := [.parts [dot.val 2, dot.val 3]])
      [{ lines := [s!"Dot[2] ds = [{dot.src 2}, {dot.src 3}];", "ds[0].twist(ds[1]);", "ds[1].twist(ds[1]);"], acts := [.copy [2, 1], twisted [2, 0] 3, .copy [2, 1], twisted [2, 1] 4], reads := [.whole "ds[0]" [2, 0], .whole "ds[1]" [2, 1]] }],
    dotCase "alias_pointer" "レシーバ自身と、別の変数を、ポインタで渡した呼び出しの後の値" [{ lines := ["a.take(&a);"], acts := [take [0]], reads := ab }, { lines := ["a.take(&b);"], acts := [take [1]], reads := ab }],
    dotCase "alias_read" "`self` を書いた後に、実引数のポインタから読んだ値"
      [{ lines := [noteNum "a.read_after(&a)", noteNum "a.read_after(&b)"], acts := [write [0, 0] 1000, .see [0, 0], .see [1, 0]], reads := ab }],
    dotCase "alias_write" "実引数のポインタへ書いた後に、`self` から読んだ値"
      [{ lines := [noteNum "a.write_other(&b)", noteNum "a.write_other(&a)"], acts := [write [1, 0] 2000, .see [0, 0], write [0, 0] 2000, .see [0, 0]], reads := ab }],
    dotCase "alias_swap" "2つのポインタの指す先を入れ替えるメソッドの呼び出しの後の値" [{ lines := ["a.swap_with(&b);"], acts := [.call [] [swap [0] [1]]], reads := ab }, { lines := ["b.swap_with(&b);"], reads := ab }],
    dotCase "alias_global" "`self` と、同じグローバル変数の両方へ書くメソッドの呼び出しの後の値" (extra := [dot.val 2])
      [{ lines := ["g_dot.x = 50;", "g_dot.y = 7;", "g_dot.with_global();"], acts := [.call [2] [upd [0] (· + 111)]], reads := ab ++ [.whole "g_dot" [2]] },
        { lines := ["a.with_global();"], acts := [.call [0] [upd [0] (· + 101)], .call [2] [upd [0] (· + 10)]], reads := ab ++ [.whole "g_dot" [2]] }],
    dotCase "both_pointers" "`self` と、実引数のポインタの指す先の両方を更新するメソッドの呼び出しの後の値" [{ lines := ["a.each(&b, 1);", "b.each(&a, 2);"], acts := [goA 1, goB 2, goB 2, goA 3], reads := ab }] ]

/-! ## `self` のアドレス -/

/-- `self` とフィールドのアドレスを、呼び出しの後で使う -/
def addressCases : List ExecCase := [
  dotCase "kept_pointer" "グローバル変数に残した `self` と `self.y` のアドレスへ書いた後の値"
    [{ lines := ["a.keep();", "g_marks.whole->x = 61;", "*g_marks.field = 62;"], acts := [write [0, 0] 61, write [0, 1] 62], reads := ab },
      { lines := ["a.go(1);", noteNum "g_marks.whole->x", noteNum "*g_marks.field"], acts := [goA 1, .see [0, 0], .see [0, 1]], reads := ab }],
  dotCase "returned_pointers" "戻り値の構造体に入れた `self` と `self.y` のアドレスを通した更新の後の値"
    [{ lines := ["Marks h = a.marks();", "h.whole->go(1);", "*h.field += 7;"], acts := [goA 1, .call [0] [upd [1] (· + 7)]], reads := ab },
      { lines := ["h = b.marks();", "(*h.whole).go(2);", "a.go(3);"], acts := [goB 2, goA 3], reads := ab }],
  dotCase "field_address" "`&self.x` を返すメソッドの戻り値を通した更新の後の値"
    [{ lines := ["*a.x_at() = 41;"], acts := [write [0, 0] 41], reads := ab }, { lines := ["int* q = a.x_at();", "*q += 1;", "a.go(1);", noteNum "*q"], acts := [nextA, goA 1, .see [0, 0]], reads := ab }],
  dotCase "element_address" "配列の要素の `self` のアドレスを通した更新の後の値" (extra := [.parts [dot.val 2, dot.val 3]])
    [{ lines := [s!"Dot[2] ds = [{dot.src 2}, {dot.src 3}];", "ds[1].keep();", "g_marks.whole->go(1);", "*ds[0].x_at() = 63;"], acts := [act [2, 1] dot.go 1, write [2, 0, 0] 63], reads := [.whole "ds[0]" [2, 0], .whole "ds[1]" [2, 1]] }] ]

/-! ## 値の `self` -/

/-- 本体と、期待する文字列を、そのまま書く検査 -/
def plainCase (name what : String) (decls lines : List String) (expect : String) : ExecCase := twice name decls lines expect what

/-- `self` が値であると文書が定める型と、`self` の一時の値 -/
def valueCases : List ExecCase := [
  -- `enums.md` の「Enumのメソッド（inherent impl）」: メソッドの中で `self` を再代入しても、呼び出し元へは伝わらない
  plainCase "value_enum" "値だけのenumの `self` へ代入するメソッドの戻り値と、呼び出しの後の変数の値"
    ["enum Mode { Off, On, Auto }", fn "impl Mode" ["int last() { self = Mode::Auto; int n = self as int; return n; }"], "struct Panel { int k; Mode m; }"]
    ["Mode m = Mode::On;", "r = \"{m.last()} {m as int}\";", "Panel p = Panel { k: 5, m: Mode::Off };", "Mode* q = &p.m;", "r = r + \" {p.m.last()} {p.m as int} {q->last()} {p.m as int} {p.k}\";"] "2 1 2 0 2 0 5",
  -- 10.20節: プリミティブ型への `impl` のメソッドの `self` は値である
  plainCase "value_primitive" "プリミティブ型の `self` を写した変数を書き換えるメソッドの戻り値と、呼び出しの後の変数の値"
    ["interface Raise { int raise(int d); }", fn "impl int for Raise" ["int raise(int d) { int n = self; n += d; self = 0; return n; }"], fn "impl long for Raise" ["int raise(int d) { long n = self; n += d as long; return (n % 1000) as int; }"]]
    ["int k = 5;", "r = \"{k.raise(3)} {k}\";", "long n = 5000000007;", "r = r + \" {n.raise(3)} {n}\";", "int[2] xs = [1, 2];", "r = r + \" {xs[1].raise(40)} {xs[0]} {xs[1]}\";"] "8 5 10 5000000007 42 1 2",
  -- `method-calls.md`: 前の段の戻り値を一時の場所へ置いて、次の段のレシーバにする
  plainCase "temporary" "関数の戻り値と、そのフィールドをレシーバにした呼び出しの値" (dot.all ++ ["struct Crate { int k; Dot v; }", fn "Dot fresh(int x)" ["Dot v = Dot { x: x, y: 0 };", "return v;"], fn "Crate packed(int x)" ["return Crate { k: 1, v: Dot { x: x, y: 0 } };"]])
    ["r = \"{fresh(5).next()} {fresh(6).next()} {packed(7).v.next()}\";", "fresh(5).go(1);", "packed(7).v.go(1);", "Dot d = fresh(5);", "r = r + \" {d.x}\";"] "6 7 8 5",
  -- ポインタのフィールドを辿る再帰
  plainCase "node_chain" "`self` からポインタを辿って、全ての節を更新した後の値"
    ["struct Node { int n; Node* next; }", fn "impl Node" ["void push_all(int d) {", "    self.n += d;", "    if (self.next != null) { self.next->push_all(d + 1); }", "    self.n *= 2;", "}"]]
    ["Node c = Node { n: 3, next: null };", "Node b = Node { n: 2, next: &c };", "Node a = Node { n: 1, next: &b };", "a.push_all(10);", "r = \"{a.n} {b.n} {c.n}\";", "b.push_all(0);", "r = r + \" {a.n} {b.n} {c.n}\";"] "22 26 30 22 52 62" ]

/-! ## 文書の例 -/

def exampleCases : List ExecCase := [
  -- `structs.md` の「直接実装 (Inherent Impl)」
  plainCase "example_translate" "`p.translate(5, 5)` の前後の値"
    ["struct Place { int x; int y; }", fn "impl Place" ["self(int x, int y) { self.x = x; self.y = y; }", "void translate(int dx, int dy) { self.x += dx; self.y += dy; }", "string print() { return \"Point({self.x}, {self.y})\"; }"]]
    ["Place p(10, 20);", "r = p.print();", "p.translate(5, 5);", "r = r + \" \" + p.print();"] "Point(10, 20) Point(15, 25)",
  -- `functions.md` の「メソッド呼び出し」
  plainCase "example_increment" "`c.increment()` の後の値" ["struct Counting { int value; }", fn "impl Counting" ["void increment() { self.value++; }"]] ["Counting c;", "c.value = 0;", "c.increment();", "r = \"{c.value}\";"] "1",
  -- `CANONICAL_SPEC.md` の10.18節
  plainCase "example_upcast" "10.18節の例の、2つの出力の値"
    ["interface Counter { void inc(); int get(); }", "struct C { int n; }", fn "impl C for Counter" ["void inc() { self.n = self.n + 1; }", "int get() { return self.n; }"]]
    ["C c = {n: 0};", "Counter k = c;", "Counter k2 = k;", "k2.inc();", "r = \"{k.get()} {k2.get()} {c.n}\";", "Counter* p = &c;", "p->inc();", "r = r + \" | {c.n}\";"] "1 1 0 | 1",
  -- `interfaces.md` の「インターフェース値」
  plainCase "example_tally" "`interfaces.md` の例の、3つの出力の値"
    ["interface Count { void inc(); int get(); }", "struct Tally { int n; }", fn "impl Tally for Count" ["void inc() { self.n = self.n + 1; }", "int get() { return self.n; }"]]
    ["Tally t = Tally{n: 0};", "Count a = t;", "Count b = a;", "a.inc();", "b.inc();", "r = \"{a.get()} {b.get()} {t.n}\";", "Count* p = &t;", "(*p).inc();", "r = r + \" | {t.n}\";", "Count c = t as Count;", "r = r + \" | {c.get()}\";"] "2 2 0 | 1 | 1",
  -- `method-chains.md` の冒頭の式
  plainCase "example_chain" "`p.translate(1, 1).translate(2, 2).x` の値と、その後の `p`"
    ["struct Shift { int x; int y; }", fn "impl Shift" ["Shift translate(int dx, int dy) { self.x += dx; self.y += dy; return self; }"]]
    ["Shift p = Shift { x: 10, y: 20 };", "int x = p.translate(1, 1).translate(2, 2).x;", "r = \"{x} {p.x} {p.y}\";"] "13 11 21" ]

def contextCases : List ExecCase := positionCases ++ aliasCases ++ addressCases ++ valueCases ++ exampleCases

end CmVerify.Items.Cm.Life04
