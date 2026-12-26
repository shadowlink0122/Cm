import CmVerify.Items.Cm.Call08.Base

/-!
# CM-CALL-08 の、関数のほかの宣言の名前の検査

- `global_`: グローバル変数
- `local_`: ローカル変数と仮引数
- `member_`: フィールド、メソッド、静的メソッド、enumのメンバ
- `typedef_`、`constant_`、`generic_`、`pointer_`、`type_`: `typedef` の別名、グローバルの定数、ジェネリック関数、関数の名前を関数ポインタへ入れる形、構造体
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec.Names

/-- グローバル変数の検査（読む、関数の中で書き換える、式に書く） -/
def globalCase (name : String) : ExecCase :=
  featured s!"global_{name}" name ["int @N = 40;", "int bump_@N(int d) { @N = @N + d; return @N; }"]
    ["int a = @N;", "println(\"{a}\");", "int b = bump_@N(2);", "println(\"{b} {@N + 1}\");"] ["40", "42 43"]

/-- 正しく動くグローバル変数の名前 -/
def globalNames : List String := [
  "print", "eprintln", "panic", "assert", "len", "exit", "memcpy", "printf", "stdout", "stderr", "errno", "environ",
  "sin", "floor", "sqrt", "abs", "start", "after", "past", "open", "close", "cm_io_port" ]

/-- `std::io` が内部で使うCの関数と同じ名前のグローバル変数（今の `cm` でコンパイルできない） -/
def globalImportedCases : List ExecCase := ["malloc", "free", "strlen", "read", "write"].map globalCase

/-- ランタイムの関数と同じ名前のグローバル変数 -/
def globalRuntimeCase : ExecCase := globalCase "cm_strcmp"

/-- ローカル変数と仮引数の検査 -/
def localCase (name : String) : ExecCase :=
  featured s!"local_{name}" name ["int twice_@N(int @N) { int r = @N * 2; return r + @N; }"]
    ["int @N = 7;", "@N = @N + 1;", "int r = twice_@N(@N);", "println(\"{@N} {r}\");"] ["8 24"]

/-- ローカル変数と仮引数の名前 -/
def localNames : List String := [
  "print", "println", "eprintln", "panic", "assert", "len", "exit", "malloc", "free", "memcpy", "printf", "strlen",
  "write", "stdout", "errno", "sin", "floor", "abs", "cm_strcmp", "cm_slice_len", "cm_string_concat",
  "cm_println_string", "start", "after" ]

/-- フィールド、メソッド、静的メソッド、enumのメンバの検査 -/
def memberCase (name : String) : ExecCase :=
  featured s!"member_{name}" name
    [ "struct Fd_@N { int @N; int z; }", "struct Mt_@N { int v; }",
      "impl Mt_@N { int @N(int a) { return self.v * 10 + a; } }",
      "struct Sm_@N { int v; }", "impl Sm_@N { static int @N(int a) { return a * 10 + 1; } }",
      "enum En_@N { Zero, @N = 7 }" ]
    [ "Fd_@N f = Fd_@N{@N: 3, z: 4};", "f.@N = f.@N + 10;", "println(\"{f.@N} {f.z}\");",
      "Mt_@N m = Mt_@N{v: 3};", "int r0 = m.@N(4);", "int r1 = Sm_@N::@N(4);", "int r2 = En_@N::@N as int;",
      "println(\"{r0} {r1} {r2}\");" ]
    ["13 4", "34 41 7"]

/-- フィールドやメソッドの名前（後ろの2行は、組み込みの文字列、スライス、`Option` などのメソッドの名前） -/
def memberNames : List String := [
  "print", "malloc", "strlen", "cm_strcmp", "exit", "stdout", "sin", "panic",
  "len", "push", "pop", "get", "set", "map", "filter", "reduce", "find", "first", "last", "sort", "reverse", "clear", "insert", "remove", "contains",
  "indexOf", "substring", "split", "trim", "unwrap", "unwrap_or", "expect", "is_some", "is_ok", "clone", "hash", "eq", "to_string", "drop", "init" ]

/-- `typedef` の別名の検査 -/
def typedefCase (name : String) : ExecCase :=
  featured s!"typedef_{name}" name ["typedef @N = long;"] ["@N v = 5000000001;", "println(\"{v}\");"] ["5000000001"]

/-- グローバルの定数の検査 -/
def constantCase (name : String) : ExecCase :=
  featured s!"constant_{name}" name ["const int @N = 40;"] ["int[2] a = [@N, 1];", "println(\"{a[0]} {@N}\");"] ["40 40"]

/-- ジェネリック関数の検査 -/
def genericCase (name : String) : ExecCase :=
  featured s!"generic_{name}" name [countDecl, "<T> T @N(T a, T b) { callsOf@N = callsOf@N + 1; return b; }"]
    ["int r = @N(4, 5);", "long s = @N(4 as long, 6 as long);", "println(\"{r} {s} {callsOf@N}\");"] ["5 6 2"]

/-- 関数の名前を、関数ポインタへ入れる検査 -/
def pointerCase (name : String) : ExecCase :=
  featured s!"pointer_{name}" name [countDecl, "int @N(int a) { callsOf@N = callsOf@N + 1; return a * 3; }"]
    ["int*(int) f = @N;", "int r = f(5);", "println(\"{r} {callsOf@N}\");"] ["15 1"]

/-- 構造体の検査 -/
def typeCase (name : String) : ExecCase :=
  featured s!"type_{name}" name
    ["struct @N { int a; long b; }", "impl @N { long sum() { return self.b + (self.a as long); } }"]
    ["@N v = @N{a: 1, b: 5000000000};", "println(\"{v.sum()}\");"] ["5000000001"]

/-- 型と同じつづりで、大文字と小文字だけが違う関数と、型の名前から始まる関数 -/
def typeFunctionCase : ExecCase :=
  featured "type_function_names" ""
    ["struct Coin { int a; }", "int coin(int a) { return a + 1; }", "int Coin_new(int a) { return a + 2; }"]
    ["int r0 = coin(4);", "Coin c = Coin{a: r0};", "int r1 = Coin_new(4);", "println(\"{c.a} {r1}\");"] ["5 6"]

/-- 宣言の種類ごとの検査（1つのプログラムに並べるので、名前は宣言の種類の間で重ならないようにする。
標準ライブラリの同じブロックで宣言しているCの関数の名前（`malloc` と `free` など）も、片方を関数の名前に、もう片方を関数でない名前に使わない） -/
def formCases : List ExecCase :=
  ["calloc", "stdout", "panic"].map typedefCase ++
  ["exit", "sin", "memcpy"].map constantCase ++
  ["strlen", "free", "floor", "max", "min", "swap", "abs"].map genericCase ++
  ["write", "cos", "printf"].map pointerCase ++
  ["File", "Tm", "Print", "String", "Slice", "Malloc", "Timeval"].map typeCase ++ [typeFunctionCase]

#guard (globalNames.length, localNames.length, memberNames.length, formCases.length) == (22, 24, 40, 24)

end CmVerify.Items.Cm.Call08
