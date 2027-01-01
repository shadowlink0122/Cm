import CmVerify.Item

/-!
# CM-DIAG-01 の型の名前の検査で、型を書く場所

誤りが別の場所の検査で見つかって拒否されることのないように、型は、1つのプログラムの1か所にだけ書く（戻り値の型の検査では、本体にその型の変数を宣言しない）。
-/

namespace CmVerify.Items.Cm.Diag01Types

/-- 名前と、型の書き方 -/
abbrev Written := String × String

/-- 誤った型 -/
def wrongs : List Written := [
  ("unknown", "Nope"), ("unknown_base", "Nope<int>"), ("unknown_argument", "Pair<int, Nope>"), ("deep_argument", "Pair<int, Pair<Nope, int>>"),
  ("few", "Pair<int>"), ("many", "Pair<int, int, int>"), ("plain_argument", "Spot<int>")]

/-- 正しい型 -/
def rights : List Written := [("plain", "Spot"), ("pair", "Pair<int, long>")]

/-- 型を書く場所。`@` は型、`#N` は検査ごとに違う名前の部分 -/
structure Place where
  name : String
  decls : List String := []
  body : List String := []
  /-- その場所に書ける正しい型 -/
  rights : List Written := rights
  /-- その場所に書く誤った型 -/
  wrongs : List Written := wrongs

def plainOnly : List Written := rights.take 1
def number : List Written := [("long", "long")]

/-- 関数と構造体のメソッドの宣言 -/
def functionPlaces : List Place :=
  let tool := "struct Tool_#N { int k; }"
  let face := "interface Face_#N { int id(); }"
  [ { name := "function_parameter", decls := ["int fn_#N(@ x) { return 1; }"] },
    { name := "function_second", decls := ["int fn_#N(int a, @ x) { return a; }"] },
    { name := "function_pointer", decls := ["int fn_#N(@* x) { return 1; }"] },
    { name := "function_slice", decls := ["int fn_#N(@[] x) { return 1; }"] },
    { name := "function_array", decls := ["int fn_#N(@[2] x) { return 1; }"] },
    { name := "function_result", decls := ["@ fn_#N(int n) { return fn_#N(n); }"] },
    { name := "function_exported", decls := ["export int fn_#N(@ x) { return 1; }"] },
    { name := "function_async", decls := ["async int fn_#N(@ x) { return 1; }"] },
    { name := "function_async_result", decls := ["async @ fn_#N(int n) { return fn_#N(n); }"] },
    { name := "function_constexpr", decls := ["constexpr int fn_#N(@ x) { return 2; }"], rights := number },
    { name := "function_constexpr_result", decls := ["constexpr @ fn_#N(int n) { return 2; }"], rights := number },
    { name := "function_namespace", decls := ["namespace area_#N { int fn_#N(@ x) { return 1; } }"] },
    { name := "function_result_pointer", decls := ["@* fn_#N(int n) { return fn_#N(n); }"] },
    { name := "generic_function_parameter", decls := ["<T> int fn_#N(T a, @ x) { return 1; }"] },
    { name := "generic_function_result", decls := ["<T> @ fn_#N(T a) { return fn_#N(a); }"] },
    { name := "extern_parameter", decls := ["extern \"C\" int ext_#N(@* x);"] },
    { name := "extern_result", decls := ["extern \"C\" @* ext_#N(int n);"] },
    { name := "extern_block_parameter", decls := ["extern \"C\" { int ext_#N(@* x); }"] },
    { name := "extern_block_result", decls := ["extern \"C\" { @* ext_#N(int n); }"] },
    { name := "method_parameter", decls := [tool, "impl Tool_#N { int take(@ x) { return 1; } }"] },
    { name := "method_second", decls := [tool, "impl Tool_#N { int take(int a, @ x) { return a; } }"] },
    { name := "method_pointer", decls := [tool, "impl Tool_#N { int take(@* x) { return 1; } }"] },
    { name := "method_slice", decls := [tool, "impl Tool_#N { int take(@[] x) { return 1; } }"] },
    { name := "method_result", decls := [tool, "impl Tool_#N { @ spin(int n) { return self.spin(n); } }"] },
    { name := "method_namespace", decls := ["namespace area_#N { struct Tool_#N { int k; } impl Tool_#N { int take(@ x) { return 1; } } }"] },
    { name := "method_private", decls := [tool, "impl Tool_#N { private int take(@ x) { return 1; } }"] },
    { name := "static_parameter", decls := [tool, "impl Tool_#N { static int take(@ x) { return 1; } }"] },
    { name := "static_result", decls := [tool, "impl Tool_#N { static @ spin(int n) { return Tool_#N::spin(n); } }"] },
    { name := "constructor", decls := [tool, "impl Tool_#N { self(@ x) { self.k = 1; } }"] },
    { name := "constructor_overload", decls := [tool, "impl Tool_#N { self() { self.k = 1; } overload self(@ x) { self.k = 2; } }"] },
    { name := "operator_parameter", decls := [tool, "impl Tool_#N { operator Tool_#N +(@ x) { return Tool_#N{k: self.k}; } }"] },
    { name := "generic_method_parameter", decls := ["struct Jar_#N<T> { T v; }", "impl<T> Jar_#N<T> { int take(@ x) { return 1; } }"] },
    { name := "interface_parameter", decls := ["interface Face_#N { int take(@ x); }"] },
    { name := "interface_result", decls := ["interface Face_#N { @ take(int n); }"] },
    { name := "interface_operator", decls := ["interface Face_#N { operator Spot +(@ x); }"] },
    { name := "interface_operator_result", decls := ["interface Face_#N { operator @ +(Spot x); }"] },
    -- 型引数の終わりの `>>` を避けて空白を入れ、型の名前のほかに誤りの無いように、メソッドには型引数を使わない
    { name := "interface_argument", decls := ["interface Conv_#N<T> { int conv(int x); }", tool, "impl Tool_#N for Conv_#N<@ > { int conv(int x) { return x; } }"] },
    { name := "impl_target", decls := ["impl @ { int own_#N() { return 1; } }"], rights := plainOnly },
    { name := "impl_interface_target", decls := [face, "impl @ for Face_#N { int id() { return 1; } }"], rights := plainOnly } ]

/-- 型の宣言 -/
def declarationPlaces : List Place := [
  { name := "field", decls := ["struct Hold_#N { @ x; }"] },
  { name := "field_pointer", decls := ["struct Hold_#N { @* x; }"] },
  { name := "field_slice", decls := ["struct Hold_#N { @[] x; }"] },
  { name := "field_array", decls := ["struct Hold_#N { @[2] x; }"] },
  { name := "field_generic", decls := ["struct Hold_#N<T> { T t; @ x; }"] },
  { name := "field_nested", decls := ["struct Hold_#N { struct Inner_#N { @ x; } int k; }"] },
  { name := "field_namespace", decls := ["namespace area_#N { struct Hold_#N { @ x; } }"] },
  { name := "field_function", decls := ["struct Hold_#N { int*(@) x; }"] },
  { name := "payload", decls := ["enum Load_#N { Empty, Full(@) }"] },
  { name := "payload_nested", decls := ["struct Hold_#N { enum Inner_#N { Empty, Full(@) } int k; }"] },
  { name := "payload_generic", decls := ["enum Load_#N<T> { Left(T), Full(@) }"] },
  { name := "typedef", decls := ["typedef Alias_#N = @;"] },
  { name := "typedef_pointer", decls := ["typedef Alias_#N = @*;"] },
  { name := "typedef_slice", decls := ["typedef Alias_#N = @[];"] },
  { name := "typedef_array", decls := ["typedef Alias_#N = @[2];"] },
  { name := "typedef_union", decls := ["typedef Alias_#N = bool | @;"] },
  { name := "typedef_union_first", decls := ["typedef Alias_#N = @ | bool;"] },
  { name := "typedef_function_parameter", decls := ["typedef Alias_#N = int*(@);"] },
  { name := "typedef_function_result", decls := ["typedef Alias_#N = @*(int);"] },
  -- 型引数のある型は、グローバル変数の宣言に直接書けない
  { name := "global_pointer", decls := ["@* g_#N = null;"], rights := plainOnly, wrongs := wrongs.take 1 },
  { name := "global_value", decls := ["@ g_#N = Spot{x: 1};"], rights := plainOnly, wrongs := wrongs.take 1 },
  { name := "global_slice", decls := ["@[] g_#N = [];"], rights := plainOnly, wrongs := wrongs.take 1 },
  { name := "global_array", decls := ["@[1] g_#N = [Spot{x: 1}];"], rights := plainOnly, wrongs := wrongs.take 1 },
  { name := "global_constant", decls := ["const @ K_#N = 1;"], rights := [("int", "int")], wrongs := wrongs.take 1 },
  { name := "macro", decls := ["macro @ K_#N = 1;"], rights := [("int", "int")], wrongs := wrongs.take 1 },
  { name := "macro_function", decls := ["macro int*(@) k_#N = (int a) => a * 2;"], rights := [("int", "int")], wrongs := wrongs.take 1 } ]

/-- インターフェースの名前を書く場所 -/
def interfacePlaces : List Place :=
  let face := "interface Face_#N { int id(); }"
  let named (name : String) (decls : List String) : Place := { name, decls := face :: decls, rights := [("face", "Face_#N")], wrongs := wrongs.take 1 }
  let derived (name : String) (decl : String) : Place := { name, decls := [decl], rights := [("ord", "Ord")], wrongs := wrongs.take 1 }
  [ named "bound_function" ["<T: @> int fn_#N(T x) { return 1; }"], named "bound_second" ["<T: Eq + @> int fn_#N(T x) { return 1; }"], named "bound_struct" ["struct Hold_#N<T: @> { T x; }"], named "bound_interface" ["interface Conv_#N<T: @> { int conv(T x); }"],
    named "bound_impl" ["struct Jar_#N<T> { T v; }", "impl<T: @> Jar_#N<T> { int one() { return 1; } }"], named "implemented" ["struct Tool_#N { int k; }", "impl Tool_#N for @ { int id() { return 1; } }"],
    derived "with" "struct Hold_#N with @ { int x; }", derived "with_second" "struct Hold_#N with Eq, @ { int x; }",
    derived "derive" "#[derive(@)] struct Hold_#N { int x; }", derived "derive_second" "#[derive(Eq, @)] struct Hold_#N { int x; }" ]

/-- 関数の本体の文と式 -/
def bodyPlaces : List Place :=
  let jar := "struct Jar_#N<T> { int k; }"
  let any := "typedef Any_#N = bool | Spot | Pair<int, long>;"
  [ { name := "local", body := ["@ x;"] },
    { name := "local_static", body := ["static @ x;"] },
    { name := "local_pointer", body := ["@* x;"] },
    { name := "local_slice", body := ["@[] x = [];"] },
    { name := "local_array", body := ["@[2] x;"] },
    { name := "local_function", body := ["int*(@) x;"] },
    { name := "lambda_parameter", body := ["auto f = (@ x) => 1;"] },
    { name := "lambda_block", body := ["auto f = (@ x) => { return 1; };"] },
    { name := "lambda_second", body := ["auto f = (int a, @ x) => a;"] },
    { name := "lambda_pointer", body := ["auto f = (@* x) => 1;"] },
    { name := "cast_pointer", body := ["int n = 1;", "int* p = &n;", "auto q = p as @*;"] },
    { name := "cast_value", body := ["int n = 1;", "auto q = n as @;"], rights := number, wrongs := wrongs.take 1 },
    { name := "cast_double", body := ["double n = 1.5;", "auto q = n as @;"], rights := number, wrongs := wrongs.take 1 },
    { name := "cast_shown", body := ["double n = 1.5;", "println(\"{n as @}\");"], rights := [], wrongs := wrongs.take 1 },
    { name := "cast_compared", body := ["double n = 1.5;", "bool b = (n as @) == 1;"], rights := number, wrongs := wrongs.take 1 },
    { name := "cast_union", decls := [any], body := ["Any_#N a = true;", "if (a is Spot) { auto v = a as @; }"] },
    { name := "is_union", decls := [any], body := ["Any_#N a = true;", "bool b = a is @;"] },
    { name := "sizeof", body := ["ulong n = sizeof(@);"] },
    { name := "sizeof_pointer", body := ["ulong n = sizeof(@*);"] },
    { name := "sizeof_array", body := ["ulong n = sizeof(@[2]);"] },
    { name := "sizeof_underscored", body := ["ulong n = __sizeof__(@);"] },
    { name := "call_argument", decls := ["<T> int fn_#N(int n) { return n; }"], body := ["int n = fn_#N<@>(1);"] },
    { name := "call_second_argument", decls := ["<T, U> int fn_#N(int n) { return n; }"], body := ["int n = fn_#N<int, @>(1);"] },
    { name := "literal_argument", decls := [jar], body := ["auto j = Jar_#N<@>{k: 1};"] },
    { name := "static_argument", decls := [jar, "impl<T> Jar_#N<T> { static int one() { return 1; } }"], body := ["int n = Jar_#N<@>::one();"] },
    { name := "local_argument", decls := [jar], body := ["Jar_#N<@> j;"] },
    { name := "for_in", body := ["Spot[1] xs = [Spot{x: 1}];", "for (@ x in xs) { }"], rights := plainOnly },
    -- パターンには、型引数のある型を書けない
    { name := "match_type", decls := [any], body := ["Any_#N a = true;", "match (a) {", "@ v => { },", "_ => { },", "}"], rights := plainOnly, wrongs := wrongs.take 1 } ]

def places : List Place := functionPlaces ++ declarationPlaces ++ interfacePlaces ++ bodyPlaces

end CmVerify.Items.Cm.Diag01Types
