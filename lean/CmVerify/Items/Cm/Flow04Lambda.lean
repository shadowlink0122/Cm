import CmVerify.Gen.Batches

/-!
# CM-FLOW-04 への追加: `match` のパターンで束縛した名前を、ラムダの中で使う

`docs/design/CANONICAL_SPEC.md` の10.15節は、束縛した名前を、ガードとアームの本体の両方から使えるとし、10.21節は、ラムダの本体で使った外側のローカル変数を、キャプチャになるとしている。
束縛した名前をラムダの中で使っても、束縛した値になることを、ラムダを書く場所ごとに確かめる。

- 検査の名前は `lambda_<束縛の種類>_<場所>_<ラムダの使い方>` である
- 値の形の `match` のアームとガードでは、束縛した名前が変数にならないので、文の形のアームとは違う処理になる
- ラムダに束縛した値が渡らないと、ラムダの引数がずれる。そのとき必ず違う結果になるように、引数を10倍して束縛した値を足す
- 束縛した名前を使わず、外側の変数だけを使うラムダ（`outer`）は、対照である
- `find` と `forEach`、16バイト以下の構造体は、`match` と関係なく、キャプチャした値が渡らないので、ここでは使わない
-/

namespace CmVerify.Items.Cm.Flow04Lambda

open CmVerify.Gen

/-- 束縛の種類の1つ（`value` は、束縛した名前 `n` から `int` の7を作る式） -/
structure Binding where
  tag : String
  decls : List String := []
  /-- 判別する変数 `o` の宣言 -/
  subject : String
  /-- パターン（`#` は、束縛する名前に置き換える） -/
  pattern : String
  /-- ほかのアームのパターン -/
  rest : List String
  value : String := "n"
  deriving Inhabited

def bindings : List Binding := [
  { tag := "option", subject := "Option<int> o = Option::Some(7);", pattern := "Option::Some(#)", rest := ["Option::None"] },
  { tag := "error", subject := "Result<string, int> o = Result::Err(7);", pattern := "Result::Err(#)", rest := ["Result::Ok(w)"] },
  { tag := "own", decls := ["enum Lamp { Lit(int), Dark }"], subject := "Lamp o = Lamp::Lit(7);", pattern := "Lamp::Lit(#)", rest := ["Lamp::Dark"] },
  { tag := "generic", decls := ["enum Cup<T> { Full(T), Empty }"], subject := "Cup<int> o = Cup::Full(7);", pattern := "Cup::Full(#)", rest := ["Cup::Empty"] },
  { tag := "type", decls := ["typedef Num = int | string;"], subject := "Num o = 7;", pattern := "int #", rest := ["string w"] },
  { tag := "variable", subject := "int o = 7;", pattern := "#", rest := [] },
  { tag := "long", subject := "Option<long> o = Option::Some(7 as long);", pattern := "Option::Some(#)", rest := ["Option::None"], value := "(n as int)" },
  { tag := "string", subject := "Option<string> o = Option::Some(\"seventh\");", pattern := "Option::Some(#)", rest := ["Option::None"], value := "(n.len() as int)" },
  { tag := "struct", decls := ["struct Spot { long x; long y; long z; }"], subject := "Option<Spot> o = Option::Some(Spot{x: 1, y: 2, z: 4});", pattern := "Option::Some(#)", rest := ["Option::None"], value := "((n.x + n.y + n.z) as int)" } ]

/-- ラムダの使い方の1つ（`@N` は、束縛した値を表す式に置き換える。`text` は、結果の値から出力する文字列を作る関数の名前） -/
structure Use where
  tag : String
  type : String
  /-- 式の値（`xs` は `[1, 2, 3]`） -/
  expr : String
  /-- 一致しないアームの値 -/
  other : String
  /-- ガードに書く条件（`expr` が正しい値のときだけ真になる） -/
  cond : String
  want : String
  deriving Inhabited

def uses : List Use := [
  { tag := "map", type := "int[]", expr := "xs.map((int x) => x * 10 + @N)", other := "xs", cond := "joined(#) == 172737", want := "172737" },
  { tag := "filter", type := "int[]", expr := "xs.filter((int x) => x * 10 + @N > 20)", other := "xs", cond := "joined(#) == 203", want := "203" },
  { tag := "some", type := "bool", expr := "xs.some((int x) => x * 10 + @N == 37)", other := "false", cond := "#", want := "1" },
  { tag := "every", type := "bool", expr := "xs.every((int x) => x * 10 + @N == x * 10 + 7)", other := "false", cond := "#", want := "1" },
  { tag := "index", type := "int", expr := "xs.findIndex((int x) => x * 10 + @N == 37)", other := "9", cond := "# == 2", want := "2" },
  { tag := "reduce", type := "int", expr := "xs.reduce((int sum, int x) => sum * 5 + x + @N, 0)", other := "0", cond := "# == 255", want := "255" },
  { tag := "call", type := "int", expr := "((int x) => x * 10 + @N)(3)", other := "0", cond := "# == 37", want := "37" } ]

/-- 値を1つの数にする（スライスは、要素を並べた数にする） -/
def helpers : List String := [
  "int joined(int[] ys) {\n    int r = 0;\n    for (int y in ys) { r = r * 100 + y; }\n    return r;\n}",
  "void show_int(int v) { println(\"{v}\"); }",
  "void show_bool(bool v) { println(\"{v as int}\"); }",
  "void show_ints(int[] v) { println(\"{joined(v)}\"); }" ]

def Use.show (u : Use) (e : String) : String := (if u.type == "int" then "show_int(" else if u.type == "bool" then "show_bool(" else "show_ints(") ++ e ++ ")"

/-- ラムダを書く場所の1つ（`body` は、束縛、使い方、ラムダを含む式から、本体の文を作る） -/
structure Place where
  tag : String
  decls : String → Binding → Use → String → List String := fun _ _ _ _ => []
  body : String → Binding → Use → String → List String

def Binding.named (b : Binding) (n : String) : String := b.pattern.replace "#" n

/-- ガードを書いたアームに一致しないときの、ほかのアームのパターン -/
def Binding.others (b : Binding) (guard : String) : List String :=
  if guard == "" then b.rest else if b.rest.isEmpty then ["_"] else b.named "m" :: b.rest

/-- 値の形の `match`（1つ目のアームの値は `v`、ほかのアームの値は `w`） -/
def valueMatch (b : Binding) (v w : String) (guard : String := "") : String :=
  "match (o) { " ++ b.named "n" ++ guard ++ " => " ++ v ++ String.join ((b.others guard).map fun p => ", " ++ p ++ " => " ++ w) ++ " }"

/-- 文の形の `match`（アームの本体は `v` と `w`） -/
def stmtMatch (b : Binding) (v w : String) (guard : String := "") : List String :=
  ["match (o) {", s!"    {b.named "n"}{guard} => {v}"] ++ (b.others guard).map (fun p => s!"    {p} => {w}") ++ ["}"]

def start (b : Binding) : List String := [b.subject, "int[] xs = [1, 2, 3];"]

def guardOf (u : Use) (e : String) : String := " if (" ++ u.cond.replace "#" e ++ ")"

/-- 値の形のアームと、ガード -/
def valuePlaces : List Place := [
  { tag := "local", body := fun _ b u e => start b ++ [s!"{u.type} r = {valueMatch b e u.other};", u.show "r" ++ ";"] },
  { tag := "assign", body := fun _ b u e => start b ++ [s!"{u.type} r = {u.other};", s!"r = {valueMatch b e u.other};", u.show "r" ++ ";"] },
  { tag := "argument", body := fun _ b u e => start b ++ [u.show (valueMatch b e u.other) ++ ";"] },
  { tag := "return"
    decls := fun s b u e => [s!"{u.type} give_{s}(int k) \{\n" ++ String.join ((start b).map fun l => "    " ++ l ++ "\n") ++ s!"    return {valueMatch b e u.other};\n}"]
    body := fun s _ u _ => [u.show s!"give_{s}(1)" ++ ";"] },
  { tag := "guard_value", body := fun _ b u e => start b ++ [s!"int r = {valueMatch b "1" "2" (guardOf u e)};", "println(\"{r}\");"] },
  { tag := "guard_stmt", body := fun _ b u e => start b ++ stmtMatch b "{ println(\"1\"); }" "{ println(\"2\"); }" (guardOf u e) } ]

/-- 文の形のアーム -/
def stmtPlaces : List Place := [
  { tag := "stmt", body := fun _ b u e => start b ++ stmtMatch b (u.show e ++ ",") "println(\"other\")," },
  { tag := "block", body := fun _ b u e => start b ++ stmtMatch b ("{ " ++ s!"{u.type} r = {e}; " ++ u.show "r" ++ "; }") "{ println(\"other\"); }" } ]

def places : List Place := valuePlaces ++ stmtPlaces

def lambdaCase (b : Binding) (p : Place) (u : Use) (tag : String := u.tag) (value : String := b.value) (setup : List String := []) : ExecCase :=
  let s := s!"lambda_{b.tag}_{p.tag}_{tag}"
  let e := u.expr.replace "@N" value
  { name := s
    decls := b.decls ++ helpers ++ p.decls s b u e
    body := setup ++ p.body s b u e
    expect := [.exact (if p.tag.startsWith "guard" then "1" else u.want) s!"束縛した値を使うラムダ（`{u.expr.replace "@N" value}`）の結果"] }

def firstBinding : Binding := bindings.head!
def mapUse : Use := uses.head!
def someUse : Use := uses[2]!
def callUse : Use := uses[6]!

/-- 束縛の種類ごと（アームでは `map`、ガードでは `some`） -/
def bindingCases : List ExecCase := bindings.flatMap fun b => places.map fun p => lambdaCase b p (if p.tag.startsWith "guard" then someUse else mapUse)

/-- ラムダの使い方ごと -/
def useCases : List ExecCase := (["local", "guard_value", "guard_stmt", "stmt", "block"].flatMap fun t => (places.filter (·.tag == t)).flatMap fun p =>
  (uses.filter fun u => u.tag != (if p.tag.startsWith "guard" then "some" else "map")).map fun u => lambdaCase firstBinding p u)

/-- 外側の変数だけを使うラムダと、外側の変数と束縛した名前の両方を使うラムダ -/
def outerCases : List ExecCase := places.filter (·.tag != "return") |>.flatMap fun p =>
  let u := if p.tag.startsWith "guard" then someUse else mapUse
  [lambdaCase firstBinding p u "outer" "k" ["int k = 7;"], lambdaCase firstBinding p u "both" "(k + n)" ["int k = 0;"]]

/-- 入れ子の `match`（外側と内側の束縛を、1つのラムダで使う） -/
def nestedCases : List ExecCase := [
  { name := "lambda_nested_value"
    decls := helpers
    body := ["Option<int> a = Option::Some(3);", "Option<int> b = Option::Some(4);", "int[] xs = [1, 2, 3];"
      , "int[] r = match (a) { Option::Some(n) => match (b) { Option::Some(m) => xs.map((int x) => x * 10 + n + m), Option::None => xs }, Option::None => xs };", "show_ints(r);"]
    expect := [.exact "172737" "値の形の2つの `match` の束縛を使うラムダの結果"] },
  { name := "lambda_nested_block"
    decls := helpers
    body := ["Option<int> a = Option::Some(3);", "Option<int> b = Option::Some(4);", "int[] xs = [1, 2, 3];"
      , "match (a) {", "    Option::Some(n) => {", "        match (b) {", "            Option::Some(m) => { show_ints(xs.map((int x) => x * 10 + n + m)); }", "            Option::None => { println(\"none\"); }", "        }", "    }", "    Option::None => { println(\"none\"); }", "}"]
    expect := [.exact "172737" "文の形の2つの `match` の束縛を使うラムダの結果"] },
  { name := "lambda_nested_mixed"
    decls := helpers
    body := ["Option<int> a = Option::Some(3);", "Option<int> b = Option::Some(4);", "int[] xs = [1, 2, 3];"
      , "match (a) {", "    Option::Some(n) => {", "        int[] r = match (b) { Option::Some(m) => xs.map((int x) => x * 10 + n + 4), Option::None => xs };", "        show_ints(r);", "    }", "    Option::None => { println(\"none\"); }", "}"]
    expect := [.exact "172737" "文の形の `match` の束縛を、中の値の形の `match` のラムダで使った結果"] } ]

def cases : List ExecCase := bindingCases ++ useCases ++ outerCases ++ nestedCases

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "lambda" 60 cases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-FLOW-04", minCases := 119, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Flow04Lambda
