import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-04 のうち、文書の例

根拠は、`docs/tutorials/ja/advanced/match.md` と `docs/tutorials/ja/types/enums.md` の、文の形の `match` の例である。
例の関数を、全てのアームが選ばれる値で呼び出す（例に書かれていない値の行は、10.15節の規則で手で決めた）。
-/

namespace CmVerify.Items.Cm.Flow04

open CmVerify.Gen.Flow

/-- 関数を値ごとに呼び出す検査（値と、出力する行を並べる） -/
def called (name fn : String) (calls : List (String × List String)) (decls : List String) (before : List String := []) : ExecCase :=
  { name, decls, body := before ++ calls.map fun (v, _) => s!"{fn}({v});", expect := calls.flatMap fun (v, ls) => ls.map fun l => Line.exact l s!"{fn}({v})" }

/-- 1行ずつの出力 -/
def each (xs : List (Int × String)) : List (String × List String) := xs.map fun (v, l) => (toString v, [l])

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- `match` の1文だけを本体に持つ関数の定義 -/
def matching (head scrutinee : String) (arms : List String) : String := fn head ([s!"match ({scrutinee}) \{"] ++ arms.map ("    " ++ ·) ++ ["}"])

def matchExamples : List ExecCase :=
  [ -- 「リテラルパターン」
    called "example_literal" "literal" (each [(2, "two"), (0, "zero"), (1, "one"), (3, "three"), (4, "other"), (-1, "other")])
      [matching "void literal(int value)" "value" ["0 => println(\"zero\"),", "1 => println(\"one\"),", "2 => println(\"two\"),", "3 => println(\"three\"),", "_ => println(\"other\"),"]],
    -- 「ブロック本体」
    called "example_block" "blocks" [("2", ["Other number"]), ("0", ["This is zero", "Nothing here"]), ("1", ["This is one", "First number"])]
      [matching "void blocks(int value)" "value" ["0 => {", "    println(\"This is zero\");", "    println(\"Nothing here\");", "},", "1 => {", "    println(\"This is one\");",
        "    println(\"First number\");", "},", "_ => {", "    println(\"Other number\");", "},"]],
    -- 「Enum値パターン」（`int` の値を、値だけのenumのバリアントと比べる）
    called "example_status" "handle_status" [("status", ["Success!"]), ("Status::Error", ["Failed!"]), ("Status::Pending", ["Waiting..."])]
      ["enum Status {\n    Ok = 0,\n    Error = 1,\n    Pending = 2\n}",
        matching "void handle_status(int s)" "s" ["Status::Ok => println(\"Success!\"),", "Status::Error => println(\"Failed!\"),", "Status::Pending => println(\"Waiting...\"),"]]
      ["int status = Status::Ok;"],
    -- 「Enumとワイルドカード」
    called "example_color" "classify_color"
      [("Color::Red", ["Primary: Red"]), ("Color::Green", ["Primary: Green"]), ("Color::Blue", ["Primary: Blue"]), ("Color::Yellow", ["Secondary color"]), ("Color::Cyan", ["Secondary color"])]
      ["enum Color {\n    Red = 0,\n    Green = 1,\n    Blue = 2,\n    Yellow = 3,\n    Cyan = 4\n}",
        matching "void classify_color(int c)" "c" ["Color::Red => println(\"Primary: Red\"),", "Color::Green => println(\"Primary: Green\"),", "Color::Blue => println(\"Primary: Blue\"),",
          "_ => println(\"Secondary color\"),"]],
    -- 「基本的なガード」
    called "example_guard" "classify" (each [(-3, "Negative"), (0, "Zero"), (8, "Positive")])
      [fn "int classify(int n)" ["match (n) {", "    v if v < 0 => println(\"Negative\"),", "    v if v == 0 => println(\"Zero\"),", "    _ => println(\"Positive\"),", "}", "return 0;"]],
    -- 「複雑な条件」
    called "example_analyze" "analyze" (each [(4, "Positive even"), (-4, "Negative even"), (5, "Positive odd"), (-5, "Negative odd"), (0, "Zero")])
      [fn "int analyze(int n)" ["match (n) {", "    x if x % 2 == 0 && x > 0 => println(\"Positive even\"),", "    x if x % 2 == 0 && x < 0 => println(\"Negative even\"),",
        "    x if x % 2 != 0 && x > 0 => println(\"Positive odd\"),", "    x if x % 2 != 0 && x < 0 => println(\"Negative odd\"),", "    _ => println(\"Zero\"),", "}", "return 0;"]],
    -- 「範囲チェック」
    called "example_score" "check_score"
      (each [(100, "Grade: A"), (90, "Grade: A"), (89, "Grade: B"), (80, "Grade: B"), (79, "Grade: C"), (70, "Grade: C"), (60, "Grade: D"), (59, "Grade: F"), (-1, "Grade: F")])
      [matching "void check_score(int score)" "score" ["s if s >= 90 => println(\"Grade: A\"),", "s if s >= 80 => println(\"Grade: B\"),", "s if s >= 70 => println(\"Grade: C\"),",
        "s if s >= 60 => println(\"Grade: D\"),", "_ => println(\"Grade: F\"),"]],
    -- 「数値リテラル・範囲パターン」（全てのアームが `return` するので、`match` の後に `return` を書かない）
    written "example_range"
      ((List.range 17).map fun (k : Nat) => s!"println(kind_of({(k : Int) - 11}));")
      ((List.range 17).map fun (k : Nat) =>
        let v : Int := (k : Int) - 11
        if v == -1 then "minus one" else if -10 ≤ v && v ≤ -5 then "low range" else if v == 0 then "zero" else if 1 ≤ v && v ≤ 5 then "small" else "other")
      [matching "string kind_of(int x)" "x" ["-1 => { return \"minus one\"; }", "-10...-5 => { return \"low range\"; }", "0 => { return \"zero\"; }", "1...5 => { return \"small\"; }", "_ => { return \"other\"; }"]],
    -- 「変数の再利用」
    called "example_describe" "describe" (each [(4, "4 is even"), (7, "7 is odd"), (-2, "-2 is even")])
      [fn "int describe(int n)" ["match (n) {", "    x if x % 2 == 0 => println(\"{x} is even\"),", "    x => println(\"{x} is odd\"),", "}", "return 0;"]],
    -- 「計算に使用」
    written "example_fizzbuzz" ["for (int i = 1; i <= 15; i++) {", "    fizzbuzz(i);", "}"]
      ["1", "2", "Fizz", "4", "Buzz", "Fizz", "7", "8", "Fizz", "Buzz", "11", "Fizz", "13", "14", "FizzBuzz"]
      [matching "void fizzbuzz(int n)" "n" ["x if x % 15 == 0 => println(\"FizzBuzz\"),", "x if x % 3 == 0 => println(\"Fizz\"),", "x if x % 5 == 0 => println(\"Buzz\"),", "x => println(\"{x}\"),"]],
    -- 「Enum型の網羅」と「ワイルドカードで解決」
    called "example_light" "handle_light" [("TrafficLight::Red", ["Stop"]), ("TrafficLight::Yellow", ["Caution"]), ("TrafficLight::Green", ["Go"])]
      ["enum TrafficLight {\n    Red = 0,\n    Yellow = 1,\n    Green = 2\n}",
        matching "void handle_light(int light)" "light" ["TrafficLight::Red => println(\"Stop\"),", "TrafficLight::Yellow => println(\"Caution\"),", "TrafficLight::Green => println(\"Go\"),"]],
    called "example_default" "with_default" [("TrafficLight::Red", ["Stop"]), ("TrafficLight::Yellow", ["Caution"]), ("TrafficLight::Green", ["Go or other"]), ("9", ["Go or other"])]
      ["enum TrafficLight {\n    Red = 0,\n    Yellow = 1,\n    Green = 2\n}",
        matching "void with_default(int light)" "light" ["TrafficLight::Red => println(\"Stop\"),", "TrafficLight::Yellow => println(\"Caution\"),", "_ => println(\"Go or other\"),"]],
    -- 「ガード付きのアームと網羅性」
    called "example_check" "check" (each [(1, "one"), (101, "big"), (100, "other")])
      [matching "void check(int v)" "v" ["1 => println(\"one\"),", "_ if v > 100 => println(\"big\"),", "_ => println(\"other\"),"]],
    -- 「HTTPステータスコード」
    called "example_http" "handle_response"
      [("HttpStatus::Ok", ["Success"]), ("404", ["Page not found"]), ("500", ["Server error"]), ("400", ["Client error: 400"]), ("499", ["Client error: 499"]), ("501", ["Server error: 501"]),
        ("302", ["Other status: 302"])]
      ["enum HttpStatus {\n    Ok = 200,\n    NotFound = 404,\n    InternalError = 500\n}",
        matching "void handle_response(int status)" "status" ["HttpStatus::Ok => println(\"Success\"),", "HttpStatus::NotFound => println(\"Page not found\"),", "HttpStatus::InternalError => println(\"Server error\"),",
          "s if s >= 400 && s < 500 => println(\"Client error: {s}\"),", "s if s >= 500 => println(\"Server error: {s}\"),", "_ => println(\"Other status: {status}\"),"]],
    -- 「ゲームの状態管理」
    called "example_game" "update_game"
      [("GameState::Menu", ["Show menu"]), ("GameState::Playing", ["Update game logic"]), ("GameState::Paused", ["Show pause screen"]), ("GameState::GameOver", ["Show game over"])]
      ["enum GameState {\n    Menu = 0,\n    Playing = 1,\n    Paused = 2,\n    GameOver = 3\n}",
        matching "void update_game(int state)" "state" ["GameState::Menu => println(\"Show menu\"),", "GameState::Playing => println(\"Update game logic\"),", "GameState::Paused => println(\"Show pause screen\"),",
          "GameState::GameOver => println(\"Show game over\"),"]],
    -- 「数値の分類」
    called "example_number" "classify_number"
      (each [(0, "Zero"), (1, "Small positive: 1"), (9, "Small positive: 9"), (10, "Medium positive: 10"), (99, "Medium positive: 99"), (100, "Large positive: 100"), (-9, "Small negative: -9"),
        (-10, "Large negative: -10")])
      [matching "void classify_number(int n)" "n" ["0 => println(\"Zero\"),", "v if v > 0 && v < 10 => println(\"Small positive: {v}\"),", "v if v >= 10 && v < 100 => println(\"Medium positive: {v}\"),",
        "v if v >= 100 => println(\"Large positive: {v}\"),", "v if v < 0 && v > -10 => println(\"Small negative: {v}\"),", "v => println(\"Large negative: {v}\"),"]],
    -- 「ワイルドカードの順序」（先頭の `_` が、全ての値に一致する）
    called "example_wildcard_first" "any_first" (each [(0, "Any"), (1, "Any"), (5, "Any")])
      [matching "void any_first(int value)" "value" ["_ => println(\"Any\"),", "0 => println(\"Zero\"),", "1 => println(\"One\"),"]],
    -- 「問題1: 曜日判定」
    written "example_day" ["for (int i = 1; i <= 7; i++) {", "    print_day(i);", "}", "print_day(0);"]
      ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Invalid day"]
      [matching "void print_day(int day)" "day" ["1 => println(\"Monday\"),", "2 => println(\"Tuesday\"),", "3 => println(\"Wednesday\"),", "4 => println(\"Thursday\"),", "5 => println(\"Friday\"),",
        "6 => println(\"Saturday\"),", "7 => println(\"Sunday\"),", "_ => println(\"Invalid day\"),"]],
    -- 「問題2: 成績判定」
    called "example_grade" "grade" (each [(95, "A: Excellent"), (85, "B: Good"), (75, "C: Average"), (65, "D: Pass"), (55, "F: Fail"), (-5, "Invalid score")])
      [matching "void grade(int score)" "score" ["s if s >= 90 => println(\"A: Excellent\"),", "s if s >= 80 => println(\"B: Good\"),", "s if s >= 70 => println(\"C: Average\"),",
        "s if s >= 60 => println(\"D: Pass\"),", "s if s >= 0 => println(\"F: Fail\"),", "_ => println(\"Invalid score\"),"]] ]

def enumExamples : List ExecCase :=
  [ -- 「matchでの分解」
    called "example_shape" "describe_shape" [("c", ["Circle with radius 5"]), ("rect", ["Rectangle 10x20"]), ("Shape::Point", ["A point"])]
      ["struct Rect { int w; int h; }", "enum Shape {\n    Circle(int),\n    Rectangle(Rect),\n    Point\n}",
        matching "void describe_shape(Shape s)" "s" ["Shape::Circle(r) => println(\"Circle with radius {r}\"),", "Shape::Rectangle(rect) => println(\"Rectangle {rect.w}x{rect.h}\"),",
          "Shape::Point => println(\"A point\"),"]]
      ["Shape c = Shape::Circle(5);", "Rect r = Rect { w: 10, h: 20 };", "Shape rect = Shape::Rectangle(r);"],
    -- 入れ子の宣言の例
    written "example_nested_enum" ["Category::Sub s = Category::Sub::REG;", "match (s) {", "    Category::Sub::MEM => { println(\"mem\"); }", "    Category::Sub::REG => { println(\"reg\"); }", "}"] ["reg"]
      ["enum Category {\n    enum Sub {\n        MEM = 10,\n        REG,\n    },\n    A = 5,\n    B,\n}"],
    -- 「Result型」と「Option型」
    written "example_divide" ["for (int b = 2; b > -1; b = b - 2) {", "    Result<int, string> r = safe_divide(10, b);", "    match (r) {", "        Result::Ok(v) => { println(\"Result: {v}\"); }",
      "        Result::Err(e) => { println(\"Error: {e}\"); }", "    }", "}"] ["Result: 5", "Error: Division by zero"]
      [fn "Result<int, string> safe_divide(int a, int b)" ["if (b == 0) {", "    return Result::Err(\"Division by zero\");", "}", "return Result::Ok(a / b);"]],
    written "example_find" ["int[] data = [1, 2, 3, 4, 5];", "for (int target = 3; target < 7; target = target + 3) {", "    Option<int> idx = find_value(data, target);", "    match (idx) {",
      "        Option::Some(i) => { println(\"Found at index {i}\"); }", "        Option::None => { println(\"Not found\"); }", "    }", "}"] ["Found at index 2", "Not found"]
      [fn "Option<int> find_value(int[] arr, int target)" ["for (int i = 0; i < arr.len(); i++) {", "    if (arr[i] == target) {", "        return Option::Some(i);", "    }", "}", "return Option::None;"]],
    -- 「match式での利用（推奨）」
    called "example_safe" "handle_status_safe" [("Status::Pending", ["Pending"]), ("Status::Ok", ["OK"]), ("Status::Error", ["Error"])]
      ["enum Status { Ok, Error, Pending }",
        matching "void handle_status_safe(Status s)" "s" ["Status::Ok => println(\"OK\"),", "Status::Error => println(\"Error\"),", "Status::Pending => println(\"Pending\"),"]] ]

/-- 文書の例の全て（同じ名前で中身の違う `enum Status` を使うので、別々のプログラムに分ける） -/
def exampleGroups : List (List ExecCase) := [matchExamples, enumExamples]

end CmVerify.Items.Cm.Flow04
