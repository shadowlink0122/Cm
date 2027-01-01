import CmVerify.Item

/-!
# CM-CONV-10 の、受理するかどうかを文書が決めていない書き方

`typedef` ユニオンの位置へ値を書く形のうち、仕様書とチュートリアルに、受理するかどうかを定めた文が無いものを確かめる。
コンパイラが診断を出して拒否するか、受理するなら、変種の型へ変換した値を持つことを求める（`ExecCase.undecided`）。
受理したうえで、別の変種や壊れた値になることは、どちらに決めても誤りである。

- `undecided_pointer_`: 固定長の配列を、ポインタの変種へ入れる（受理するなら、先頭の要素のアドレスになる）
- `undecided_interface_`: 構造体を、インターフェースの変種へ入れる（受理するなら、構造体の複製を包んだ値になる）
- `undecided_branch_`: 三項演算子と式形式の `match` で、ユニオンの値の枝と、変種の型の値の枝が混ざる
- `undecided_compound_`、`undecided_plus_`: ユニオンの値の算術と複合代入（受理するなら、中の値の算術になる）
  - `docs/architecture/types/inference.md` は、片方が `string` の `+` を文字列の連結と説明しているので、文字列を足す形は、つないだ文字列になる
-/

namespace CmVerify.Items.Cm.Conv10

open CmVerify.Gen

/-- ポインタと文字列のユニオンと、中のポインタが `first` と同じかどうかを1行にする関数 -/
def pointerDecls : List String := [
  "typedef PtrOrText = int* | string;",
  "string cv_same(PtrOrText u, int* first) {
    if (u is string) { return \"text\"; }
    int* back = u as int*;
    bool same = back == first;
    return \"pointer {same}\";
}" ]

/-- 固定長の配列を、ポインタの変種へ入れる検査 -/
def pointerCases : List ExecCase :=
  let array := ["int[3] cells = [7, 8, 9];", "int* first = &cells[0];"]
  [ .undecided "pointer_init" pointerDecls (array ++ ["PtrOrText u = cells;", "println(cv_same(u, first));"]) [.exact "pointer true"],
    .undecided "pointer_as" pointerDecls (array ++ ["PtrOrText u = cells as PtrOrText;", "println(cv_same(u, first));"]) [.exact "pointer true"],
    .undecided "pointer_arg" pointerDecls (array ++ ["println(cv_same(cells, first));"]) [.exact "pointer true"] ]

/-- インターフェースと整数のユニオン `union`（変種の並びは `arms`）と、中身を1行にする関数 -/
def interfaceDecls (arms : String) : List String := [
  "interface Named { long id(); }",
  "struct Dog { long n; long m; }",
  "impl Dog for Named { long id() { return self.n * 10 + self.m; } }",
  s!"typedef NamedOrInt = {arms};",
  "string cv_named(NamedOrInt u) {
    if (u is int) { int n = u as int; return \"int {n}\"; }
    Named k = u as Named;
    long got = k.id();
    return \"named {got}\";
}" ]

/-- 構造体を、インターフェースの変種へ入れる検査（フィールドは、アドレスにならない小さい値にする） -/
def interfaceCases : List ExecCase :=
  let dog := "Dog d = Dog{n: 4, m: 1};"
  [ .undecided "interface_init" (interfaceDecls "Named | int") [dog, "NamedOrInt u = d;", "println(cv_named(u));"] [.exact "named 41"],
    .undecided "interface_as" (interfaceDecls "Named | int") [dog, "NamedOrInt u = d as NamedOrInt;", "println(cv_named(u));"] [.exact "named 41"],
    .undecided "interface_arg" (interfaceDecls "Named | int") [dog, "println(cv_named(d));"] [.exact "named 41"],
    .undecided "interface_second_arm" (interfaceDecls "int | Named") [dog, "NamedOrInt u = d;", "println(cv_named(u));"] [.exact "named 41"] ]

/-- 整数と文字列のユニオンと、中身を1行にする関数（どの変種でもない値も見分ける） -/
def textDecls : List String := [
  "typedef IntOrText = int | string;",
  "string cv_text(IntOrText u) {
    if (u is int) { int n = u as int; return \"int {n}\"; }
    if (u is string) { string t = u as string; return \"text \" + t; }
    return \"none\";
}" ]

/-- ユニオンの値の枝と、変種の型の値の枝が混ざる検査（選ぶのは、2つ目に書いた枝） -/
def branchCases : List ExecCase :=
  let values := ["int i = 7;", "int j = 9;", "string s = \"seven\";", "bool first = false;", "int key = 2;"]
  let say := "println(cv_text(u));"
  [ .undecided "branch_ternary_text" textDecls (values ++ ["IntOrText u = first ? (i as IntOrText) : s;", say]) [.exact "text seven"],
    .undecided "branch_ternary_int" textDecls (values ++ ["IntOrText u = first ? (i as IntOrText) : j;", say]) [.exact "int 9"],
    .undecided "branch_match_text" textDecls (values ++ ["IntOrText u = match (key) { 1 => i as IntOrText, _ => s };", say]) [.exact "text seven"],
    .undecided "branch_ternary_union_last" textDecls (values ++ ["IntOrText u = first ? s : (i as IntOrText);", say]) [.exact "int 7"],
    .undecided "branch_match_union_last" textDecls (values ++ ["IntOrText u = match (key) { 1 => s, _ => i as IntOrText };", say]) [.exact "int 7"] ]

/-- ユニオンの値の算術と複合代入の検査（名前に使う語、ユニオンへ入れる値、文、結果の変数、結果） -/
def arithmeticCases : List ExecCase :=
  [("compound_add", "5", "u += 1;", "u", "int 6"), ("compound_subtract", "5", "u -= 1;", "u", "int 4"),
    ("compound_multiply", "5", "u *= 2;", "u", "int 10"), ("compound_add_text", "\"ab\"", "u += \"cd\";", "u", "text abcd"),
    ("plus_int", "5", "IntOrText v = u + 1;", "v", "int 6"), ("plus_text", "\"ab\"", "IntOrText v = u + \"cd\";", "v", "text abcd")].map
    fun (word, value, line, got, out) =>
      .undecided word textDecls [s!"IntOrText u = {value};", line, s!"println(cv_text({got}));"] [.exact out]

/-- 受理するかどうかを文書が決めていない書き方の検査 -/
def undecidedCases : List ExecCase := pointerCases ++ interfaceCases ++ branchCases ++ arithmeticCases

#guard undecidedCases.length == 18

end CmVerify.Items.Cm.Conv10
