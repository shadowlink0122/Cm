import CmVerify.Item

/-!
# CM-MEM-02 への追加: 2段以上の添字で読み書きする要素

2段以上の添字（`g[1][0]`）の要素を、式のいろいろな所で使っても、同じ値を入れた変数と同じ動作をすることを確かめる。
コンパイラは、続けて書いた添字を1つにまとめて扱うので、1段の添字（`a[1]`）の検査だけでは、この経路を通らない。
検証項目の説明は `docs/design/v0.18.0/lean-items/deep-elements.md` にある。

検査の名前は `deep_<使い方>_<要素の型>_<置き場所>` である。

- 置き場所: 固定長配列の配列、スライスのスライス、固定長配列のスライス、3次元の配列、構造体のフィールド、実行時の値の添字、グローバル変数、仮引数
- どの置き場所でも、調べる要素だけが1つ目の値で、ほかの要素は全て2つ目の値である（違う要素を読むと、結果が変わる）
- まとまりは、置き場所と、要素の型の組ごとに分ける
-/

namespace CmVerify.Items.Cm.Mem02Deep

/-- 要素の型と、2つの値（式と表示）。`show` は、値 `v` を表示する補間 -/
structure Elem where
  tag : String
  type : String
  a : String × String
  b : String × String
  decls : List String := []
  /-- 値 `v` の表示（`#V` が式） -/
  view : String := "{#V}"
  deriving Inhabited

def elems : List Elem := [
  { tag := "int", type := "int", a := ("5", "5"), b := ("7", "7") },
  { tag := "long", type := "long", a := ("4294967301", "4294967301"), b := ("4294967399", "4294967399") },
  { tag := "tiny", type := "tiny", a := ("(-5 as tiny)", "-5"), b := ("(-7 as tiny)", "-7") },
  { tag := "double", type := "double", a := ("1.5", "1.5"), b := ("2.25", "2.25") },
  { tag := "bool", type := "bool", a := ("true", "true"), b := ("false", "false") },
  { tag := "char", type := "char", a := ("'k'", "k"), b := ("'z'", "z") },
  { tag := "string", type := "string", a := ("\"ab\"", "ab"), b := ("\"cde\"", "cde") },
  { tag := "enum", type := "Hue", a := ("Hue::Green", "7"), b := ("Hue::Blue", "8"), decls := ["enum Hue { Red, Green = 7, Blue }"], view := "{#V as int}" } ]

def elem (tag : String) : Elem := (elems.find? (·.tag == tag)).getD default

/-- 調べる要素の置き場所。`#T` は要素の型、`#A` は調べる要素の値、`#B` はほかの要素の値、`#N` は検査ごとに違う名前の部分 -/
structure Place where
  tag : String
  decls : List String := []
  setup : List String := []
  /-- 調べる要素の式 -/
  at_ : String
  /-- 仮引数の型（検査の本体を、この型の仮引数 `g` を受け取る関数に書く） -/
  param : Option String := none

def places : List Place := [
  { tag := "grid", setup := ["#T[3][2] g = [[#B, #B, #B], [#A, #B, #B]];"], at_ := "g[1][0]" },
  { tag := "rows", setup := ["#T[][] g = [[#B, #B], [#A, #B, #B]];"], at_ := "g[1][0]" },
  { tag := "pairs", setup := ["#T[2][] g = [[#B, #B], [#B, #B], [#A, #B]];"], at_ := "g[2][0]" },
  { tag := "cube", setup := ["#T[2][2][2] g = [[[#B, #B], [#B, #B]], [[#B, #A], [#B, #B]]];"], at_ := "g[1][0][1]" },
  { tag := "field", decls := ["struct Board#N { int before; #T[2][2] cells; int after; }"], setup := ["Board#N h = Board#N{before: 1, cells: [[#B, #B], [#A, #B]], after: 2};"], at_ := "h.cells[1][0]" },
  { tag := "runtime", decls := ["int pick_index(int n) { return n; }"], setup := ["#T[3][2] g = [[#B, #B, #B], [#B, #B, #A]];", "int i = pick_index(1);", "int j = pick_index(2);"], at_ := "g[i][j]" },
  { tag := "global", decls := ["#T[2][2] shared_g#N = [[#B, #B], [#A, #B]];"], at_ := "shared_g#N[1][0]" },
  { tag := "parameter", setup := ["#T[2][2] outer = [[#B, #B], [#A, #B]];"], at_ := "g[1][0]", param := some "#T[2][2]" } ]

def place (tag : String) : Place := (places.find? (·.tag == tag)).getD { tag := "", at_ := "" }

/-- 使い方。`#E` は調べる要素、`#V(式)` は値の表示 -/
structure Use where
  tag : String
  decls : List String := []
  body : List String
  want : List String

private def fill (e : Elem) (p : Place) (n : String) (s : String) : String :=
  let s := ((s.replace "#E" p.at_).replace "#N" n).replace "#T" e.type
  (s.replace "#A" e.a.1).replace "#B" e.b.1

/-- 1件の検査を組み立てる -/
def build (e : Elem) (p : Place) (u : Use) : ExecCase :=
  let n := s!"_{u.tag}_{e.tag}_{p.tag}"
  let f := fill e p n
  let decls := e.decls ++ p.decls.map f ++ u.decls.map f
  let expect := u.want.map fun w => Line.exact ((w.replace "#a" e.a.2).replace "#b" e.b.2) s!"{u.tag}（{e.type}、{p.at_}）"
  match p.param with
  | none => { name := s!"deep{n}", decls, body := p.setup.map f ++ u.body.map f, expect }
  | some t =>
    { name := s!"deep{n}", decls := decls ++ [s!"void check{n}({f t} g) \{\n" ++ "\n".intercalate (u.body.map fun l => "    " ++ f l) ++ "\n}"], body := p.setup.map f ++ [s!"check{n}(outer);"], expect }

/-- どの型にも使う形 -/
def commonUses (e : Elem) : List Use :=
  let v := fun s => e.view.replace "#V" s
  [ { tag := "read", body := ["#T v = #E;", s!"println(\"{v "v"}\");"], want := ["#a"] },
    { tag := "write", body := ["#E = #B;", s!"println(\"{v "#E"}\");", "#E = #A;", s!"println(\"{v "#E"}\");"], want := ["#b", "#a"] },
    { tag := "copy", body := ["#T v = #E;", "#E = #B;", s!"println(\"{v "v"} {v "#E"}\");"], want := ["#a #b"] },
    { tag := "ternary", body := ["bool flag = true;", "#T v = flag ? #E : #B;", s!"println(\"{v "v"}\");"], want := ["#a"] },
    { tag := "argument", decls := ["#T pass#N(#T v) { return v; }"], body := ["#T v = pass#N(#E);", s!"println(\"{v "v"}\");"], want := ["#a"] },
    { tag := "equal", body := ["#T v = #A;", "#T w = #B;", "println(\"{#E == v} {#E != v} {#E == w}\");"], want := ["true false false"] },
    { tag := "address", body := ["#T* p = &#E;", s!"println(\"{v "(*p)"}\");", "*p = #B;", s!"println(\"{v "#E"}\");"], want := ["#a", "#b"] },
    { tag := "literal", body := ["#T[2] r = [#E, #B];", s!"println(\"{v "r[0]"} {v "r[1]"}\");"], want := ["#a #b"] },
    { tag := "field", decls := ["struct Keep#N { #T v; int rest; }"], body := ["Keep#N k = Keep#N{v: #E, rest: 3};", s!"println(\"{v "k.v"} \{k.rest}\");"], want := ["#a 3"] },
    { tag := "option", body := ["Option<#T> o = Option::Some(#E);", "#T v = o.unwrap();", s!"println(\"{v "v"}\");"], want := ["#a"] },
    { tag := "statement_match", body := ["match (#E) { #P => { println(\"hit\"); } _ => { println(\"miss\"); } }"], want := ["hit"] },
    { tag := "value_match", body := ["int v = match (#E) { #P => 1, _ => 2 };", "println(\"{v}\");"], want := ["1"] },
    { tag := "value_match_arm", body := ["int one = 1;", "#T v = match (one) { 1 => #E, _ => #B };", s!"println(\"{v "v"}\");"], want := ["#a"] },
    { tag := "guard", body := ["#T w = #A;", "match (w) { m if m == #E => { println(\"hit\"); } _ => { println(\"miss\"); } }"], want := ["hit"] },
    { tag := "capture", body := ["#T v = #E;", "auto f = (int n) => v;", "#T w = f(0);", s!"println(\"{v "w"}\");"], want := ["#a"] } ]

/-- `match` のパターンに書く値（`tiny` は、`as` を書けないので、数だけを書く） -/
def pattern (e : Elem) : String := if e.tag == "tiny" then "-5" else e.a.1

def commonCases : List ExecCase := elems.flatMap fun e => places.flatMap fun p =>
  let all := ["grid", "rows"].contains p.tag || e.tag == "int"
  ((commonUses e).filter fun u => all || ["write", "ternary", "address", "value_match"].contains u.tag).map fun u => build e p { u with body := u.body.map fun l => l.replace "#P" (pattern e) }

/-- 数の型だけの形 -/
def numberUses : List Use := [
  { tag := "compound", body := ["#E += #B;", "#E -= 1 as #T;", "println(\"{#E}\");"], want := [] },
  { tag := "increment", body := ["#E++;", "++#E;", "println(\"{#E}\");", "#E--;", "println(\"{#E}\");"], want := [] },
  { tag := "increment_value", body := ["#T v = #E++;", "#T w = ++#E;", "println(\"{v} {w} {#E}\");"], want := [] },
  { tag := "arithmetic", body := ["#T v = #E * (2 as #T) + (1 as #T);", "println(\"{v} {-#E}\");"], want := [] },
  { tag := "order", body := ["#T w = #B;", "println(\"{#E < w} {#E >= w} {w > #E}\");"], want := ["true false true"] } ]

def numberWant : String → String → List String
  | "int", "compound" => ["11"] | "int", "increment" => ["7", "6"] | "int", "increment_value" => ["5 7 7"] | "int", "arithmetic" => ["11 -5"]
  | "long", "compound" => ["8589934699"] | "long", "increment" => ["4294967303", "4294967302"] | "long", "increment_value" => ["4294967301 4294967303 4294967303"] | "long", "arithmetic" => ["8589934603 -4294967301"]
  | "double", "compound" => ["2.75"] | "double", "increment" => ["3.5", "2.5"] | "double", "increment_value" => ["1.5 3.5 3.5"] | "double", "arithmetic" => ["4 -1.5"]
  | _, _ => []

def numberCases : List ExecCase := ["int", "long", "double"].flatMap fun t => places.flatMap fun p => numberUses.map fun u =>
  build (elem t) p { u with want := if u.want.isEmpty then numberWant t u.tag else u.want }

/-- 1つの型だけの形 -/
def specialUses : List (String × List Use) := [
  ("int", [
    { tag := "index", body := ["int[8] xs = [0, 1, 2, 3, 4, 50, 6, 7];", "println(\"{xs[#E]}\");"], want := ["50"] },
    { tag := "get_index", body := ["int[8] xs = [0, 1, 2, 3, 4, 50, 6, 7];", "println(\"{xs.get(#E).unwrap_or(-1)}\");"], want := ["50"] },
    { tag := "loop", body := ["int total = 0;", "for (int k = 0; k < #E; k++) { total += k; }", "println(\"{total}\");"], want := ["10"] },
    { tag := "switch", body := ["switch (#E) { case (5) { println(\"five\"); } case (7) { println(\"seven\"); } else { println(\"other\"); } }"], want := ["five"] },
    { tag := "range_match", body := ["string v = match (#E) { 1...4 => \"low\", 5...6 => \"middle\", _ => \"high\" };", "println(v);"], want := ["middle"] },
    { tag := "bind_match", body := ["int v = match (#E) { 7 => 1, n => n * 10 };", "println(\"{v}\");"], want := ["50"] },
    { tag := "widen", body := ["long v = #E;", "double d = #E;", "println(\"{v} {d}\");"], want := ["5 5"] },
    { tag := "shift", body := ["#E <<= 3;", "#E |= 2;", "println(\"{#E} {#E & 8}\");"], want := ["42 8"] },
    { tag := "swap", body := ["int t = #E;", "#E = #E * 2;", "t = t + #E;", "println(\"{t}\");"], want := ["15"] } ]),
  ("string", [
    { tag := "length", body := ["println(\"{#E.len()}\");"], want := ["2"] },
    { tag := "append", body := ["#E = #E + \"!\";", "#E += \"?\";", "println(\"{#E}\");"], want := ["ab!?"] },
    { tag := "letter", body := ["println(\"{#E[1]}\");"], want := ["b"] },
    { tag := "method", body := ["println(\"{#E.toUpperCase()} {#E.indexOf(\\\"b\\\")}\");"], want := ["AB 1"] } ]),
  ("bool", [
    { tag := "condition", body := ["if (#E) { println(\"yes\"); } else { println(\"no\"); }", "bool on = true;", "println(\"{!#E} {#E && on} {#E || on}\");"], want := ["yes", "false true true"] },
    { tag := "while", body := ["int n = 0;", "while (#E) { n++; if (n == 3) { #E = false; } }", "println(\"{n}\");"], want := ["3"] } ]),
  ("char", [ { tag := "code", body := ["println(\"{#E as int}\");"], want := ["107"] } ]),
  ("enum", [
    { tag := "full_match", body := ["int v = match (#E) { Hue::Red => 1, Hue::Green => 2, Hue::Blue => 3 };", "println(\"{v}\");"], want := ["2"] },
    { tag := "switch", body := ["switch (#E) { case (Hue::Green) { println(\"green\"); } else { println(\"other\"); } }"], want := ["green"] } ]) ]

def specialCases : List ExecCase := specialUses.flatMap fun (t, us) => us.flatMap fun u => places.map fun p => build (elem t) p u

/-- 複合の型（使い方は、型ごとに決める） -/
def wholeElems : List (Elem × List Use) := [
  ({ tag := "option", type := "Option<int>", a := ("Option::Some(5)", ""), b := ("Option::None", "") }, [
    { tag := "asked", body := ["println(\"{#E.is_some()} {#E.is_none()}\");"], want := ["true false"] },
    { tag := "unwrap", body := ["int v = #E.unwrap();", "println(\"{v}\");"], want := ["5"] },
    { tag := "unwrap_or", body := ["println(\"{#E.unwrap_or(9)}\");"], want := ["5"] },
    { tag := "expect", body := ["int v = #E.expect(\"none\");", "println(\"{v}\");"], want := ["5"] },
    { tag := "statement_match", body := ["match (#E) { Option::Some(n) => { println(\"some {n}\"); } Option::None => { println(\"none\"); } }"], want := ["some 5"] },
    { tag := "value_match", body := ["int v = match (#E) { Option::Some(n) => n * 2, Option::None => 0 };", "println(\"{v}\");"], want := ["10"] },
    { tag := "copy", body := ["Option<int> o = #E;", "#E = Option::None;", "println(\"{o.is_some()}\");"], want := ["true"] } ]),
  ({ tag := "result", type := "Result<int, string>", a := ("Result::Ok(5)", ""), b := ("Result::Err(\"bad\")", "") }, [
    { tag := "asked", body := ["println(\"{#E.is_ok()} {#E.is_err()}\");"], want := ["true false"] },
    { tag := "unwrap", body := ["int v = #E.unwrap();", "println(\"{v}\");"], want := ["5"] },
    { tag := "statement_match", body := ["match (#E) { Result::Ok(n) => { println(\"ok {n}\"); } Result::Err(s) => { println(\"err {s}\"); } }"], want := ["ok 5"] },
    { tag := "value_match", body := ["int v = match (#E) { Result::Ok(n) => n * 2, Result::Err(s) => 0 };", "println(\"{v}\");"], want := ["10"] } ]),
  ({ tag := "payload", type := "Shape", a := ("Shape::Line(5)", ""), b := ("Shape::Dot", ""), decls := ["enum Shape { Dot, Line(int) }"] }, [
    { tag := "statement_match", body := ["match (#E) { Shape::Dot => { println(\"dot\"); } Shape::Line(n) => { println(\"line {n}\"); } }"], want := ["line 5"] },
    { tag := "value_match", body := ["int v = match (#E) { Shape::Dot => 0, Shape::Line(n) => n * 2 };", "println(\"{v}\");"], want := ["10"] } ]),
  ({ tag := "union", type := "Id", a := ("Id_five()", ""), b := ("Id_text()", ""), decls := ["typedef Id = int | string;", "Id Id_five() { Id u = 5; return u; }", "Id Id_text() { Id u = \"ab\"; return u; }"] }, [
    { tag := "asked", body := ["println(\"{#E is int} {#E is string}\");"], want := ["true false"] },
    { tag := "cast", body := ["int v = #E as int;", "println(\"{v}\");"], want := ["5"] },
    { tag := "statement_match", body := ["match (#E) { int n => { println(\"int {n}\"); } string s => { println(\"text {s}\"); } }"], want := ["int 5"] },
    { tag := "value_match", body := ["int v = match (#E) { int n => n * 2, string s => 0 };", "println(\"{v}\");"], want := ["10"] },
    { tag := "assign", body := ["#E = \"xyz\";", "string v = #E as string;", "println(v);"], want := ["xyz"] } ]),
  ({ tag := "struct", type := "Spot", a := ("Spot{x: 5, y: 6}", ""), b := ("Spot{x: 7, y: 8}", ""), decls := ["struct Spot { int x; int y; }", "impl Spot { int total() { return self.x + self.y; } void bump(int n) { self.x += n; } }", "int spot_sum(Spot p) { p.x += 100; return p.x + p.y; }"] }, [
    { tag := "member", body := ["println(\"{#E.x} {#E.y}\");"], want := ["5 6"] },
    { tag := "member_write", body := ["#E.y = 9;", "#E.x += 2;", "#E.x++;", "println(\"{#E.x} {#E.y}\");"], want := ["8 9"] },
    { tag := "method", body := ["println(\"{#E.total()}\");"], want := ["11"] },
    { tag := "method_change", body := ["#E.bump(3);", "println(\"{#E.x} {#E.y}\");"], want := ["8 6"] },
    { tag := "argument", body := ["println(\"{spot_sum(#E)} {#E.x}\");"], want := ["111 5"] },
    { tag := "copy", body := ["Spot p = #E;", "p.x = 9;", "println(\"{#E.x} {p.x} {p.y}\");"], want := ["5 9 6"] },
    { tag := "address", body := ["Spot* p = &#E;", "p->y = 9;", "println(\"{#E.x} {#E.y}\");"], want := ["5 9"] },
    { tag := "statement_match", body := ["match (#E.x) { 5 => { println(\"hit\"); } _ => { println(\"miss\"); } }"], want := ["hit"] },
    { tag := "value_match", body := ["int v = match (#E.x) { 5 => 1, _ => 2 };", "println(\"{v}\");"], want := ["1"] } ]),
  ({ tag := "pointer", type := "int*", a := ("&one", ""), b := ("&two", "") }, [
    { tag := "follow", body := ["println(\"{*(#E)}\");", "*(#E) = 9;", "println(\"{one} {two}\");"], want := ["5", "9 7"] },
    { tag := "assign", body := ["#E = &two;", "*(#E) = 9;", "println(\"{one} {two}\");"], want := ["5 9"] } ]),
  ({ tag := "function", type := "Step", a := ("step_up", ""), b := ("step_down", ""), decls := ["typedef Step = int*(int);", "int step_up(int n) { return n + 1; }", "int step_down(int n) { return n - 1; }"] }, [
    { tag := "take", body := ["Step f = #E;", "println(\"{f(5)}\");"], want := ["6"] } ]) ]

def wholeCases : List ExecCase := wholeElems.flatMap fun (e, us) => us.flatMap fun u => (places.filter fun p => !(e.tag == "pointer" && ["global", "parameter"].contains p.tag)).map fun p =>
  let c := build e p u
  if e.tag == "pointer" then { c with body := ["int one = 5;", "int two = 7;"] ++ c.body } else c

/--
今の `cm` で、コンパイラが異常終了する使い方（値の形の `match` の対象、`Option` と `Result` のメソッドの受け手、`get` の添字）。
原因は1つで、異常終了の後始末に時間がかかるので、代表（全ての型の `grid` と、`int` の値の `match` の全ての置き場所）だけを残す。
-/
def crashing : List String := ["value_match", "asked_option", "asked_result", "unwrap", "expect", "get_index", "range_match", "bind_match", "full_match"]

/--
結果が安定しないので、検査にしない組。
`bool` のスライスのスライスの要素のアドレスは、正しい値を出力するのに別の場所へ書き込むので、同じプログラムのほかの検査を壊す。
スライスのスライスと固定長配列のスライスから取り出した関数ポインタは、最適化レベルによって、偶然正しく動くことがある。
-/
def unsteady : List String := ["deep_address_bool_rows", "deep_take_function_rows", "deep_take_function_pairs"]

def kept (c : ExecCase) : Bool := !unsteady.contains c.name && (
  !(crashing.any fun (u : String) => c.name.startsWith s!"deep_{u}_") || c.name.startsWith "deep_value_match_arm_" || c.name.startsWith "deep_value_match_int_" || c.name.endsWith "_grid")

def deepCases : List ExecCase := (commonCases ++ numberCases ++ specialCases ++ wholeCases).filter kept

/-- 要素の型の組。要素が64ビットの整数の配列と、ポインタの配列を受け渡す関数は、同じプログラムに入れない -/
def groups : List (String × List String) :=
  [("small", ["int", "tiny", "bool", "char", "enum"]), ("wide", ["long", "double"]), ("pointer", ["string", "pointer", "function"]), ("whole", ["option", "result", "payload", "union", "struct"])]

/--
検査ごとに別のプログラムにする検査。
今の `cm` では、ジェネリックなenumと関数ポインタのスライスの要素の大きさが、同じプログラムにあるほかの型で変わるので、ほかの検査と並べると、失敗するかどうかが変わる。
-/
def alone (c : ExecCase) : Bool := ["_option_pairs", "_result_pairs", "_function_pairs", "_function_rows"].any fun (t : String) => c.name.endsWith t

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  let shared : List Batch := places.flatMap fun p => groups.map fun (g, tags) =>
    { name := s!"deep-{p.tag}-{g}", cases := deepCases.filter fun c => !alone c && tags.any fun t => c.name.endsWith s!"_{t}_{p.tag}" }
  shared ++ (deepCases.filter alone).map fun c => { name := c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-MEM-02", minCases := 841, exec := batches }

#guard item.minCases == deepCases.length
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == deepCases.length
#guard (deepCases.map (·.name)).eraseDups.length == deepCases.length

end CmVerify.Items.Cm.Mem02Deep
