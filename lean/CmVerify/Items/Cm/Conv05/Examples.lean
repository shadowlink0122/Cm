import CmVerify.Items.Cm.Conv05.Types

/-!
# CM-CONV-05 の、チュートリアルの例

チュートリアルに載っている、値enumと整数の変換の例を、書かれたとおりのプログラムで確かめる。
例は、同じ名前のenum（`Status`、`Color`）を別の内容で宣言しているので、例ごとに1つのプログラムにして動かす。

- 例に `import` が無いときは、`import std::io::println;` を足す
- 例に `main` が無いときは、例の関数を呼ぶ `main` を足す（足した呼び出しは、それぞれの検査の説明に書く）
- 例の注釈に値が書いてあるものは、その値を期待値にする
- 注釈に値が無いものは、規則から期待値を決める
  - 選ばれるアームや `case` が、渡したバリアントの名前か、宣言に書いた値から直接決まる例は、そのアームの出力を期待値に書く
  - それ以外は、`CmVerify/Spec/Enum.lean` の定義で求めた値を期待値にする
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 行の並びを1つのプログラムにする -/
def program (lines : List String) : Option String := some ("\n".intercalate lines ++ "\n")

/-- チュートリアルの `Color` と `Direction` の宣言（`docs/tutorials/ja/types/enums.md` の「値の指定とオートインクリメント」） -/
def autoIncrementDecls : List String := [
  "enum Color {",
  "    Red = 1,",
  "    Green = 2,",
  "    Blue = 4",
  "}",
  "",
  "enum Direction {",
  "    North,      // 0",
  "    East,       // 1",
  "    South = 10,",
  "    West        // 11 (10 + 1)",
  "}" ]

/-- `docs/tutorials/ja/types/enums.md` の「値の指定とオートインクリメント」の例 -/
def tutorialAutoIncrement : ExecCase :=
  { name := "tutorial_auto_increment"
    whole := program (["import std::io::println;", ""] ++ autoIncrementDecls ++ [
      "",
      "int main() {",
      "    // 値の確認",
      "    println(\"North: {Direction::North as int}\"); // 0",
      "    println(\"South: {Direction::South as int}\"); // 10",
      "    return 0;",
      "}" ])
    expect := [
      Line.exact "North: 0" "注釈の値: Direction::North as int は 0",
      Line.exact "South: 10" "注釈の値: Direction::South as int は 10" ] }

/-- 同じ宣言の、注釈に値が書いてある残りのメンバと、値を書いた `Color` のメンバ（`main` は足したもの） -/
def tutorialAutoIncrementRest : ExecCase :=
  { name := "tutorial_auto_increment_rest"
    whole := program (["import std::io::println;", ""] ++ autoIncrementDecls ++ [
      "",
      "int main() {",
      "    println(\"East: {Direction::East as int}\");",
      "    println(\"West: {Direction::West as int}\");",
      "    println(\"{Color::Red as int} {Color::Green as int} {Color::Blue as int}\");",
      "    return 0;",
      "}" ])
    expect := [
      Line.exact "East: 1" "宣言の注釈の値: East は 1",
      Line.exact "West: 11" "宣言の注釈の値: West は 11 (10 + 1)",
      Line.exact (" ".intercalate ((Spec.Enum.assign [some 1, some 2, some 4]).map toString)) "宣言に書いた値: Red = 1、Green = 2、Blue = 4" ] }

/-- `docs/tutorials/ja/types/enums.md` の「ネスト型宣言（enum内enum・enum内struct）」の例 -/
def tutorialNested : ExecCase :=
  { name := "tutorial_nested"
    whole := program [
      "import std::io::println;",
      "",
      "enum Category {",
      "    enum Sub {",
      "        MEM = 10,",
      "        REG,",
      "    },",
      "    A = 5,",
      "    B,",
      "}",
      "",
      "enum Msg {",
      "    struct Payload {",
      "        int code;",
      "    },",
      "    Data(Msg::Payload),",
      "    Quit,",
      "}",
      "",
      "int main() {",
      "    println(\"{Category::A as int}\");         // 5（ネスト宣言は値を消費しない）",
      "    println(\"{Category::Sub::MEM as int}\");  // 10",
      "",
      "    Category::Sub s = Category::Sub::REG;",
      "    match (s) {",
      "        Category::Sub::MEM => { println(\"mem\"); }",
      "        Category::Sub::REG => { println(\"reg\"); }",
      "    }",
      "",
      "    Msg::Payload p;",
      "    p.code = 7;",
      "    Msg m = Msg::Data(p);",
      "    return 0;",
      "}" ]
    expect := [
      Line.exact "5" "注釈の値: Category::A as int は 5",
      Line.exact "10" "注釈の値: Category::Sub::MEM as int は 10",
      Line.exact "reg" "Category::Sub::REG を入れた変数の match" ] }

/-- `docs/tutorials/ja/advanced/match.md` の「Enum値パターン」の「基本的な使い方」の宣言と関数 -/
def statusPatternDecls : List String := [
  "enum Status {",
  "    Ok = 0,",
  "    Error = 1,",
  "    Pending = 2",
  "}",
  "",
  "void handle_status(int s) {",
  "    match (s) {",
  "        Status::Ok => println(\"Success!\"),",
  "        Status::Error => println(\"Failed!\"),",
  "        Status::Pending => println(\"Waiting...\"),",
  "    }",
  "}" ]

/-- `docs/tutorials/ja/advanced/match.md` の「Enum値パターン」の「基本的な使い方」の例 -/
def tutorialStatusPattern : ExecCase :=
  { name := "tutorial_status_pattern"
    whole := program (["import std::io::println;", ""] ++ statusPatternDecls ++ [
      "",
      "int main() {",
      "    int status = Status::Ok;",
      "    handle_status(status);",
      "    return 0;",
      "}" ])
    expect := [Line.exact "Success!" "int status = Status::Ok; を handle_status へ渡す"] }

/-- 同じ関数へ、残りのメンバと、メンバの値と同じ整数を渡す（`main` は足したもの） -/
def tutorialStatusPatternRest : ExecCase :=
  { name := "tutorial_status_pattern_rest"
    whole := program (["import std::io::println;", ""] ++ statusPatternDecls ++ [
      "",
      "int main() {",
      "    int failed = Status::Error;",
      "    handle_status(failed);",
      "    handle_status(Status::Pending);",
      "    handle_status(1);",
      "    handle_status(2);",
      "    return 0;",
      "}" ])
    expect := [
      Line.exact "Failed!" "int failed = Status::Error; を渡す",
      Line.exact "Waiting..." "Status::Pending を、int の仮引数へ直接渡す",
      Line.exact "Failed!" "Status::Error の値と同じ 1 を渡す",
      Line.exact "Waiting..." "Status::Pending の値と同じ 2 を渡す" ] }

/-- `docs/tutorials/ja/advanced/match.md` の「Enumとワイルドカード」の例（`main` は足したもの） -/
def tutorialColorWildcard : ExecCase :=
  { name := "tutorial_color_wildcard"
    whole := program [
      "import std::io::println;",
      "",
      "enum Color {",
      "    Red = 0,",
      "    Green = 1,",
      "    Blue = 2,",
      "    Yellow = 3,",
      "    Cyan = 4",
      "}",
      "",
      "void classify_color(int c) {",
      "    match (c) {",
      "        Color::Red => println(\"Primary: Red\"),",
      "        Color::Green => println(\"Primary: Green\"),",
      "        Color::Blue => println(\"Primary: Blue\"),",
      "        _ => println(\"Secondary color\"),",
      "    }",
      "}",
      "",
      "int main() {",
      "    classify_color(Color::Red);",
      "    classify_color(Color::Green);",
      "    classify_color(Color::Blue);",
      "    classify_color(Color::Yellow);",
      "    classify_color(Color::Cyan);",
      "    return 0;",
      "}" ]
    expect := [
      Line.exact "Primary: Red" "Color::Red を渡す",
      Line.exact "Primary: Green" "Color::Green を渡す",
      Line.exact "Primary: Blue" "Color::Blue を渡す",
      Line.exact "Secondary color" "Color::Yellow を渡す（_ のアーム）",
      Line.exact "Secondary color" "Color::Cyan を渡す（_ のアーム）" ] }

/-- `docs/tutorials/ja/advanced/match.md` の「網羅性チェック」の「Enum型の網羅」と「ワイルドカードで解決」の例（`main` は足したもの） -/
def tutorialTrafficLight : ExecCase :=
  { name := "tutorial_traffic_light"
    whole := program [
      "import std::io::println;",
      "",
      "enum TrafficLight {",
      "    Red = 0,",
      "    Yellow = 1,",
      "    Green = 2",
      "}",
      "",
      "void handle_light(int light) {",
      "    match (light) {",
      "        TrafficLight::Red => println(\"Stop\"),",
      "        TrafficLight::Yellow => println(\"Caution\"),",
      "        TrafficLight::Green => println(\"Go\"),",
      "        // 全てのケースを網羅している",
      "    }",
      "}",
      "",
      "void with_default(int light) {",
      "    match (light) {",
      "        TrafficLight::Red => println(\"Stop\"),",
      "        TrafficLight::Yellow => println(\"Caution\"),",
      "        _ => println(\"Go or other\"),",
      "        // ワイルドカードで残りをカバー",
      "    }",
      "}",
      "",
      "int main() {",
      "    handle_light(TrafficLight::Red);",
      "    handle_light(TrafficLight::Yellow);",
      "    handle_light(TrafficLight::Green);",
      "    with_default(TrafficLight::Red);",
      "    with_default(TrafficLight::Yellow);",
      "    with_default(TrafficLight::Green);",
      "    return 0;",
      "}" ]
    expect := [
      Line.exact "Stop" "handle_light(TrafficLight::Red)",
      Line.exact "Caution" "handle_light(TrafficLight::Yellow)",
      Line.exact "Go" "handle_light(TrafficLight::Green)",
      Line.exact "Stop" "with_default(TrafficLight::Red)",
      Line.exact "Caution" "with_default(TrafficLight::Yellow)",
      Line.exact "Go or other" "with_default(TrafficLight::Green)（_ のアーム）" ] }

/-- `HttpStatus` のメンバの値（宣言に書いた値） -/
def httpValues : List Int := Spec.Enum.assign [some 200, some 404, some 500]

/--
`handle_response` の出力を、規則から求める。
メンバの値と同じ整数は、そのメンバのアームが選ばれる。
それ以外は、ガードの条件が真になる最初のアームが選ばれる（`docs/design/CANONICAL_SPEC.md` の10.15節）。
-/
def httpLine (status : Int) : String :=
  match Spec.Enum.index httpValues status with
  | some 0 => "Success"
  | some 1 => "Page not found"
  | some _ => "Server error"
  | none =>
    if status ≥ 400 && status < 500 then s!"Client error: {status}"
    else if status ≥ 500 then s!"Server error: {status}"
    else s!"Other status: {status}"

/-- `handle_response` へ渡す値 -/
def httpInputs : List Int := [200, 404, 500, 403, 503, 100]

/-- `docs/tutorials/ja/advanced/match.md` の「実践例」の「HTTPステータスコード」の例（`main` は足したもの） -/
def tutorialHttpStatus : ExecCase :=
  { name := "tutorial_http_status"
    whole := program ([
      "import std::io::println;",
      "",
      "enum HttpStatus {",
      "    Ok = 200,",
      "    NotFound = 404,",
      "    InternalError = 500",
      "}",
      "",
      "void handle_response(int status) {",
      "    match (status) {",
      "        HttpStatus::Ok => println(\"Success\"),",
      "        HttpStatus::NotFound => println(\"Page not found\"),",
      "        HttpStatus::InternalError => println(\"Server error\"),",
      "        s if s >= 400 && s < 500 => println(\"Client error: {s}\"),",
      "        s if s >= 500 => println(\"Server error: {s}\"),",
      "        _ => println(\"Other status: {status}\"),",
      "    }",
      "}",
      "",
      "int main() {" ] ++
      httpInputs.map (fun n => s!"    handle_response({n});") ++ [
      "    handle_response(HttpStatus::NotFound);",
      "    return 0;",
      "}" ])
    expect := (httpInputs.map fun n => Line.exact (httpLine n) s!"handle_response({n})") ++
      [Line.exact (httpLine 404) "handle_response(HttpStatus::NotFound)"] }

/-- `docs/tutorials/ja/advanced/match.md` の「実践例」の「ゲームの状態管理」の例（`main` は足したもの） -/
def tutorialGameState : ExecCase :=
  { name := "tutorial_game_state"
    whole := program [
      "import std::io::println;",
      "",
      "enum GameState {",
      "    Menu = 0,",
      "    Playing = 1,",
      "    Paused = 2,",
      "    GameOver = 3",
      "}",
      "",
      "void update_game(int state) {",
      "    match (state) {",
      "        GameState::Menu => println(\"Show menu\"),",
      "        GameState::Playing => println(\"Update game logic\"),",
      "        GameState::Paused => println(\"Show pause screen\"),",
      "        GameState::GameOver => println(\"Show game over\"),",
      "    }",
      "}",
      "",
      "int main() {",
      "    update_game(GameState::Menu);",
      "    update_game(GameState::Playing);",
      "    update_game(GameState::Paused);",
      "    update_game(GameState::GameOver);",
      "    return 0;",
      "}" ]
    expect := [
      Line.exact "Show menu" "update_game(GameState::Menu)",
      Line.exact "Update game logic" "update_game(GameState::Playing)",
      Line.exact "Show pause screen" "update_game(GameState::Paused)",
      Line.exact "Show game over" "update_game(GameState::GameOver)" ] }

/-- `docs/tutorials/ja/basics/control-flow.md` の「Enum値とswitch」の例 -/
def tutorialSwitchStatus : ExecCase :=
  { name := "tutorial_switch_status"
    whole := program [
      "import std::io::println;",
      "",
      "enum Status {",
      "    Ok = 0,",
      "    Error = 1,",
      "    Pending = 2",
      "}",
      "",
      "int main() {",
      "    Status status = Status::Ok;",
      "    switch (status) {",
      "        case(Status::Ok) {",
      "            println(\"Success\");",
      "        }",
      "        case(Status::Error) {",
      "            println(\"Failed\");",
      "        }",
      "        case(Status::Pending) {",
      "            println(\"Waiting\");",
      "        }",
      "    }",
      "",
      "    return 0;",
      "}" ]
    expect := [Line.exact "Success" "Status::Ok を入れた変数の switch"] }

/-- `docs/tutorials/ja/types/enums.md` の「制御構文での利用」の「switch文での利用」の例 -/
def tutorialSwitchElse : ExecCase :=
  { name := "tutorial_switch_else"
    whole := program [
      "import std::io::println;",
      "",
      "enum Status { Ok, Error, Pending }",
      "",
      "void handle_status(Status s) {",
      "    switch (s) {",
      "        case(Status::Ok) {",
      "            println(\"All good.\");",
      "        }",
      "        case(Status::Error) {",
      "            println(\"Something went wrong.\");",
      "        }",
      "        else {",
      "            println(\"Still waiting...\");",
      "        }",
      "    }",
      "}",
      "",
      "int main() {",
      "    handle_status(Status::Error);",
      "    return 0;",
      "}" ]
    expect := [Line.exact "Something went wrong." "handle_status(Status::Error)"] }

/-- `docs/tutorials/ja/types/enums.md` の「制御構文での利用」の「match式での利用（推奨）」の例 -/
def tutorialMatchSafe : ExecCase :=
  { name := "tutorial_match_safe"
    whole := program [
      "import std::io::println;",
      "",
      "enum Status { Ok, Error, Pending }",
      "",
      "void handle_status_safe(Status s) {",
      "    match (s) {",
      "        Status::Ok => println(\"OK\"),",
      "        Status::Error => println(\"Error\"),",
      "        Status::Pending => println(\"Pending\"),",
      "    }",
      "}",
      "",
      "int main() {",
      "    handle_status_safe(Status::Pending);",
      "    return 0;",
      "}" ]
    expect := [Line.exact "Pending" "handle_status_safe(Status::Pending)"] }

/-- `docs/tutorials/ja/types/enums.md` の「Enum型の定義」の例 -/
def tutorialDefinition : ExecCase :=
  { name := "tutorial_definition"
    whole := program [
      "import std::io::println;",
      "",
      "enum Status {",
      "    Ok,",
      "    Error,",
      "    Pending",
      "}",
      "",
      "int main() {",
      "    Status s = Status::Ok;",
      "    ",
      "    if (s == Status::Ok) {",
      "        println(\"Success!\");",
      "    }",
      "    return 0;",
      "}" ]
    expect := [Line.exact "Success!" "Status::Ok を入れた変数と、Status::Ok の =="] }

/-- `docs/tutorials/ja/types/enums.md` の「練習問題」の解答例の宣言と関数 -/
def weekendDecls : List String := [
  "enum Day {",
  "    Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday",
  "}",
  "",
  "bool is_weekend(Day d) {",
  "    return match (d) {",
  "        Day::Saturday | Day::Sunday => true,",
  "        _ => false,",
  "    };",
  "}" ]

/-- `docs/tutorials/ja/types/enums.md` の「練習問題」の解答例 -/
def tutorialWeekend : ExecCase :=
  { name := "tutorial_weekend"
    whole := program (["import std::io::println;", ""] ++ weekendDecls ++ [
      "",
      "int main() {",
      "    Day today = Day::Saturday;",
      "    if (is_weekend(today)) {",
      "        println(\"It's weekend!\");",
      "    } else {",
      "        println(\"Work day...\");",
      "    }",
      "    return 0;",
      "}" ])
    expect := [Line.exact "It's weekend!" "Day::Saturday を入れた変数を is_weekend へ渡す"] }

/-- `Day` のメンバの名前（宣言の順） -/
def dayNames : List String := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

/-- `Day` のメンバの値（全て省いているので、`0` から順に割り当てられる） -/
def dayValues : List Int := Spec.Enum.assign (dayNames.map fun _ => none)

/-- `is_weekend` の結果を、規則から求める（値が `Saturday` か `Sunday` の値と同じなら真） -/
def weekendLine (name : String) : String :=
  let value := fun (n : String) => (dayNames.zip dayValues).lookup n
  if value name == value "Saturday" || value name == value "Sunday" then "true" else "false"

/-- 同じ関数へ、全てのメンバを渡す（`main` は足したもの） -/
def tutorialWeekendRest : ExecCase :=
  { name := "tutorial_weekend_rest"
    whole := program (["import std::io::println;", ""] ++ weekendDecls ++ [
      "",
      "int main() {" ] ++
      dayNames.map (fun n => s!"    println(\"\{is_weekend(Day::{n})}\");") ++ [
      "    return 0;",
      "}" ])
    expect := dayNames.map fun n => Line.exact (weekendLine n) s!"is_weekend(Day::{n})" }

/-- バリアントに割り当てられる値と、`int` の値の照合の例 -/
def exampleValueCases : List ExecCase :=
  [tutorialAutoIncrement, tutorialAutoIncrementRest, tutorialNested, tutorialStatusPattern, tutorialStatusPatternRest]

/-- `int` の値を、バリアントの名前のパターンで照合する例 -/
def exampleMatchCases : List ExecCase :=
  [tutorialColorWildcard, tutorialTrafficLight, tutorialHttpStatus, tutorialGameState]

/-- enumの値を、`switch`、`match`、`==` で調べる例 -/
def exampleSwitchCases : List ExecCase :=
  [tutorialSwitchStatus, tutorialSwitchElse, tutorialMatchSafe, tutorialDefinition, tutorialWeekend, tutorialWeekendRest]

/-- チュートリアルの例の全て -/
def exampleCases : List ExecCase := exampleValueCases ++ exampleMatchCases ++ exampleSwitchCases

-- 期待値
#guard tutorialAutoIncrementRest.expect.map (·.text) == ["East: 1", "West: 11", "1 2 4"]
#guard tutorialHttpStatus.expect.map (·.text) ==
  ["Success", "Page not found", "Server error", "Client error: 403", "Server error: 503", "Other status: 100", "Page not found"]
#guard tutorialWeekendRest.expect.map (·.text) == ["false", "false", "false", "false", "false", "true", "true"]
-- チュートリアルの `Direction` の宣言の注釈の値は、定義で求めた値と同じである
#guard Spec.Enum.assign [none, none, some 10, none] == [0, 1, 10, 11]
-- 例の名前は重ならない
#guard (dedup (exampleCases.map (·.name))).length == exampleCases.length
-- どの例も、1つのプログラムとして動かす
#guard exampleCases.all (·.whole.isSome)
-- 期待する出力に、目印と紛れる行は無い
#guard exampleCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"

end CmVerify.Items.Cm.Conv05
