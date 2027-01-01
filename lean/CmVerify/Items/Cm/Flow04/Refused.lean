import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow04.Examples

/-!
# CM-FLOW-04 のうち、コンパイルエラーになる形と、名前の規則

根拠は、`docs/design/CANONICAL_SPEC.md` の10.14節（再宣言）と10.15節（網羅性）、`docs/tutorials/ja/advanced/match.md` の「変数束縛パターン」、「網羅性チェック」、「よくある間違い」である。
-/

namespace CmVerify.Items.Cm.Flow04

open CmVerify.Gen.Flow

/-- 仮引数 `v` を判別する関数 `f` のプログラムが、コンパイルエラーになること（`diags` は、診断に含まれる文字列） -/
def refused (name type : String) (arms : List String) (call : String) (diags : List String) (decls : List String := []) (before : List String := []) : ExecCase :=
  { name := s!"refused_{name}", decls := decls ++ [matching s!"void f({type} v)" "v" arms], body := before ++ [s!"f({call});"], expect := [], ending := .reject diags }

def refusedCases : List ExecCase :=
  let openMatch := "Non-exhaustive match"
  let guarded := "Non-exhaustive match: arms with a guard do not count toward exhaustiveness because the guard may be false (add an arm without a guard, such as '_')"
  let light := ["enum TrafficLight { Red = 0, Yellow = 1, Green = 2 }"]
  let shape := ["enum Shape { Circle(int), Name(string), Dot }"]
  let value := ["typedef Value = int | string;"]
  let enclosing := fun (x : String) => s!"Variable '{x}' is already declared in an enclosing scope (a variable cannot be redeclared in a nested scope of the same function; use a different name)"
  let line := "println(\"one\")"
  [ -- 値を全て覆っていない（「網羅性エラー」と「網羅性の不足」の例を含む）
    refused "light_open" "int" ["TrafficLight::Red => println(\"Stop\"),", "TrafficLight::Yellow => println(\"Caution\"),"] "0" [openMatch] light,
    refused "enum_open" "TrafficLight" ["TrafficLight::Red => println(\"Stop\"),", "TrafficLight::Yellow => println(\"Caution\"),"] "TrafficLight::Red" [openMatch] light,
    refused "payload_open" "Shape" ["Shape::Circle(r) => println(\"{r}\"),", "Shape::Dot => {}"] "Shape::Dot" [openMatch] shape,
    refused "option_open" "Option<int>" ["Option::Some(x) => println(\"{x}\"),"] "o" [openMatch] [] ["Option<int> o = Option::Some(1);"],
    refused "result_open" "Result<int, string>" ["Result::Err(e) => println(\"{e}\"),"] "r" [openMatch] [] ["Result<int, string> r = Result::Ok(1);"],
    refused "int_open" "int" [s!"1 => {line},", s!"2...5 => {line},"] "1" [openMatch], refused "bool_open" "bool" [s!"true => {line},"] "true" [openMatch],
    refused "string_open" "string" [s!"\"a\" => {line},"] "s" [openMatch] [] ["string s = \"a\";"], refused "char_open" "char" [s!"'a' => {line},"] "'a'" [openMatch],
    refused "double_open" "double" [s!"1.5 => {line},"] "1.5" [openMatch], refused "union_open" "Value" [s!"int i => {line},"] "1 as Value" [openMatch] value,
    -- ガードの付いたアームを数えれば、覆っている（「ガード付きのアームと網羅性」の例を含む）
    refused "int_guard" "int" [s!"1 => {line},", "_ if v > 100 => println(\"big\"),"] "1" [guarded],
    refused "enum_guard" "TrafficLight" [s!"TrafficLight::Red => {line},", s!"TrafficLight::Yellow => {line},", s!"TrafficLight::Green if g_on => {line},"] "TrafficLight::Red" [guarded] (light ++ ["bool g_on = true;"]),
    refused "payload_guard" "Shape" [s!"Shape::Circle(r) if r > 0 => {line},", s!"Shape::Name(t) => {line},", s!"Shape::Dot => {line},"] "Shape::Dot" [guarded] shape,
    refused "option_guard" "Option<int>" [s!"Option::Some(x) if x > 0 => {line},", s!"Option::None => {line},"] "o" [guarded] [] ["Option<int> o = Option::Some(1);"],
    refused "bool_guard" "bool" [s!"true => {line},", s!"false if g_on => {line},"] "true" [guarded] ["bool g_on = true;"],
    refused "string_guard" "string" [s!"\"a\" => {line},", s!"t if t.len() > 3 => {line},"] "s" [guarded] [] ["string s = \"a\";"],
    refused "union_guard" "Value" [s!"int i if i > 0 => {line},", s!"string s => {line},"] "1 as Value" [guarded] value,
    -- 束縛の名前が、見えている変数か仮引数の名前と同じである（10.14節）
    refused "name_parameter" "int" [s!"1 => {line},", "v => println(\"{v}\"),"] "1" [enclosing "v"],
    refused "name_payload" "Shape" ["Shape::Circle(v) => println(\"{v}\"),", s!"_ => {line},"] "Shape::Dot" [enclosing "v"] shape,
    refused "name_union" "Value" ["int v => println(\"{v}\"),", s!"_ => {line},"] "1 as Value" [enclosing "v"] value,
    { name := "refused_name_local", decls := [fn "void f(int v)" ["int k = v;", "match (v) {", "    k if k > 0 => println(\"{k}\"),", "    _ => println(\"rest\"),", "}"]], body := ["f(1);"], expect := [], ending := .reject [enclosing "k"] },
    { name := "refused_name_nested", decls := [fn "void f(int v)" ["match (v) {", "    k => { match (k + 1) { 1 => {} k => {} } }", "}"]], body := ["f(1);"], expect := [], ending := .reject [enclosing "k"] },
    -- 束縛は、アームの本体の直下と同じスコープに属する（10.14節）
    refused "name_body" "int" ["k => { int k = 5; println(\"{k}\"); }"] "1" ["Variable 'k' is already declared in this scope"],
    refused "name_body_block" "int" ["k => { { int k = 5; println(\"{k}\"); } }"] "1" [enclosing "k"],
    -- 「カンマの忘れ」の例
    { name := "refused_comma"
      body := ["int value = 1;", "match (value) {", "    0 => println(\"zero\"),", "    1 => println(\"one\")", "    2 => println(\"two\"),", "    _ => println(\"other\"),", "}"], expect := [], ending := .reject ["error"] } ]

/-- 名前の規則のうち、受理される形 -/
def acceptedCases : List ExecCase :=
  [ -- 別々のアームと、`match` の後と、別の `match` で、同じ名前を使う
    called "accepted_names" "names" [("Shape::Circle(4)", ["circle 4", "twice 8", "after 1"]), ("Shape::Name(\"nm\")", ["name nm", "twice 2", "after 1"]), ("Shape::Dot", ["rest", "after 1"])]
      ["enum Shape { Circle(int), Name(string), Dot }",
        fn "void names(Shape s)" ["match (s) {", "    Shape::Circle(x) => println(\"circle {x}\"),", "    Shape::Name(x) => println(\"name {x}\"),", "    _ => println(\"rest\"),", "}",
          "match (s) {", "    Shape::Circle(x) => { int y = x * 2; println(\"twice {y}\"); }", "    Shape::Name(x) => { uint y = x.len() as uint; println(\"twice {y}\"); }", "    Shape::Dot => {}", "}", "int x = 1;", "println(\"after {x}\");"]],
    -- グローバル変数と同じ名前の束縛（10.14節: 受理して警告を出す。束縛が、グローバル変数を隠す）
    called "accepted_global_name" "hides" [("7", ["local 7", "global 42"])]
      ["int g_shared = 42;", fn "void hides(int v)" ["match (v) {", "    0 => println(\"zero\"),", "    g_shared => println(\"local {g_shared}\"),", "}", "println(\"global {g_shared}\");"]] ]

end CmVerify.Items.Cm.Flow04
