import CmVerify.Items.Cm.Life06.Forms

/-!
# `CM-LIFE-06` の、一時の値の作り方と、書く場所ごとの検査

意味論の言語には、関数を名前で直接呼び出す式しか無い。
同じ動作をする別の書き方（静的メソッド、関数ポインタ、配列の添字の中など）は、`make_Res(1)` で書いて期待する行を求めてから、文字列を置き換えて作る。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-! ## 値を作る呼び出しの書き方 -/

/-- 値を作る呼び出しの書き方 -/
structure Route where
  name : String
  /-- 足す宣言 -/
  decls : List String := []
  /-- 検査の関数の先頭に足す文 -/
  setup : String := ""
  /-- `make_Res(1)` の代わりに書く式 -/
  call : String
  /-- 式の文として、値を捨てられるかどうか（`match` は、文になる） -/
  drop : Bool := true

def plant : List String := ["struct Plant { int base; }", "impl Plant {\n    Res produce(int n) { return make_Res(self.base + n); }\n    static Res create(int n) { return make_Res(n); }\n}"]

def routes : List Route := [
  -- ジェネリックでない構造体のメソッド
  { name := "method", decls := plant, setup := "Plant p = Plant{base: 0};", call := "p.produce(1)" },
  -- 名前で呼び出す関数のほかの書き方（どれも、破棄の時点は同じである）
  { name := "static", decls := plant, call := "Plant::create(1)" },
  { name := "generic", decls := ["<T> T echo(T v) { return move v; }"], call := "echo(make_Res(1))" },
  { name := "pointer", decls := ["typedef MakeRes = Res*(int);"], setup := "const MakeRes fp = make_Res;", call := "fp(1)" },
  { name := "lambda", decls := ["typedef MakeRes = Res*(int);"], setup := "const MakeRes fl = (int n) => { return Res{id: n}; };", call := "fl(1)" },
  { name := "interface", decls := plant ++ ["interface Builder { Res build(int n); }", "impl Plant for Builder { Res build(int n) { return make_Res(self.base + n); } }"], setup := "Plant p = Plant{base: 0}; Builder w = p;", call := "w.build(1)" },
  { name := "cell", decls := ["struct Kit<T> { T v; }", "impl<T> Kit<T> { Res build(int n) { return make_Res(n); } }"], setup := "Kit<bool> g = Kit<bool>{v: true};", call := "g.build(1)" },
  { name := "ternary", setup := "int c = 1;", call := "(c == 1 ? make_Res(1) : make_Res(2))" },
  { name := "match", setup := "int c = 1;", call := "(match (c) { 1 => make_Res(1), _ => make_Res(2) })", drop := false }]

/-- 値の使い方（変数に入れない使い方は、文か条件の終わりに破棄する。変数、引数、フィールドに入れた値は、その持ち主が破棄する） -/
def uses : List (String × List Stmt) := [
  ("receiver", [.num "k" (.first (mk 1)), .tell "k" (.var "k"), .say "last"]),
  ("field", [.num "k" (.field (mk 1) []), .tell "k" (.var "k"), .say "last"]),
  ("loop", [.num "i" (.lit 0), .whileLoop (.and (.less (.var "i") 2) (.same (.first (mk 1)) 1)) [.addNum "i" (.lit 1), .tell "i" (.var "i")], .say "last"]),
  ("drop", [.discard (mk 1), .say "last"]),
  ("bind", [.bind "a" res (mk 1), local' "b" 5, .tell "a" (.id (at' "a")), .say "last"]),
  ("assign", [local' "a" 5, .set (at' "a") (mk 1), .tell "a" (.id (at' "a")), .say "last"]),
  ("argument", [sink res (mk 1), .say "last"]),
  ("store", [.bind "o" pair (.literal pair 0 (.lit 5)), .set (at' "o" [1]) (mk 1), .tell "y" (.id (at' "o" [1])), .say "last"])]

def routeCases : List ExecCase := routes.flatMap fun r => (uses.filter fun (u, _) => r.drop || u != "drop").map fun (u, body) =>
  let f := s!"route_{r.name}_{u}"
  (solo f body).rewrite ([("make_Res(1)", r.call)] ++ (if r.setup.isEmpty then [] else [(s!"void {f}() \{", s!"void {f}() \{\n    {r.setup}")])) r.decls

/-! ## 一時の値を書く場所 -/

def positionDecls : List String := ["struct Num { int v; }", "int same_number(int k) { return k; }"]

/-- 一時の値を書く場所（`int k = make_Res(1).first();` の代わりに書く文で、どれも `k` は1になる） -/
def positions : List (String × String) := [
  ("index", "int[3] a = [0, 1, 2]; int k = a[make_Res(1).first()];"),
  ("element", "int[2] a = [7, 8]; a[make_Res(1).first()] = 1; int k = a[1];"),
  ("arith", "int k = 2 * make_Res(1).first() - 1;"),
  ("negate", "int m = -make_Res(1).first(); int k = -m;"),
  ("cast", "long m = make_Res(1).first() as long; int k = m as int;"),
  ("compare", "bool q = make_Res(1).first() == 1; int k = q ? 1 : 0;"),
  ("logic", "bool c = false; bool q = c || make_Res(1).first() == 1; int k = q ? 1 : 0;"),
  ("ternary", "int k = make_Res(1).first() == 1 ? 1 : 0;"),
  ("match", "int k = match (make_Res(1).first()) { 1 => 1, _ => 0 };"),
  ("argument", "int k = same_number(make_Res(1).first());"),
  ("record", "Num m = Num{v: make_Res(1).first()}; int k = m.v;"),
  ("member", "Num m = Num{v: 0}; m.v = make_Res(1).first(); int k = m.v;"),
  ("array", "int[2] a = [7, make_Res(1).first()]; int k = a[1];"),
  ("slice", "int[] a = [7, make_Res(1).first()]; int k = a[1];"),
  ("push", "int[] a = []; a.push(make_Res(1).first()); int k = a[0];"),
  ("compound", "int[2] a = [7, 0]; a[1] += make_Res(1).first(); int k = a[1];"),
  ("deref", "int v = 0; int* p = &v; *p = make_Res(1).first(); int k = v;"),
  ("payload", "Option<int> o = Option::Some(make_Res(1).first()); int k = 0; match (o) { Option::Some(x) => { k = x; } Option::None => { k = 2; } }"),
  ("string", "string s = \"{make_Res(1).first()}\"; int k = s.len() as int;"),
  ("each", "int k = 0; for (int x in [make_Res(1).first()]) { k += x; }"),
  ("constant", "const int k = make_Res(1).first();"),
  ("infer", "auto k = make_Res(1).first();"),
  ("static", "static int k = make_Res(1).first();"),
  ("must", "int k = 0; must { k = make_Res(1).first(); }"),
  ("defer", "int k = 0; { defer { k = make_Res(1).first(); } }")]

/-- 三項演算子、`&&`、`||`、式の形の `match` の、選ばれたときだけ評価する部分（その部分の終わりに破棄する） -/
def armCases : List ExecCase := [
  raw "arm_ternary" [] ["int c = 1;", "println(\"k{(c == 1 ? make_Res(1).first() : make_Res(2).first())}\");", "println(\"k{(c == 0 ? make_Res(3).first() : make_Res(4).first())}\");", "println(\"last\");"] ["D1", "k1", "D4", "k4", "last"],
  raw "arm_logic" [] ["int c = 1;", "println(\"k{(c == 1 && make_Res(1).first() == 1)}\");", "println(\"k{(c == 0 && make_Res(2).first() == 2)}\");", "println(\"k{(c == 0 || make_Res(3).first() == 3)}\");", "println(\"k{(c == 1 || make_Res(4).first() == 4)}\");", "println(\"last\");"]
    ["D1", "ktrue", "kfalse", "D3", "ktrue", "ktrue", "last"],
  raw "arm_match" [] ["int c = 1;", "println(\"k{(match (c) { 1 => make_Res(1).first(), _ => make_Res(2).first() })}\");", "println(\"last\");"] ["D1", "k1", "last"]]

def positionCases : List ExecCase := (positions.map fun (name, text) =>
  (solo s!"position_{name}" [.num "k" (.first (mk 1)), .tell "k" (.var "k"), .say "last"]).rewrite [("int k = make_Res(1).first();", text)] positionDecls) ++ armCases

/-! ## 続けて呼び出すメソッドと、コンストラクタ -/

def chainCases : List ExecCase :=
  let step := ["struct Step { int id; }", "impl Step {\n    ~self() { println(\"P{self.id}\"); }\n    Step next() { return Step{id: self.id + 1}; }\n    int first() { return self.id; }\n}", "Step make_Step(int n) { return Step{id: n}; }"]
  let unit := ["struct Unit { int id; }", "impl Unit {\n    self() { self.id = 90; }\n    overload self(int id) { self.id = id; }\n    ~self() { println(\"U{self.id}\"); }\n}"]
  [raw "chain_receiver" step ["println(\"v{make_Step(1).next().next().first()}\");", "println(\"last\");"] ["v3", "P3", "P2", "P1", "last"],
    raw "chain_drop" step ["make_Step(5).next();", "println(\"last\");"] ["P6", "P5", "last"],
    raw "chain_bind" step ["Step a = make_Step(7).next();", "println(\"a{a.id}\");", "println(\"last\");"] ["P7", "a8", "last", "P8"],
    -- コンストラクタで作った変数
    raw "built_locals" unit ["Unit a(1);", "Unit b();", "{", "    Unit c(2);", "    println(\"in\");", "}", "Unit d;", "println(\"last\");"] ["in", "U2", "last", "U90", "U90", "U1"],
    raw "built_loop" unit ["for (int i = 0; i < 2; i += 1) {", "    Unit a(i + 10);", "    println(\"i{i}\");", "}", "for (Unit b(20); b.id < 22; b.id += 1) {", "    println(\"b{b.id}\");", "}", "println(\"last\");"] ["i0", "U10", "i1", "U11", "b20", "b21", "U22", "last"],
    raw "built_assign" unit ["Unit a(1);", "Unit b(2);", "b = move a;", "println(\"b{b.id}\");", "println(\"last\");"] ["U2", "b1", "last", "U1"]]

#guard (routeCases ++ positionCases).all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
