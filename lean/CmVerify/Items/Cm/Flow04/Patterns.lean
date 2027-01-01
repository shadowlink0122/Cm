import CmVerify.Items.Cm.Flow04.Examples

/-!
# CM-FLOW-04 のうち、パターンに書く名前とリテラルの検査

根拠は次のとおりである。

- `docs/tutorials/ja/types/enums.md` の「match式での利用（推奨）」（全てのパターンを網羅しているかを、コンパイラがチェックする）と、「異なるEnum型間の代入」（名前が異なるenumは、別の型として扱われる）
- `docs/design/CANONICAL_SPEC.md` の10.16節（ユニットバリアントは、ペイロードの無い、そのenum型の値である）、10.2節（比較で浮動小数と整数が混ざるときは、整数を浮動小数へ変換する）、5節（`typedef` は、C++互換の型の別名である）

検査は、次の4つに分かれる。

- `refused_pattern_<名前>` と `accepted_pattern_<名前>`: パターンの1か所だけが違う、誤った形と正しい形の対
  - `foreign_`: 判別する値と別のenumのバリアント
  - `unknown_`: 宣言に無い名前
  - `kind_`: 判別する値の型と違う種類のパターン
  - `binding_`: ペイロードの無いバリアントに書いた束縛など
- `alias_<名前>`: `typedef` の別名の型の値と、別名の名前で書いたパターン
- `own_<名前>`: 組み込みの `Result`、`Option` と同じ名前で、自分で宣言したenum
- `undecided_<名前>`: 浮動小数の値と整数のパターンの組と、その逆（受け付けるなら、数として比べた結果になる。拒否してもよい）
-/

namespace CmVerify.Items.Cm.Flow04

/-- 1か所だけが違う、誤った形と正しい形の対 -/
structure Slip where
  name : String
  /-- 判別する値の型 -/
  type : String
  /-- アーム（`@` に、誤った書き方か、正しい書き方が入る） -/
  arms : List String
  bad : String
  good : String
  /-- 渡す値と、正しい形で出力する行 -/
  calls : List (String × String)
  decls : List String := []
  before : List String := []
  deriving Inhabited

def Slip.refused (s : Slip) : ExecCase :=
  { name := s!"refused_pattern_{s.name}", decls := s.decls ++ [matching s!"void f({s.type} v)" "v" (s.arms.map (·.replace "@" s.bad))]
    body := s.before ++ s.calls.map (fun (v, _) => s!"f({v});"), expect := [], ending := .reject ["error: "] }

def Slip.accepted (s : Slip) : ExecCase :=
  called s!"accepted_pattern_{s.name}" s!"pick_{s.name}" (s.calls.map fun (v, l) => (v, [l]))
    (s.decls ++ [matching s!"void pick_{s.name}({s.type} v)" "v" (s.arms.map (·.replace "@" s.good))]) s.before

/-- 検査で使うenumの宣言 -/
def color := "enum Color { Red, Green, Blue }"
/-- `Color` と同じ名前のバリアントを、違う順に並べたenum -/
def tone := "enum Tone { Blue, Green, Red }"
def shape := "enum Shape { Dot, Circle(int), Name(string) }"
/-- `Shape` と同じ位置に、違う型のペイロードを持つenum -/
def event := "enum Event { Quit, Key(char), Text(string) }"
def box := "enum Box<T> { Full(T), Empty }"
def crate := "enum Crate<T> { Empty, Full(T) }"

/-- `println` だけのアーム -/
def say (pattern text : String) : String := s!"{pattern} => println(\"{text}\"),"

def slips : List Slip :=
  let colors := [color, tone]
  let shapes := [shape, event]
  let red := [("Color::Red", "red"), ("Color::Blue", "rest")]
  let some4 := ["Option<int> full = Option::Some(4);", "Option<int> none = Option::None;"]
  let ok4 := ["Result<int, string> ok = Result::Ok(4);", "Result<int, string> err = Result::Err(\"bad\");"]
  let boxes := ["Box<int> full = Box::Full(4);", "Box<int> empty = Box::Empty;"]
  [ -- 別のenumのバリアント
    { name := "foreign_one", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "Tone::Red", good := "Color::Red", calls := red, decls := colors },
    { name := "foreign_all", type := "Color", arms := [say "@::Red" "red", say "@::Green" "green", say "@::Blue" "blue"], bad := "Tone", good := "Color", calls := [("Color::Red", "red"), ("Color::Green", "green"), ("Color::Blue", "blue")], decls := colors },
    { name := "foreign_last", type := "Color", arms := [say "Color::Red" "red", say "Color::Green" "green", say "@" "blue"], bad := "Tone::Blue", good := "Color::Blue", calls := [("Color::Red", "red"), ("Color::Blue", "blue")], decls := colors },
    { name := "foreign_or", type := "Color", arms := [say "@::Red | @::Green" "warm", say "_" "rest"], bad := "Tone", good := "Color", calls := [("Color::Red", "warm"), ("Color::Blue", "rest")], decls := colors },
    { name := "foreign_second", type := "Color", arms := [say "Color::Green | @" "warm", say "_" "rest"], bad := "Tone::Red", good := "Color::Red", calls := [("Color::Red", "warm"), ("Color::Blue", "rest")], decls := colors },
    { name := "foreign_guard", type := "Color", arms := [say "@ if g_on" "red", say "_" "rest"], bad := "Tone::Red", good := "Color::Red", calls := red, decls := colors ++ ["bool g_on = true;"] },
    { name := "foreign_unit", type := "Shape", arms := [say "@" "dot", say "_" "rest"], bad := "Event::Quit", good := "Shape::Dot", calls := [("Shape::Dot", "dot"), ("Shape::Circle(4)", "rest")], decls := shapes },
    { name := "foreign_payload", type := "Shape", arms := [say "@(k)" "one {k}", say "_" "rest"], bad := "Event::Key", good := "Shape::Circle", calls := [("Shape::Circle(65)", "one 65"), ("Shape::Dot", "rest")], decls := shapes },
    { name := "foreign_ignored", type := "Shape", arms := [say "@(_)" "one", say "_" "rest"], bad := "Event::Key", good := "Shape::Circle", calls := [("Shape::Circle(65)", "one"), ("Shape::Dot", "rest")], decls := shapes },
    { name := "foreign_generic", type := "Box<int>", arms := [say "@(x)" "full {x}", say "_" "rest"], bad := "Crate::Full", good := "Box::Full", calls := [("full", "full 4"), ("empty", "rest")], decls := [box, crate], before := boxes },
    { name := "foreign_option", type := "Option<int>", arms := [say "@" "none", say "_" "rest"], bad := "Color::Red", good := "Option::None", calls := [("none", "none"), ("full", "rest")], decls := [color], before := some4 },
    { name := "foreign_result", type := "Result<int, string>", arms := [say "@(x)" "one {x}", say "_" "rest"], bad := "Option::Some", good := "Result::Ok", calls := [("ok", "one 4"), ("err", "rest")], before := ok4 },
    { name := "foreign_none", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "Option::None", good := "Color::Red", calls := red, decls := [color] },
    -- 宣言に無い名前
    { name := "unknown_enum", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "Colour::Red", good := "Color::Red", calls := red, decls := [color] },
    { name := "unknown_one", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "Color::Rde", good := "Color::Red", calls := red, decls := [color] },
    { name := "unknown_or", type := "Color", arms := [say "Color::Green | @" "warm", say "_" "rest"], bad := "Color::Rde", good := "Color::Red", calls := [("Color::Red", "warm"), ("Color::Blue", "rest")], decls := [color] },
    { name := "unknown_guard", type := "Color", arms := [say "@ if g_on" "red", say "_" "rest"], bad := "Color::Rde", good := "Color::Red", calls := red, decls := [color, "bool g_on = true;"] },
    { name := "unknown_unit", type := "Shape", arms := [say "@" "dot", say "_" "rest"], bad := "Shape::Dott", good := "Shape::Dot", calls := [("Shape::Dot", "dot"), ("Shape::Circle(4)", "rest")], decls := [shape] },
    { name := "unknown_payload", type := "Shape", arms := [say "@(r)" "circle {r}", say "_" "rest"], bad := "Shape::Circel", good := "Shape::Circle", calls := [("Shape::Circle(4)", "circle 4"), ("Shape::Dot", "rest")], decls := [shape] },
    { name := "unknown_option", type := "Option<int>", arms := [say "@" "none", say "_" "rest"], bad := "Option::Nothing", good := "Option::None", calls := [("none", "none"), ("full", "rest")], before := some4 },
    { name := "unknown_result", type := "Result<int, string>", arms := [say "@(e)" "err {e}", say "_" "rest"], bad := "Result::Error", good := "Result::Err", calls := [("err", "err bad"), ("ok", "rest")], before := ok4 },
    { name := "unknown_generic", type := "Box<int>", arms := [say "@(x)" "full {x}", say "_" "rest"], bad := "Box::Fill", good := "Box::Full", calls := [("full", "full 4"), ("empty", "rest")], decls := [box], before := boxes },
    -- 文書の「Enum値パターン」のように、`int` の値をバリアントと比べる形でも、名前は宣言にあるものだけを書ける
    { name := "unknown_int", type := "int", arms := [say "@" "one", say "_" "rest"], bad := "Color::Gren", good := "Color::Green", calls := [("1", "one"), ("0", "rest")], decls := [color] },
    -- 判別する値の型と違う種類のパターン
    { name := "kind_string_enum", type := "string", arms := [say "@" "one", say "_" "rest"], bad := "Color::Red", good := "\"a\"", calls := [("a", "one"), ("b", "rest")], decls := [color], before := ["string a = \"a\";", "string b = \"b\";"] },
    { name := "kind_struct_enum", type := "Point", arms := [say "@" "one", say "_" "rest"], bad := "Color::Red", good := "p if p.x == 1", calls := [("Point{x: 1}", "one"), ("Point{x: 2}", "rest")], decls := [color, "struct Point { int x; }"] },
    { name := "kind_bool_enum", type := "bool", arms := [say "@" "one", say "_" "rest"], bad := "Color::Red", good := "true", calls := [("true", "one"), ("false", "rest")], decls := [color] },
    { name := "kind_double_enum", type := "double", arms := [say "@" "one", say "_" "rest"], bad := "Color::Red", good := "1.5", calls := [("1.5", "one"), ("0.0", "rest")], decls := [color] },
    { name := "kind_union_enum", type := "Value", arms := [say "@" "one", say "_" "rest"], bad := "Color::Red", good := "int i", calls := [("1 as Value", "one"), ("s as Value", "rest")], decls := [color, "typedef Value = int | string;"], before := ["string s = \"s\";"] },
    { name := "kind_int_string", type := "int", arms := [say "@" "one", say "_" "rest"], bad := "\"1\"", good := "1", calls := [("1", "one"), ("2", "rest")] },
    { name := "kind_string_int", type := "string", arms := [say "@" "one", say "_" "rest"], bad := "1", good := "\"1\"", calls := [("a", "one"), ("b", "rest")], before := ["string a = \"1\";", "string b = \"2\";"] },
    { name := "kind_bool_string", type := "bool", arms := [say "@" "one", say "_" "rest"], bad := "\"true\"", good := "true", calls := [("true", "one"), ("false", "rest")] },
    { name := "kind_enum_string", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "\"Red\"", good := "Color::Red", calls := red, decls := [color] },
    { name := "kind_payload_int", type := "Shape", arms := [say "@" "dot", say "_" "rest"], bad := "0", good := "Shape::Dot", calls := [("Shape::Dot", "dot"), ("Shape::Circle(4)", "rest")], decls := [shape] },
    { name := "kind_int_payload", type := "int", arms := [say "@" "one", say "_" "rest"], bad := "Shape::Circle(r)", good := "1", calls := [("1", "one"), ("2", "rest")], decls := [shape] },
    { name := "kind_union_missing", type := "Value", arms := [say "@ d" "one", say "_" "rest"], bad := "double", good := "int", calls := [("1 as Value", "one"), ("s as Value", "rest")], decls := ["typedef Value = int | string;"], before := ["string s = \"s\";"] },
    -- 束縛の数
    { name := "binding_unit", type := "Shape", arms := [say "@" "dot", say "_" "rest"], bad := "Shape::Dot(x)", good := "Shape::Dot", calls := [("Shape::Dot", "dot"), ("Shape::Circle(4)", "rest")], decls := [shape] },
    { name := "binding_value", type := "Color", arms := [say "@" "red", say "_" "rest"], bad := "Color::Red(x)", good := "Color::Red", calls := red, decls := [color] },
    { name := "binding_none", type := "Option<int>", arms := [say "@" "none", say "_" "rest"], bad := "Option::None(x)", good := "Option::None", calls := [("none", "none"), ("full", "rest")], before := some4 },
    { name := "binding_two", type := "Shape", arms := [say "@" "circle {x}", say "_" "rest"], bad := "Shape::Circle(x, y)", good := "Shape::Circle(x)", calls := [("Shape::Circle(4)", "circle 4"), ("Shape::Dot", "rest")], decls := [shape] },
    { name := "binding_empty", type := "Shape", arms := [say "@" "circle", say "_" "rest"], bad := "Shape::Circle()", good := "Shape::Circle(_)", calls := [("Shape::Circle(4)", "circle"), ("Shape::Dot", "rest")], decls := [shape] } ]

/-- 別名の型の値を元の名前のパターンで判別する形（`_value`）と、パターンも別名の名前で書く形（1つずつ別のプログラムにする） -/
def aliasCases : List ExecCase :=
  let alias := fun (name type : String) (arms : List String) (calls : List (String × String)) (decls before : List String) =>
    called s!"alias_{name}" "f" (calls.map fun (v, l) => (v, [l])) (decls ++ [matching s!"void f({type} v)" "v" arms]) before
  let units := fun (n : String) => ["Red", "Green", "Blue"].map fun v => say s!"{n}::{v}" v
  let forms := fun (n : String) => [say s!"{n}::Circle(r)" "circle {r}", say s!"{n}::Name(t)" "name {t}", say s!"{n}::Dot" "dot"]
  let options := fun (n : String) => [say s!"{n}::Some(x)" "some {x}", say s!"{n}::None" "none"]
  let colors := ["Red", "Green", "Blue"].map fun v => (s!"Color::{v}", v)
  let shapes := [("Shape::Circle(4)", "circle 4"), ("Shape::Name(\"nm\")", "name nm"), ("Shape::Dot", "dot")]
  let some4 := ["Maybe full = Option::Some(4);", "Maybe none = Option::None;"]
  let found := [("full", "some 4"), ("none", "none")]
  [ alias "unit_value" "Hue" (units "Color") colors [color, "typedef Hue = Color;"] [],
    alias "unit" "Hue" (units "Hue") colors [color, "typedef Hue = Color;"] [],
    alias "payload_value" "Form" (forms "Shape") shapes [shape, "typedef Form = Shape;"] [],
    alias "payload" "Form" (forms "Form") shapes [shape, "typedef Form = Shape;"] [],
    alias "option_value" "Maybe" (options "Option") found ["typedef Maybe = Option<int>;"] some4,
    alias "option" "Maybe" (options "Maybe") found ["typedef Maybe = Option<int>;"] some4 ]

/-- 組み込みの名前のenumを、自分で宣言したプログラム（1つずつ別のプログラムにする） -/
def ownCases : List ExecCase :=
  let own := fun (name decl type : String) (arms before : List String) (calls : List (String × String)) =>
    called s!"own_{name}" "f" (calls.map fun (v, l) => (v, [l])) [decl, matching s!"void f({type} v)" "v" arms] before
  [ own "result_plain" "enum Result { Win, Lose, Draw }" "Result" [say "Result::Win" "win", say "Result::Lose" "lose", say "Result::Draw" "draw"] [] [("Result::Win", "win"), ("Result::Lose", "lose"), ("Result::Draw", "draw")],
    own "result_rest" "enum Result { Win, Lose, Draw }" "Result" [say "Result::Lose" "lose", say "_" "rest"] [] [("Result::Win", "rest"), ("Result::Lose", "lose"), ("Result::Draw", "rest")],
    own "result_payload" "enum Result { Win(int), Lose, Draw }" "Result" [say "Result::Win(n)" "win {n}", say "Result::Lose" "lose", say "Result::Draw" "draw"] [] [("Result::Win(3)", "win 3"), ("Result::Lose", "lose"), ("Result::Draw", "draw")],
    own "result_generic" "enum Result<T> { Waiting, Done(T) }" "Result<int>" [say "Result::Done(n)" "done {n}", say "Result::Waiting" "waiting"] ["Result<int> done = Result::Done(3);", "Result<int> waiting = Result::Waiting;"] [("done", "done 3"), ("waiting", "waiting")],
    own "result_same" "enum Result<T, E> { Ok(T), Err(E) }" "Result<int, string>" [say "Result::Ok(n)" "ok {n}", say "Result::Err(e)" "err {e}"] ["Result<int, string> ok = Result::Ok(1);", "Result<int, string> err = Result::Err(\"bad\");"] [("ok", "ok 1"), ("err", "err bad")],
    own "option_plain" "enum Option { On, Off }" "Option" [say "Option::On" "on", say "Option::Off" "off"] [] [("Option::On", "on"), ("Option::Off", "off")],
    own "option_same" "enum Option<T> { Some(T), None }" "Option<int>" [say "Option::Some(n)" "some {n}", say "Option::None" "none"] ["Option<int> full = Option::Some(1);", "Option<int> none = Option::None;"] [("full", "some 1"), ("none", "none")] ]

/-- 呼び出しを、並びを変えて3回繰り返す（前の呼び出しがメモリに残した値を読む不具合が、偶然に正しい結果にならないようにする） -/
def again (calls : List α) : List α := calls ++ calls.reverse ++ calls

/-- 浮動小数の値と整数のパターンの組と、その逆（1つずつ別のプログラムにする） -/
def mixedCases : List ExecCase :=
  let mixed := fun (name type : String) (arms : List String) (calls : List (String × String)) =>
    { called s!"undecided_{name}" "f" ((again calls).map fun (v, l) => (v, [l])) [matching s!"void f({type} v)" "v" arms] with ending := .rejectOr ["error: "] }
  let floats := ["double", "float", "udouble", "ufloat"]
  floats.map (fun t => mixed s!"{t}_literal" t [say "0" "zero", say "2" "two", say "_" "rest"] [(s!"0.0 as {t}", "zero"), (s!"2.0 as {t}", "two"), (s!"2.5 as {t}", "rest")]) ++
  floats.map (fun t => mixed s!"{t}_range" t [say "1...5" "low", say "_" "rest"] [(s!"1.0 as {t}", "low"), (s!"2.5 as {t}", "low"), (s!"5.0 as {t}", "low"), (s!"5.5 as {t}", "rest")]) ++
  [ mixed "double_or" "double" [say "1 | 3" "odd", say "_" "rest"] [("1.0", "odd"), ("3.0", "odd"), ("2.0", "rest")],
    mixed "double_negative" "double" [say "-1" "minus", say "_" "rest"] [("-1.0", "minus"), ("1.0", "rest")],
    mixed "int_literal" "int" [say "1.0" "one", say "2.5" "half", say "_" "rest"] [("1", "one"), ("2", "rest")],
    mixed "int_range" "int" [say "0.5...2.5" "low", say "_" "rest"] [("1", "low"), ("2", "low"), ("0", "rest"), ("3", "rest")] ]

def patternCases : List ExecCase := slips.map (·.accepted)
def patternRefusals : List ExecCase := slips.map (·.refused)

-- 誤った形と正しい形は、どちらもパターンの1か所だけが違う
#guard slips.all fun s => s.bad != s.good && (s.arms.filter fun a => (a.splitOn "@").length > 1).length ≥ 1

end CmVerify.Items.Cm.Flow04
