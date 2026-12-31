import CmVerify.Item

/-!
# CM-FLOW-05 のうち、アームの値の中に書いた `match` の検査

`docs/tutorials/ja/advanced/match.md` の「戻り値を返す（式形式）」は、アームの式本体の中の `match` の判別式に、関数の呼び出しを書けないとし、ブロックの中で変数へ受けてから `match` する書き方を勧めている。
診断の文は決めていないので、次の2つの組で確かめる。

- `undecided_nested_<名前>`: 判別式に関数の呼び出しを書いた形（コンパイルエラーになるか、書いたとおりに1回呼び出した値になる）
- `nested_block_<名前>`: 文書が勧める、変数へ受けてから `match` する形
-/

namespace CmVerify.Items.Cm.Flow05

/-- アームの値の中に書く `match` -/
structure Inner where
  name : String
  /-- 判別式の型と、関数の呼び出し -/
  type : String
  call : String
  arms : List String
  /-- 呼び出したときの値 -/
  value : String
  /-- `match` の値の型 -/
  result : String := "int"
  decls : List String := []

/-- 呼ばれた回数を数える関数 -/
def countedDecl (sig body : String) : String := s!"{sig} \{\n    asked++;\n    {body}\n}"

def inners : List Inner :=
  let twice := countedDecl "int twice(int n)" "return n * 2;"
  [ { name := "int", type := "int", call := "twice(3)", arms := ["6 => 60", "_ => 0"], value := "60", decls := [twice] },
    { name := "range", type := "int", call := "twice(4)", arms := ["0...5 => 1", "6...9 => 2", "_ => 3"], value := "2", decls := [twice] },
    { name := "binding", type := "int", call := "twice(k + 4)", arms := ["0 => -5", "n => n + 1"], value := "11", decls := [twice] },
    { name := "guard", type := "int", call := "twice(5)", arms := ["n if n > 20 => 1", "n if n > 5 => n", "_ => 3"], value := "10", decls := [twice] },
    { name := "bool", type := "bool", call := "is_big(9)", arms := ["true => 1", "false => 2"], value := "1", decls := [countedDecl "bool is_big(int n)" "return n > 5;"] },
    { name := "string", type := "string", call := "word(2)", arms := ["\"two\" => 2", "_ => 0"], value := "2", decls := [countedDecl "string word(int n)" "return n == 2 ? \"two\" : \"other\";"] },
    { name := "enum", type := "Color", call := "next(Color::Red)", arms := ["Color::Red => 1", "Color::Green => 2", "Color::Blue => 3"], value := "2"
      decls := ["enum Color { Red, Green, Blue }", countedDecl "Color next(Color c)" "return c == Color::Red ? Color::Green : Color::Blue;"] },
    { name := "payload", type := "Shape", call := "grow(4)", arms := ["Shape::Circle(size) => size", "Shape::Dot => -1"], value := "5"
      decls := ["enum Shape { Dot, Circle(int) }", countedDecl "Shape grow(int n)" "return Shape::Circle(n + 1);"] },
    { name := "option", type := "Option<int>", call := "find(4)", arms := ["Option::Some(x) => x", "Option::None => -1"], value := "40"
      decls := [countedDecl "Option<int> find(int n)" "if (n > 0) { return Option::Some(n * 10); }\n    return Option::None;"] },
    { name := "result", type := "Result<int, string>", call := "parse(-1)", arms := ["Result::Ok(x) => x", "Result::Err(e) => -7"], value := "-7"
      decls := [countedDecl "Result<int, string> parse(int n)" "if (n < 0) { return Result::Err(\"minus\"); }\n    return Result::Ok(n);"] },
    { name := "method", type := "int", call := "counter.after(2)", arms := ["7 => 70", "_ => 0"], value := "70"
      decls := ["struct Counter { int base; }", "impl Counter {\n    int after(int n) {\n        asked++;\n        return self.base + n;\n    }\n}", "Counter counter = Counter{base: 5};"] },
    { name := "text_value", type := "int", call := "twice(3)", arms := ["6 => \"six\"", "_ => \"other\""], value := "six", result := "string", decls := [twice] } ]

/-- 選ばれなかったときの、外側の `match` の値 -/
def Inner.other (i : Inner) : String := if i.result == "string" then "none" else "-1"

def Inner.show (i : Inner) (v : String) : String := if i.result == "string" then s!"\"{v}\"" else v

/-- 外側の `match` が、中の `match` を選んだときと、選ばなかったときの、値と呼ばれた回数 -/
def Inner.lines (i : Inner) : List Line :=
  [.exact i.value "中の `match` を選んだときの値", .exact "1" "呼ばれた回数", .exact i.other "ほかのアームを選んだときの値", .exact "1" "呼ばれた回数（増えない）"]

def Inner.body (i : Inner) (fn : String) : List String :=
  let print := fun (k : Nat) => if i.result == "string" then s!"println({fn}({k}));" else "println(\"{" ++ s!"{fn}({k})" ++ "}\");"
  [print 1, "println(\"{asked}\");", print 2, "println(\"{asked}\");"]

def Inner.direct (i : Inner) : ExecCase :=
  { name := s!"undecided_nested_{i.name}", ending := .rejectOr ["error: "], expect := i.lines, body := i.body "f"
    decls := ["int asked = 0;"] ++ i.decls ++
      [s!"{i.result} f(int k) \{\n    return match (k) \{\n        1 => match ({i.call}) \{ {", ".intercalate i.arms} },\n        _ => {i.show i.other},\n    };\n}"] }

def Inner.block (i : Inner) : ExecCase :=
  { name := s!"nested_block_{i.name}", expect := i.lines, body := i.body "f"
    decls := ["int asked = 0;"] ++ i.decls ++
      [s!"{i.result} f(int k) \{\n    {i.result} r = {i.show i.other};\n    match (k) \{\n        1 => \{\n            {i.type} t = {i.call};\n            r = match (t) \{ {", ".intercalate i.arms} };\n        },\n        _ => \{},\n    }\n    return r;\n}"] }

/-- 判別式の場所や入れ子の深さを変えた形 -/
def nestedOthers : List ExecCase :=
  let twice := countedDecl "int twice(int n)" "return n * 2;"
  let form := fun (name body : String) (lines : List String) =>
    { name := s!"undecided_nested_{name}", ending := .rejectOr ["error: "], decls := ["int asked = 0;", twice, s!"int f(int k) \{\n    return {body};\n}"]
      body := ["for (int i = 0; i < 3; i++) {", "    println(\"{f(i)}\");", "}", "println(\"{asked}\");"], expect := lines.map fun l => .exact l "`match` の値と、呼ばれた回数" : ExecCase }
  [ form "last_arm" "match (k) { 0 => 1, _ => match (twice(k)) { 2 => 20, n => n } }" ["1", "20", "4", "2"],
    form "each_arm" "match (k) { 0 => match (twice(5)) { 10 => 100, _ => 1 }, 1 => match (twice(6)) { 12 => 120, _ => 2 }, _ => match (twice(7)) { 14 => 140, _ => 3 } }" ["100", "120", "140", "3"],
    form "deep" "match (k) { 0 => 1, m => match (m) { 1 => 2, _ => match (twice(m)) { 4 => 40, _ => 3 } } }" ["1", "2", "40", "1"],
    form "outer_call" "match (twice(k)) { 0 => 1, m => match (twice(m)) { 4 => 40, n => n } }" ["1", "40", "8", "5"],
    form "sum" "match (k) { 0 => 1, _ => 100 + match (twice(k)) { 2 => 20, n => n } }" ["1", "120", "104", "2"] ]

def nestedCases : List ExecCase := inners.map (·.direct) ++ nestedOthers
def nestedBlocks : List ExecCase := inners.map (·.block)

end CmVerify.Items.Cm.Flow05
