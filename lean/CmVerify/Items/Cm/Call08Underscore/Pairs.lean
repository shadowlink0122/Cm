import CmVerify.Items.Cm.Call08Underscore.Roles

/-!
# CM-CALL-08 の、`_` の有無だけが違う2つの名前

- `pair_<役割>_<場所>`: `Name` と `Name_`（`tail`）、`Name` と `_Name`（`head`）、`Name_` と `_Name`（`swap`）を、同じ役割で宣言して、別々のものになること
- `join_<組>`: 2つの名前をつないだ文字列が同じになる組（型 `Red` とインターフェース `Fox_Animal`、型 `Red_Fox` とインターフェース `Animal` など）
- `operator_<名前>`: 演算子の実装に付く名前（`op_eq` など）と同じ名前の、静的メソッドとふつうのメソッド
-/

namespace CmVerify.Items.Cm.Call08Underscore

/-- 2つの名前 `a`、`b` の役割（`t` は、ほかの宣言の名前に足す字） -/
structure Pair where
  name : String
  decls : (a b t : String) → List String := fun _ _ _ => []
  body : (a b t : String) → List String
  out : List String
  /-- 名前の照合の順によって結果が変わりうる役割（8組の名前を1つの検査にまとめ、どの順でも誤りを見つける） -/
  many : Bool := false
  deriving Inhabited

def part (t : String) : List String := [s!"struct Part{t} \{ int x; }"]

def pairs : List Pair := [
  { name := "struct", decls := fun a b _ => [s!"struct {a} \{ int v; }", s!"struct {b} \{ int v; long w; }", s!"impl {a} \{ int get() \{ return self.v; } }", s!"impl {b} \{ int get() \{ return self.v * 10; } }"]
    body := fun a b _ => [s!"{a} x = {a}\{v: 1};", s!"{b} y = {b}\{v: 2, w: 3};", say "{x.get()} {y.get()} {y.w}"], out := ["1 20 3"] },
  { name := "struct_destructor", decls := fun a b _ => [s!"struct {a} \{ int v; }", s!"struct {b} \{ int v; }", s!"impl {a} \{ ~self() \{ {say "first {self.v}"} } }", s!"impl {b} \{ ~self() \{ {say "second {self.v}"} } }"]
    body := fun a b _ => ["{", s!"    {a} x = {a}\{v: 1};", "    " ++ say "{x.v}", "}", "{", s!"    {b} y = {b}\{v: 2};", "    " ++ say "{y.v}", "}"], out := ["1", "first 1", "2", "second 2"] },
  { name := "generic_struct", decls := fun a b _ => [s!"struct {a}<T> \{ T v; }", s!"struct {b}<T> \{ T v; T w; }", s!"impl<T> {a}<T> \{ T get() \{ return self.v; } }", s!"impl<T> {b}<T> \{ T get() \{ return self.w; } }"]
    body := fun a b _ => [s!"{a}<int> x = {a}<int>\{v: 1};", s!"{b}<int> y = {b}<int>\{v: 2, w: 3};", say "{x.get()} {y.get()}"], out := ["1 3"], many := true },
  { name := "interface", decls := fun a b t => [s!"interface {a} \{ int id(); }", s!"interface {b} \{ int id(); }"] ++ part t ++ [s!"struct Other{t} \{ int x; }", s!"impl Part{t} for {a} \{ int id() \{ return self.x; } }", s!"impl Other{t} for {b} \{ int id() \{ return self.x * 10; } }"]
    body := fun a b t => [s!"Part{t} p = Part{t}\{x: 1};", s!"Other{t} q = Other{t}\{x: 2};", s!"{a} x = p;", s!"{b} y = q;", say "{x.id()} {y.id()}"], out := ["1 20"] },
  { name := "interface_method", decls := fun a b t => [s!"interface Show{t} \{ int {a}(); int {b}(); }"] ++ part t ++ [s!"impl Part{t} for Show{t} \{ int {a}() \{ return self.x; } int {b}() \{ return self.x * 10; } }"]
    body := fun a b t => [s!"Part{t} p = Part{t}\{x: 3};", s!"Show{t} s = p;", say ("{s." ++ a ++ "()} {s." ++ b ++ "()} {p." ++ a ++ "()} {p." ++ b ++ "()}")], out := ["3 30 3 30"] },
  { name := "method", decls := fun a b t => part t ++ [s!"impl Part{t} \{ int {a}() \{ return self.x; } int {b}() \{ return self.x * 10; } }"], body := fun a b t => [s!"Part{t} p = Part{t}\{x: 3};", say ("{p." ++ a ++ "()} {p." ++ b ++ "()}")], out := ["3 30"] },
  { name := "method_static", decls := fun a b t => part t ++ [s!"impl Part{t} \{ static int {a}() \{ return 1; } static int {b}() \{ return 2; } }"], body := fun a b t => [say ("{Part" ++ t ++ "::" ++ a ++ "()} {Part" ++ t ++ "::" ++ b ++ "()}")], out := ["1 2"] },
  { name := "method_generic", decls := fun a b t => [s!"struct Box{t}<T> \{ T v; T w; }", s!"impl<T> Box{t}<T> \{ T {a}() \{ return self.v; } T {b}() \{ return self.w; } }"]
    body := fun a b t => [s!"Box{t}<int> x = Box{t}<int>\{v: 1, w: 2};", say ("{x." ++ a ++ "()} {x." ++ b ++ "()}")], out := ["1 2"], many := true },
  { name := "method_generic_reverse", decls := fun a b t => [s!"struct Box{t}<T> \{ T v; T w; }", s!"impl<T> Box{t}<T> \{ T {b}() \{ return self.w; } T {a}() \{ return self.v; } }"]
    body := fun a b t => [s!"Box{t}<int> x = Box{t}<int>\{v: 1, w: 2};", say ("{x." ++ b ++ "()} {x." ++ a ++ "()}")], out := ["2 1"], many := true },
  { name := "method_bound", decls := fun a b t => [s!"interface Show{t} \{ int {a}(); int {b}(); }"] ++ part t ++ [s!"impl Part{t} for Show{t} \{ int {a}() \{ return self.x; } int {b}() \{ return self.x * 10; } }", s!"<T: Show{t}> int ask{t}(T p) \{ return p.{a}() * 100 + p.{b}(); }"]
    body := fun _ _ t => [s!"Part{t} p = Part{t}\{x: 3};", say ("{ask" ++ t ++ "(p)}")], out := ["330"] },
  { name := "function", decls := fun a b _ => [s!"int {a}(int x) \{ return x + 1; }", s!"int {b}(int x) \{ return x + 2; }"], body := fun a b _ => [say ("{" ++ a ++ "(5)} {" ++ b ++ "(5)}")], out := ["6 7"] },
  { name := "function_generic", decls := fun a b _ => [s!"<T> T {a}(T x, T y) \{ return x; }", s!"<T> T {b}(T x, T y) \{ return y; }"], body := fun a b _ => [say ("{" ++ a ++ "(5, 6)} {" ++ b ++ "(5, 6)} {" ++ a ++ "(1.5, 2.5)} {" ++ b ++ "(1.5, 2.5)}")], out := ["5 6 1.5 2.5"] },
  { name := "function_overlap", decls := fun a b t => [s!"int {a}(int x) \{ return x + 1; }", s!"int {b} = 9;", s!"int use{t}() \{ return {a}({b}); }"], body := fun _ b t => [say ("{use" ++ t ++ "()} {" ++ b ++ "}")], out := ["10 9"] },
  { name := "field", decls := fun a b t => [s!"struct Box{t} \{ int {a}; int {b}; }"], body := fun a b t => [s!"Box{t} x = Box{t}\{{b}: 2, {a}: 1};", s!"x.{b} = x.{b} + 5;", say ("{x." ++ a ++ "} {x." ++ b ++ "}")], out := ["1 7"] },
  { name := "local", body := fun a b _ => [s!"int {a} = 1;", s!"int {b} = 2;", s!"{b} = {b} + {a};", say ("{" ++ a ++ "} {" ++ b ++ "}")], out := ["1 3"] },
  { name := "global", decls := fun a b _ => [s!"int {a} = 1;", s!"int {b} = 2;"], body := fun a b _ => [s!"{b} = {b} + {a};", say ("{" ++ a ++ "} {" ++ b ++ "}")], out := ["1 3"] },
  { name := "static_local", decls := fun a b t => [s!"int next{t}() \{ static int {a} = 1; static int {b} = 10; {a}++; {b} = {b} + 10; return {a} + {b}; }"], body := fun _ _ t => [s!"next{t}();", say ("{next" ++ t ++ "()}")], out := ["33"] },
  { name := "argument", decls := fun a b t => [s!"int join{t}(int {a}, int {b}) \{ return {a} * 10 + {b}; }"], body := fun _ _ t => [say ("{join" ++ t ++ "(3, 4)}")], out := ["34"] },
  { name := "capture", body := fun a b _ => [s!"int {a} = 1;", s!"int {b} = 20;", s!"auto f = (int x) => x + {a} + {b};", say "{f(100)}"], out := ["121"] },
  { name := "parameter", decls := fun a b t => [s!"<{a}, {b}> {b} second{t}({a} x, {b} y) \{ return y; }"], body := fun _ _ t => [say ("{second" ++ t ++ "(5, 1.5)} {second" ++ t ++ "(1.5, 5)}")], out := ["1.5 5"] },
  { name := "parameter_struct", decls := fun a b t => [s!"struct Duo{t}<{a}, {b}> \{ {a} first; {b} second; }", s!"impl<{a}, {b}> Duo{t}<{a}, {b}> \{ {b} last() \{ return self.second; } }"], body := fun _ _ t => [s!"Duo{t}<int, string> d = Duo{t}<int, string>\{first: 5, second: \"x\"};", say "{d.first} {d.last()}"], out := ["5 x"] },
  { name := "enum", decls := fun a b _ => [s!"enum {a} \{ Red, Blue }", s!"enum {b} \{ Green, Gold, Blue }"], body := fun a b _ => [s!"{a} x = {a}::Blue;", s!"{b} y = {b}::Blue;", say "{x as int} {y as int}"], out := ["1 2"] },
  { name := "variant", decls := fun a b t => [s!"enum Hue{t} \{ {a}(int), {b}(int) }"], body := fun a b t => [s!"Hue{t} c = Hue{t}::{b}(8);", "match (c) {", s!"    Hue{t}::{a}(v) => \{ " ++ say "first {v}" ++ " }", s!"    Hue{t}::{b}(v) => \{ " ++ say "second {v}" ++ " }", "}"], out := ["second 8"] },
  { name := "alias", decls := fun a b _ => [s!"typedef {a} = int;", s!"typedef {b} = long;"], body := fun a b _ => [s!"{a} x = 5;", s!"{b} y = 6;", say "{sizeof(x)} {sizeof(y)}"], out := ["4 8"] },
  { name := "namespace", decls := fun a b _ => [s!"namespace {a} \{ int near() \{ return 1; } }", s!"namespace {b} \{ int near() \{ return 2; } }"], body := fun a b _ => [say ("{" ++ a ++ "::near()} {" ++ b ++ "::near()}")], out := ["1 2"] } ]

def pairShapes : List (String × (String → String × String)) := [("tail", fun n => (n, n ++ "_")), ("head", fun n => (n, "_" ++ n)), ("swap", fun n => (n ++ "_", "_" ++ n))]

def words : List String := ["Twin", "Row", "Bag", "Key", "Node", "Leaf", "Cell", "Word"]

def pairCases : List ExecCase := pairs.zipIdx.flatMap fun (p, i) => pairShapes.zipIdx.map fun ((s, f), j) =>
  let k := i * pairShapes.length + j
  let names := (if p.many then words else ["Twin"]).map fun w => (f s!"{w}{k}", s!"{k}{w}")
  { name := s!"pair_{p.name}_{s}", decls := names.flatMap fun ((a, b), t) => p.decls a b t
    body := names.flatMap fun ((a, b), t) => if p.many then ["{"] ++ (p.body a b t).map ("    " ++ ·) ++ ["}"] else p.body a b t
    expect := names.flatMap fun ((a, b), _) => p.out.map fun l => .exact l s!"`{a}` と `{b}` は、別の名前である" }

/-! ## つないだ文字列が同じになる組 -/

/-- 名前の途中で区切る場所だけが違う2つの組（`x` と `y` の間に `mid` を置いた名前を、2通りに分ける）。`same` が真なら、つないだ文字列が同じになる -/
def joinCase (name : String) (decls body out : List String) : ExecCase := { name := s!"join_{name}", decls, body, expect := out.map fun l => .exact l "つないだ文字列が同じになっても、別のものになる" }

/-- 型とインターフェースの組ごとに、別の実装を呼ぶ -/
def tableCase (tag : String) (t1 i1 t2 i2 : String) : ExecCase :=
  joinCase s!"table_{tag}" [s!"interface {i1} \{ int id(); }", s!"interface {i2} \{ int id(); }", s!"struct {t1} \{ int x; }", s!"struct {t2} \{ int x; }", s!"impl {t1} for {i1} \{ int id() \{ return self.x; } }", s!"impl {t2} for {i2} \{ int id() \{ return self.x * 10; } }"]
    [s!"{t1} p = {t1}\{x: 1};", s!"{t2} q = {t2}\{x: 2};", s!"{i1} x = p;", s!"{i2} y = q;", say "{x.id()} {y.id()}"] ["1 20"]

/-- 型引数の組ごとに、別の特殊化を呼ぶ（2つの関数の、全ての型引数の組を呼ぶ） -/
def specialCase (tag : String) (fs ts us : List String) : ExecCase :=
  let all := ts ++ us
  joinCase s!"special_{tag}" ([s!"interface Code{tag} \{ int code(); }"] ++ (all.zipIdx.flatMap fun (t, i) => [s!"struct {t} \{ int x; }", s!"impl {t} for Code{tag} \{ int code() \{ return {i + 1}; } }"]) ++
      fs.zipIdx.map fun (f, i) => s!"<T: Code{tag}, U: Code{tag}> int {f}(T a, U b) \{ return {i + 1} * 100 + a.code() * 10 + b.code(); }")
    ((all.zipIdx.map fun (t, i) => s!"{t} v{i} = {t}\{x: 0};") ++ [say (" ".intercalate (fs.flatMap fun f => (List.range ts.length).flatMap fun i => (List.range us.length).map fun j => s!"\{{f}(v{i}, v{ts.length + j})}"))])
    [" ".intercalate ((List.range fs.length).flatMap fun k => (List.range ts.length).flatMap fun i => (List.range us.length).map fun j => toString ((k + 1) * 100 + (i + 1) * 10 + (ts.length + j + 1)))]

def joinCases : List ExecCase := [
  tableCase "middle" "Red1" "Fox1_Animal" "Red1_Fox1" "Animal", tableCase "tail" "Red2_" "Animal2" "Red2" "_Animal2", tableCase "long" "Red3" "Fox_Big_Animal3" "Red3_Fox_Big" "Animal3", tableCase "apart" "Red4" "Animal4" "Red4_Fox" "Animal4b",
  specialCase "Tail" ["ids1"] ["Node1", "Node1_"] ["Leaf1", "_Leaf1"], specialCase "Name" ["pick2", "pick2_"] ["Node2", "_Node2"] ["Leaf2"], specialCase "Middle" ["ids3"] ["A3", "A3_B3"] ["B3_C3", "C3"], specialCase "Plain" ["ids4", "ids5"] ["Node4", "Tree4"] ["Leaf4", "Root4"],
  joinCase "method_split" ["struct Pt5 { int x; }", "struct Pt5_a { int x; }", "impl Pt5 { int a_b() { return self.x; } }", "impl Pt5_a { int b() { return self.x * 10; } }"] ["Pt5 p = Pt5{x: 1};", "Pt5_a q = Pt5_a{x: 2};", say "{p.a_b()} {q.b()}"] ["1 20"],
  joinCase "static_split" ["struct Pt6 { int x; }", "struct Pt6_a { int x; }", "impl Pt6 { static int a_b() { return 1; } }", "impl Pt6_a { static int b() { return 2; } }"] [say "{Pt6::a_b()} {Pt6_a::b()}"] ["1 2"],
  joinCase "method_function" ["struct Pt7 { int x; }", "impl Pt7 { int get() { return self.x; } static int make() { return 3; } }", "int Pt7_get(Pt7 p) { return p.x * 10; }", "int Pt7_make() { return 4; }"] ["Pt7 p = Pt7{x: 1};", say "{p.get()} {Pt7_get(p)} {Pt7::make()} {Pt7_make()}"] ["1 10 3 4"],
  joinCase "namespace_split" ["namespace left8 { int a_b() { return 1; } }", "namespace left8_a { int b() { return 2; } }", "int left8_a_b() { return 3; }"] [say "{left8::a_b()} {left8_a::b()} {left8_a_b()}"] ["1 2 3"],
  joinCase "enum_split" ["enum Hue9 { Red_Blue, Gold }", "enum Hue9_Red { Green, Blue }"] ["Hue9 a = Hue9::Red_Blue;", "Hue9_Red b = Hue9_Red::Blue;", say "{a as int} {b as int}"] ["0 1"],
  joinCase "generic_struct_split" ["struct Duo10<T, U> { T a; U b; }", "struct Node10 { int x; }", "struct Node10_ { int x; int y; }", "struct Leaf10 { int z; }", "struct _Leaf10 { int z; int w; }"]
    ["Duo10<Node10_, Leaf10> p = Duo10<Node10_, Leaf10>{a: Node10_{x: 1, y: 2}, b: Leaf10{z: 3}};", "Duo10<Node10, _Leaf10> q = Duo10<Node10, _Leaf10>{a: Node10{x: 4}, b: _Leaf10{z: 5, w: 6}};", say "{p.a.x} {p.a.y} {p.b.z} {q.a.x} {q.b.z} {q.b.w}"] ["1 2 3 4 5 6"],
  joinCase "generic_name_type" ["struct Cell11<T> { T v; }", "struct Cell11_int { int v; }", "impl<T> Cell11<T> { T get() { return self.v; } }", "impl Cell11_int { int get() { return self.v * 10; } }"] ["Cell11<int> p = Cell11<int>{v: 1};", "Cell11_int q = Cell11_int{v: 2};", say "{p.get()} {q.get()}"] ["1 20"],
  joinCase "field_global" ["struct Box12 { int v; }", "Box12 cell12 = Box12{v: 1};", "int cell12_v = 2;", "int cell12_ = 3;"] ["cell12.v = cell12.v + 10;", say "{cell12.v} {cell12_v} {cell12_}"] ["11 2 3"] ]

/-! ## 演算子の実装の名前 -/

/-- 演算子と、実装に付く名前、`5` と `3` の結果 -/
def operators : List (String × String × String) := [("op_add", "+", "8"), ("op_sub", "-", "2"), ("op_mul", "*", "15"), ("op_div", "/", "1"), ("op_mod", "%", "2"), ("op_eq", "==", "false"), ("op_ne", "!=", "true"), ("op_lt", "<", "false"), ("op_gt", ">", "true"), ("op_le", "<=", "false"), ("op_ge", ">=", "true")]

def interfaceOf (op : String) : String := match op with
  | "+" => "Add" | "-" => "Sub" | "*" => "Mul" | "/" => "Div" | "%" => "Mod" | "==" | "!=" => "Eq" | _ => "Ord"

/-- その演算子を使うために書く実装（`==` は `!=` に、`<` は残りの3つの順序の比較に使われる） -/
def implOf (ty op : String) : String :=
  let write := if op == "!=" then "==" else if [">", "<=", ">="].contains op then "<" else op
  let arith := ["+", "-", "*", "/", "%"].contains op
  s!"impl {ty} for {interfaceOf op} \{ operator {if arith then ty else "bool"} {write}({ty} o) \{ return {if arith then s!"{ty}\{v: self.v {write} o.v}" else s!"self.v {write} o.v"}; } }"

def operatorCases : List ExecCase := operators.zipIdx.flatMap fun ((n, op, r), i) =>
  let arith := ["+", "-", "*", "/", "%"].contains op
  let use := fun (ty : String) => [s!"{ty} a = {ty}\{v: 5};", s!"{ty} b = {ty}\{v: 3};"] ++ if arith then [s!"{ty} c = a {op} b;"] else [s!"bool c = a {op} b;"]
  let shown := if arith then "{c.v}" else "{c}"
  [ { name := s!"operator_static_{n}", decls := [s!"struct Coin{i}s \{ int v; }", implOf s!"Coin{i}s" op, s!"impl Coin{i}s \{ static int {n}(int x, int y) \{ return x * 100 + y; } }"]
      body := use s!"Coin{i}s" ++ [say (shown ++ " {Coin" ++ toString i ++ "s::" ++ n ++ "(7, 8)}")], expect := [.exact s!"{r} 708" s!"静的メソッド `{n}` と、演算子 `{op}` は、別のものである"] },
    { name := s!"operator_method_{n}", decls := [s!"struct Coin{i}m \{ int v; }", implOf s!"Coin{i}m" op, s!"impl Coin{i}m \{ int {n}(int x) \{ return self.v * 100 + x; } }"]
      body := use s!"Coin{i}m" ++ [say (shown ++ " {a." ++ n ++ "(7)}")], expect := [.exact s!"{r} 507" s!"メソッド `{n}` と、演算子 `{op}` は、別のものである"] } ]

end CmVerify.Items.Cm.Call08Underscore
