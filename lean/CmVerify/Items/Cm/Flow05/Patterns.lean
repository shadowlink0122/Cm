import CmVerify.Item

/-!
# CM-FLOW-05 のうち、パターンに書く名前とリテラルの検査

式形式の `match` のパターンに書いた名前とリテラルを、判別する値の型と照らし合わせることを確かめる。

根拠は次のとおりである。

- `docs/tutorials/ja/types/enums.md` の「match式での利用（推奨）」（全てのパターンを網羅しているかを、コンパイラがチェックする）と、「異なるEnum型間の代入」（名前が異なるenumは、別の型として扱われる）
- `docs/design/CANONICAL_SPEC.md` の10.16節（ユニットバリアントは、ペイロードの無い、そのenum型の値である）、10.2節（比較で浮動小数と整数が混ざるときは、整数を浮動小数へ変換する）、5節（`typedef` は、C++互換の型の別名である）

検査は、次の4つに分かれる。

- `refused_name_<名前>` と `accepted_name_<名前>`: パターンの1か所だけが違う、誤った形と正しい形の対
- `alias_<名前>`: `typedef` の別名の型の値と、別名の名前で書いたパターン
- `own_<名前>`: 組み込みの `Result`、`Option` と同じ名前で、自分で宣言したenum
- `undecided_<名前>`: 浮動小数の値と整数のパターンの組と、その逆（受け付けるなら、数として比べた結果になる。拒否してもよい）
-/

namespace CmVerify.Items.Cm.Flow05

/-- 1か所だけが違う、誤った形と正しい形の対 -/
structure Slip where
  name : String
  /-- 判別する値の型 -/
  type : String
  /-- アーム（`@` に、誤った書き方か、正しい書き方が入る） -/
  arms : List String
  bad : String
  good : String
  /-- 渡す値と、正しい形の `match` の値 -/
  calls : List (String × String)
  decls : List String := []
  before : List String := []
  deriving Inhabited

/-- 判別する値を受け取り、`match` の値を返す関数 -/
def namingFn (fn type : String) (arms : List String) : String := s!"string {fn}({type} v) \{\n    return match (v) \{\n" ++ String.join (arms.map fun a => s!"        {a},\n") ++ "    };\n}"

/-- `match` の値を1行ずつ出力する検査 -/
def picked (name fn type : String) (arms : List String) (calls : List (String × String)) (decls before : List String := []) : ExecCase :=
  { name, decls := decls ++ [namingFn fn type arms], body := before ++ calls.map (fun (v, _) => "println(" ++ fn ++ "(" ++ v ++ "));"), expect := calls.map fun (v, l) => .exact l s!"`{v}` を判別した値" }

def Slip.refused (s : Slip) : ExecCase :=
  { picked s!"refused_name_{s.name}" "f" s.type (s.arms.map (·.replace "@" s.bad)) s.calls s.decls s.before with expect := [], ending := .reject ["error: "] }

def Slip.accepted (s : Slip) : ExecCase := picked s!"accepted_name_{s.name}" s!"pick_{s.name}" s.type (s.arms.map (·.replace "@" s.good)) s.calls s.decls s.before

def color := "enum Color { Red, Green, Blue }"
/-- `Color` と同じ名前のバリアントを、違う順に並べたenum -/
def tone := "enum Tone { Blue, Green, Red }"
def shape := "enum Shape { Dot, Circle(int), Name(string) }"
/-- `Shape` と同じ位置に、違う型のペイロードを持つenum -/
def event := "enum Event { Quit, Key(char), Text(string) }"

def slips : List Slip :=
  let red := [("Color::Red", "red"), ("Color::Blue", "rest")]
  let dot := [("Shape::Dot", "dot"), ("Shape::Circle(4)", "rest")]
  let round := [("Shape::Circle(65)", "one 65"), ("Shape::Dot", "rest")]
  let one := [("1", "one"), ("2", "rest")]
  let some4 := ["Option<int> full = Option::Some(4);", "Option<int> none = Option::None;"]
  let ok4 := ["Result<int, string> ok = Result::Ok(4);", "Result<int, string> err = Result::Err(\"bad\");"]
  let texts := ["string a = \"1\";", "string b = \"2\";"]
  let value := "typedef Value = int | string;"
  [ -- 別のenumのバリアント
    { name := "foreign_one", type := "Color", arms := ["@ => \"red\"", "_ => \"rest\""], bad := "Tone::Red", good := "Color::Red", calls := red, decls := [color, tone] },
    { name := "foreign_all", type := "Color", arms := ["@::Red => \"red\"", "@::Green => \"green\"", "@::Blue => \"blue\""], bad := "Tone", good := "Color", calls := [("Color::Red", "red"), ("Color::Green", "green"), ("Color::Blue", "blue")], decls := [color, tone] },
    { name := "foreign_or", type := "Color", arms := ["Color::Green | @ => \"warm\"", "_ => \"rest\""], bad := "Tone::Red", good := "Color::Red", calls := [("Color::Red", "warm"), ("Color::Blue", "rest")], decls := [color, tone] },
    { name := "foreign_guard", type := "Color", arms := ["@ if g_on => \"red\"", "_ => \"rest\""], bad := "Tone::Red", good := "Color::Red", calls := red, decls := [color, tone, "bool g_on = true;"] },
    { name := "foreign_unit", type := "Shape", arms := ["@ => \"dot\"", "_ => \"rest\""], bad := "Event::Quit", good := "Shape::Dot", calls := dot, decls := [shape, event] },
    { name := "foreign_payload", type := "Shape", arms := ["@(k) => \"one {k}\"", "_ => \"rest\""], bad := "Event::Key", good := "Shape::Circle", calls := round, decls := [shape, event] },
    { name := "foreign_option", type := "Option<int>", arms := ["@ => \"none\"", "_ => \"rest\""], bad := "Color::Red", good := "Option::None", calls := [("none", "none"), ("full", "rest")], decls := [color], before := some4 },
    { name := "foreign_result", type := "Result<int, string>", arms := ["@(x) => \"one {x}\"", "_ => \"rest\""], bad := "Option::Some", good := "Result::Ok", calls := [("ok", "one 4"), ("err", "rest")], before := ok4 },
    -- 宣言に無い名前
    { name := "unknown_enum", type := "Color", arms := ["@ => \"red\"", "_ => \"rest\""], bad := "Colour::Red", good := "Color::Red", calls := red, decls := [color] },
    { name := "unknown_one", type := "Color", arms := ["@ => \"red\"", "_ => \"rest\""], bad := "Color::Rde", good := "Color::Red", calls := red, decls := [color] },
    { name := "unknown_or", type := "Color", arms := ["Color::Green | @ => \"warm\"", "_ => \"rest\""], bad := "Color::Rde", good := "Color::Red", calls := [("Color::Red", "warm"), ("Color::Blue", "rest")], decls := [color] },
    { name := "unknown_payload", type := "Shape", arms := ["@(k) => \"one {k}\"", "_ => \"rest\""], bad := "Shape::Circel", good := "Shape::Circle", calls := round, decls := [shape] },
    { name := "unknown_option", type := "Option<int>", arms := ["@ => \"none\"", "_ => \"rest\""], bad := "Option::Nothing", good := "Option::None", calls := [("none", "none"), ("full", "rest")], before := some4 },
    { name := "unknown_result", type := "Result<int, string>", arms := ["@(e) => \"err {e}\"", "_ => \"rest\""], bad := "Result::Error", good := "Result::Err", calls := [("err", "err bad"), ("ok", "rest")], before := ok4 },
    -- 判別する値の型と違う種類のパターン
    { name := "kind_bool_enum", type := "bool", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "Color::Red", good := "true", calls := [("true", "one"), ("false", "rest")], decls := [color] },
    { name := "kind_string_enum", type := "string", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "Color::Red", good := "\"1\"", calls := [("a", "one"), ("b", "rest")], decls := [color], before := texts },
    { name := "kind_int_string", type := "int", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "\"1\"", good := "1", calls := one },
    { name := "kind_string_int", type := "string", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "1", good := "\"1\"", calls := [("a", "one"), ("b", "rest")], before := texts },
    { name := "kind_payload_int", type := "Shape", arms := ["@ => \"dot\"", "_ => \"rest\""], bad := "0", good := "Shape::Dot", calls := dot, decls := [shape] },
    { name := "kind_int_payload", type := "int", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "Shape::Circle(r)", good := "1", calls := one, decls := [shape] },
    { name := "kind_union_missing", type := "Value", arms := ["@ d => \"one\"", "_ => \"rest\""], bad := "double", good := "int", calls := [("1 as Value", "one"), ("a as Value", "rest")], decls := [value], before := texts },
    -- 束縛の数
    { name := "binding_unit", type := "Shape", arms := ["@ => \"dot\"", "_ => \"rest\""], bad := "Shape::Dot(x)", good := "Shape::Dot", calls := dot, decls := [shape] },
    { name := "binding_value", type := "Color", arms := ["@ => \"red\"", "_ => \"rest\""], bad := "Color::Red(x)", good := "Color::Red", calls := red, decls := [color] },
    { name := "binding_none", type := "Option<int>", arms := ["@ => \"none\"", "_ => \"rest\""], bad := "Option::None(x)", good := "Option::None", calls := [("none", "none"), ("full", "rest")], before := some4 },
    { name := "binding_two", type := "Shape", arms := ["@ => \"one {x}\"", "_ => \"rest\""], bad := "Shape::Circle(x, y)", good := "Shape::Circle(x)", calls := round, decls := [shape] },
    { name := "binding_empty", type := "Shape", arms := ["@ => \"one\"", "_ => \"rest\""], bad := "Shape::Circle()", good := "Shape::Circle(_)", calls := [("Shape::Circle(4)", "one"), ("Shape::Dot", "rest")], decls := [shape] } ]

/-- 別名の型の値を元の名前のパターンで判別する形（`_value`）と、パターンも別名の名前で書く形（1つずつ別のプログラムにする） -/
def aliasCases : List ExecCase :=
  let units := fun (n : String) => ["Red", "Green", "Blue"].map fun v => s!"{n}::{v} => \"{v}\""
  let forms := fun (n : String) => [n ++ "::Circle(r) => \"circle {r}\"", n ++ "::Name(t) => \"name {t}\"", n ++ "::Dot => \"dot\""]
  let options := fun (n : String) => [n ++ "::Some(x) => \"some {x}\"", n ++ "::None => \"none\""]
  let colors := ["Red", "Green", "Blue"].map fun v => (s!"Color::{v}", v)
  let shapes := [("Shape::Circle(4)", "circle 4"), ("Shape::Name(\"nm\")", "name nm"), ("Shape::Dot", "dot")]
  let some4 := ["Maybe full = Option::Some(4);", "Maybe none = Option::None;"]
  let found := [("full", "some 4"), ("none", "none")]
  [ picked "alias_unit_value" "f" "Hue" (units "Color") colors [color, "typedef Hue = Color;"], picked "alias_unit" "f" "Hue" (units "Hue") colors [color, "typedef Hue = Color;"],
    picked "alias_payload_value" "f" "Form" (forms "Shape") shapes [shape, "typedef Form = Shape;"], picked "alias_payload" "f" "Form" (forms "Form") shapes [shape, "typedef Form = Shape;"],
    picked "alias_option_value" "f" "Maybe" (options "Option") found ["typedef Maybe = Option<int>;"] some4, picked "alias_option" "f" "Maybe" (options "Maybe") found ["typedef Maybe = Option<int>;"] some4 ]

/-- 組み込みの名前のenumを、自分で宣言したプログラム（1つずつ別のプログラムにする） -/
def ownCases : List ExecCase := [
  picked "own_result_plain" "f" "Result" ["Result::Win => \"win\"", "Result::Lose => \"lose\"", "Result::Draw => \"draw\""] [("Result::Win", "win"), ("Result::Lose", "lose"), ("Result::Draw", "draw")] ["enum Result { Win, Lose, Draw }"],
  picked "own_result_payload" "f" "Result" ["Result::Win(n) => \"win {n}\"", "Result::Lose => \"lose\"", "Result::Draw => \"draw\""] [("Result::Win(3)", "win 3"), ("Result::Lose", "lose"), ("Result::Draw", "draw")] ["enum Result { Win(int), Lose, Draw }"],
  picked "own_result_generic" "f" "Result<int>" ["Result::Done(n) => \"done {n}\"", "Result::Waiting => \"waiting\""] [("done", "done 3"), ("waiting", "waiting")] ["enum Result<T> { Waiting, Done(T) }"] ["Result<int> done = Result::Done(3);", "Result<int> waiting = Result::Waiting;"],
  picked "own_option_plain" "f" "Option" ["Option::On => \"on\"", "Option::Off => \"off\""] [("Option::On", "on"), ("Option::Off", "off")] ["enum Option { On, Off }"],
  picked "own_option_same" "f" "Option<int>" ["Option::Some(n) => \"some {n}\"", "Option::None => \"none\""] [("full", "some 1"), ("none", "none")] ["enum Option<T> { Some(T), None }"] ["Option<int> full = Option::Some(1);", "Option<int> none = Option::None;"],
  -- 組み込みと逆の順に並べた宣言（自分の宣言が優先される）
  picked "own_option_reversed" "f" "Option<int>" ["Option::Some(n) => \"some {n}\"", "Option::None => \"none\""] [("full", "some 1"), ("none", "none")] ["enum Option<T> { None, Some(T) }"] ["Option<int> full = Option::Some(1);", "Option<int> none = Option::None;"] ]

/-- 呼び出しを、並びを変えて3回繰り返す（前の呼び出しがメモリに残した値を読む不具合が、偶然に正しい結果にならないようにする） -/
def again (calls : List α) : List α := calls ++ calls.reverse ++ calls

/-- 浮動小数の値と整数のパターンの組と、その逆（1つずつ別のプログラムにする） -/
def mixedCases : List ExecCase :=
  let mixed := fun (name type : String) (arms : List String) (calls : List (String × String)) => { picked s!"undecided_{name}" "f" type arms (again calls) with ending := .rejectOr ["error: "] }
  let floats := ["double", "float", "udouble", "ufloat"]
  floats.map (fun t => mixed s!"{t}_literal" t ["0 => \"zero\"", "2 => \"two\"", "_ => \"rest\""] [(s!"0.0 as {t}", "zero"), (s!"2.0 as {t}", "two"), (s!"2.5 as {t}", "rest")]) ++
  floats.map (fun t => mixed s!"{t}_range" t ["1...5 => \"low\"", "_ => \"rest\""] [(s!"1.0 as {t}", "low"), (s!"2.5 as {t}", "low"), (s!"5.5 as {t}", "rest")]) ++
  [ mixed "int_literal" "int" ["1.0 => \"one\"", "2.5 => \"half\"", "_ => \"rest\""] [("1", "one"), ("2", "rest")],
    mixed "int_range" "int" ["0.5...2.5 => \"low\"", "_ => \"rest\""] [("1", "low"), ("2", "low"), ("0", "rest"), ("3", "rest")] ]

def nameCases : List ExecCase := slips.map (·.accepted)
def nameRefusals : List ExecCase := slips.map (·.refused)

-- 誤った形と正しい形は、どちらもパターンの1か所だけが違う
#guard slips.all fun s => s.bad != s.good && (s.arms.filter fun a => (a.splitOn "@").length > 1).length ≥ 1

end CmVerify.Items.Cm.Flow05
