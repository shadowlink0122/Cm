import CmVerify.Items.Cm.Call05.Shapes

/-!
# CM-CALL-05 の、コンパイルエラーになる形の検査

`docs/design/CANONICAL_SPEC.md` の10.21節と、`docs/tutorials/ja/advanced/lambda.md` がコンパイルエラーになると書いている形を確かめる。

- 文面が変数や関数の名前を含むものは、違う名前の違反を1つのプログラムに並べて、全ての文面を照合する
- 文面が名前を含まないものは、1つのプログラムに違反を1つだけ置く
- チュートリアルが文面を書いていないものは、エラーの診断が型検査で出ることだけを照合する

同じ形をキャプチャしないラムダで書いたものは、`accept_` の検査が確かめる。
-/

namespace CmVerify.Items.Cm.Call05

/-- キャプチャした変数への代入の文面 -/
def assignText (x : String) : String := s!"Cannot assign to captured variable '{x}' inside a closure"

/-- 引数渡しの文面 -/
def passText (n : Nat) (f : String) : String := s!"Cannot pass a capturing closure to function parameter {n} of '{f}'"

/-- 書き込みの文を1つずつ別のラムダに入れて、全ての文面を照合する検査 -/
def assignReject (name : String) (decls vars : List String) (writes : List (String × String)) : ExecCase :=
  reject ("reject_assign_" ++ name) (writes.map (assignText ·.1))
    (vars ++ writes.zipIdx.map fun ((_, w), i) => s!"const void*() f{i} = () => \{ {w} };") decls

/-- キャプチャした変数への書き込み -/
def assignRejects : List ExecCase := [
  assignReject "forms" [] ((List.range 12).map fun i => s!"int v{i} = {i + 1};")
    [("v0", "v0 = 5;"), ("v1", "v1 += 5;"), ("v2", "v2 -= 5;"), ("v3", "v3 *= 5;"), ("v4", "v4 /= 5;"), ("v5", "v5 %= 5;"), ("v6", "v6 <<= 1;"), ("v7", "v7 |= 8;"),
      ("v8", "v8++;"), ("v9", "++v9;"), ("v10", "v10--;"), ("v11", "--v11;")],
  assignReject "places" [spot, "struct Frame { Spot at; int[3] ns; }"]
    ["Spot p = Spot{x: 1, y: 2};", "Frame q = Frame{at: Spot{x: 1, y: 2}, ns: [1, 2, 3]};", "Frame r = Frame{at: Spot{x: 1, y: 2}, ns: [1, 2, 3]};", "int[3] a = [1, 2, 3];", "int[] s = [1, 2, 3];", "Spot[2] ps = [Spot{x: 1, y: 2}, Spot{x: 3, y: 4}];",
      "Spot u = Spot{x: 1, y: 2};", "int[3] b = [1, 2, 3];"]
    [("p", "p.x = 5;"), ("q", "q.at.y = 5;"), ("r", "r.ns[1] = 5;"), ("a", "a[1] = 5;"), ("s", "s[1] = 5;"), ("ps", "ps[1].x = 5;"), ("u", "u.x++;"), ("b", "b[0] += 5;")],
  assignReject "kinds" [spot, "enum Hue { Red = 1, Blue = 2 }"]
    ["string s = \"a\";", "double d = 1.5;", "bool b = true;", "char c = 'a';", "long g = 1;", "Spot p = Spot{x: 1, y: 2};", "Hue h = Hue::Red;", "int n = 1;", "int* q = &n;"]
    [("s", "s = \"b\";"), ("d", "d = 2.5;"), ("b", "b = false;"), ("c", "c = 'b';"), ("g", "g = 2;"), ("p", "p = Spot{x: 3, y: 4};"), ("h", "h = Hue::Blue;"), ("q", "q = q + 1;")],
  -- 警告はコンパイルを止めないので、別のエラーと同じプログラムで文面を照合する
  reject "reject_destructor_warning" ["implicit copy of 'Res' which has a destructor", assignText "n"]
    ["Res r = Res{id: 1};", "int n = 1;", "const int*() f = () => r.id + 100;", "const void*() h = () => { n = 2; };", "println(\"{f()}\");"] ["struct Res { int id; }", "impl Res { ~self() { println(\"dtor {self.id}\"); } }"],
  reject "reject_move" ["Cannot move captured variable 'n' inside a closure", "Cannot move captured variable 's' inside a closure", "Cannot move captured variable 'p' inside a closure"]
    ["int n = 3;", "string s = \"a\";", "Spot p = Spot{x: 1, y: 2};", "const int*() f1 = () => { int m = move n; return m; };", "const string*() f2 = () => { string m = move s; return m; };", "const int*() f3 = () => { Spot m = move p; return m.x; };"] [spot]]

/-- 戻り値の文面 -/
def returnText : String := "Cannot return a capturing closure"
/-- 三項演算子と `match` 式の文面 -/
def branchText : String := "Cannot use a capturing closure as a branch of a conditional or match expression"

/-- キャプチャ付きクロージャ `f` を、`body` の中で持ち出す検査 -/
def escapeReject (name : String) (diags body : List String) (decls : List String := []) : ExecCase :=
  reject ("reject_" ++ name) diags (["int k = 5;", "int*(int) f = (int x) => x + k;"] ++ body) decls

/-- 戻り値の検査（`body` は、`n` を仮引数に持つ関数の本体） -/
def returnReject (name : String) (body : List String) : ExecCase :=
  reject ("reject_return_" ++ name) [returnText] ["int*(int) f = fn_make(1);", "println(\"{f(1)}\");"] [fn "int*(int) fn_make(int n)" body]

/-- 関数の仮引数にクロージャを受け取る、構造体とその操作 -/
def tool : List String := ["struct Tool { int k; }", "\n".intercalate ["impl Tool {", "    self(int*(int) way) { self.k = way(2); }", "    int take(int*(int) way) { return way(self.k); }",
  "    static int run(int*(int) way) { return way(2); }", "    static int run_after(int v, int*(int) way) { return way(v); }", "}"]]

/-- 持ち出しの検査 -/
def escapeRejects : List ExecCase := [
  returnReject "direct" ["return (int x) => { return x + n; };"],
  returnReject "variable" ["int*(int) g = (int x) => x + n;", "return g;"],
  returnReject "address" ["int*(int) g = (int x) => x + n;", "return &g;"],
  returnReject "moved" ["int*(int) g = (int x) => x + n;", "int*(int) h = move g;", "return h;"],
  returnReject "copied" ["const int*(int) g = (int x) => x + n;", "auto h = g;", "auto m = h;", "return m;"],
  reject "reject_return_expression_body" [returnText] ["int n = 1;", "const Way*() mk = () => (int x) => x + n;", "Way g = mk();", "println(\"{g(1)}\");"] ["typedef Way = int*(int);"],
  reject "reject_return_method" [returnText] ["Maker m = Maker{k: 4};", "int*(int) f = m.make();", "println(\"{f(1)}\");"] ["struct Maker { int k; }", "impl Maker { int*(int) make() { return (int x) => x + self.k; } }"],
  -- 関数への引数渡し（呼び出し先の名前を変えて、1つのプログラムに並べる）
  escapeReject "pass_functions" [passText 1 "fn_pass_variable", passText 1 "fn_pass_lambda", passText 1 "fn_pass_address", passText 1 "fn_pass_moved", passText 2 "fn_pass_second"]
    ["int a = fn_pass_variable(f, 1);", "int b = fn_pass_lambda((int x) => x - k, 1);", "int c = fn_pass_address(&f, 1);", "int d = fn_pass_second(1, f);", "int e = fn_pass_moved(move f, 1);", "println(\"{a} {b} {c} {d} {e}\");"]
    ((["variable", "lambda", "address", "moved"].map fun n => fn s!"int fn_pass_{n}(int*(int) way, int v)" ["return way(v);"]) ++ [fn "int fn_pass_second(int v, int*(int) way)" ["return way(v);"]]),
  escapeReject "pass_generic" anyDiag ["println(\"{fn_pass_generic(f, 1)}\");"] [fn "<T> T fn_pass_generic(T*(T) way, T v)" ["return way(v);"]],
  escapeReject "pass_method" anyDiag ["Tool m = Tool{k: 1};", "println(\"{m.take(f)}\");"] tool,
  escapeReject "pass_arrow_method" anyDiag ["Tool m = Tool{k: 1};", "Tool* p = &m;", "println(\"{p->take(f)}\");"] tool,
  escapeReject "pass_constructor" anyDiag ["Tool m(f);", "println(\"{m.k}\");"] tool,
  escapeReject "pass_interface" anyDiag ["Plug m = Plug{k: 2};", "Takes i = m;", "println(\"{i.take(f)}\");"] ["interface Takes { int take(int*(int) way); }", "struct Plug { int k; }", "impl Plug for Takes { int take(int*(int) way) { return way(self.k); } }"],
  escapeReject "pass_generic_method" anyDiag ["Bin<int> b = Bin<int>{v: 3};", "println(\"{b.apply(f)}\");"] ["struct Bin<T> { T v; }", "impl<T> Bin<T> { T apply(T*(T) way) { return way(self.v); } }"],
  -- 格納
  escapeReject "store_field" anyDiag ["Slotted h = Slotted{cb: (int x) => x, z: 1};", "h.cb = f;", "println(\"{(h.cb)(1)}\");"] ["struct Slotted { int*(int) cb; int z; }"],
  escapeReject "store_struct_literal" anyDiag ["Slotted h = Slotted{cb: f, z: 1};", "println(\"{(h.cb)(1)}\");"] ["struct Slotted { int*(int) cb; int z; }"],
  escapeReject "store_element" anyDiag ["Way[2] fs = [(int x) => x, (int x) => x];", "fs[0] = f;", "Way g = fs[0];", "println(\"{g(1)}\");"] ["typedef Way = int*(int);"],
  escapeReject "store_array_literal" anyDiag ["Way[2] fs = [f, f];", "Way g = fs[0];", "println(\"{g(1)}\");"] ["typedef Way = int*(int);"],
  escapeReject "store_slice_literal" anyDiag ["Way[] fs = [f];", "println(\"{fs.len()}\");"] ["typedef Way = int*(int);"],
  escapeReject "store_push" anyDiag ["int*(int)[] fs = [];", "fs.push(f);", "println(\"{fs.len()}\");"],
  escapeReject "store_enum_payload" anyDiag ["Job e = Job::Work(f);", "println(\"made\");"] ["enum Job { Work(int*(int)), Rest }"],
  escapeReject "static_variable" anyDiag ["static int*(int) kept = (int x) => x + k;", "println(\"{kept(1)}\");"],
  escapeReject "assign_declared" anyDiag ["int*(int) g = (int x) => x;", "g = (int x) => x * k;", "println(\"{g(1)}\");"],
  escapeReject "assign_global" anyDiag ["g_slot = f;", "println(\"{g_slot(1)}\");"] ["typedef Way = int*(int);", "Way g_slot = (int x) => x;"],
  escapeReject "assign_namespace" anyDiag ["ns_slot::slot = f;", "Way g = ns_slot::slot;", "println(\"{g(1)}\");"] ["typedef Way = int*(int);", "\n".intercalate (braces "namespace ns_slot" ["Way slot = (int x) => x;"])],
  escapeReject "assign_static" anyDiag ["static int*(int) kept = (int x) => x;", "kept = f;", "println(\"{kept(1)}\");"],
  escapeReject "rebind_function" ["Cannot reassign variable 'f' that holds a capturing closure"] ["f = fn_twice;", "println(\"{f(1)}\");"] [fn "int fn_twice(int v)" ["return v * 2;"]],
  -- 分岐の値とキャスト
  escapeReject "branch_ternary" [branchText] ["bool c = k > 3;", "int*(int) g = c ? f : (int x) => x;", "println(\"{g(1)}\");"],
  escapeReject "branch_called" [branchText] ["bool c = k > 3;", "int b = (c ? f : f)(10);", "println(\"{b}\");"],
  escapeReject "branch_match" [branchText] ["int*(int) g = match (k) { 5 => f, _ => (int x) => x };", "println(\"{g(1)}\");"],
  escapeReject "cast_void" ["Cannot cast a capturing closure to '*void'"] ["void* p = f as void*;", "println(\"{p != null}\");"],
  escapeReject "cast_function" anyDiag ["int*(int) g = f as int*(int);", "println(\"{g(1)}\");"]]

/-- 今の `cm` が診断を出さずに受理してしまう持ち出し方 -/
def leakRejects : List ExecCase :=
  let way := "typedef Way = int*(int);"
  let either := "typedef Either = int*(int) | int;"
  [ escapeReject "leak_static_method" anyDiag ["println(\"{Tool::run(f)}\");"] tool,
    escapeReject "leak_static_method_lambda" anyDiag ["println(\"{Tool::run((int x) => x * k)}\");"] tool,
    escapeReject "leak_static_method_second" anyDiag ["println(\"{Tool::run_after(3, f)}\");"] tool,
    escapeReject "leak_enum_static_method" anyDiag ["println(\"{Hue::run(f)}\");"] ["enum Hue { Red = 1, Blue = 2 }", "impl Hue { static int run(int*(int) way) { return way(2); } }"],
    escapeReject "leak_generic_static_method" anyDiag ["println(\"{Bin<int>::run(f, 3)}\");"] ["struct Bin<T> { T v; }", "impl<T> Bin<T> { static T run(T*(T) way, T w) { return way(w); } }"],
    escapeReject "leak_constructor_expression" anyDiag ["Tool m = Tool(f);", "println(\"{m.k}\");"] tool,
    escapeReject "leak_alias_parameter" anyDiag ["println(\"{fn_alias_parameter(f)}\");"] [way, fn "int fn_alias_parameter(Way way)" ["return way(1);"]],
    escapeReject "leak_alias_push" anyDiag ["Way[] fs = [];", "fs.push(f);", "println(\"{fs.len()}\");"] [way],
    escapeReject "leak_function_pointer" anyDiag ["const int*(Way) h = fn_pointed;", "println(\"{h(f)}\");"] [way, fn "int fn_pointed(int*(int) way)" ["return way(1);"]],
    escapeReject "leak_option" anyDiag ["Option<Way> o = Option::Some(f);", "Way g = o.unwrap();", "println(\"{g(1)}\");"] [way],
    escapeReject "leak_result" anyDiag ["Result<Way, int> o = Result::Ok(f);", "println(\"{o.is_ok()}\");"] [way],
    escapeReject "leak_union" anyDiag ["Either u = f;", "Way g = u as Way;", "println(\"{g(1)}\");"] [way, either],
    escapeReject "leak_union_argument" anyDiag ["println(\"{fn_union_argument(f)}\");"] [way, either, fn "int fn_union_argument(Either e)" ["Way g = e as Way;", "return g(1);"]],
    escapeReject "leak_union_struct_literal" anyDiag ["Wrap h = Wrap{e: f};", "Way g = h.e as Way;", "println(\"{g(1)}\");"] [way, either, "struct Wrap { Either e; }"],
    escapeReject "leak_union_push" anyDiag ["Either[] es = [];", "es.push(f);", "println(\"{es.len()}\");"] [way, either],
    -- デフォルト引数の値に書いた、ほかの仮引数と `self` を使うラムダ
    reject "reject_leak_default_parameter" anyDiag ["println(\"{fn_default(5)}\");"] [fn "int fn_default(int n, int*(int) way = (int x) => x + n)" ["return way(1);"]],
    reject "reject_leak_default_self" anyDiag ["Tool m = Tool{k: 5};", "println(\"{m.take(1)}\");"]
      ["struct Tool { int k; }", "\n".intercalate (braces "impl Tool" (braces "int take(int v, int*(int) way = (int x) => x + self.k)" ["return way(v);"]))],
    -- フィールドとペイロードの型を、別名か型引数で書いた形
    escapeReject "leak_alias_struct_literal" anyDiag ["Slotted h = Slotted{cb: f, z: 1};", "println(\"{(h.cb)(1)}\");"] [way, "struct Slotted { Way cb; int z; }"],
    escapeReject "leak_generic_struct_literal" anyDiag ["Bin<Way> b = Bin<Way>{v: f};", "Way g = b.v;", "println(\"{g(1)}\");"] [way, "struct Bin<T> { T v; }"],
    escapeReject "leak_alias_enum_payload" anyDiag ["Job e = Job::Work(f);", "println(\"made\");"] [way, "enum Job { Work(Way), Rest }"],
    escapeReject "leak_generic_enum_payload" anyDiag ["Maybe<Way> e = Maybe::Has(f);", "println(\"made\");"] [way, "enum Maybe<T> { Has(T), Gone }"]]

end CmVerify.Items.Cm.Call05
