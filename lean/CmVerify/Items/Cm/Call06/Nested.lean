import CmVerify.Items.Cm.Call06.Forms

/-!
# CM-CALL-06 の、呼び出しを組み合わせた検査

- `nested_` — 呼び出しの結果を、別の呼び出しの引数、条件、計算に使う
- `chain_` — インターフェース値やポインタを返すメソッドを、続けて呼ぶ
- `tree_` — 子をインターフェースの型で持つ木を、メソッドの中から順に呼ぶ
- `mutual_` — 2つの型の実装が、互いのメソッドを呼び合う
- `name_` — インターフェースに無いメソッドや、同じ名前のフィールドと関数を持つ型を呼ぶ
- `ref_` — インターフェース値の変数を指すポインタを通して、呼び出しと代入を行う
- `convert_` — 実引数の暗黙の変換が要る呼び出し
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-! ## 式の中の呼び出し -/

/-- `read` の値 -/
def readOf (o : Obj) (k : Int) : Int := match o.kind with
  | 0 => o.n * 10 + k
  | 1 => o.a * 100000 + o.n * 10 + k
  | _ => -(o.n * 1000) - o.a * 10 - k

-- `readOf` は、実装の意味と同じ値になる
#guard three.all fun o => (List.range 4).all fun k => (meters.find? (·.table == o.table)).bind (·.method "read") |>.any fun m => (m o (k : Nat)).1 == toString (readOf o (k : Nat))

def nestedCases : List ExecCase :=
  let (a, b, c) := (three.getD 0 default, three.getD 1 default, three.getD 2 default)
  let vars := three.zipIdx.map fun (o, i) => s!"Meter m{i} = {(Source.made o).expr};"
  [ { name := "nested_argument", decls := meterDecls ++ [makeDecl]
      body := vars ++ [say "{m1.read(m0.read(m0.read(4) as int) as int)}", "m2.add(m0.read(1) as int);", say "{m2.read(0)}"]
      expect := lines [toString (readOf b (readOf a (readOf a 4))), toString (readOf { c with n := c.n + readOf a 1, a := c.a - 1 } 0)] },
    { name := "nested_operands", decls := meterDecls ++ [makeDecl]
      body := vars ++ [say "{m0.read(1) + m1.read(2) * m0.read(3) - m2.read(4)}", "long acc = 100;", "acc += m0.read(5);", "acc -= m2.read(6);", say "{acc}", say "{-m1.read(1)} {m1.read(2) % 1000}"]
      expect := lines [toString (readOf a 1 + readOf b 2 * readOf a 3 - readOf c 4), toString (100 + readOf a 5 - readOf c 6), s!"{-(readOf b 1)} {(readOf b 2).tmod 1000}"] },
    { name := "nested_conditions", decls := meterDecls ++ [makeDecl]
      body := vars ++ [
        "if (m0.read(1) < m1.read(1) && m2.read(1) < 0) { println(\"both\"); } else { println(\"other\"); }", "if (m0.read(1) > m1.read(1) || m2.read(1) > 0) { println(\"either\"); } else { println(\"none\"); }",
        "int n = 0;", "while (m0.read(n) < 36) { n++; }", say "{n}", "for (long i = m0.read(0); i < m0.read(3); i++) { m2.add(1); }", say "{m2.read(0)}",
        "bool is_small = m0.label() == \"small3\";", say "{is_small} {m0.label() != m1.label()}", "string joined = m0.label() + \"+\" + m1.label();", "println(joined);",
        "match (m0.label()) { \"small3\" => { println(\"matched\"); }, _ => { println(\"unmatched\"); }, }"]
      expect := lines ["both", "none", "6", toString (readOf { c with n := c.n + 3, a := c.a - 3 } 0), "true true", "small3+wide-3", "matched"] },
    { name := "nested_ignored", decls := meterDecls ++ [makeDecl], body := vars ++ ["m0.read(1);", "m0.add(2);", "make_meter(1, 5).add(3);", "m1.label();", say "{m0.read(1)} {m1.read(1)}"]
      expect := lines [s!"{readOf { a with n := a.n + 2 } 1} {readOf b 1}"] } ]

/-! ## 続けて呼ぶ -/

/-- `next` が別の型の値を返し、`same` が引数のポインタを返すインターフェース -/
def linkDecls : List String := [
  block "interface Link" ["Link next(int k);", "int id();", "Link* pick(int k, La* a, Lb* b);"], "struct La { int n; }", "struct Lb { long pad; int n; }",
  block "impl La for Link" [block "int id()" ["return 1000 + self.n;"], block "Link* pick(int k, La* a, Lb* b)" ["if (k == 0) { return a; }", "return b;"],
    block "Link next(int k)" ["Lb made = Lb{pad: -1, n: self.n + k};", "return made;"]],
  block "impl Lb for Link" [block "Link next(int k)" ["La made = La{n: self.n * 2 + k};", "return made;"], block "Link* pick(int k, La* a, Lb* b)" ["if (k == 0) { return b; }", "return a;"], block "int id()" ["return 2000 + self.n;"]]]

/-- `Link` の値（`true` は `La`）と、`next`、`id` の意味 -/
def linkNext : Bool × Int → Int → Bool × Int
  | (true, n), k => (false, n + k)
  | (false, n), k => (true, n * 2 + k)
def linkId : Bool × Int → Int
  | (true, n) => 1000 + n
  | (false, n) => 2000 + n

def chainCases : List ExecCase :=
  let first : Bool × Int := (true, 1)
  let steps := fun (ks : List Int) => ks.foldl linkNext first
  [ { name := "chain_value", decls := linkDecls
      body := ["La a = La{n: 1};", "Link l = a;", say "{l.next(1).id()} {l.next(1).next(2).id()} {l.next(1).next(2).next(3).id()}", "Link m = l;", "for (int i = 0; i < 5; i++) {", "    m = m.next(i);", "    " ++ say "{m.id()}", "}", say "{l.id()}"]
      expect := lines ([" ".intercalate ([[1], [1, 2], [1, 2, 3]].map fun ks => toString (linkId (steps ks)))] ++ ((List.range 5).map fun i => toString (linkId (steps ((List.range (i + 1)).map (fun (j : Nat) => (j : Int)))))) ++ [toString (linkId first)]) },
    { name := "chain_pointer", decls := linkDecls
      body := ["La a = La{n: 1};", "Lb b = Lb{pad: -1, n: 2};", "Link* p = &a;", say "{p->pick(0, &a, &b)->id()} {p->pick(1, &a, &b)->id()}", say "{p->pick(1, &a, &b)->pick(0, &a, &b)->id()} {p->pick(1, &a, &b)->pick(1, &a, &b)->id()}",
        "p = p->pick(1, &a, &b);", "b.n = 50;", say "{p->id()}"]
      expect := lines ["1001 2002", "2002 1001", "2050"] } ]

/-! ## 木 -/

/-- 計算の木 -/
inductive Tree where
  | leaf (v : Int)
  | pair (minus : Bool) (l r : Tree)

/-- 木の値（葉は、深さを掛ける。左の子は `1` つ、右の子は `2` つ深い） -/
def Tree.eval : Tree → Int → Int
  | .leaf v, d => v * d
  | .pair minus l r, d => if minus then l.eval (d + 1) - r.eval (d + 2) else l.eval (d + 1) + r.eval (d + 2)

/-- 木の中の番号ごとの変数の宣言（`ref` は、子の式の書き方）と、根の変数の名前 -/
def Tree.build (ref : String → String) (kind : String) : Tree → String → List String × String
  | .leaf v, id => ([s!"Leaf{kind} t{id} = Leaf{kind}\{v: {v}};"], s!"t{id}")
  | .pair minus l r, id =>
    let (cl, nl) := l.build ref kind (id ++ "l")
    let (cr, nr) := r.build ref kind (id ++ "r")
    (cl ++ cr ++ [s!"Pair{kind} t{id} = Pair{kind}\{l: {ref nl}, minus: {minus}, r: {ref nr}};"], s!"t{id}")

def treeDecls (kind ty call : String) : List String := [
  s!"interface Node{kind} \{ long eval(int depth); }", s!"struct Leaf{kind} \{ long v; }", s!"struct Pair{kind} \{ {ty} l; bool minus; {ty} r; }",
  block s!"impl Leaf{kind} for Node{kind}" [block "long eval(int depth)" ["return self.v * (depth as long);"]],
  block s!"impl Pair{kind} for Node{kind}" [block "long eval(int depth)" [
    s!"long a = self.l{call}eval(depth + 1);", s!"long b = self.r{call}eval(depth + 2);", "if (self.minus) { return a - b; }", "return a + b;"]]]

def tree : Tree := .pair true (.pair false (.leaf 3) (.pair true (.leaf 5) (.leaf 11))) (.pair false (.pair true (.leaf 7) (.leaf 2)) (.leaf 13))

def treeCases : List ExecCase :=
  let (codeP, rootP) := tree.build ("&" ++ ·) "P" ""
  let (codeV, rootV) := tree.build id "V" ""
  [ { name := "tree_pointer", decls := treeDecls "P" "NodeP*" "->", body := codeP ++ [s!"NodeP* top = &{rootP};", say "{top->eval(1)} {top->eval(4)}"], expect := lines [s!"{tree.eval 1} {tree.eval 4}"] },
    { name := "tree_value", decls := treeDecls "V" "NodeV" ".", body := codeV ++ [s!"NodeV top = {rootV};", say "{top.eval(1)} {top.eval(4)}"], expect := lines [s!"{tree.eval 1} {tree.eval 4}"] } ]

/-! ## 互いに呼び合う -/

/-- `n` から `0` まで、`step` を順に呼んだときの値（`0` で `7` を返し、1段ごとに `10` を足す）と、偶数番目と奇数番目の相手が足した `n` の合計 -/
def stepValue (n : Nat) : Int := 7 + 10 * n
def stepTotals (n : Nat) : Int × Int :=
  let total := fun (r : Nat) => (((List.range (n + 1)).filter fun k => (n - k) % 2 == r).foldl (· + ·) 0 : Nat)
  (total 0, total 1)

/-- 相手をポインタで持って、互いのメソッドを呼び合う2つの型（相手は、後から `meet` で入れ替える。インターフェースへのポインタの引数は `arg_badge_ref` が確かめるので、ここでは構造体の変数から直接呼ぶ） -/
def mutualCase : ExecCase :=
  let step := fun (add : String) => block "int step(int n)" [s!"self.total = self.total + {add};", "if (n == 0) { return 7; }", "return self.mate->step(n - 1) + 10;"]
  let meet := block "void meet(Stepper* other)" ["self.mate = other;"]
  { name := "mutual_step"
    decls := [
      block "interface Stepper" ["int step(int n);", "void meet(Stepper* other);"], "struct Stopper { int n; }", "struct Even { int total; Stepper* mate; }", "struct Odd { Stepper* mate; long total; }",
      block "impl Stopper for Stepper" [block "int step(int n)" ["return self.n;"], block "void meet(Stepper* other)" ["self.n = other->step(0);"]],
      block "impl Even for Stepper" [meet, step "n"], block "impl Odd for Stepper" [step "(n as long)", meet]]
    body := ["Stopper z = Stopper{n: -100};", "Even e = Even{total: 0, mate: &z};", "Odd o = Odd{mate: &e, total: 0};", "Stepper* p = &e;", "Stepper* q = &o;", say "{p->step(1)} {e.total}", "e.meet(q);", say "{p->step(6)} {e.total} {o.total}", say "{q->step(3)} {e.total} {o.total}"]
    expect := lines [s!"{(-100 : Int) + 10} 1", s!"{stepValue 6} {1 + (stepTotals 6).1} {(stepTotals 6).2}", s!"{stepValue 3} {1 + (stepTotals 6).1 + (stepTotals 3).2} {(stepTotals 6).2 + (stepTotals 3).1}"] }

/-! ## 名前 -/

def nameCases : List ExecCase := [
  { name := "name_extra"
    decls := ["interface Calc { int calc(int x); int twice(); }", "struct MyCalc { int base; }",
      block "impl MyCalc" [block "int thrice(int x)" ["return x * 3 + self.base;"]],
      block "impl MyCalc for Calc" [block "private int helper(int n)" ["return n * 2 + self.base;"], block "int twice()" ["return self.calc(1) * 2;"], block "int extra()" ["return 5;"], block "int calc(int x)" ["return self.helper(x) * 100 + self.thrice(x);"]]]
    body := ["MyCalc a = MyCalc{base: 10};", "Calc c = a;", "Calc* p = &a;", say "{c.calc(5)} {c.twice()} {p->calc(6)} {a.extra()}"]
    expect := lines [s!"{(5 * 2 + 10) * 100 + 25} {((1 * 2 + 10) * 100 + 13) * 2} {(6 * 2 + 10) * 100 + 28} 5"] },
  { name := "name_private_shared"
    decls := ["interface Doubler { int twice(int x); }", "interface Tripler { int thrice(int x); }", "struct Shared { int n; }",
      block "impl Shared for Doubler" [block "private int scaled(int k, int x)" ["return x * k + self.n;"], block "int twice(int x)" ["return self.scaled(2, x);"]], block "impl Shared for Tripler" [block "int thrice(int x)" ["return self.scaled(3, x);"]]]
    body := ["Shared s = Shared{n: 7};", "Doubler d = s;", "Tripler t = s;", "Tripler* p = &s;", say "{d.twice(5)} {t.thrice(5)} {p->thrice(6)}"], expect := lines ["17 22 25"] },
  { name := "name_field"
    decls := ["interface Measured { int size(); int n(); }", "struct Boxed { int n; int size; }", block "impl Boxed for Measured" [block "int n()" ["return self.n * 2;"], block "int size()" ["return self.size * 3;"]]]
    body := ["Boxed a = Boxed{n: 3, size: 4};", "Measured m = a;", say "{m.size()} {m.n()} {a.size} {a.n} {a.size()}"], expect := lines ["12 6 4 3 12"] },
  { name := "name_function"
    decls := ["interface Port { int load(int k); int store(int k); }", "struct Dock { int n; }", block "impl Dock for Port" [block "int load(int k)" ["return self.n * 10 + k;"], block "int store(int k)" ["return load(k) + self.load(k);"]],
      block "int load(int k)" ["return k * 100;"], block "int store(int k)" ["return k * 1000;"]]
    body := ["Dock a = Dock{n: 3};", "Port p = a;", say "{p.load(1)} {p.store(2)} {load(1)} {store(1)}"], expect := lines ["31 232 100 1000"] } ]

/-! ## インターフェース値の変数を指すポインタ -/

/--
インターフェース値の置き場所 `place` を指すポインタの検査（`start` は、置き場所を作る文と、最初の値）。

- `use` は、ポインタを通した呼び出しだけを行う
- `follow` は、置き場所へ別の値を入れてから、ポインタを通して読む
- `store` は、ポインタを通して別の値を入れてから、置き場所を直接読む
-/
def refCase (name kind : String) (decls : List String) (start : String → List String) (place : String) : ExecCase := Build.case (name := s!"ref_{kind}_{name}") (decls := decls) do
  let first : Source := .made { kind := 0, n := 3 }
  Build.code (start first.expr)
  Build.attach place first
  Build.code [s!"Meter* p = &{place};"]
  Build.alias "p" place
  match kind with
  | "use" =>
    Build.show' [.read (arrow "p") "p" 1, .label (arrow "p") "p"]
    Build.add (arrow "p") "p" 4
    Build.show' [.read (arrow "p") "p" 2, .read (dot "(*p)") "p" 3, .read (dot place) place 2]
  | "follow" =>
    let next : Source := .made { kind := 1, n := 5 }
    Build.code [s!"{place} = {next.expr};"]
    Build.replace place next
    Build.show' [.read (arrow "p") "p" 1, .label (arrow "p") "p"]
  | _ =>
    let next : Source := .made { kind := 1, n := 5 }
    Build.code [s!"*p = {next.expr};"]
    Build.replace "p" next
    Build.show' [.read (dot place) place 1, .label (dot place) place]

/-- 置き場所の名前、宣言、作る文、式 -/
def refPlaces : List (String × List String × (String → List String) × String) := [
  ("local", [], fun e => [s!"Meter m = {e};"], "m"), ("field", [byValue.host], fun e => [s!"HostV h = {byValue.hostLit e 71 72};"], "h.m"),
  ("element", [], fun e => [s!"Meter[2] xs = [{(Source.made { kind := 2, n := 9 }).expr}, {e}];"], "xs[1]"), ("slice", [], fun e => ["Meter[] xs;", s!"xs.push({(Source.made { kind := 2, n := 9 }).expr});", s!"xs.push({e});"], "xs[1]"),
  ("global", ["Small first_ref = Small{n: 1};", "Meter g_ref = first_ref;"], fun e => [s!"g_ref = {e};"], "g_ref")]

-- 変数のアドレスを取った後の、その変数への代入は、借用の検査がコンパイルエラーにするので、`follow` は、ほかの置き場所で確かめる
def refCases : List ExecCase := (["use", "follow", "store"].flatMap fun k => (refPlaces.filter fun (n, _) => k != "follow" || !["local", "global"].contains n).map fun (n, d, s, p) => refCase n k d s p) ++ [
  Build.case (name := "ref_param") (decls := [block "void replace_at(Meter* p, Meter v)" ["*p = v;"]]) do
    Build.var "a" (.made { kind := 0, n := 3 })
    Build.var "b" (.made { kind := 1, n := 5 })
    Build.code ["replace_at(&a, b);"]
    Build.replace "a" (.value "b")
    Build.show' [.read (dot "a") "a" 1, .label (dot "a") "a", .label (dot "b") "b"],
  Build.case (name := "ref_swap") (decls := [block "<T> void swap_at(T* x, T* y)" ["T held = *x;", "*x = *y;", "*y = held;"]]) do
    Build.var "a" (.made { kind := 0, n := 3 })
    Build.var "b" (.made { kind := 1, n := 5 })
    Build.var "c" (.value "a")
    Build.code ["swap_at(&a, &b);"]
    Build.replace "a" (.value "b")
    Build.replace "b" (.value "c")
    Build.show' [.label (dot "a") "a", .label (dot "b") "b"],
  { Build.case (name := "ref_vector") (do
      Build.code ["Vector<Meter> v;", s!"v.push({(Source.made { kind := 0, n := 3 }).expr});", s!"v.push({(Source.made { kind := 1, n := 5 }).expr});", say "{v.len()}", "Meter a = *v.get(0);", "Meter b = *v.get(1);"]
      Build.expect ["2"]
      Build.attach "a" (.made { kind := 0, n := 3 })
      Build.attach "b" (.made { kind := 1, n := 5 })
      Build.show' [.label (dot "a") "a", .label (dot "b") "b"]) with imports := ["std::collections::vector::*"] } ]

/-! ## 実引数の変換 -/

/--
実引数の暗黙の変換が要る呼び出し（具象の型の変数からの直接の呼び出しと、インターフェース値を通した呼び出しは、同じ結果になる）。
違う値の2つの変数 `k0` と `k1` で呼ぶので、前の計算の値がレジスタに残っていても、両方の行が偶然に一致することは無い。
-/
def convertCases : List ExecCase :=
  let one := fun (name param body : String) (shown before extra : List String) =>
    ({ name := "convert_" ++ name
       decls := extra ++ [s!"interface Takes_{name} \{ string take({param} x); }", s!"struct Taker_{name} \{ int n; }", block s!"impl Taker_{name} for Takes_{name}" [block s!"string take({param} x)" [s!"return \"{body}\";"]]]
       body := before ++ [s!"Taker_{name} t = Taker_{name}\{n: 3};", s!"Takes_{name} v = t;"] ++ ((List.range 2).flatMap fun i => [s!"string r{i} = v.take(k{i});", s!"println(r{i});"]), expect := lines shown } : ExecCase)
  [ one "int_long" "long" "{x} {self.n}" ["-5 3", "-2147483648 3"] ["int k0 = -5;", "int k1 = -2147483648;"] [], one "int_double" "double" "{x} {self.n}" ["7 3", "-1234 3"] ["int k0 = 7;", "int k1 = -1234;"] [],
    one "float_double" "double" "{x} {self.n}" ["2.5 3", "-4.25 3"] ["float k0 = 2.5 as float;", "float k1 = -4.25 as float;"] [],
    one "array_slice" "int[]" "{x.len()} {x[0]} {x[2]} {self.n}" ["3 11 13 3", "3 21 23 3"] ["int[3] k0 = [11, 12, 13];", "int[3] k1 = [21, 22, 23];"] [],
    one "struct_iface" "Badge2" "{x.code()} {self.n}" ["7004 3", "8000005 3"] ["Pin2 k0 = Pin2{n: 4};", "Medal2 k1 = Medal2{pad: -1, n: 5};"]
      ["interface Badge2 { int code(); }", "struct Pin2 { int n; }", "struct Medal2 { long pad; int n; }", block "impl Pin2 for Badge2" [block "int code()" ["return 7000 + self.n;"]], block "impl Medal2 for Badge2" [block "int code()" ["return 8000000 + self.n;"]]] ]

/-! ## ジェネリックなインターフェース -/

/-- 型引数を付けたインターフェースの型の値を呼ぶ -/
def genericIfaceCases : List ExecCase :=
  let decls := [block "interface Store<T>" ["T load();", "void keep(T v);"], "struct IntStore { int v; }", "struct LongStore { tiny pad; long v; }",
    block "impl IntStore for Store<int>" [block "int load()" ["return self.v;"], block "void keep(int v)" ["self.v = v;"]], block "impl LongStore for Store<long>" [block "void keep(long v)" ["self.v = v;"], block "long load()" ["return self.v;"]]]
  [ { name := "generic_iface_int", decls, body := ["IntStore s = IntStore{v: 3};", "Store<int> h = s;", "h.keep(4);", say "{h.load()} {s.v}"], expect := lines ["4 3"] },
    { name := "generic_iface_long", decls, body := ["LongStore s = LongStore{pad: -1, v: 5000000001};", "Store<long> h = s;", "h.keep(6000000001);", say "{h.load()} {s.v}"], expect := lines ["6000000001 5000000001"] } ]

end CmVerify.Items.Cm.Call06
