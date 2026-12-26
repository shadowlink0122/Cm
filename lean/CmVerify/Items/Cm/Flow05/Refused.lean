import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-05 のうち、文書の例と、コンパイルエラーになる形

根拠は、`docs/tutorials/ja/advanced/match.md`、`docs/tutorials/ja/types/enums.md`、`docs/design/CANONICAL_SPEC.md` の10.14節と10.15節と10.16節である。
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen.Flow

/-! ## 文書の例 -/

def exampleCases : List ExecCase :=
  [ -- `match.md` の「戻り値を返す（式形式）」
    written "example_name" ["for (int value = 0; value < 5; value++) {", "    string name = match (value) {", "        0 => \"zero\",", "        1 => \"one\",", "        2 => \"two\",",
        "        _ => \"other\",", "    };", "    println(name);", "}"] ["zero", "one", "two", "other", "other"],
    written "example_getv" ["int x = match (getv(21)) {", "    Result::Ok(v) => v,", "    Result::Err(e) => -1,", "};", "println(\"{x}\");", "x = match (getv(-1)) {",
        "    Result::Ok(v) => v,", "    Result::Err(e) => -1,", "};", "println(\"{x} {asked}\");"] ["21", "-1 2"]
      ["int asked = 0;", "Result<int, string> getv(int n) {\n    asked++;\n    if (n < 0) { return Result::Err(\"negative\"); }\n    return Result::Ok(n);\n}"],
    written "example_point" ["for (int k = 1; k < 3; k++) {", "    Point p = match (k) {", "        1 => {x: 1, y: 2},", "        _ => {x: 3, y: 4},", "    };", "    println(\"{p.x} {p.y}\");", "}"]
      ["1 2", "3 4"] ["struct Point { int x; int y; }"],
    -- `match.md` の「評価順と束縛」
    written "example_clamp" ["println(\"{clamp(Option::Some(250))}\");", "println(\"{clamp(Option::Some(42))}\");", "println(\"{clamp(Option::None)}\");"] ["100", "42", "0"]
      ["int clamp(Option<int> o) {\n    return match (o) {\n        Option::Some(v) if v > 100 => 100,\n        Option::Some(v) => v,\n        Option::None => 0,\n    };\n}"],
    -- 10.15節
    written "example_size" ["println(\"{size(1)} / {size(200)} / {size(3)}\");"] ["one / big 200 / small"]
      ["string size(int v) {\n    return match (v) {\n        1 => \"one\",\n        n if n > 100 => \"big {n}\",\n        _ => \"small\",\n    };\n}"],
    -- 10.16節と、`enums.md` の「ユニットバリアントを値として書く」
    written "example_unit_variant"
      ["println(\"{unwrap_or(Opt::None, 7)}\");", "Opt[] xs = [Opt::Some(1), Opt::None];", "println(\"{unwrap_or(xs[1], -1)}\");", "bool has = false;",
        "Opt t = has ? Opt::Some(9) : Opt::None;", "println(\"{unwrap_or(t, 0)}\");"] ["7", "-1", "0"]
      ["enum Opt { Some(int), None }", "int unwrap_or(Opt o, int d) {\n    return match (o) {\n        Opt::Some(v) => v,\n        Opt::None => d,\n    };\n}"],
    -- `enums.md` の「Enumのメソッド（inherent impl）」
    written "example_impl" ["Color c = Color::Green;", "println(\"{c.name()} {c.is_warm()}\");", "Figure s = Figure::Square(4);", "println(\"{s.area10()}\");"] ["green false", "16"]
      ["enum Color { Red, Green, Blue }",
        "impl Color {\n    string name() {\n        return match (self) {\n            Color::Red => \"red\",\n            Color::Green => \"green\",\n            Color::Blue => \"blue\",\n        };\n    }\n    bool is_warm() { return self == Color::Red; }\n}",
        "enum Figure { Circle(int), Square(int) }",
        "impl Figure {\n    int area10() {\n        return match (self) {\n            Figure::Circle(r) => r * r * 3,\n            Figure::Square(s) => s * s,\n        };\n    }\n}"],
    -- `enums.md` の「メソッド（Rust準拠）」
    written "example_methods"
      ["Result<int, string> r = safe_divide(10, 2);", "bool ok = r.is_ok();", "bool err = r.is_err();", "int v = r.unwrap();", "int v2 = r.unwrap_or(-1);", "int v3 = r.expect(\"must divide\");",
        "println(\"{ok} {err} {v} {v2} {v3}\");", "Option<int> o = find_value([1, 2, 3], 2);", "bool s = o.is_some();", "bool n = o.is_none();", "int i = o.unwrap_or(0);", "println(\"{s} {n} {i}\");"]
      ["true false 5 5 5", "true false 1"]
      ["Result<int, string> safe_divide(int a, int b) {\n    if (b == 0) { return Result::Err(\"Division by zero\"); }\n    return Result::Ok(a / b);\n}",
        "Option<int> find_value(int[] arr, int target) {\n    for (int i = 0; i < arr.len(); i++) {\n        if (arr[i] == target) { return Option::Some(i); }\n    }\n    return Option::None;\n}"],
    -- `enums.md` の「問題1: 曜日Enum」
    written "example_weekend" ["println(\"{is_weekend(Day::Saturday)} {is_weekend(Day::Sunday)} {is_weekend(Day::Monday)} {is_weekend(Day::Friday)}\");"] ["true true false false"]
      ["enum Day { Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday }", "bool is_weekend(Day d) {\n    return match (d) {\n        Day::Saturday | Day::Sunday => true,\n        _ => false,\n    };\n}"] ]

/-! ## コンパイルエラーになる形 -/

/-- 関数 `f` の本体が `return match (v) { … };` のプログラムが、コンパイルエラーになること（`diags` は、診断に含まれる文字列） -/
def refused (name : String) (type : String) (arms : List String) (call : String) (diags : List String) (decls : List String := []) (before : List String := []) : ExecCase :=
  { name := s!"refused_{name}", decls := decls ++ [s!"int f({type} v) \{\n    return match (v) \{ {", ".intercalate arms} };\n}"]
    body := before ++ [s!"println(\"\{f({call})}\");"], expect := [], ending := .reject diags }

def refusedCases : List ExecCase :=
  let openMatch := "Non-exhaustive match"
  let guarded := "arms with a guard do not count toward exhaustiveness"
  let level := ["enum Level { Low, Mid, High }"]
  let value := ["typedef Value = int | string;"]
  [ -- 値を全て覆っていない
    refused "enum_open" "Level" ["Level::Low => 1", "Level::High => 3"] "Level::Low" [openMatch] level,
    refused "option_open" "Option<int>" ["Option::Some(x) => x"] "o" [openMatch] [] ["Option<int> o = Option::Some(1);"],
    refused "int_open" "int" ["1 => 1", "2...5 => 2"] "1" [openMatch], refused "bool_open" "bool" ["true => 1"] "true" [openMatch],
    refused "string_open" "string" ["\"a\" => 1", "\"b\" => 2"] "s" [openMatch] [] ["string s = \"a\";"],
    refused "char_open" "char" ["'a' => 1"] "'a'" [openMatch], refused "union_open" "Value" ["int i => 1"] "1 as Value" [openMatch] value,
    -- ガードの付いたアームを数えれば、覆っている
    refused "int_guard" "int" ["1 => 1", "_ if v > 100 => 2"] "1" [guarded], refused "enum_guard" "Level" ["Level::Low => 1", "Level::Mid => 2", "Level::High if g_on => 3"] "Level::Low" [guarded] (level ++ ["bool g_on = true;"]),
    refused "string_guard" "string" ["\"a\" => 1", "t if t.len() > 3 => 2"] "s" [guarded] [] ["string s = \"a\";"],
    refused "union_guard" "Value" ["int i if i > 0 => 1", "string s => 2"] "1 as Value" [guarded] value,
    -- 束縛の名前が、仮引数の名前と同じである（10.14節）
    refused "binding_name" "int" ["1 => 1", "v => v"] "1" ["Variable 'v' is already declared in an enclosing scope"],
    -- アームの値の型が揃わない
    refused "arm_types" "int" ["1 => 1", "_ => s"] "1" ["Match arm 2 has incompatible type"] ["string s = \"s\";"] ]

end CmVerify.Items.Cm.Flow05
