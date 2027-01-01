import CmVerify.Items.Cm.Op11.Objects

/-!
# CM-OP-11 の、チュートリアルの例

チュートリアルに載っている `&&`、`||`、三項演算子の例を、書かれたとおりの式で確かめる。
例の注釈に値が書いてあるものは、その値を期待値にする。
値が書いていないものは、同じ式を `CmVerify/Spec/Logic.lean` の定義で計算した値を期待値にする。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- `docs/tutorials/ja/basics/operators.md` の「論理演算子」の「AND (&&)」 -/
def tutorialAnd : ExecCase :=
  { name := "tutorial_and"
    body := [
      "bool a = true;",
      "bool b = false;",
      "bool result = a && b;",
      "println(\"{result}\");",
      "int x = 5;",
      "if (x > 0 && x < 10) {",
      "    println(\"xは1から9の間\");",
      "}",
      "println(\"end\");" ]
    expect := [
      Line.exact "false" "注釈の値: bool result = a && b;  // false",
      Line.exact "xは1から9の間" "x = 5 のときの if (x > 0 && x < 10)",
      Line.exact "end" "検査の終わり" ] }

/-- `docs/tutorials/ja/basics/operators.md` の「論理演算子」の「OR (||)」 -/
def tutorialOr : ExecCase :=
  { name := "tutorial_or"
    body := [
      "bool a = true;",
      "bool b = false;",
      "bool result = a || b;",
      "println(\"{result}\");",
      "int x = 150;",
      "if (x < 0 || x > 100) {",
      "    println(\"範囲外\");",
      "}",
      "println(\"end\");" ]
    expect := [
      Line.exact "true" "注釈の値: bool result = a || b;  // true",
      Line.exact "範囲外" "x = 150 のときの if (x < 0 || x > 100)",
      Line.exact "end" "検査の終わり" ] }

/-- `docs/tutorials/ja/basics/operators.md` の「演算子の優先順位」の例 -/
def tutorialPrecedence : ExecCase :=
  { name := "tutorial_precedence"
    body := [
      "bool b = 5 > 3 && 10 < 20;",
      "bool b2 = 5 > 3 || false && true;",
      "println(\"{b} {b2}\");" ]
    expect := [Line.exact "true true" "注釈の値: b は true、b2 は true (&&が先)"] }

/--
`docs/tutorials/ja/basics/operators.md` の「三項演算子」の例。
注釈に値が無いので、「条件式 `?` 真の値 `:` 偽の値」の規則で計算した値を期待値にする。
-/
def tutorialTernary : ExecCase :=
  { name := "tutorial_ternary"
    body := [
      "int a = 10;",
      "int b = 20;",
      "int max = (a > b) ? a : b;",
      "int age = 20;",
      "string status = (age >= 20) ? \"Adult\" : \"Minor\";",
      "int x = 5;",
      "int sign = (x > 0) ? 1 : (x < 0) ? -1 : 0;",
      "println(\"{max} {status} {sign}\");" ]
    expect := [
      Line.exact s!"{Logic.cond (decide ((10 : Int) > 20)) (10 : Int) 20} {Logic.cond (decide ((20 : Int) ≥ 20)) "Adult" "Minor"} {Logic.cond (decide ((5 : Int) > 0)) (1 : Int) (Logic.cond (decide ((5 : Int) < 0)) (-1) 0)}"
        "max、status、sign" ] }

/-- `docs/tutorials/ja/basics/control-flow.md` の「三項演算子」の例（ローカルの `const`） -/
def tutorialConstTernary : ExecCase :=
  { name := "tutorial_const_ternary"
    body := [
      "const int a = 10;",
      "const int b = 20;",
      "const int max = (a > b) ? a : b;",
      "const int age = 25;",
      "const string status = (age >= 20) ? \"Adult\" : \"Minor\";",
      "const int x = 5;",
      "const int sign = (x > 0) ? 1 : (x < 0) ? -1 : 0;",
      "println(\"{max} {status} {sign}\");" ]
    expect := [
      Line.exact s!"{Logic.cond (decide ((10 : Int) > 20)) (10 : Int) 20} {Logic.cond (decide ((25 : Int) ≥ 20)) "Adult" "Minor"} {Logic.cond (decide ((5 : Int) > 0)) (1 : Int) (Logic.cond (decide ((5 : Int) < 0)) (-1) 0)}"
        "max、status、sign" ] }

/-- `docs/tutorials/ja/basics/control-flow.md` の「三項演算子」の、無名の構造体のリテラルの例 -/
def tutorialAnonStruct : ExecCase :=
  { name := "tutorial_anon_struct"
    decls := ["struct Point { int x; int y; }"]
    body := [
      "bool cond = true;",
      "Point p = cond ? {x: 1, y: 2} : {x: 3, y: 4};",
      "println(\"{p.x} {p.y}\");",
      "bool other = false;",
      "Point q = other ? {x: 1, y: 2} : {x: 3, y: 4};",
      "println(\"{q.x} {q.y}\");" ]
    expect := [
      Line.exact (Logic.cond true "1 2" "3 4") "cond が真のときの p",
      Line.exact (Logic.cond false "1 2" "3 4") "条件が偽のときの q" ] }

/--
`docs/tutorials/ja/advanced/const.md` の「定数式」の例。
`MAX` を配列の大きさに使う行は、同じ文書の「配列サイズに使用」の書き方を `MAX` に当てはめたものである。
-/
def tutorialConstMax : ExecCase :=
  { name := "tutorial_const_max"
    decls := [
      "const int A = 10;",
      "const int B = 20;",
      "const int MAX = A > B ? A : B;" ]
    body := [
      "println(\"{MAX}\");",
      "int[MAX] data;",
      "println(\"{data.size()}\");" ]
    expect := [
      Line.exact "20" "注釈の値: const int MAX = A > B ? A : B;  // 20",
      Line.exact "20" "int[MAX] data の size()" ] }

/-- `docs/tutorials/ja/basics/string-interpolation.md` の、プレースホルダの中の三項演算子の例 -/
def tutorialInterpolation : ExecCase :=
  { name := "tutorial_interpolation"
    body := [
      "bool ok = true;",
      "println(\"{ok ? 1 : 0}\");",
      "bool ng = false;",
      "println(\"{ng ? 1 : 0}\");" ]
    expect := [
      Line.exact "1" "注釈の値: println(\"{ok ? 1 : 0}\");  // → 1",
      Line.exact (toString (Logic.cond false (1 : Nat) 0)) "条件が偽のとき" ] }

/-- `docs/tutorials/ja/types/enums.md` の、三項演算子の枝に書くユニットバリアントの例 -/
def tutorialEnumBranch : ExecCase :=
  { name := "tutorial_enum_branch"
    decls := optDecls
    body := [
      "bool has = false;",
      "Opt t = has ? Opt::Some(9) : Opt::None;",
      "println(\"{unwrap_or(t, 0)}\");",
      "bool got = true;",
      "Opt u = got ? Opt::Some(9) : Opt::None;",
      "println(\"{unwrap_or(u, 0)}\");" ]
    expect := [
      Line.exact "0" "注釈の値: println(\"{unwrap_or(t, 0)}\");  // 0",
      Line.exact (toString (Logic.cond true (9 : Nat) 0)) "条件が真のとき" ] }

/--
`docs/tutorials/ja/basics/pointers.md` の「高階関数」の例。
三項演算子で大きい方と小さい方を返す関数を、関数ポインタの実引数にして呼ぶ。
関数の名前は、他の例のローカル変数 `max` と重ならないように、`max_of` と `min_of` に変えた。
-/
def tutorialHigherOrder : ExecCase :=
  { name := "tutorial_higher_order"
    decls := [
      "int apply(int*(int, int) fn, int x, int y) { return fn(x, y); }",
      "int max_of(int a, int b) { return a > b ? a : b; }",
      "int min_of(int a, int b) { return a < b ? a : b; }" ]
    body := [
      "int result1 = apply(max_of, 10, 5);",
      "int result2 = apply(min_of, 10, 5);",
      "println(\"{result1} {result2}\");" ]
    expect := [Line.exact "10 5" "注釈の値: result1 は 10、result2 は 5"] }

/-- 閏年かどうか（`docs/tutorials/ja/basics/operators.md` の練習問題の解答例の式を、`Spec.Logic` の定義で書いたもの） -/
def leap (year : Nat) : Bool :=
  Logic.lor (Logic.land (year % 4 == 0) (year % 100 != 0)) (year % 400 == 0)

/-- 閏年の判定を確かめる年 -/
def leapYears : List Nat := [2025, 2024, 1900, 2000, 2100, 2400, 1, 4, 100, 400]

/-- `docs/tutorials/ja/basics/operators.md` の練習問題「閏年判定」の解答例 -/
def tutorialLeapYear : ExecCase :=
  { name := "tutorial_leap_year"
    decls := ["bool is_leap_year(int year) { return (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0); }"]
    body := [
      s!"int[{leapYears.length}] years = [{", ".intercalate (leapYears.map toString)}];",
      s!"for (int i = 0; i < {leapYears.length}; i++) \{",
      "    int year = years[i];",
      "    if (is_leap_year(year)) {",
      "        println(\"{year} is a leap year\");",
      "    } else {",
      "        println(\"{year} is not a leap year\");",
      "    }",
      "}" ]
    expect := leapYears.map fun y =>
      Line.exact (if leap y then s!"{y} is a leap year" else s!"{y} is not a leap year") s!"is_leap_year({y})" }

/-- チュートリアルの例の全て -/
def exampleCases : List ExecCase := [
  tutorialAnd, tutorialOr, tutorialPrecedence, tutorialTernary, tutorialConstTernary, tutorialAnonStruct,
  tutorialConstMax, tutorialInterpolation, tutorialEnumBranch, tutorialHigherOrder, tutorialLeapYear ]

-- 期待値
#guard tutorialTernary.expect.map (·.text) == ["20 Adult 1"]
#guard tutorialConstTernary.expect.map (·.text) == ["20 Adult 1"]
#guard tutorialAnonStruct.expect.map (·.text) == ["1 2", "3 4"]
#guard tutorialInterpolation.expect.map (·.text) == ["1", "0"]
#guard tutorialEnumBranch.expect.map (·.text) == ["0", "9"]
-- 解答例の年（2025）は閏年でない
#guard !leap 2025 && leap 2024 && !leap 1900 && leap 2000
#guard (tutorialLeapYear.expect.map (·.text)).take 2 == ["2025 is not a leap year", "2024 is a leap year"]

end CmVerify.Items.Cm.Op11
