import CmVerify.Items.Cm.Mem12.Kinds

/-!
# CM-MEM-12 の `private` のメンバと、修飾子の書き方の検査

`docs/design/CANONICAL_SPEC.md` の6.1節は、`private` のメンバを、外から直接は使えないと定めている。
`docs/releases/v0.17.0.md` は、見える範囲が構造体の単位である（同じ構造体の `impl` の中からは、どの値のメンバも使える）と定めている。

- `reject_private_`: 構造体の外から `private` のメンバを使うと、コンパイルエラーになる
- `accept_private_`: 構造体の `impl` の中からは使えて、値が正しい
- `reject_default_`: `default` のメンバの個数と型の誤り、`const` の変数と `private` のメンバへの、名前を省いた書き込み
-/

namespace CmVerify.Items.Cm.Mem12

/-- `private` のメンバの診断。文書に文面が無いので、位置の付いたエラーであることだけを見る -/
private def rejected (name : String) (decls body : List String) : ExecCase := { name := s!"reject_{name}", decls, body := body ++ ["println(\"accepted\");"], expect := [], ending := .reject ["error: ", " --> "] }

def safe : List String := ["struct Safe { int open; private int pin; private string word; private int[3] cells; }", "impl Safe { self(int n) { self.open = n; self.pin = n * 2; self.word = \"w{n}\"; self.cells = [n, n + 1, n + 2]; } int get() { return self.pin; } }"]

/-- `main` から使う形 -/
def outside : List (String × List String × List String) := [
  ("read", [], ["println(\"{s.pin}\");"]), ("read_declare", [], ["int x = s.pin;", "println(\"{x}\");"]), ("read_string", [], ["println(\"{s.word}\");"]), ("read_element", [], ["println(\"{s.cells[1]}\");"]),
  ("read_method", [], ["println(\"{s.word.len()}\");"]), ("write", [], ["s.pin = 9;"]), ("write_element", [], ["s.cells[1] = 9;"]), ("compound", [], ["s.pin += 1;"]), ("increment", [], ["s.pin++;"]),
  ("address", [], ["int* p = &s.pin;", "println(\"{*p}\");"]), ("pointer", [], ["Safe* p = &s;", "println(\"{(*p).pin}\");"]), ("arrow", [], ["Safe* p = &s;", "println(\"{p->pin}\");"]), ("arrow_write", [], ["Safe* p = &s;", "p->pin = 9;"]),
  ("array", [], ["Safe[1] xs = [s];", "println(\"{xs[0].pin}\");"]), ("call", ["Safe make_safe() { Safe k(3); return k; }"], ["println(\"{make_safe().pin}\");"]), ("lambda", [], ["auto f = (int n) => { return s.pin + n; };", "println(\"{f(1)}\");"]),
  ("sizeof", [], ["println(\"{sizeof(s.pin)}\");"]), ("typeof", [], ["typeof(s.pin) x = 3;", "println(\"{x}\");"]), ("condition", [], ["if (s.pin > 1) { println(\"big\"); }"]), ("switch", [], ["switch (s.pin) { case(6) { println(\"six\"); } else { println(\"other\"); } }"]),
  ("match", [], ["match (s.pin) { 6 => { println(\"six\"); } _ => { println(\"other\"); } }"]), ("argument", ["int doubled(int n) { return n * 2; }"], ["println(\"{doubled(s.pin)}\");"]), ("for_in", [], ["for (int c in s.cells) { println(\"{c}\"); }"]),
  ("function", ["int peek_pin(Safe s) { return s.pin; }"], ["println(\"{peek_pin(s)}\");"]), ("other_struct", ["struct Keeper { Safe s; }", "impl Keeper { int peek() { return self.s.pin; } }"], ["Keeper k = Keeper{s: s};", "println(\"{k.peek()}\");"]),
  ("other_method", ["struct Keeper { int n; }", "impl Keeper { int peek(Safe s) { return s.pin; } }"], ["Keeper k = Keeper{n: 1};", "println(\"{k.peek(s)}\");"]),
  ("other_constructor", ["struct Keeper { int n; }", "impl Keeper { self(Safe s) { self.n = s.pin; } }"], ["Keeper k(s);", "println(\"{k.n}\");"]),
  ("extension", ["impl int { int peek(Safe s) { return self + s.pin; } }"], ["int n = 1;", "println(\"{n.peek(s)}\");"]) ]

def plainSafe : List String := ["struct Chest { int open; private int pin; }", "impl Chest { int get() { return self.pin; } void put(int n) { self.pin = n; } }"]

def privateRejects : List ExecCase := (outside.map fun (n, ds, body) => rejected s!"private_{n}" (safe ++ ds) ("Safe s(3);" :: body)) ++ [
  rejected "private_global" (plainSafe ++ ["Chest shared_chest = Chest{open: 1};"]) ["println(\"{shared_chest.pin}\");"],
  rejected "private_nested" (plainSafe ++ ["struct Room { Chest c; }"]) ["Room r;", "r.c.put(3);", "println(\"{r.c.pin}\");"],
  rejected "private_generic_read" ["struct Box1<T> { int open; private T pin; }", "impl<T> Box1<T> { void put(T v) { self.pin = v; } }"] ["Box1<int> b;", "b.put(4);", "println(\"{b.pin}\");"],
  rejected "private_generic_write" ["struct Box1<T> { int open; private T pin; }", "impl<T> Box1<T> { T get() { return self.pin; } }"] ["Box1<int> b;", "b.pin = 4;", "println(\"{b.get()}\");"],
  rejected "private_generic_function" ["struct Box1<T> { int open; private T pin; }", "<T> T steal(Box1<T> b) { return b.pin; }"] ["Box1<int> b;", "println(\"{steal(b)}\");"],
  rejected "private_literal" plainSafe ["Chest c = Chest{open: 1, pin: 2};", "println(\"{c.open}\");"],
  rejected "private_literal_untyped" plainSafe ["Chest c = {open: 1, pin: 2};", "println(\"{c.open}\");"],
  rejected "private_literal_argument" (plainSafe ++ ["int read_open(Chest c) { return c.open; }"]) ["println(\"{read_open(Chest{open: 1, pin: 2})}\");"] ]

/-- `impl` の中から使う形 -/
def privateAccepts : List ExecCase :=
  let case := fun (n : String) (decls body want : List String) => ({ name := s!"accept_private_{n}", decls, body, expect := want.map (.exact · "`private` のメンバの値") } : ExecCase)
  [ case "method" safe ["Safe s(3);", "println(\"{s.get()} {s.open}\");"] ["6 3"],
    case "all_members" (safe ++ ["impl Safe { void show_all() { println(\"{self.open} {self.pin} {self.word} {self.cells[2]}\"); } }"]) ["Safe s(3);", "s.show_all();"] ["3 6 w3 5"],
    case "other_value" (safe ++ ["impl Safe { int sum(Safe o) { return self.pin + o.pin; } }"]) ["Safe s(3);", "Safe t(4);", "println(\"{s.sum(t)}\");"] ["14"],
    case "other_pointer" (safe ++ ["impl Safe { void raise(Safe* o) { o->pin = self.pin + 1; } }"]) ["Safe s(3);", "Safe t(4);", "s.raise(&t);", "println(\"{t.get()} {s.get()}\");"] ["7 6"],
    case "static" ["struct Chest { int open; private int pin; }", "impl Chest { static Chest filled(int n) { Chest c; c.open = n; c.pin = n * 2; return c; } int get() { return self.pin; } }"] ["Chest c = Chest::filled(3);", "println(\"{c.open} {c.get()}\");"] ["3 6"],
    case "static_literal" ["struct Coffer { int open; private int pin; }", "impl Coffer { static Coffer filled(int n) { return Coffer{open: n, pin: n * 2}; } int get() { return self.pin; } }"] ["Coffer c = Coffer::filled(3);", "println(\"{c.open} {c.get()}\");"] ["3 6"],
    case "interface" (["interface Peeks { int peek(); }"] ++ safe ++ ["impl Safe for Peeks { int peek() { return self.pin + 1; } }"]) ["Safe s(3);", "Peeks p = s;", "println(\"{s.peek()} {p.peek()}\");"] ["7 7"],
    case "operator" (safe ++ ["impl Safe { operator Safe +(Safe o) { Safe r(0); r.pin = self.pin + o.pin; return r; } }"]) ["Safe s(3);", "Safe t(4);", "Safe u = s + t;", "println(\"{u.get()} {u.open}\");"] ["14 0"],
    case "destructor" ["struct Guard { int open; private int pin; }", "impl Guard { self(int n) { self.open = n; self.pin = n * 2; } ~self() { println(\"drop {self.pin}\"); } }"] ["if (true) { Guard g(3); println(\"in {g.open}\"); }", "println(\"out\");"] ["in 3", "drop 6", "out"],
    case "lambda" (safe ++ ["impl Safe { int mapped(int k) { int p = self.pin; auto f = (int n) => { return n * p; }; return f(2) + k; } }"]) ["Safe s(3);", "println(\"{s.mapped(1)}\");"] ["13"],
    case "generic" ["struct Box1<T> { int open; private T pin; }", "impl<T> Box1<T> { T get() { return self.pin; } void put(T v) { self.pin = v; } }"] ["Box1<string> b;", "b.put(\"x\");", "Box1<int> c;", "c.put(4);", "println(\"{b.get()} {c.get()}\");"] ["x 4"],
    case "equal" ["struct Lock with Eq { int open; private int pin; }", "impl Lock { void put(int n) { self.pin = n; } }"] ["Lock a;", "Lock b;", "a.open = 1;", "b.open = 1;", "a.put(3);", "b.put(3);", "println(\"{a == b}\");", "b.put(4);", "println(\"{a == b}\");"] ["true", "false"],
    case "debug" ["struct Key with Debug { int open; private int pin; }", "impl Key { void put(int n) { self.pin = n; } }"] ["Key a;", "a.open = 1;", "a.put(3);", "println(\"{a.debug()}\");"] ["Key { open: 1, pin: 3 }"],
    case "copy" safe ["Safe s(3);", "Safe t = s;", "s.open = 8;", "println(\"{t.open} {t.get()} {s.open} {s.get()}\");"] ["3 6 8 6"] ]

/-- 修飾子の書き方と、名前を省いた書き込みの誤り -/
def defaultRejects : List ExecCase := [
  { name := "reject_default_two", decls := ["struct Twice { default int a; default int b; }"], body := ["Twice t;", "t.a = 1;", "println(\"{t.a}\");"], expect := [], ending := .reject ["error: "] },
  rejected "default_wrong_write" int.base ["Wrap_int w = make_int(1, 5);", "w = \"text\";", "println(\"{w.value}\");"],
  rejected "default_wrong_read" int.base ["Wrap_int w = make_int(1, 5);", "string x = w;", "println(\"{x}\");"],
  rejected "default_missing_write" ["struct Bare { int before; int value; }"] ["Bare w = Bare{before: 1, value: 5};", "w = 20;", "println(\"{w.value}\");"],
  rejected "default_missing_read" ["struct Bare { int before; int value; }"] ["Bare w = Bare{before: 1, value: 5};", "int x = w;", "println(\"{x}\");"],
  rejected "default_other_struct" (int.base ++ ["struct Point2 { int x; int y; }"]) ["Wrap_int w = make_int(1, 5);", "Point2 p = w;", "println(\"{p.x}\");"],
  rejected "default_const_variable" int.base ["const Wrap_int w = make_int(1, 5);", "w = 20;", "println(\"{w.value}\");"],
  rejected "default_private_write" ["struct Vault { int open; private default int pin; }", "impl Vault { int get() { return self.pin; } }"] ["Vault v;", "v = 20;", "println(\"{v.get()}\");"],
  rejected "default_private_read" ["struct Vault { int open; private default int pin; }", "impl Vault { void put(int n) { self.pin = n; } }"] ["Vault v;", "v.put(6);", "int x = v;", "println(\"{x}\");"] ]

/-- `private` の `default` のメンバは、`impl` の中では、名前を省いて使える -/
def privateDefaultCase : ExecCase :=
  { name := "accept_private_default", decls := ["struct Vault { int open; private default int pin; }", "impl Vault { void put(int n) { self = n; } int get() { int x = self; return x; } }"]
    body := ["Vault v;", "v.open = 1;", "v.put(6);", "println(\"{v.open} {v.get()}\");"], expect := [.exact "1 6" "`impl` の中での、名前を省いた読み書き"] }

def privateCases : List ExecCase := privateRejects ++ privateAccepts ++ defaultRejects ++ [privateDefaultCase]

end CmVerify.Items.Cm.Mem12
