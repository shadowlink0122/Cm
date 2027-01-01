import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow09.Values

/-!
# CM-FLOW-09 のうち、コンパイルエラーになる形

根拠は、`docs/tutorials/ja/types/enums.md` の「?演算子（エラー伝播）」の「Resultの`?`はResultを返す関数の中で、Optionの`?`はOptionを返す関数の中でのみ使用できます」である。
診断の文を定めた文書は無いので、今の `cm` の診断の文で確かめる。
-/

namespace CmVerify.Items.Cm.Flow09

open CmVerify.Gen.Flow

/-- `?` を付ける値を作る関数 -/
def sources : List String :=
  [fn "Option<int> find(int v)" ["if (v < 0) { return Option::None; }", "return Option::Some(v);"], fn "Result<int, string> parse(int v)" ["if (v < 0) { return Result::Err(\"minus\"); }", "return Result::Ok(v);"],
    fn "Result<int, int> count(int v)" ["if (v < 0) { return Result::Err(404); }", "return Result::Ok(v);"]]

/-- 関数 `f` のプログラムが、コンパイルエラーになること（`diags` は、診断に含まれる文字列） -/
def refused (name head : String) (body : List String) (call : String) (diags : List String) (decls : List String := []) : ExecCase :=
  { name := s!"refused_{name}", decls := sources ++ decls ++ [fn head body], body := [call], expect := [], ending := .reject diags }

def refusedCases : List ExecCase :=
  let inside := fun (kind : String) => s!"'?' can only be used inside functions returning {kind}"
  let target := "'?' can only be used on Result/Option values"
  [ -- 囲む関数の戻り値が、`Option` でも `Result` でもない
    refused "in_int" "int f(int v)" ["int a = find(v)?;", "return a;"] "println(\"{f(1)}\");" [inside "Option"], refused "in_int_result" "int f(int v)" ["int a = parse(v)?;", "return a;"] "println(\"{f(1)}\");" [inside "Result"],
    refused "in_void" "void f(int v)" ["int a = find(v)?;", "println(\"{a}\");"] "f(1);" [inside "Option"],
    { name := "refused_in_main", decls := sources, body := ["int a = parse(1)?;", "println(\"{a}\");"], expect := [], ending := .reject [inside "Result"] },
    -- `Option` と `Result` が混ざる
    refused "option_in_result" "Result<int, string> f(int v)" ["int a = find(v)?;", "return Result::Ok(a);"] "f(1).is_ok();" [inside "Option"],
    refused "result_in_option" "Option<int> f(int v)" ["int a = parse(v)?;", "return Option::Some(a);"] "f(1).is_some();" [inside "Result"],
    refused "nested_mixed" "Result<int, string> f(int v)" ["int a = both(v)??;", "return Result::Ok(a);"] "f(1).is_ok();" [inside "Option"]
      [fn "Result<Option<int>, string> both(int v)" ["if (v < 0) { return Result::Err(\"minus\"); }", "Option<int> o = find(v - 5);", "return Result::Ok(o);"]],
    -- 関数の外
    { name := "refused_global", decls := sources ++ ["int g_outside = find(1)?;"], body := ["println(\"{g_outside}\");"], expect := [], ending := .reject [inside "Option"] },
    -- `Option` と `Result` の値ではない
    refused "on_int" "Option<int> f(int v)" ["int a = v?;", "return Option::Some(a);"] "f(1).is_some();" [target], refused "on_string" "Option<int> f(int v)" ["string s = \"a\";", "string a = s?;", "return Option::Some(v);"] "f(1).is_some();" [target],
    refused "on_payload" "Option<int> f(int v)" ["int a = find(v)??;", "return Option::Some(a);"] "f(1).is_some();" [target],
    refused "on_enum" "Option<int> f(int v)" ["Maybe m = Maybe::Just(v);", "int a = m?;", "return Option::Some(a);"] "f(1).is_some();" [target] ["enum Maybe { Just(int), Nothing }"] ]

/-- 失敗の値の型が、囲む関数の戻り値の型と違うもの -/
def refusedErrorCases : List ExecCase :=
  let ok := "return Result::Ok(a as long);"
  [ refused "error_string_as_int" "Result<long, int> f(int v)" ["int a = parse(v)?;", ok] "println(\"{f(1).is_ok()}\");" ["error"], refused "error_int_as_string" "Result<long, string> f(int v)" ["int a = count(v)?;", ok] "println(\"{f(1).is_ok()}\");" ["error"],
    refused "error_enum_as_enum" "Result<long, Color> f(int v)" ["int a = shaped(v)?;", ok] "println(\"{f(1).is_ok()}\");" ["error"]
      ["enum Color { Red, Blue }", "enum Form { Round, Flat }", fn "Result<int, Form> shaped(int v)" ["if (v < 0) { return Result::Err(Form::Flat); }", "return Result::Ok(v);"]],
    refused "error_int_as_struct" "Result<long, Detail> f(int v)" ["int a = count(v)?;", ok] "println(\"{f(1).is_ok()}\");" ["error"] ["struct Detail { int code; int extra; }"],
    refused "error_string_as_struct" "Result<long, Detail> f(int v)" ["int a = parse(v)?;", ok] "println(\"{f(1).is_ok()}\");" ["error"] ["struct Detail { int code; int extra; }"] ]

end CmVerify.Items.Cm.Flow09
