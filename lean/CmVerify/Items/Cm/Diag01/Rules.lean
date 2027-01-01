import CmVerify.Items.Cm.Diag01.Names

/-!
# CM-DIAG-01 のうち、文書が「コンパイルエラーになる」と書いている、書き方の決まりの検査

決まりに反する形（`reject_`）と、1か所だけを直した正しい形（`accept_`）を対にして確かめる。

- `const_`: `const` の変数と仮引数への代入（`docs/tutorials/ja/basics/variables.md` の「const修飾子」）
- `compare_`: `bool` と数値の比較（`docs/tutorials/ja/basics/operators.md` の「比較の規則」）
- `payload_`: enumのバリアントが持つ値の数（`docs/tutorials/ja/types/enums.md` の「Tagged Union」）
- `literal_`、`field_`: 構造体リテラルの書き方と、定義に無いフィールド（`docs/tutorials/ja/types/structs.md`）
- `case_`: 文字列の `switch` の `case` に書ける値（`docs/tutorials/ja/basics/control-flow.md` の「switch文」）
- `iterator_`: `for-in` で反復する構造体のメソッド（同じ文書の「独自イテレータ」）
- `constexpr_`: 対応していない `constexpr` の変数（`docs/tutorials/ja/advanced/const.md` の「制限事項」）

`accept_base_` は、リテラル型の値を、元の型の値として使う形で、拒否されないことだけを確かめる（`docs/tutorials/ja/types/typedef.md` の「関数引数・戻り値でのリテラル型」）。
-/

namespace CmVerify.Items.Cm.Diag01

/-- `const` の変数の型と、代入の文、最初の値、代入の後に出力する文字列 -/
def constForms : List (String × String × String × String × String × String) := [
  ("int", "int", "1", "a = 2;", "{a}", "2"),
  ("int_add", "int", "1", "a += 2;", "{a}", "3"),
  ("char", "char", "'a'", "a = 'b';", "{a}", "b"),
  ("bool", "bool", "false", "a = true;", "{a}", "true"),
  ("double", "double", "1.5", "a = 2.5;", "{a}", "2.5"),
  ("double_mul", "double", "1.5", "a *= 2.0;", "{a}", "3"),
  ("string", "string", "\"a\"", "a = \"b\";", "{a}", "b"),
  ("string_add", "string", "\"a\"", "a += \"b\";", "{a}", "ab"),
  ("enum", "Tint", "Tint::Red", "a = Tint::Blue;", "{a as int}", "1"),
  ("payload_enum", "Opt", "Opt::None", "a = Opt::Some(3);", "{a == Opt::Some(3)}", "true"),
  ("struct", "Spot", "Spot{x: 1}", "a = Spot{x: 2};", "{a.x}", "2"),
  ("array", "int[2]", "[1, 1]", "a = [1, 2];", "{a[1]}", "2"),
  ("slice", "int[]", "[1, 1]", "a = [1, 4];", "{a[1]}", "4") ]

/-- `const` の変数を置く場所（外側、`main` の本体）。`#Q` は `const` の有無、`#T` は型、`#V` は値、`#A` は代入の文、`#S` は出力、`#N` は検査ごとの名前 -/
def constPlaces : List (String × List String × List String) := [
  ("local", [], ["#Q#T a = #V;", "#A", "println(\"#S\");"]),
  ("param", ["void change_#N(#Q#T a) {\n#A\nprintln(\"#S\");\n}"], ["#T first = #V;", "change_#N(first);"]),
  ("global", ["#Q#T g_#N = #V;"], ["#A", "println(\"#S\");"]),
  ("block", [], ["#Q#T a = #V;", "if (true) {", "#A", "}", "println(\"#S\");"]) ]

def constRules : List Rule := constPlaces.flatMap fun (place, decls, body) => constForms.map fun (tag, type, value, write, shown, want) =>
  let id := s!"{place}_{tag}"
  let var := if place == "global" then s!"g_{id}" else "a"
  let named (s : String) := if place == "global" then ((s.replace "{a" ("{" ++ var)).replace "a = " s!"{var} = ").replace "a += " s!"{var} += " |>.replace "a *= " s!"{var} *= " else s
  let put (s : String) := (((((s.replace "#N" id).replace "#T" type).replace "#V" value).replace "#A" (named write)).replace "#S" (named shown)).replace "#Q" "#X"
  { name := id, decls := ["enum Tint { Red, Blue }", optionDecl, "struct Spot { int x; }"] ++ decls.map put, body := body.map put, wrong := "const ", right := "", want := [want] }

/-- `bool` と数値の比較（演算子の6種と、相手の型の10種。左右のどちらに書いても型エラーになる） -/
def compareRules : List Rule :=
  let one (name type value other cast : String) (want : Bool) (left : Bool) (op : String) : Rule :=
    let pair := if left then s!"#X {op} {other}" else s!"{other} {op} #X"
    { name, body := ["bool flag = true;", s!"{type} n = {value};", s!"bool r = {pair};", "println(\"{r} {n}\");"], wrong := "flag", right := s!"(flag as {cast})", want := [s!"{want} {value}"] }
  let ops : List (String × String × (Nat → Nat → Bool)) := [("eq", "==", (· == ·)), ("ne", "!=", (· != ·)), ("lt", "<", (· < ·)), ("gt", ">", (· > ·)), ("le", "<=", (· ≤ ·)), ("ge", ">=", (· ≥ ·))]
  (ops.flatMap fun (tag, op, f) =>
    [one s!"{tag}_literal" "int" "2" "2" "int" (f 1 2) true op, one s!"{tag}_literal_left" "int" "2" "2" "int" (f 2 1) false op]) ++
  (["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "float", "double"].flatMap fun t =>
    let v := if t == "float" || t == "double" then "1.5" else "1"
    let same := v == "1"
    [one s!"type_{t}" t v "n" t same true "==", one s!"type_{t}_left" t v "n" t same false "=="])

/-- バリアントが持つ値の数（2つ以上を書くとコンパイルエラーになる） -/
def payloadRules : List Rule :=
  let shape (name decl use : String) (wrong right : String) (body : List String) (want : List String) : Rule := { name, decls := [decl], body := [use] ++ body, wrong, right, want }
  let dot (name decl type : String) (wrong : String := "int, int") : Rule := shape name decl s!"{type} s = {type}::Dot;" wrong "int" [s!"println(\"\{s == {type}::Dot}\");"] ["true"]
  [ dot "last" "enum PlLast { Dot, Wide(#X) }" "PlLast",
    dot "first" "enum PlFirst { Wide(#X), Dot }" "PlFirst",
    dot "middle" "enum PlMiddle { Name(string), Wide(#X), Dot }" "PlMiddle",
    dot "types" "enum PlTypes { Dot, Wide(#X) }" "PlTypes" "int, string",
    dot "three" "enum PlThree { Dot, Wide(#X) }" "PlThree" "int, int, int",
    dot "nested" "struct PlOuter {\nint k;\nenum Shape { Dot, Wide(#X) }\n}" "PlOuter::Shape",
    shape "generic" "enum PlGeneric<T> { Dot, Wide(#X) }" "PlGeneric<int> s = PlGeneric::Wide(3);" "T, T" "T" ["match (s) {", "PlGeneric::Wide(n) => println(\"{n}\"),", "PlGeneric::Dot => println(\"dot\"),", "}"] ["3"],
    { name := "built", decls := ["enum PlBuilt { Dot, Wide(#X) }"], body := ["PlBuilt s = PlBuilt::Wide(3);", "println(\"{s == PlBuilt::Wide(3)}\");"], wrong := "int, int", right := "int", want := ["true"] },
    { name := "unused", decls := ["enum PlUnused { Dot, Wide(#X) }"], body := ["println(\"done\");"], wrong := "int, int", right := "int", want := ["done"] },
    { name := "namespace", decls := ["namespace pl_space {\nenum PlSpace { Dot, Wide(#X) }\n}"], body := ["println(\"done\");"], wrong := "int, int", right := "int", want := ["done"] } ]

/-- 構造体リテラルを書く場所。`#L` は、型の名前を書いたリテラルか、省いたリテラル -/
def literalPlaces : List (String × Bool × List String × List String) :=
  let sum := "int sum(Point p) { return p.x * 10 + p.y; }"
  let shown (e : String) := [s!"int s = sum({e});", "println(\"{s}\");"]
  [ ("declaration", true, [sum], ["Point p = #L;"] ++ shown "p"),
    ("auto", false, [sum], ["auto p = #L;"] ++ shown "p"),
    ("assign", true, [sum], ["Point p = Point{x: 7, y: 7};", "p = #L;"] ++ shown "p"),
    ("argument", true, [sum], shown "#L"),
    ("method_argument", false, ["struct Tool { int k; }", "impl Tool {\nint sum(Point p) { return p.x * 10 + p.y; }\n}"], ["Tool t;", "int s = t.sum(#L);", "println(\"{s}\");"]),
    ("return", true, [sum, "Point make_return_#N() { return #L; }"], shown "make_return_#N()"),
    ("field", true, [sum, "struct Line { Point start; }"], ["Line l = Line{start: #L};"] ++ shown "l.start"),
    ("field_assign", true, [sum, "struct Line { Point start; }"], ["Line l;", "l.start = #L;"] ++ shown "l.start"),
    ("element", true, [sum], ["Point[2] a = [#L, #L];"] ++ shown "a[1]"),
    ("push", false, [sum], ["Point[] a = [];", "a.push(#L);"] ++ shown "a[0]"),
    ("payload", false, [sum, "enum Pack { Empty, Full(Point) }"], ["Pack k = Pack::Full(#L);", "match (k) {", "Pack::Full(p) => { int s = sum(p); println(\"{s}\"); },", "Pack::Empty => println(\"empty\"),", "}"]),
    ("global", false, [sum, "Point g_#N = #L;"], shown "g_#N") ]

/-- リテラルの中身の誤り（定義に無い名前、同じ名前の重複、名前を書かない形）と、文書が定めている診断の文 -/
def literalSlips : List (String × String × String) := [
  ("unknown", "x: 1, z: 2", "Unknown field 'z' in struct 'Point'"),
  ("unknown_extra", "x: 1, y: 2, z: 3", "Unknown field 'z' in struct 'Point'"),
  ("repeated", "x: 1, x: 2, y: 3", "Field 'x' is specified more than once in the literal of struct 'Point'"),
  ("repeated_last", "x: 1, y: 2, y: 3", "Field 'y' is specified more than once in the literal of struct 'Point'"),
  ("positional", "1, 2", "Expected field name in struct literal (named initialization required)") ]

def literalCases : List ExecCase := literalPlaces.flatMap fun (place, bare, decls, body) =>
  (if bare then ["Point", ""] else ["Point"]).flatMap fun type =>
    let id := place ++ (if type == "" then "_bare" else "")
    let put (inside : String) (l : List String) := l.map fun s => (s.replace "#L" (type ++ "{" ++ inside ++ "}")).replace "#N" id
    let made (name inside : String) (want : List String) (ending : Ending) : ExecCase :=
      { name, decls := "struct Point { int x; int y; }" :: put inside decls, body := put inside body, expect := want.map (Line.exact · "フィールドの値"), ending }
    made s!"accept_literal_{id}" "y: 2, x: 1" ["12"] .normal :: literalSlips.map fun (slip, inside, diag) =>
      -- 名前を書かない形は構文エラーになる（型の名前も省いた `{1, 2}` の診断の文は、文書が定めていない）
      made s!"reject_literal_{id}_{slip}" inside [] (.reject (if slip != "positional" then diagnosed ++ [diag] else if type == "" then ["error: "] else ["error: ", diag]))

/-- 型を決められない無名のリテラルと、定義に無いフィールドの読み書き -/
def fieldRules : List Rule :=
  let point := "struct Point { int x; int y; }"
  let cannot := ["Cannot infer the struct type of an anonymous struct literal"]
  let line := "struct Line { Point start; }"
  [ { name := "infer_auto", decls := [point], body := ["auto p = #X{x: 1, y: 2};", "println(\"{p.x} {p.y}\");"], wrong := "", right := "Point", want := ["1 2"], diag := cannot },
    { name := "infer_method", decls := [point, "struct Acc { int k; }", "impl Acc {\nint sum(Point p) { return p.x * 10 + p.y; }\n}"], body := ["Acc a;", "int s = a.sum(#X{x: 1, y: 2});", "println(\"{s}\");"], wrong := "", right := "Point", want := ["12"], diag := cannot },
    { name := "write", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "p.#X = 5;", "println(\"{p.y}\");"], wrong := "z", right := "y", want := ["5"] },
    { name := "add", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "p.#X += 5;", "println(\"{p.y}\");"], wrong := "z", right := "y", want := ["7"] },
    { name := "read", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "int n = p.#X;", "println(\"{n}\");"], wrong := "z", right := "y", want := ["2"] },
    { name := "shown", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "println(\"{p.#X}\");"], wrong := "z", right := "y", want := ["2"] },
    { name := "argument", decls := [point, "int twice(int n) { return n * 2; }"], body := ["Point p = Point{x: 1, y: 2};", "int n = twice(p.#X);", "println(\"{n}\");"], wrong := "z", right := "y", want := ["4"] },
    { name := "pointer", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "Point* q = &p;", "q->#X = 5;", "println(\"{p.y}\");"], wrong := "z", right := "y", want := ["5"] },
    { name := "pointer_read", decls := [point], body := ["Point p = Point{x: 1, y: 2};", "Point* q = &p;", "int n = q->#X;", "println(\"{n}\");"], wrong := "z", right := "y", want := ["2"] },
    { name := "inner", decls := [point, line], body := ["Line l = Line{start: Point{x: 1, y: 2}};", "l.start.#X = 5;", "println(\"{l.start.y}\");"], wrong := "z", right := "y", want := ["5"] },
    { name := "element", decls := [point], body := ["Point[2] a = [Point{x: 1, y: 2}, Point{x: 3, y: 4}];", "a[1].#X = 5;", "println(\"{a[1].y} {a[0].y}\");"], wrong := "z", right := "y", want := ["5 2"] },
    { name := "result", decls := [point, "Point make() { return Point{x: 1, y: 2}; }"], body := ["int n = make().#X;", "println(\"{n}\");"], wrong := "z", right := "y", want := ["2"] },
    { name := "self", decls := [point, "impl Point {\nint second() { return self.#X; }\n}"], body := ["Point p = Point{x: 1, y: 2};", "println(\"{p.second()}\");"], wrong := "z", right := "y", want := ["2"] } ]

/-- 文字列の `switch` の `case` には、文字列リテラルだけを書ける -/
def caseRules : List Rule :=
  let one (name wrong : String) (decls : List String := []) (before : List String := []) : Rule :=
    { name, decls, body := before ++ ["string s = \"stop\";", "switch (s) {", "case(#X) { println(\"halt\"); }", "case(\"go\") { println(\"run\"); }", "else { println(\"unknown\"); }", "}"], wrong, right := "\"stop\"", want := ["halt"], syntaxError := true }
  [ one "const_global" "CASE_STOP" ["const string CASE_STOP = \"stop\";"],
    one "global" "case_stop" ["string case_stop = \"stop\";"],
    one "const_local" "STOP" [] ["const string STOP = \"stop\";"],
    one "local" "stop" [] ["string stop = \"stop\";"],
    one "int" "1",
    one "char" "'s'",
    one "bool" "true",
    one "join" "\"st\" + \"op\"",
    one "call" "case_make()" ["string case_make() { return \"stop\"; }"] ]

/-- `for-in` で反復する構造体に要るメソッド -/
def iteratorRules : List Rule :=
  let one (name wrong right : String) (iter step : String) (loop : String := "for (int v in c) {") : Rule :=
    let own := s!"It_{name}"
    { name, decls := [s!"struct {own} \{ int cur; int max; }", s!"struct {own}_step \{ int cur; int max; }", s!"impl {own} \{\n" ++ iter.replace "#S" s!"{own}_step" ++ "\n}", s!"impl {own}_step \{\n{step}\n}"],
      body := [s!"{own} c = {own}\{cur: 0, max: 3};", loop, "println(\"{v}\");", "}"], wrong, right, want := ["1", "2", "3"] }
  let iter := "#S iter() { return #S{cur: self.cur, max: self.max}; }"
  let has := "bool has_next() { return self.cur < self.max; }"
  let next := "int next() { self.cur = self.cur + 1; return self.cur; }"
  [ one "no_has_next" "" has iter ("#X\n" ++ next),
    one "no_next" "" next iter (has ++ "\n#X"),
    one "has_next_int" "int has_next() { return self.max - self.cur; }" has iter ("#X\n" ++ next),
    one "next_option" "Option<int> next() { self.cur = self.cur + 1; return Option::Some(self.cur); }" next iter (has ++ "\n#X") "for (v in c) {",
    one "no_iter" "steps" "iter" "#S #X() { return #S{cur: self.cur, max: self.max}; }" (has ++ "\n" ++ next) ]

/-- `constexpr` の変数は、専用の診断で拒否する -/
def constexprRules : List Rule :=
  let one (name type value want : String) : List Rule := [
    { name := s!"global_{name}", decls := [s!"#X {type} CE_{name} = {value};"], body := [s!"println(\"\{CE_{name}}\");"], wrong := "constexpr", right := "const", want := [want], syntaxError := true },
    { name := s!"local_{name}", body := [s!"#X {type} k = {value};", "println(\"{k}\");"], wrong := "constexpr", right := "const", want := [want], syntaxError := true } ]
  one "int" "int" "5" "5" ++ one "string" "string" "\"a\"" "a" ++ one "sum" "int" "2 + 3" "5"

/-- リテラル型の値を、元の型の演算と文で使う -/
def baseCases : List ExecCase :=
  let one (name : String) (body : List String) (want : String) (decls : List String := []) : ExecCase :=
    { name := s!"accept_base_{name}", decls := ["typedef Digit = 1 | 2 | 3;", "typedef Way = \"up\" | \"down\";"] ++ decls, body := ["Digit d = 2;", "Way w = \"down\";"] ++ body, expect := [.exact want "元の型の値としての結果"] }
  let int (name expr want : String) : ExecCase := one name [s!"int n = {expr};", "println(\"{n}\");"] want
  let test (name expr want : String) : ExecCase := one name ["int k = 3;", "string s = \"down\";", s!"bool b = {expr};", "println(\"{b}\");"] want
  let arms (scrutinee first second : String) : List String := [s!"int r = match ({scrutinee}) \{", s!"{first} => 10,", s!"{second} => 20,", "_ => 30,", "};", "println(\"{r}\");"]
  [ int "add" "d + 1" "3", int "add_left" "1 + d" "3", int "sub" "d - 5" "-3", int "mul" "d * 7" "14", int "div" "7 / d" "3", int "rem" "7 % d" "1", int "neg" "-d" "-2", int "not" "~d" "-3",
    int "and" "d & 6" "2", int "or" "d | 5" "7", int "xor" "d ^ 7" "5", int "shift" "1 << d" "4", int "shifted" "d << 3" "16", int "both" "d + d" "4", int "nested" "(d + 1) * d" "6", int "cast" "d as int" "2",
    one "cast_long" ["long n = d as long;", "println(\"{n}\");"] "2", one "compound" ["int n = 5;", "n += d;", "println(\"{n}\");"] "7", one "text_compound" ["string s = \"a\";", "s += w;", "println(\"{s}\");"] "adown",
    int "length" "w.len()" "4", one "method" ["string s = w.substring(1, 3);", "println(\"{s}\");"] "ow", one "index" ["int[4] t = [10, 20, 30, 40];", "int n = t[d];", "println(\"{n}\");"] "30", one "slice_index" ["int[] t = [10, 20, 30, 40];", "int n = t[d];", "println(\"{n}\");"] "30",
    test "less" "d < k" "true", test "less_left" "k < d" "false", test "equal" "d == k" "false", test "text_equal" "w == s" "true", test "text_equal_left" "s == w" "true",
    one "loop" ["int n = 0;", "for (int i = 0; i < d; i++) { n += 10; }", "println(\"{n}\");"] "20",
    one "switch" ["switch (d) {", "case(1) { println(\"one\"); }", "case(2) { println(\"two\"); }", "else { println(\"other\"); }", "}"] "two",
    one "text_switch" ["switch (w) {", "case(\"up\") { println(\"one\"); }", "case(\"down\") { println(\"two\"); }", "else { println(\"other\"); }", "}"] "two",
    one "match" (arms "d" "1" "2") "20", one "text_match" (arms "w" "\"up\"" "\"down\"") "20",
    one "generic" ["int n = base_same<int>(d);", "println(\"{n}\");"] "2" ["<T> T base_same(T x) { return x; }"] ]

def ruleCases : List ExecCase :=
  constRules.flatMap (·.cases "const") ++ compareRules.flatMap (·.cases "compare") ++ payloadRules.flatMap (·.cases "payload") ++ literalCases ++ fieldRules.flatMap (·.cases "field") ++
  caseRules.flatMap (·.cases "case") ++ iteratorRules.flatMap (·.cases "iterator") ++ constexprRules.flatMap (·.cases "constexpr") ++ baseCases

end CmVerify.Items.Cm.Diag01
