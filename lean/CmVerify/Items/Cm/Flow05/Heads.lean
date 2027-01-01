import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-05 のうち、判別式の型とパターン

判別式の型ごとに、使えるパターンを並べた式形式の `match` を関数にし、値ごとに呼び出して、どのアームが選ばれるかを確かめる。
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen
open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Pat)

/-! ## 整数 -/

/-- 整数の型と、最小の値、最大の値 -/
def ranges : List (String × Int × Int) :=
  [("tiny", -128, 127), ("utiny", 0, 255), ("short", -32768, 32767), ("ushort", 0, 65535), ("int", -2147483648, 2147483647), ("uint", 0, 4294967295),
    ("long", -9223372036854775808, 9223372036854775807), ("ulong", 0, 18446744073709551615)]

/-- パターンの並びのうち、最初に一致するものの番号（どれにも一致しなければ、`_` のアームの番号） -/
def firstHit (arms : List (List Pat)) (v : Int) : Nat := (arms.findIdx? fun ps => ps.any (·.hit v)).getD arms.length

/-- 整数の型の検査（リテラル、両端を含む範囲、`|` で並べたパターン、`_`） -/
def integerCases : List ExecCase :=
  ranges.map fun (type, lo, hi) =>
    let arms : List (List Pat) := [[.one lo], [.one hi], [.range 2 5], [.one 1, .one (hi - 1)], [.range (lo + 6) (lo + 8), .one (hi - 3)], [.range 4 9]]
    let values := dedup [lo, lo + 1, lo + 5, lo + 6, lo + 7, lo + 8, lo + 9, 1, 2, 5, 6, 9, 10, hi - 4, hi - 3, hi - 2, hi - 1, hi]
    let text := arms.zipIdx.map fun (ps, k) => s!"        {patsText ps} => {k},"
    written s!"by_{type}" (values.map fun v => s!"println(\"= \{by_{type}({v})}\");") (values.map fun v => s!"= {firstHit arms v}")
      [s!"int by_{type}({type} v) \{\n    return match (v) \{\n{"\n".intercalate text}\n        _ => {arms.length},\n    };\n}"]

/-! ## 整数の他の型 -/

/-- 値と、選ばれるアームの値を並べた検査（アームの値は `int`） -/
structure Dial where
  name : String
  /-- 判別式の型 -/
  type : String
  /-- アームのソース -/
  arms : List String
  /-- 値のソースと、選ばれるアームの値 -/
  calls : List (String × Int)
  decls : List String := []
  /-- 呼び出しの前に書く文 -/
  before : List String := []

def Dial.toCase (d : Dial) : ExecCase :=
  let fn := s!"by_{d.name}"
  written fn (d.before ++ d.calls.map fun (v, _) => s!"println(\"= \{{fn}({v})}\");") (d.calls.map fun (_, r) => s!"= {r}")
    (d.decls ++ [s!"int {fn}({d.type} v) \{\n    return match (v) \{\n{"\n".intercalate (d.arms.map ("        " ++ · ++ ","))}\n    };\n}"])

def shapeDecl : String := "enum Shape { Nothing, Circle(int), Name(string), Spot(Place2) }"

def dials : List Dial :=
  let level := "enum Level { Low = 3, Mid = 10, High, Top = -4 }"
  let shape := ["struct Place2 { int x; int y; }", shapeDecl]
  let value := "typedef Value = int | string | bool;"
  [ { name := "bool", type := "bool", arms := ["true => 1", "false => 2"], calls := [("true", 1), ("false", 2)] },
    { name := "bool_rest", type := "bool", arms := ["false => 1", "_ => 2"], calls := [("true", 2), ("false", 1)] },
    { name := "char", type := "char", arms := ["'a' => 1", "'b' | 'c' => 2", "'0'...'9' => 3", "' ' => 4", "_ => 5"]
      calls := [("'a'", 1), ("'b'", 2), ("'c'", 2), ("'0'", 3), ("'5'", 3), ("'9'", 3), ("' '", 4), ("'d'", 5), ("':'", 5)] },
    { name := "string", type := "string", arms := ["\"\" => 1", "\"one\" => 2", "\"two\" | \"three\" => 3", "_ => 4"]
      before := ["string empty = \"\";", "string head = \"o\";", "string one = head + \"ne\";", "string two = \"two\";", "string three = \"three\";",
        "string longer = one + \"s\";", "string upper = \"One\";"]
      -- `one` は実行時に作った文字列である（内容で比べることを確かめる）
      calls := [("empty", 1), ("one", 2), ("two", 3), ("three", 3), ("longer", 4), ("head", 4), ("upper", 4)] },
    { name := "double", type := "double", arms := ["1.5 => 1", "-0.25 => 2", "_ => 3"], calls := [("1.5", 1), ("-0.25", 2), ("0.25", 3), ("1.0", 3)] },
    { name := "enum", type := "Level", arms := ["Level::Low => 1", "Level::Mid => 2", "Level::High => 3", "Level::Top => 4"], decls := [level]
      calls := [("Level::Low", 1), ("Level::Mid", 2), ("Level::High", 3), ("Level::Top", 4)] },
    { name := "enum_rest", type := "Level", arms := ["Level::High | Level::Low => 1", "_ => 2"], decls := [level]
      calls := [("Level::Low", 1), ("Level::Mid", 2), ("Level::High", 1), ("Level::Top", 2)] },
    -- `|` で並べたバリアントだけで、全てのバリアントを覆う
    { name := "enum_or", type := "Level", arms := ["Level::High | Level::Low => 1", "Level::Mid | Level::Top => 2"], decls := [level]
      calls := [("Level::Low", 1), ("Level::Mid", 2), ("Level::High", 1), ("Level::Top", 2)] },
    -- `int` の値を、値だけのenumのバリアントと比べる
    { name := "int_enum", type := "int", arms := ["Level::Low => 1", "Level::Mid => 2", "Level::High => 3", "_ => 4"], decls := [level]
      calls := [("3", 1), ("10", 2), ("11", 3), ("-4", 4), ("0", 4)] },
    { name := "payload", type := "Shape", arms := ["Shape::Nothing => 1", "Shape::Circle(r) => r * 2", "Shape::Name(t) => t.len() as int", "Shape::Spot(p) => p.x - p.y"]
      decls := shape, before := ["string four = \"four\";", "string empty = \"\";"]
      calls := [("Shape::Nothing", 1), ("Shape::Circle(21)", 42), ("Shape::Circle(-5)", -10), ("Shape::Name(four)", 4), ("Shape::Name(empty)", 0),
        ("Shape::Spot(Place2 { x: 9, y: 11 })", -2)] },
    { name := "payload_guard", type := "Shape"
      arms := ["Shape::Circle(r) if r > 10 => r", "Shape::Spot(p) if p.x == p.y => 100", "Shape::Name(t) if t == \"go\" => 200", "Shape::Circle(r) => r + 1000", "_ => 300"]
      decls := shape, before := ["string go = \"go\";", "string stay = \"stay\";"]
      calls := [("Shape::Circle(11)", 11), ("Shape::Circle(10)", 1010), ("Shape::Spot(Place2 { x: 3, y: 3 })", 100), ("Shape::Spot(Place2 { x: 3, y: 4 })", 300),
        ("Shape::Name(go)", 200), ("Shape::Name(stay)", 300), ("Shape::Nothing", 300)] },
    { name := "option", type := "Option<int>", arms := ["Option::Some(x) if x > 100 => 100", "Option::Some(x) => x", "Option::None => -1"]
      before := ["Option<int> big = Option::Some(250);", "Option<int> small = Option::Some(42);", "Option<int> none = Option::None;"]
      calls := [("big", 100), ("small", 42), ("none", -1)] },
    { name := "option_string", type := "Option<string>", arms := ["Option::Some(x) => x.len() as int", "Option::None => -1"]
      before := ["Option<string> some = Option::Some(\"abc\");", "Option<string> empty = Option::Some(\"\");", "Option<string> none = Option::None;"]
      calls := [("some", 3), ("empty", 0), ("none", -1)] },
    { name := "result", type := "Result<int, string>", arms := ["Result::Ok(x) => x", "Result::Err(e) => 0 - (e.len() as int)"]
      before := ["Result<int, string> ok = Result::Ok(5);", "Result<int, string> err = Result::Err(\"bad\");"], calls := [("ok", 5), ("err", -3)] },
    -- 中のenumの値を、束縛した名前で判別する（中がジェネリックenumか、作らない構造体のペイロードを持つenumだと、今の `cm` は隣の変数を壊すので、結果が機械によって変わる）
    { name := "option_piece", type := "Option<Piece>"
      arms := ["Option::Some(inner) => match (inner) { Piece::Disc(r) => r, Piece::Label(t) => t.len() as int, Piece::Blank => -1 }", "Option::None => -2"]
      decls := ["enum Piece { Blank, Disc(int), Label(string) }"]
      before := ["string four = \"four\";", "Piece disc = Piece::Disc(5);", "Piece label = Piece::Label(four);", "Piece blank = Piece::Blank;", "Option<Piece> first = Option::Some(disc);",
        "Option<Piece> second = Option::Some(label);", "Option<Piece> third = Option::Some(blank);", "Option<Piece> none = Option::None;"]
      calls := [("first", 5), ("second", 4), ("third", -1), ("none", -2)] },
    { name := "union", type := "Value", arms := ["int i if i > 40 => i", "int i => 0 - i", "string s => s.len() as int", "bool b => 77"], decls := [value]
      before := ["string text = \"text\";"], calls := [("42 as Value", 42), ("40 as Value", -40), ("text as Value", 4), ("true as Value", 77), ("false as Value", 77)] },
    { name := "union_rest", type := "Value", arms := ["string s => 1", "_ => 2"], decls := [value], before := ["string text = \"text\";"]
      calls := [("42 as Value", 2), ("text as Value", 1), ("true as Value", 2)] },
    -- `?` のビットは比べない
    { name := "masked", type := "int", arms := ["0b1?00 => 1", "0b0??1 => 2", "_ => 3"]
      calls := (List.range 16).map fun (v : Nat) => (toString v, if v &&& 11 == 8 then 1 else if v &&& 9 == 1 then 2 else 3) } ]

def dialCases : List ExecCase := integerCases ++ dials.map Dial.toCase

end CmVerify.Items.Cm.Flow05
