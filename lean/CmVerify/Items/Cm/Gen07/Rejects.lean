import CmVerify.Items.Cm.Gen07.Rows

/-!
# CM-GEN-07 の、コンパイラが拒否する形

- `reject_<理由>`: 文書がエラーと定めている形が、コンパイルエラーになる
- `accept_<理由>`: エラーになる部分だけを正しく書いたプログラムが、コンパイルできて、正しい値になる（別の誤りで拒否されたのを、成功と取り違えないための対）

エラーにする根拠は、次の文書にある。

- `docs/tutorials/ja/advanced/macros.md`: 型を検査する、グローバルスコープでのみ定義できる、定義より前のマクロは使えない、循環参照は許可されない
- `docs/architecture/macro/expansion.md`: マクロは、`const` の変数と通常の関数の宣言になり、通常の宣言と同じ型検査を通る
  - そのため、`const` の変数への代入、同じ名前の2つの宣言、実引数の個数と型の誤りも、エラーになる
- `docs/design/CANONICAL_SPEC.md` の10.19節: `int` と `char`、`int` と `bool` の間は、`as` が要る

文面を定めた文書は無いので、診断は `error: ` だけを照合する。
-/

namespace CmVerify.Items.Cm.Gen07

/-- 拒否される形と、受理される形の組 -/
structure Pair where
  name : String
  badDecls : List String
  goodDecls : List String
  bad : List String
  good : List String
  expect : List String
  deriving Inhabited

/-- 宣言だけが違う組 -/
def declPair (name : String) (bad good : List String) (body expect : List String) : Pair := { name, badDecls := bad, goodDecls := good, bad := body, good := body, expect }

/-- 文だけが違う組 -/
def bodyPair (name : String) (decls bad good expect : List String) : Pair := { name, badDecls := decls, goodDecls := decls, bad, good, expect }

def pairs : List Pair :=
  let shown := ["println(\"{K}\");"]
  let twice := "macro int*(int) twice = (int x) => x * 2;"
  let add := "macro int*(int, int) add = (int a, int b) => a + b;"
  [ -- 宣言の型と、初期化子の型
    declPair "string_to_int" ["macro int K = \"3\";"] ["macro int K = 3;"] shown ["3"],
    declPair "int_to_string" ["macro string K = 3;"] ["macro string K = \"3\";"] shown ["3"],
    declPair "int_to_bool" ["macro bool K = 1;"] ["macro bool K = true;"] shown ["true"],
    declPair "bool_to_int" ["macro int K = true;"] ["macro int K = 1;"] shown ["1"],
    declPair "char_to_int" ["macro int K = 'a';"] ["macro int K = 'a' as int;"] shown ["97"],
    declPair "int_to_char" ["macro char K = 97;"] ["macro char K = 97 as char;"] shown ["a"],
    declPair "string_to_double" ["macro double K = \"0.5\";"] ["macro double K = 0.5;"] shown ["0.5"],
    declPair "int_to_struct" ["struct Point { int x; }", "macro Point K = 3;"] ["struct Point { int x; }", "macro Point K = Point{x: 3};"] ["println(\"{K.x}\");"] ["3"],
    declPair "array_size" ["macro int[3] K = [1, 2];"] ["macro int[3] K = [1, 2, 3];"] ["println(\"{K[1]}\");"] ["2"],
    -- 宣言の形
    declPair "undefined_type" ["macro Nope K = 3;"] ["macro int K = 3;"] shown ["3"],
    declPair "undefined_name" ["macro int K = nope;"] ["macro int K = 3;"] shown ["3"],
    declPair "no_initializer" ["macro int K;"] ["macro int K = 3;"] shown ["3"],
    declPair "no_type" ["macro K = 3;"] ["macro int K = 3;"] shown ["3"],
    -- 定義できる場所と順序
    bodyPair "local_constant" [] ("macro int K = 3;" :: shown) ("int K = 3;" :: shown) ["3"],
    bodyPair "local_function" [] ["macro int*(int) f = (int x) => x * 2;", "println(\"{f(3)}\");"] ["int*(int) f = (int x) => x * 2;", "println(\"{f(3)}\");"] ["6"],
    declPair "earlier_use" ["macro int K = FIRST + 1;", "macro int FIRST = 2;"] ["macro int FIRST = 2;", "macro int K = FIRST + 1;"] shown ["3"],
    declPair "cycle_self" ["macro int K = K + 1;"] ["macro int K = 1 + 1;"] shown ["2"],
    declPair "cycle_two" ["macro int K = L + 1;", "macro int L = K + 1;"] ["macro int L = 1;", "macro int K = L + 1;"] shown ["2"],
    declPair "duplicate" ["macro int K = 3;", "macro int K = 4;"] ["macro int L = 3;", "macro int K = 4;"] shown ["4"],
    declPair "duplicate_const" ["const int K = 3;", "macro int K = 4;"] ["const int L = 3;", "macro int K = 4;"] shown ["4"],
    declPair "duplicate_variable" ["int K = 3;", "macro int K = 4;"] ["int L = 3;", "macro int K = 4;"] shown ["4"],
    declPair "duplicate_function" ["int twice(int x) { return x + x; }", twice] ["int again(int x) { return x + x; }", twice] ["println(\"{twice(3)}\");"] ["6"],
    declPair "duplicate_function_macro" [twice, "macro int*(int) twice = (int x) => x + x;"] [twice, "macro int*(int) again = (int x) => x + x;"] ["println(\"{twice(3)}\");"] ["6"],
    -- 値の書き換え
    bodyPair "assign" ["macro int K = 3;"] ["K = 4;", "println(\"{K}\");"] ["int k = K;", "k = 4;", "println(\"{K}\");"] ["3"],
    bodyPair "assign_compound" ["macro int K = 3;"] ["K += 1;", "println(\"{K}\");"] ["int k = K;", "k += 1;", "println(\"{K}\");"] ["3"],
    bodyPair "increment" ["macro int K = 3;"] ["K++;", "println(\"{K}\");"] ["int k = K;", "k++;", "println(\"{K}\");"] ["3"],
    bodyPair "decrement" ["macro int K = 3;"] ["--K;", "println(\"{K}\");"] ["int k = K;", "--k;", "println(\"{K}\");"] ["3"],
    bodyPair "assign_made" ["macro int K = 1 + 2;"] ["K = 4;", "println(\"{K}\");"] ["int k = K;", "k = 4;", "println(\"{K}\");"] ["3"],
    bodyPair "assign_string" ["macro string K = \"a\";"] ["K = \"b\";", "println(\"{K}\");"] ["string k = K;", "k = \"b\";", "println(\"{K}\");"] ["a"],
    bodyPair "assign_field" ["struct Point { int x; }", "macro Point K = Point{x: 3};"] ["K.x = 4;", "println(\"{K.x}\");"] ["Point k = K;", "k.x = 4;", "println(\"{K.x}\");"] ["3"],
    bodyPair "assign_element" ["macro int[2] K = [3, 4];"] ["K[0] = 5;", "println(\"{K[0]}\");"] ["int[2] k = K;", "k[0] = 5;", "println(\"{K[0]}\");"] ["3"],
    -- 使う場所の型
    bodyPair "use_string_as_int" ["macro string K = \"3\";"] ["int n = K;", "println(\"{n}\");"] ["string n = K;", "println(\"{n}\");"] ["3"],
    bodyPair "use_int_as_string" ["macro int K = 3;"] ["string n = K;", "println(\"{n}\");"] ["int n = K;", "println(\"{n}\");"] ["3"],
    bodyPair "use_int_as_condition" ["macro int K = 3;"] ["if (K) { println(\"then\"); }"] ["if (K != 0) { println(\"then\"); }"] ["then"],
    bodyPair "call_constant" ["macro int K = 3;"] ["int n = K();", "println(\"{n}\");"] ["int n = K;", "println(\"{n}\");"] ["3"],
    -- 関数マクロ
    bodyPair "few_arguments" [add] ["int n = add(1);", "println(\"{n}\");"] ["int n = add(1, 2);", "println(\"{n}\");"] ["3"],
    bodyPair "many_arguments" [add] ["int n = add(1, 2, 3);", "println(\"{n}\");"] ["int n = add(1, 2);", "println(\"{n}\");"] ["3"],
    bodyPair "argument_type" [twice] ["int n = twice(\"x\");", "println(\"{n}\");"] ["int n = twice(3);", "println(\"{n}\");"] ["6"],
    bodyPair "result_type" [twice] ["string s = twice(3);", "println(s);"] ["int s = twice(3);", "println(s);"] ["6"],
    declPair "body_type" ["macro int*(int) f = (int x) => \"a\";"] ["macro int*(int) f = (int x) => x;"] ["println(\"{f(3)}\");"] ["3"],
    declPair "block_type" ["macro string*(int) f = (int x) => { return x; };"] ["macro string*(int) f = (int x) => { return \"{x}\"; };"] ["println(\"{f(3)}\");"] ["3"],
    declPair "body_name" ["macro int*(int) f = (int x) => y;"] ["macro int*(int) f = (int x) => x;"] ["println(\"{f(3)}\");"] ["3"],
    declPair "parameter_type" ["macro int*(string) f = (int x) => x;"] ["macro int*(int) f = (int x) => x;"] ["println(\"{f(3)}\");"] ["3"],
    declPair "parameter_count" ["macro int*(int) f = (int a, int b) => a + b;"] ["macro int*(int, int) f = (int a, int b) => a + b;"] ["println(\"{f(1, 2)}\");"] ["3"],
    declPair "not_function" ["macro int*(int) f = 3;"] ["macro int*(int) f = (int x) => 3;"] ["println(\"{f(1)}\");"] ["3"] ]

def rejectCases : List ExecCase := pairs.map fun p => { name := s!"reject_{p.name}", decls := p.badDecls, body := p.bad, expect := [], ending := .reject ["error: "] }

/-- 受理される形は、名前が重ならないように、1つずつ別のプログラムにする -/
def acceptCases : List ExecCase := pairs.map fun p => { name := s!"accept_{p.name}", decls := p.goodDecls, body := p.good, expect := p.expect.map (.exact ·) }

-- 2つの形は、宣言か文のどちらか1つだけが違う
#guard pairs.all fun p => (p.badDecls != p.goodDecls) != (p.bad != p.good)

end CmVerify.Items.Cm.Gen07
