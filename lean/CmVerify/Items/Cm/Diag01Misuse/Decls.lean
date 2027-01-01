import CmVerify.Items.Cm.Diag01Misuse.Methods

/-!
# CM-DIAG-01 の誤った使い方の検査のうち、宣言

正しい宣言と誤った宣言を対にして、1つのプログラムに1つだけ書く。

- `accept_decl_<形>`: 正しい宣言（使って、値を出力して確かめる）
- `reject_decl_<形>`: 誤った宣言（診断は、誤りのある行を指す。インラインアセンブリのオペランド以外は、宣言を使わなくてもコンパイルエラーになる）
- `undecided_decl_global_itself`: 自分を読むグローバル変数の初期化子（拒否するか、受理するなら、まだ評価していない変数の値を `0` とする）
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen.Lines

structure Decl where
  name : String
  right : String
  /-- 正しい宣言を使って、値を1行に出力する文 -/
  use : List String
  want : String
  /-- 誤った宣言（行に分けて書き、誤りのある行を `!` で始める） -/
  wrong : List String
  /-- 正しい宣言と誤った宣言の両方が要る、ほかの宣言 -/
  before : List String := []
  /-- 誤った宣言を使う文（使わない宣言を調べない診断のため） -/
  call : List String := []

def sizeDecl := "impl Spot { int size() { return self.x; } }"

def sayDecl := "interface Say { int say(); }"

/-- 戻り値 -/
def returnDecls : List Decl :=
  let called := ["println(\"{dd()}\");"]
  let method := ["Spot z = Spot{x: 2};", "println(\"{z.dd()}\");"]
  [ { name := "return_nothing", right := "int dd() { return 1; }", use := called, want := "1", wrong := ["int dd() {", "!return;", "}"] },
    { name := "return_struct", right := "int dd() { return 1; }", use := called, want := "1", wrong := ["int dd() {", "!return Spot{x: 1};", "}"] },
    { name := "return_pointer", right := "int dd(int* q) { return *q; }", use := ["int w = 7;", "println(\"{dd(&w)}\");"], want := "7", wrong := ["int dd(int* q) {", "!return q;", "}"] },
    { name := "return_slice", right := "int dd(int[] a) { return a[0]; }", use := ["println(\"{dd([5, 6])}\");"], want := "5", wrong := ["int dd(int[] a) {", "!return a;", "}"] },
    { name := "return_value", right := "void dd() { println(\"dd\"); return; }", use := ["dd();"], want := "dd", wrong := ["void dd() {", "!return 1;", "}"] },
    { name := "return_method", right := "impl Spot { int dd() { return self.x; } }", use := method, want := "2", wrong := ["impl Spot {", "int dd() {", "!return;", "}", "}"] },
    { name := "return_method_text", right := "impl Spot { int dd() { return self.x; } }", use := method, want := "2", wrong := ["impl Spot {", "int dd() {", "!return \"q\";", "}", "}"] },
    { name := "return_method_value", right := "impl Spot { void dd() { println(\"{self.x}\"); } }", use := ["Spot z = Spot{x: 2};", "z.dd();"], want := "2", wrong := ["impl Spot {", "void dd() {", "!return 1;", "}", "}"] },
    { name := "return_static", right := "impl Spot { static int dd() { return 4; } }", use := ["println(\"{Spot::dd()}\");"], want := "4", wrong := ["impl Spot {", "static int dd() {", "!return \"q\";", "}", "}"] },
    { name := "return_generic", right := "<T> T dd(T a) { return a; }", use := ["println(\"{dd(3)}\");"], want := "3", wrong := ["<T> int dd(T a) {", "!return \"q\";", "}"] },
    { name := "return_operator", right := "impl Spot { operator Spot +(Spot o) { return Spot{x: self.x + o.x}; } }", use := ["Spot z = Spot{x: 2};", "Spot r = z + z;", "println(\"{r.x}\");"], want := "4", wrong := ["impl Spot {", "operator Spot +(Spot o) {", "!return 1;", "}", "}"] },
    { name := "return_constructor", right := "struct Dd { int a; }\nimpl Dd { self(int a) { self.a = a; } }", use := ["Dd r(6);", "println(\"{r.a}\");"], want := "6", wrong := ["struct Dd { int a; }", "impl Dd {", "self(int a) {", "!self.a = a; return 1;", "}", "}"] },
    { name := "return_destructor", right := "struct Dd { int a; }\nimpl Dd { ~self() { println(\"gone\"); } }", use := ["Dd r = Dd{a: 1};"], want := "gone", wrong := ["struct Dd { int a; }", "impl Dd {", "~self() {", "!return 1;", "}", "}"] },
    { name := "return_lambda", right := "int dd() { int*() f = () => { return 1; }; return f(); }", use := called, want := "1", wrong := ["int dd() {", "!int*() f = () => { return; };", "return f();", "}"] } ]

/-- 仮引数と型パラメータ -/
def parameterDecls : List Decl := [
  { name := "default_order", right := "int dd(int a, int b = 1) { return a + b; }", use := ["println(\"{dd(3)}\");"], want := "4", wrong := ["!int dd(int a = 1, int b) { return a + b; }"] },
  { name := "default_order_method", right := "impl Spot { int dd(int a, int b = 1) { return a + b; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.dd(3)}\");"], want := "4", wrong := ["impl Spot {", "!int dd(int a = 1, int b) { return a + b; }", "}"] },
  { name := "parameter_twice", right := "int dd(int a, int b) { return a + b; }", use := ["println(\"{dd(3, 4)}\");"], want := "7", wrong := ["!int dd(int a, int a) { return a; }"] },
  { name := "parameter_twice_method", right := "impl Spot { int dd(int a, int b) { return a + b; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.dd(3, 4)}\");"], want := "7", wrong := ["impl Spot {", "!int dd(int a, int a) { return a; }", "}"] },
  { name := "parameter_untyped", right := "int dd(int a) { return a; }", use := ["println(\"{dd(3)}\");"], want := "3", wrong := ["!int dd(a) { return 1; }"] },
  { name := "parameter_void", right := "int dd(int a) { return a; }", use := ["println(\"{dd(3)}\");"], want := "3", wrong := ["!int dd(void a) { return 1; }"] },
  { name := "operator_index", right := "impl Spot { operator Spot +(Spot o) { return Spot{x: self.x + o.x}; } }", use := ["Spot z = Spot{x: 2};", "Spot r = z + z;", "println(\"{r.x}\");"], want := "4", wrong := ["impl Spot {", "!operator int [](int i) { return 1; }", "}"] },
  { name := "operator_call", right := "impl Spot { operator Spot -(Spot o) { return Spot{x: self.x - o.x}; } }", use := ["Spot z = Spot{x: 2};", "Spot r = z - z;", "println(\"{r.x}\");"], want := "0", wrong := ["impl Spot {", "!operator int ()(int i) { return 1; }", "}"] },
  { name := "operator_name", right := "impl Spot { operator Spot *(Spot o) { return Spot{x: self.x * o.x}; } }", use := ["Spot z = Spot{x: 2};", "Spot r = z * z;", "println(\"{r.x}\");"], want := "4", wrong := ["impl Spot {", "!operator int plus(int i) { return 1; }", "}"] } ]

/-- 名前の重複と、enumの値 -/
def nameDecls : List Decl :=
  let pair := "struct Dd { int a; int b; }"
  let read := ["Dd r = Dd{a: 1, b: 2};", "println(\"{r.a} {r.b}\");"]
  let hue := "enum Dd { A = 1, B = 2 }"
  let chosen := ["Dd r = Dd::B;", "println(\"{r as int}\");"]
  [ { name := "struct_twice", right := pair, use := read, want := "1 2", wrong := ["struct Dd { int a; }", "!struct Dd { int b; }"] },
    { name := "enum_twice", right := hue, use := chosen, want := "2", wrong := ["enum Dd { A }", "!enum Dd { B }"] },
    { name := "struct_enum", right := hue, use := chosen, want := "2", wrong := ["struct Dd { int a; }", "!enum Dd { A }"] },
    { name := "struct_interface", right := sayDecl ++ "\nimpl Spot for Say { int say() { return 3; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.say()}\");"], want := "3", wrong := ["struct Dd { int a; }", "!interface Dd { int id(); }"] },
    { name := "interface_twice", right := sayDecl ++ "\nimpl Spot for Say { int say() { return 3; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.say()}\");"], want := "3", wrong := ["interface Dd { int id(); }", "!interface Dd { int no(); }"] },
    { name := "typedef_twice", right := "typedef Dd = int;", use := ["Dd r = 5;", "println(\"{r}\");"], want := "5", wrong := ["typedef Dd = int;", "!typedef Dd = long;"] },
    { name := "typedef_struct", right := "typedef Dd = int;", use := ["Dd r = 5;", "println(\"{r}\");"], want := "5", wrong := ["struct Dd { int a; }", "!typedef Dd = long;"] },
    { name := "field_twice", right := pair, use := read, want := "1 2", wrong := ["struct Dd {", "int a;", "!int a;", "}"] },
    { name := "field_twice_type", right := pair, use := read, want := "1 2", wrong := ["struct Dd {", "int a;", "!string a;", "}"] },
    { name := "variant_twice", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "A,", "!A", "}"] },
    { name := "variant_twice_payload", right := "enum Dd { A, B(int) }", use := ["Dd r = Dd::B(5);", "match (r) { Dd::B(k) => println(\"{k}\"), _ => println(\"no\"), }"], want := "5", wrong := ["enum Dd {", "A(int),", "!A(string)", "}"] },
    { name := "interface_method_twice", right := "interface Dd { int id(); int no(); }\nimpl Spot for Dd { int id() { return 1; } int no() { return 2; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.id()} {z.no()}\");"], want := "1 2", wrong := ["interface Dd {", "int id();", "!int id();", "}"] },
    { name := "function_twice", right := "int dd() { return 1; }", use := ["println(\"{dd()}\");"], want := "1", wrong := ["int dd() { return 1; }", "!int dd() { return 2; }"] },
    { name := "global_twice", right := "int dd = 1;", use := ["println(\"{dd}\");"], want := "1", wrong := ["int dd = 1;", "!int dd = 2;"] },
    { name := "method_twice", right := "impl Spot { int dd() { return 1; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.dd()}\");"], want := "1", wrong := ["impl Spot {", "int dd() { return 1; }", "!int dd() { return 2; }", "}"] },
    { name := "method_twice_apart", right := "impl Spot { int dd() { return 1; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.dd()}\");"], want := "1", wrong := ["impl Spot { int dd() { return 1; } }", "!impl Spot { int dd() { return 2; } }"] },
    { name := "destructor_twice", right := "struct Dd { int a; }\nimpl Dd { ~self() { println(\"gone\"); } }", use := ["Dd r = Dd{a: 1};"], want := "gone", wrong := ["struct Dd { int a; }", "impl Dd {", "~self() { println(\"a\"); }", "!~self() { println(\"b\"); }", "}"] },
    { name := "value_twice", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "A = 1,", "!B = 1", "}"] },
    { name := "value_twice_next", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "A = 1,", "B = 0,", "!C", "}"] },
    { name := "value_text", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "!A = \"q\"", "}"] },
    { name := "value_double", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "!A = 1.5", "}"] },
    { name := "value_bool", right := hue, use := chosen, want := "2", wrong := ["enum Dd {", "!A = true", "}"] } ]

/-- インターフェースの実装、`self`、文にならない宣言 -/
def shapeDecls : List Decl :=
  let said := ["Spot z = Spot{x: 2};", "println(\"{z.say()}\");"]
  let good := "impl Spot for Say { int say() { return 3; } }"
  let plain := "struct Dd { int a; int b; }"
  let read := ["Dd r = Dd{a: 1, b: 2};", "println(\"{r.a} {r.b}\");"]
  [ { name := "impl_missing", before := [sayDecl], right := good, use := said, want := "3", wrong := ["!impl Spot for Say { }"] },
    { name := "impl_result", before := [sayDecl], right := good, use := said, want := "3", wrong := ["impl Spot for Say {", "!string say() { return \"q\"; }", "}"] },
    { name := "impl_void", before := [sayDecl], right := good, use := said, want := "3", wrong := ["impl Spot for Say {", "!void say() { }", "}"] },
    { name := "impl_more", before := [sayDecl], right := good, use := said, want := "3", wrong := ["impl Spot for Say {", "!int say(int a) { return a; }", "}"] },
    { name := "impl_parameter", right := "interface Ask { int ask(int a); }\nimpl Spot for Ask { int ask(int a) { return a; } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.ask(4)}\");"], want := "4", wrong := ["interface Ask { int ask(int a); }", "impl Spot for Ask {", "!int ask(string a) { return 1; }", "}"] },
    { name := "impl_twice", before := [sayDecl], right := good, use := said, want := "3", wrong := ["impl Spot for Say { int say() { return 1; } }", "!impl Spot for Say { int say() { return 2; } }"] },
    { name := "impl_enum", before := [sayDecl, "enum Hue { Red }"], right := good, use := said, want := "3", wrong := ["!impl Spot for Hue { int say() { return 1; } }"] },
    { name := "impl_struct", before := [sayDecl], right := good, use := said, want := "3", wrong := ["!impl Spot for Spot { int say() { return 1; } }"] },
    { name := "self_function", right := "int dd(Spot z) { return z.x; }", use := ["println(\"{dd(Spot{x: 2})}\");"], want := "2", wrong := ["!int dd() { return self.x; }"] },
    { name := "void_field", right := plain, use := read, want := "1 2", wrong := ["struct Dd {", "int a;", "!void b;", "}"] },
    { name := "void_payload", right := "enum Dd { A, B(int) }", use := ["Dd r = Dd::B(5);", "match (r) { Dd::B(k) => println(\"{k}\"), _ => println(\"no\"), }"], want := "5", wrong := ["enum Dd {", "A,", "!B(void)", "}"] },
    { name := "void_global", right := "int dd = 1;", use := ["println(\"{dd}\");"], want := "1", wrong := ["!void dd = 1;"] },
    { name := "const_open", right := "const int DD = 1;", use := ["println(\"{DD}\");"], want := "1", wrong := ["!const int DD;"] },
    { name := "destructor_parameter", right := "struct Dd { int a; }\nimpl Dd { ~self() { println(\"gone\"); } }", use := ["Dd r = Dd{a: 1};"], want := "gone", wrong := ["struct Dd { int a; }", "impl Dd {", "!~self(int a) { }", "}"] },
    { name := "destructor_name", right := "struct Dd { int a; }\nimpl Dd { ~self() { println(\"gone\"); } }", use := ["Dd r = Dd{a: 1};"], want := "gone", wrong := ["struct Dd { int a; }", "impl Dd {", "!~Dd() { }", "}"] },
    { name := "extern_body", right := "extern \"C\" { int abs(int v); }", use := ["println(\"{abs(-4)}\");"], want := "4", wrong := ["!extern \"C\" { int abs(int v) { return v; } }"] },
    { name := "interface_body", before := [], right := sayDecl ++ "\n" ++ good, use := said, want := "3", wrong := ["interface Dd {", "!int id() { return 1; }", "}"] },
    { name := "interface_field", before := [], right := sayDecl ++ "\n" ++ good, use := said, want := "3", wrong := ["interface Dd {", "!int id;", "}"] },
    { name := "literal_type", right := "typedef Dd = \"a\" | \"b\";", use := ["Dd r = \"b\";", "println(r);"], want := "b", wrong := ["!typedef Dd = \"a\" | true;"] },
    { name := "typedef_empty", right := "typedef Dd = int;", use := ["Dd r = 5;", "println(\"{r}\");"], want := "5", wrong := ["!typedef Dd = ;"] },
    { name := "method_private", right := "impl Spot { private int dd() { return 1; } int ee() { return self.dd(); } }", use := ["Spot z = Spot{x: 2};", "println(\"{z.ee()}\");"], want := "1", wrong := ["impl Spot {", "!export private int dd() { return 1; }", "}"] } ]

/-- 構文に無い宣言（`docs/bnf/common/decl.bnf`） -/
def absentDecls : List Decl :=
  let plain := "int dd(int a) { return a; }"
  let used := ["println(\"{dd(3)}\");"]
  let good := sayDecl ++ "\nimpl Spot for Say { int say() { return 3; } }"
  let said := ["Spot z = Spot{x: 2};", "println(\"{z.say()}\");"]
  let method := ["Spot z = Spot{x: 2};", "println(\"{z.dd()}\");"]
  let read := ["Dd r = Dd{a: 3};", "println(\"{r.a}\");"]
  [ { name := "rest", right := plain, use := used, want := "3", wrong := ["!int dd(int a, ...) { return a; }"] },
    { name := "type_default", right := "<T> T dd(T a) { return a; }", use := used, want := "3", wrong := ["!<T = int> T dd(T a) { return a; }"] },
    { name := "type_default_struct", right := "struct Dd<T> { T a; }", use := ["Dd<int> r = Dd<int>{a: 3};", "println(\"{r.a}\");"], want := "3", wrong := ["!struct Dd<T = int> { T a; }"] },
    { name := "type_scope", right := plain, use := used, want := "3", wrong := ["!int dd(Spot:: a) { return 1; }"] },
    { name := "extern_nested", right := "struct Dd { struct In { int a; } In i; }", use := ["Dd r = Dd{i: Dd::In{a: 3}};", "println(\"{r.i.a}\");"], want := "3", wrong := ["extern struct Dd {", "!struct In { int a; }", "int b;", "}"] },
    { name := "directive", right := "#ifdef __NOPE__\nint dd(int a) { return 0; }\n#else\n" ++ plain ++ "\n#endif", use := used, want := "3", wrong := ["!#nope"] },
    { name := "const_function", right := plain, use := used, want := "3", wrong := ["!const int dd(int a) { return a; }"] },
    { name := "impl_nothing", right := "impl Spot { int dd() { return self.x; } }", use := method, want := "2", wrong := ["!impl { int dd() { return 1; } }"] },
    { name := "impl_unknown", right := good, use := said, want := "3", wrong := ["!impl Spot for Nope { int say() { return 3; } }"] },
    { name := "payload_two", right := "enum Dd { A, B(int) }", use := ["Dd r = Dd::B(5);", "match (r) { Dd::B(k) => println(\"{k}\"), _ => println(\"no\"), }"], want := "5", wrong := ["!enum Dd { A, B(int, int) }"] },
    { name := "interface_static", right := good, use := said, want := "3", wrong := ["interface Dd {", "!static int id();", "}"] },
    { name := "interface_private", right := good, use := said, want := "3", wrong := ["interface Dd {", "!private int id();", "}"] },
    { name := "struct_method", right := "struct Dd { int a; }\nimpl Dd { int id() { return self.a; } }", use := ["Dd r = Dd{a: 3};", "println(\"{r.id()}\");"], want := "3", wrong := ["struct Dd {", "int a;", "!int id() { return 1; }", "}"] },
    { name := "struct_default", right := "struct Dd { int a; }", use := read, want := "3", wrong := ["struct Dd {", "!int a = 1;", "}"] },
    { name := "self_name", right := "impl Spot { int dd() { return self.x; } }", use := method, want := "2", wrong := ["impl Spot {", "!int self(int a) { return a; }", "}"] },
    { name := "use_body", right := "use libc { long labs(long v); }", use := ["long r = labs(-4);", "println(\"{r}\");"], want := "4", wrong := ["use libc {", "!long labs(long v) { return v; }", "}"] },
    { name := "export_star", right := "export " ++ plain, use := used, want := "3", wrong := ["!export * \"x\";"] },
    { name := "export_attribute", right := "#[inline] export " ++ plain, use := used, want := "3", wrong := [plain, "!#[inline] export { dd };"] },
    { name := "macro_open", right := "macro int DD = 1;", use := ["println(\"{DD}\");"], want := "1", wrong := ["!macro int DD;"] },
    { name := "macro_untyped", right := "macro int DD = 1;", use := ["println(\"{DD}\");"], want := "1", wrong := ["!macro DD = 1;"] } ]

/-- 見えない名前、同じ名前空間の関数の重複、演算子の仮引数の個数（`docs/tutorials/ja/advanced/operators.md` の「サポートされる演算子」） -/
def scopeDecls : List Decl :=
  let method := ["Spot z = Spot{x: 2};", "println(\"{z.dd()}\");"]
  let add := "impl Spot { operator Spot +(Spot o) { return Spot{x: self.x + o.x}; } }"
  let sum := ["Spot z = Spot{x: 2};", "Spot r = z + z;", "println(\"{r.x}\");"]
  let same := "impl Spot { operator bool ==(Spot o) { return self.x == o.x; } }"
  let compared := ["Spot z = Spot{x: 2};", "println(\"{z == z}\");"]
  let inImpl := fun (line : String) => ["impl Spot {", "!" ++ line, "}"]
  [ { name := "namespace_twice", right := "namespace dd_s { int a() { return 1; } }\nnamespace dd_s { int b() { return 2; } }", use := ["println(\"{dd_s::a()} {dd_s::b()}\");"], want := "1 2", wrong := ["namespace dd_s { int a() { return 1; } }", "!namespace dd_s { int a() { return 2; } }"] },
    { name := "method_bare", right := "impl Spot { int size() { return self.x; } int dd() { return self.size(); } }", use := method, want := "2", wrong := ["impl Spot {", "int size() { return self.x; }", "!int dd() { return size(); }", "}"] },
    { name := "field_bare", right := "impl Spot { int dd() { return self.x; } }", use := method, want := "2", wrong := inImpl "int dd() { return x; }" },
    { name := "operator_fewer", right := add, use := sum, want := "4", wrong := inImpl "operator Spot +() { return Spot{x: 1}; }" },
    { name := "operator_more", right := add, use := sum, want := "4", wrong := inImpl "operator Spot +(Spot o, Spot p) { return o; }" },
    { name := "operator_compare_fewer", right := same, use := compared, want := "true", wrong := inImpl "operator bool ==() { return true; }" },
    { name := "operator_compare_more", right := same, use := compared, want := "true", wrong := inImpl "operator bool ==(Spot o, Spot p) { return true; }" } ]

/-- `__asm__` を含む関数（`docs/design/CANONICAL_SPEC.md` の10.20節。本体が `__asm__` だけで戻り命令のある関数では、レジスタで渡される整数とポインタの仮引数だけをオペランドに書ける） -/
def assemblyDecls : List Decl :=
  let asm := fun (operand : String) => "__asm__(\"nop // " ++ operand ++ "\");"
  let bare := fun (parameters operand : String) => ["void dd(" ++ parameters ++ ") {", "!__asm__(\"nop // " ++ operand ++ "\\nret\");", "}"]
  let naked := fun (name parameters operand args : String) => ({ name := s!"asm_{name}", right := "void dd(int a) { __asm__(\"nop // ${r:a}\\nret\"); }", use := ["dd(5);", "println(\"back\");"], want := "back", wrong := bare parameters operand, call := [s!"dd({args});"] } : Decl)
  let generic := fun (name operand : String) => ({ name := s!"asm_{name}", right := "<T> int dd(T a) { const long n = __sizeof__(T); " ++ asm "${r:n}" ++ " return 1; }", use := ["println(\"{dd(3)}\");"], want := "1", wrong := ["<T> int dd(T a) {", "const long n = __sizeof__(T);", "!" ++ asm operand, "return 1;", "}"], call := ["int r = dd(3);"] } : Decl)
  let twelve := List.range 12
  [ naked "unknown" "int a" "${r:nope}" "5", naked "double" "double a" "${r:a}" "1.5", naked "struct" "Spot a" "${r:a}" "Spot{x: 1}", naked "after_struct" "Spot a, int b" "${r:b}" "Spot{x: 1}, 5", naked "memory" "int a" "${m:a}" "5",
    naked "on_stack" (", ".intercalate (twelve.map fun i => s!"int a{i}")) "${r:a10}" (", ".intercalate (twelve.map toString)), { naked "global" "int a" "${r:g_dd}" "5" with before := ["int g_dd = 1;"] },
    generic "generic_immediate" "${i:n}", generic "generic_embed" "${n}" ]

def decls : List Decl := returnDecls ++ parameterDecls ++ nameDecls ++ shapeDecls ++ absentDecls ++ scopeDecls ++ assemblyDecls

/-- `#[test]` を付けた関数（`--test` を付けてコンパイルする。付けないと、宣言が取り除かれる） -/
def testDecls : List Decl := [
  { name := "test_parameter", right := "#[test]\nvoid dd() { println(\"dd\"); }", use := ["dd();"], want := "dd", wrong := ["#[test]", "!void dd(int a) { }"] },
  { name := "test_result", right := "#[test]\nvoid dd() { println(\"dd\"); }", use := ["dd();"], want := "dd", wrong := ["#[test]", "!int dd() { return 1; }"] } ]

/-- 名前に番号を付ける（正しい宣言は、1つのプログラムに並べて動かす） -/
def numbered (i : Nat) (text : String) : String :=
  ["dd", "Dd", "DD", "ee", "Spot", "Say", "Ask", "Hue"].foldl (fun t name => t.replace name s!"{name}{i}") text

def declAccepted (ds : List Decl) : List ExecCase := ds.zipIdx.map fun (d, i) =>
  { name := s!"accept_decl_{d.name}", decls := (spot :: d.before ++ [d.right]).map (numbered i), body := d.use.map (numbered i), expect := [.exact (numbered i d.want) "宣言を使った値"] }

def declRefused (ds : List Decl) : List ExecCase := ds.map fun d =>
  let lines := d.wrong.map fun l => if l.startsWith "!" then (l.drop 1).toString else l
  let line := (((d.wrong.find? (·.startsWith "!")).getD "").drop 1).toString
  let c : ExecCase := { name := s!"reject_decl_{d.name}", decls := spot :: d.before ++ ["\n".intercalate lines], body := d.call ++ ["println(\"end\");"], expect := [] }
  -- 同じ行が2回現れる宣言（重複したフィールドなど）では、2つ目が誤りになる
  let at_ := (programLines c).zipIdx.filter fun (l, _) => l == line
  pointing c.name c (((at_.getLast?).map fun (_, i) => i + 1).getD 0)

/-- 受理するかどうかを文書が決めていない宣言（`docs/design/CANONICAL_SPEC.md` の10.19節は、まだ評価していないグローバル変数を読むとゼロ値になるとしているが、自分を書けるかどうかには触れていない） -/
def declUndecided : List ExecCase := [.undecided "decl_global_itself" ["int dd = dd + 1;"] ["println(\"{dd}\");"] [.exact "1" "ゼロ値に1を足した値"]]

#guard (decls ++ testDecls).all fun d => (d.wrong.filter (·.startsWith "!")).length == 1

end CmVerify.Items.Cm.Diag01Misuse
