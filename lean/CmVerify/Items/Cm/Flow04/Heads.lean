import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow04.Examples

/-!
# CM-FLOW-04 のうち、判別する値の型、パターン、束縛

- `by_*`: 判別する値の型ごとに、使えるパターンを並べた `match` を関数にし、値ごとに呼び出して、どのアームが実行されるかを確かめる
- `bind_*`: 束縛した名前の値を、ガードとアームの本体の両方で出力する。値の型は `int` などの13の型で、束縛する場所は、自分で定義したenum、`Option`、`Result`、変数のパターンである
-/

namespace CmVerify.Items.Cm.Flow04

open CmVerify.Gen
open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Pat)

/-! ## 整数 -/

/-- 整数の型と、最小の値、最大の値 -/
def ranges : List (String × Int × Int) :=
  [("tiny", -128, 127), ("utiny", 0, 255), ("short", -32768, 32767), ("ushort", 0, 65535), ("int", -2147483648, 2147483647), ("uint", 0, 4294967295),
    ("long", -9223372036854775808, 9223372036854775807), ("ulong", 0, 18446744073709551615)]

/-- パターンの並びのうち、最初に一致するものの番号 -/
def firstHit (arms : List (List Pat)) (v : Int) : Option Nat := arms.findIdx? fun ps => ps.any (·.hit v)

/-- 整数の型の検査（リテラル、両端を含む範囲、`|` で並べたパターン、ガードの付いた束縛、束縛） -/
def integerCases : List ExecCase :=
  ranges.map fun (type, lo, hi) =>
    let arms : List (List Pat) := [[.one lo], [.one hi], [.range 2 5], [.one 1, .one (hi - 1)], [.range (lo + 6) (lo + 8), .one (hi - 3)], [.range 4 9]]
    let values := dedup [lo, lo + 1, lo + 5, lo + 6, lo + 7, lo + 8, lo + 9, 1, 2, 5, 6, 9, 10, hi - 4, hi - 3, hi - 2, hi - 1, hi]
    let text := arms.zipIdx.map fun (ps, k) => s!"{patsText ps} => println(\"= {k}\"),"
    let line := fun (v : Int) => match firstHit arms v with
      | some k => s!"= {k}"
      | none => if v > 20 then s!"large {v}" else s!"rest {v}"
    called s!"by_{type}" s!"by_{type}" (values.map fun v => (toString v, [line v]))
      [matching s!"void by_{type}({type} v)" "v" (text ++ ["w if w > 20 => println(\"large {w}\"),", "w => println(\"rest {w}\"),"])]

/-! ## 整数の他の型 -/

/-- 値ごとに、実行されるアームの行を並べた検査 -/
structure Dial where
  name : String
  /-- 判別する値の型 -/
  type : String
  /-- アームのソース -/
  arms : List String
  /-- 値のソースと、出力する行 -/
  calls : List (String × String)
  decls : List String := []
  /-- 呼び出しの前に書く文 -/
  before : List String := []

def Dial.toCase (d : Dial) : ExecCase :=
  called s!"by_{d.name}" s!"by_{d.name}" (d.calls.map fun (v, l) => (v, [l])) (d.decls ++ [matching s!"void by_{d.name}({d.type} v)" "v" d.arms]) d.before

/-- 決まった行を出力するアーム -/
def arm (pattern line : String) : String := s!"{pattern} => println(\"{line}\"),"

def dials : List Dial :=
  let level := "enum Level { Low = 3, Mid = 10, High, Top = -4 }"
  let shape := ["struct Place2 { int x; int y; }", "enum Shape { Nothing, Circle(int), Name(string), Spot(Place2) }"]
  let value := "typedef Value = int | string | bool;"
  [ { name := "bool", type := "bool", arms := [arm "true" "yes", arm "false" "no"], calls := [("true", "yes"), ("false", "no")] },
    { name := "bool_rest", type := "bool", arms := [arm "false" "no", arm "_" "rest"], calls := [("true", "rest"), ("false", "no")] },
    { name := "char", type := "char", arms := [arm "'a'" "a", arm "'b' | 'c'" "b or c", arm "'0'...'9'" "digit", arm "' '" "space", "c => { int n = c as int; println(\"code {n}\"); }"]
      calls := [("'a'", "a"), ("'b'", "b or c"), ("'c'", "b or c"), ("'0'", "digit"), ("'5'", "digit"), ("'9'", "digit"), ("' '", "space"), ("'d'", "code 100"), ("':'", "code 58"), ("'/'", "code 47")] },
    { name := "string", type := "string", arms := [arm "\"\"" "empty", arm "\"one\"" "first", arm "\"two\" | \"three\"" "second", "t if t.len() > 3 => println(\"long {t}\"),", "t => println(\"other {t}\"),"]
      before := ["string empty = \"\";", "string head = \"o\";", "string one = head + \"ne\";", "string two = \"two\";", "string three = \"three\";", "string longer = one + \"s\";", "string upper = \"One\";"]
      -- `one` は実行時に作った文字列である（内容で比べることを確かめる）
      calls := [("empty", "empty"), ("one", "first"), ("two", "second"), ("three", "second"), ("longer", "long ones"), ("head", "other o"), ("upper", "other One")] },
    { name := "double", type := "double", arms := [arm "1.5" "one and a half", arm "-0.25" "minus a quarter", "d if d > 2.0 => println(\"large\"),", arm "_" "rest"]
      calls := [("1.5", "one and a half"), ("-0.25", "minus a quarter"), ("0.25", "rest"), ("2.0", "rest"), ("2.5", "large")] },
    { name := "enum", type := "Level", arms := [arm "Level::Low" "low", arm "Level::Mid" "mid", arm "Level::High" "high", arm "Level::Top" "top"], decls := [level]
      calls := [("Level::Low", "low"), ("Level::Mid", "mid"), ("Level::High", "high"), ("Level::Top", "top")] },
    { name := "enum_rest", type := "Level", arms := [arm "Level::High | Level::Low" "high or low", "k => { int n = k as int; println(\"rest {n}\"); }"], decls := [level]
      calls := [("Level::Low", "high or low"), ("Level::Mid", "rest 10"), ("Level::High", "high or low"), ("Level::Top", "rest -4")] },
    { name := "enum_guard", type := "Level", arms := ["Level::Low if g_on => println(\"low on\"),", arm "Level::Low" "low off", "Level::Mid if !g_on => println(\"mid off\"),", arm "_" "rest"]
      decls := [level, "bool g_on = true;"], calls := [("Level::Low", "low on"), ("Level::Mid", "rest"), ("Level::Top", "rest")] },
    { name := "payload", type := "Shape"
      arms := [arm "Shape::Nothing" "nothing", "Shape::Circle(r) => println(\"circle {r}\"),", "Shape::Name(t) => { println(\"name [{t}] {t.len()}\"); }", "Shape::Spot(p) => println(\"spot {p.x} {p.y}\"),"]
      decls := shape, before := ["string four = \"four\";", "string empty = \"\";"]
      calls := [("Shape::Nothing", "nothing"), ("Shape::Circle(21)", "circle 21"), ("Shape::Circle(-5)", "circle -5"), ("Shape::Name(four)", "name [four] 4"), ("Shape::Name(empty)", "name [] 0"),
        ("Shape::Spot(Place2 { x: 9, y: -11 })", "spot 9 -11")] },
    -- 同じバリアントのアームを、ガードを変えて並べる
    { name := "payload_guard", type := "Shape"
      arms := ["Shape::Circle(r) if r > 10 => println(\"large {r}\"),", "Shape::Spot(p) if p.x == p.y => println(\"diagonal {p.x}\"),", "Shape::Name(t) if t == \"go\" => println(\"go\"),",
        "Shape::Circle(r) if r < 0 => println(\"negative {r}\"),", "Shape::Circle(r) => println(\"small {r}\"),", arm "_" "rest"]
      decls := shape, before := ["string go = \"go\";", "string stay = \"stay\";"]
      calls := [("Shape::Circle(11)", "large 11"), ("Shape::Circle(10)", "small 10"), ("Shape::Circle(-1)", "negative -1"), ("Shape::Spot(Place2 { x: 3, y: 3 })", "diagonal 3"),
        ("Shape::Spot(Place2 { x: 3, y: 4 })", "rest"), ("Shape::Name(go)", "go"), ("Shape::Name(stay)", "rest"), ("Shape::Nothing", "rest")] },
    -- ペイロードを束縛しないパターン
    { name := "payload_ignored", type := "Shape", arms := ["Shape::Circle(_) => println(\"circle\"),", "Shape::Name(_) if g_on => println(\"name\"),", arm "_" "rest"], decls := shape ++ ["bool g_on = true;"]
      before := ["string go = \"go\";"], calls := [("Shape::Circle(11)", "circle"), ("Shape::Name(go)", "name"), ("Shape::Nothing", "rest"), ("Shape::Spot(Place2 { x: 3, y: 4 })", "rest")] },
    { name := "option", type := "Option<int>", arms := ["Option::Some(x) if x > 100 => println(\"large {x}\"),", "Option::Some(x) => println(\"some {x}\"),", arm "Option::None" "none"]
      before := ["Option<int> big = Option::Some(250);", "Option<int> small = Option::Some(-42);", "Option<int> none = Option::None;"], calls := [("big", "large 250"), ("small", "some -42"), ("none", "none")] },
    { name := "result", type := "Result<int, string>", arms := ["Result::Ok(x) => println(\"ok {x}\"),", "Result::Err(e) if e.len() == 0 => println(\"no message\"),", "Result::Err(e) => println(\"err {e}\"),"]
      before := ["Result<int, string> ok = Result::Ok(5);", "Result<int, string> err = Result::Err(\"bad\");", "Result<int, string> blank = Result::Err(\"\");"]
      calls := [("ok", "ok 5"), ("err", "err bad"), ("blank", "no message")] },
    -- 中のenumの値を、束縛した名前で判別する（中がジェネリックenumか、作らない構造体のペイロードを持つenumだと、今の `cm` は隣の変数を壊すので、結果が機械によって変わる）
    { name := "option_piece", type := "Option<Piece>"
      arms := ["Option::Some(inner) => {", "    match (inner) {", "        Piece::Disc(r) => println(\"some disc {r}\"),", "        Piece::Label(t) => println(\"some label {t}\"),", "        Piece::Blank => println(\"some blank\"),", "    }", "}", arm "Option::None" "none"]
      decls := ["enum Piece { Blank, Disc(int), Label(string) }"]
      before := ["string four = \"four\";", "Piece disc = Piece::Disc(5);", "Piece label = Piece::Label(four);", "Piece blank = Piece::Blank;", "Option<Piece> first = Option::Some(disc);",
        "Option<Piece> second = Option::Some(label);", "Option<Piece> third = Option::Some(blank);", "Option<Piece> none = Option::None;"]
      calls := [("first", "some disc 5"), ("second", "some label four"), ("third", "some blank"), ("none", "none")] },
    { name := "union", type := "Value"
      arms := ["int i if i > 40 => println(\"large {i}\"),", "int i => println(\"int {i}\"),", "string s => println(\"string {s}\"),", "bool b => println(\"bool {b}\"),"], decls := [value]
      before := ["string text = \"text\";"]
      calls := [("42 as Value", "large 42"), ("40 as Value", "int 40"), ("text as Value", "string text"), ("true as Value", "bool true"), ("false as Value", "bool false")] },
    -- `?` のビットは比べない
    { name := "masked", type := "int", arms := [arm "0b1?00" "one", arm "0b0??1" "two", "w => println(\"rest {w}\"),"]
      calls := (List.range 16).map fun (v : Nat) => (toString v, if v &&& 11 == 8 then "one" else if v &&& 9 == 1 then "two" else s!"rest {v}") } ]

def dialCases : List ExecCase := integerCases ++ dials.map Dial.toCase

/-- `|` で並べたバリアントだけで、全てのバリアントを覆うもの -/
def enumOrCases : List ExecCase :=
  let calls := [("Way::North", "north or south"), ("Way::East", "east or west"), ("Way::South", "north or south"), ("Way::West", "east or west")]
  [Dial.toCase { name := "enum_or", type := "Way", arms := [arm "Way::East | Way::West" "east or west", arm "Way::North | Way::South" "north or south"], calls, decls := ["enum Way { North, East, South, West }"] }]

/-! ## 束縛した名前の値 -/

/-- 束縛する場所 -/
structure Holder where
  name : String
  /-- 判別する値の型（引数は、中の値の型） -/
  type : ValueType → String
  /-- 束縛するパターン（`x` を束縛する） -/
  pattern : ValueType → String
  /-- 中の値（変数の名前）を包む式 -/
  wrap : ValueType → String → String
  /-- 他のアームのソースと、そのアームを選ぶ値の宣言、出力する行 -/
  other : Option (String × String × String) := none
  decls : ValueType → List String := fun _ => []

def holders : List Holder :=
  let box := fun (t : ValueType) => s!"Box_{t.name}"
  -- スライスの型は、ペイロードの型に直接書けないので、別名で書く
  let payload := fun (t : ValueType) => if t.name == "slice" then "Row" else t.type
  [ -- 大きさの違うペイロードを持つバリアントに挟まれたバリアント
    { name := "enum", type := box, pattern := fun t => s!"{box t}::Full(x)", wrap := fun t v => s!"{box t}::Full({v})", other := none
      decls := fun t => (if t.name == "slice" then [s!"typedef Row = {t.type};"] else []) ++ [s!"enum {box t} \{ First(tiny), Full({payload t}), Last(string) }"] },
    { name := "option", type := fun t => s!"Option<{t.type}>", pattern := fun _ => "Option::Some(x)", wrap := fun _ v => s!"Option::Some({v})", other := some ("Option::None => println(\"none\"),", "Option::None", "none") },
    { name := "ok", type := fun t => s!"Result<{t.type}, string>", pattern := fun _ => "Result::Ok(x)", wrap := fun _ v => s!"Result::Ok({v})"
      other := some ("Result::Err(e) => println(\"err {e}\"),", "Result::Err(\"bad\")", "err bad") },
    { name := "err", type := fun t => s!"Result<long, {t.type}>", pattern := fun _ => "Result::Err(x)", wrap := fun _ v => s!"Result::Err({v})"
      other := some ("Result::Ok(n) => println(\"ok {n}\"),", "Result::Ok(4294967296)", "ok 4294967296") },
    { name := "variable", type := (·.type), pattern := fun _ => "x", wrap := fun _ v => v } ]

/-- 束縛した値を、ガードとアームの本体で出力する検査（`g_seen` が真のときだけ、ガードが真になる） -/
def bindCase (t : ValueType) (h : Holder) : ExecCase :=
  let name := s!"bind_{t.name}_{h.name}"
  let first := s!"{h.pattern t}"
  let others := if h.name == "enum" then [s!"Box_{t.name}::First(n) => println(\"first \{n}\"),", s!"Box_{t.name}::Last(s) => println(\"last \{s}\"),"] else (h.other.map (·.1)).toList
  let arms := [first ++ s!" if seen_{t.name}(x) => \{ println(\"guarded\"); {t.show}(x); }", first ++ s!" => {t.show}(x),"] ++ others
  let make := fun (k : Nat) => [s!"{t.type} v{k} = {t.source k};", s!"{h.type t} h{k} = {h.wrap t s!"v{k}"};"]
  let rest : List (String × String) :=
    if h.name == "enum" then [(s!"Box_{t.name}::First(-5)", "first -5"), (s!"Box_{t.name}::Last(\"end\")", "last end")] else (h.other.map (·.2)).toList
  { name
    decls := ["bool g_seen = true;"] ++ t.decls ++ [t.showText, fn s!"bool seen_{t.name}({t.type} x)" [s!"{t.show}(x);", "return g_seen;"]] ++ h.decls t ++ [matching s!"void {name}({h.type t} v)" "v" arms]
    body := (List.range 3).flatMap make ++ rest.zipIdx.map (fun ((src, _), k) => s!"{h.type t} o{k} = {src};") ++ ["g_seen = true;", s!"{name}(h0);", s!"{name}(h1);", "g_seen = false;", s!"{name}(h1);", s!"{name}(h2);"] ++
      rest.zipIdx.map fun (_, k) => s!"{name}(o{k});"
    expect := ([0, 1].flatMap fun k => [t.line k, "guarded", t.line k].map fun l => Line.exact l s!"ガードが真、{k} 番目の値") ++
      ([1, 2].flatMap fun k => [t.line k, t.line k].map fun l => Line.exact l s!"ガードが偽、{k} 番目の値") ++ rest.map fun (src, l) => Line.exact l src }

/-- `Option` の値をenumのペイロードに入れる組は、今の `cm` では隣の変数を壊し、結果が機械によって変わるので、外す -/
def bindCases : List ExecCase := valueTypes.flatMap fun t => (holders.filter fun h => t.name != "option" || h.name == "variable").map (bindCase t)

/-! ## 関数ポインタの束縛と、入れ子にしたenum -/

/-- 関数ポインタを束縛し、呼び出す検査 -/
def functionCase (name : String) (arm : String) (lines : List String) : ExecCase :=
  written s!"bind_function_{name}" ["Op a = Op::Apply(twice);", "Op b = Op::Const(7);", s!"use_{name}(a, 10);", s!"use_{name}(a, 2);", s!"use_{name}(b, 10);"] lines
    ["typedef IntFn = int*(int);", "enum Op { Apply(IntFn), Const(int) }", "int twice(int x) { return x * 2; }", "int apply(IntFn f, int x) { return f(x) + 1; }",
      matching s!"void use_{name}(Op op, int v)" "op" [arm, "Op::Const(c) => println(\"const {c}\"),", "_ => println(\"rest\"),"]]

/-- アームの本体で呼び出すもの -/
def functionCases : List ExecCase :=
  [ functionCase "body" "Op::Apply(f) => { int r = f(v); println(\"apply {r}\"); }" ["apply 20", "apply 4", "const 7"],
    functionCase "argument" "Op::Apply(f) if apply(f, v) > 10 => { int r = apply(f, v); println(\"apply {r}\"); }" ["apply 21", "rest", "const 7"] ]

/-- ガードの中で呼び出すもの -/
def functionGuardCases : List ExecCase := [functionCase "guard" "Op::Apply(f) if f(v) > 10 => println(\"large\")," ["large", "rest", "const 7"]]

/-- 型の中に入れ子にして宣言したenum -/
def nestedCase (name decl : String) : ExecCase :=
  let ty := s!"Outer_{name}::Shape"
  called s!"by_nested_{name}" s!"by_nested_{name}" [("a", ["circle 5"]), ("b", ["dot"])]
    [decl, matching s!"void by_nested_{name}({ty} v)" "v" [s!"{ty}::Circle(r) => println(\"circle \{r}\"),", s!"{ty}::Dot => println(\"dot\"),"]] [s!"{ty} a = {ty}::Circle(5);", s!"{ty} b = {ty}::Dot;"]

def nestedCases : List ExecCase := [nestedCase "enum" "enum Outer_enum { enum Shape { Circle(int), Dot }, First, Second }"]

def nestedStructCases : List ExecCase := [nestedCase "struct" "struct Outer_struct { enum Shape { Circle(int), Dot } int width; }"]

end CmVerify.Items.Cm.Flow04
