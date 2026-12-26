import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-05 のうち、`++` を含む判別式と、`Option` と `Result` のメソッドのレシーバ

`docs/tutorials/ja/types/enums.md` の「メソッド（Rust準拠）」のメソッドは、式形式の `match` と同じように、レシーバの値を調べてから中の値を取り出す。
レシーバと判別式に、`++`、関数の呼び出し、三項演算子を書き、1回だけ評価されることを確かめる。
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen.Flow

/-! ## `++`、`--`、`+=` を含む判別式 -/

/-- `i` の最初の値を変えて、`match` の値と、その後の `i` を出力する（`apply` は、最初の値から、判別式の値と、その後の `i` の値を求める） -/
def stepCase (name : String) (scrutinee : String) (apply : Int → Int × Int) : ExecCase :=
  let fn := s!"step_{name}"
  let arms := "1 => 10, 2 | 3 => 20, 5 => 30, v => v * 100 + v"
  let pick := fun (v : Int) => if v == 1 then 10 else if v == 2 || v == 3 then 20 else if v == 5 then 30 else v * 101
  written fn ([0, 1, 2, 3, 4].map fun (i : Int) => s!"{fn}({i});") ([0, 1, 2, 3, 4].map fun (i : Int) => s!"{pick (apply i).1} {(apply i).2}")
    [s!"void {fn}(int first) \{\n    int i = first;\n    int r = match ({scrutinee}) \{ {arms} };\n    println(\"\{r} \{i}\");\n}"]

def stepCases : List ExecCase :=
  [ stepCase "post" "i++" fun i => (i, i + 1), stepCase "pre" "++i" fun i => (i + 1, i + 1), stepCase "post_down" "i--" fun i => (i, i - 1),
    stepCase "pre_down" "--i" fun i => (i - 1, i - 1), stepCase "add" "i += 2" fun i => (i + 2, i + 2), stepCase "inner" "i++ + 1" fun i => (i + 1, i + 1),
    -- 配列の添字の中
    written "step_index" ["step_index(0);", "step_index(1);", "step_index(2);"] ["10 1", "20 2", "707 3"]
      ["void step_index(int first) {\n    int[4] xs = [1, 2, 7, 5];\n    int i = first;\n    int r = match (xs[i++]) { 1 => 10, 2 => 20, 5 => 30, v => v * 100 + v };\n    println(\"{r} {i}\");\n}"],
    -- 要素を取り違えて読んでも、未定義の値にならないように、続く2つの要素をどちらも `Some` にする
    written "step_option" ["step_option(0);", "step_option(2);"] ["10 1", "-1 3"]
      ["void step_option(int first) {\n    Option<int>[4] opts;\n    opts[0] = Option::Some(10);\n    opts[1] = Option::Some(20);\n    opts[2] = Option::None;\n    opts[3] = Option::Some(30);\n    int i = first;\n    int r = match (opts[i++]) { Option::Some(v) => v, Option::None => -1 };\n    println(\"{r} {i}\");\n}"],
    -- 先に変数へ入れてから判別する（上の対照）
    written "step_saved" ["step_saved(0);", "step_saved(1);", "step_saved(4);"] ["0 1", "10 2", "404 5"]
      ["void step_saved(int first) {\n    int i = first;\n    int k = i++;\n    int r = match (k) { 1 => 10, 2 | 3 => 20, 5 => 30, v => v * 100 + v };\n    println(\"{r} {i}\");\n}"] ]

/-! ## `Option` と `Result` のメソッド -/

/-- 呼び出した回数を数え、`k` が正なら `Some(k * 10)`、そうでなければ `None` を返す関数と、`Result` を返す同じ形の関数 -/
def finders : List String :=
  ["int calls = 0;",
    "Option<int> find(int k) {\n    calls++;\n    if (k > 0) { return Option::Some(k * 10); }\n    return Option::None;\n}",
    "Result<int, string> check(int k) {\n    calls++;\n    if (k > 0) { return Result::Ok(k * 10); }\n    return Result::Err(\"bad\");\n}"]

def methodCases : List ExecCase :=
  let options := ["Option<int> some = Option::Some(5);", "Option<int> none = Option::None;"]
  let results := ["Result<int, string> ok = Result::Ok(5);", "Result<int, string> err = Result::Err(\"bad\");"]
  let mk := fun (name : String) (body lines : List String) (decls : List String) => written s!"method_{name}" body lines decls
  [ mk "option_variable"
      (options ++ ["println(\"{some.is_some()} {some.is_none()} {none.is_some()} {none.is_none()}\");", "println(\"{some.unwrap_or(-1)} {none.unwrap_or(-1)}\");",
        "int a = some.unwrap();", "int b = some.expect(\"must have\");", "println(\"{a} {b}\");"])
      ["true false false true", "5 -1", "5 5"] [],
    mk "result_variable"
      (results ++ ["println(\"{ok.is_ok()} {ok.is_err()} {err.is_ok()} {err.is_err()}\");", "println(\"{ok.unwrap_or(-1)} {err.unwrap_or(-1)}\");",
        "int a = ok.unwrap();", "int b = ok.expect(\"must have\");", "string e = err.unwrap_err();", "println(\"{a} {b} {e}\");"])
      ["true false false true", "5 -1", "5 5 bad"] [],
    -- 1つの文に1つずつ、関数の呼び出しをレシーバにする
    mk "option_call"
      ["calls = 0;", "bool a = find(4).is_some();", "println(\"{a} {calls}\");", "bool b = find(0).is_none();", "println(\"{b} {calls}\");",
        "int c = find(3).unwrap();", "println(\"{c} {calls}\");", "int d = find(-1).unwrap_or(-7);", "println(\"{d} {calls}\");",
        "int e = find(2).unwrap_or(-7) + 1;", "println(\"{e} {calls}\");", "int f = find(6).expect(\"must have\");", "println(\"{f} {calls}\");",
        "if (find(1).is_some()) { println(\"yes {calls}\"); }", "println(\"{find(8).unwrap_or(0)} {calls}\");"]
      ["true 1", "true 2", "30 3", "-7 4", "21 5", "60 6", "yes 7", "80 8"] finders,
    mk "result_call"
      ["calls = 0;", "bool a = check(4).is_ok();", "println(\"{a} {calls}\");", "bool b = check(0).is_err();", "println(\"{b} {calls}\");",
        "int c = check(3).unwrap();", "println(\"{c} {calls}\");", "int d = check(-1).unwrap_or(-7);", "println(\"{d} {calls}\");",
        "string e = check(0).unwrap_err();", "println(\"{e} {calls}\");", "int f = check(6).expect(\"must have\");", "println(\"{f} {calls}\");"]
      ["true 1", "true 2", "30 3", "-7 4", "bad 5", "60 6"] finders,
    mk "place"
      ["Keep k = Keep { item: Option::Some(4), rest: Option::None };", "println(\"{k.item.unwrap_or(0)} {k.rest.unwrap_or(0)} {k.item.is_some()} {k.rest.is_some()}\");",
        "Option<int>[2] xs;", "xs[0] = Option::None;", "xs[1] = Option::Some(9);", "int i = 1;", "println(\"{xs[i].unwrap_or(0)} {xs[i - 1].unwrap_or(0)}\");",
        "println(\"{k.both()}\");"]
      ["4 0 true false", "9 0", "4"]
      ["struct Keep { Option<int> item; Option<int> rest; }", "impl Keep {\n    int both() { return self.item.unwrap_or(0) + self.rest.unwrap_or(0); }\n}"],
    mk "string"
      ["Option<string> some = Option::Some(\"abc\");", "Option<string> none = Option::None;", "string a = some.unwrap_or(\"x\");", "string b = none.unwrap_or(\"x\");",
        "string c = some.unwrap();", "println(\"[{a}] [{b}] [{c}]\");"]
      ["[abc] [x] [abc]"] [] ]

/-- レシーバに `++` と三項演算子を書いたもの -/
def methodStepCases : List ExecCase :=
  let opts := ["Option<int>[4] opts;", "opts[0] = Option::None;", "opts[1] = Option::Some(10);", "opts[2] = Option::Some(20);", "opts[3] = Option::Some(30);", "int i = 0;"]
  let mk := fun (name : String) (body lines : List String) => written s!"method_{name}" body lines
  [ mk "step_unwrap" (opts ++ ["i = 1;", "int a = opts[i++].unwrap();", "println(\"{a} {i}\");"]) ["10 2"],
    mk "step_unwrap_or" (opts ++ ["int a = opts[i++].unwrap_or(-1);", "println(\"{a} {i}\");", "int b = opts[i++].unwrap_or(-1);", "println(\"{b} {i}\");"]) ["-1 1", "10 2"],
    mk "step_expect" (opts ++ ["i = 1;", "int a = opts[i++].expect(\"must have\");", "println(\"{a} {i}\");"]) ["10 2"],
    mk "step_unwrap_err"
      ["Result<int, int>[3] rs;", "rs[0] = Result::Err(10);", "rs[1] = Result::Err(20);", "rs[2] = Result::Err(30);", "int i = 0;", "int a = rs[i++].unwrap_err();", "println(\"{a} {i}\");"] ["10 1"],
    -- タグだけを調べるメソッドは、レシーバを1回だけ使う
    mk "step_is_some" (opts ++ ["bool a = opts[i++].is_some();", "println(\"{a} {i}\");", "bool b = opts[i++].is_some();", "println(\"{b} {i}\");"]) ["false 1", "true 2"],
    mk "ternary_unwrap_or"
      ["Option<int> some = Option::Some(7);", "Option<int> none = Option::None;", "for (int k = 0; k < 6; k++) {", "    int a = (k % 3 == 1 ? some : none).unwrap_or(-1);",
        "    println(\"{a}\");", "}"] ["-1", "7", "-1", "-1", "7", "-1"],
    mk "ternary_is_some"
      ["Option<int> some = Option::Some(7);", "Option<int> none = Option::None;", "for (int k = 0; k < 6; k++) {", "    bool a = (k % 3 == 1 ? some : none).is_some();",
        "    println(\"{a}\");", "}"] ["false", "true", "false", "false", "true", "false"] ]

/-- 関数の呼び出しをレシーバにし、評価するかどうかが実行時に決まる場所に書いたもの -/
def methodInsideCases : List ExecCase :=
  let mk := fun (name : String) (body lines : List String) => written s!"method_inside_{name}" ("calls = 0;" :: body) lines finders
  [ mk "while" ["int n = 0;", "while (find(3 - n).is_some()) {", "    n++;", "    if (n > 10) { break; }", "}", "println(\"{n} {calls}\");"] ["3 4"],
    mk "for" ["int s = 0;", "for (int i = 0; check(2 - i).is_ok(); i++) {", "    s += 10;", "    if (s > 100) { break; }", "}", "println(\"{s} {calls}\");"] ["20 3"],
    mk "arm" ["for (int k = 0; k < 3; k++) {", "    int r = match (k) { 1 => find(k).unwrap_or(-1), _ => 5 };", "    println(\"{r} {calls}\");", "}"] ["5 0", "10 1", "5 1"],
    mk "guard" ["for (int k = 0; k < 3; k++) {", "    int r = match (k) { v if find(v - 1).is_some() => v * 100, _ => 5 };", "    println(\"{r} {calls}\");", "}"] ["5 1", "5 2", "200 3"] ]

end CmVerify.Items.Cm.Flow05
