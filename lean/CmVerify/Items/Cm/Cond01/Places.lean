import CmVerify.Items.Cm.Cond01.Trees

/-!
# CM-COND-01 の、ディレクティブを書く場所と、捨てる行の中身

- `place_<場所>_<on|off>`: 関数の本体のほかの場所（宣言の全体、フィールド、enumの値、仮引数、リテラルの要素、式の途中など）に書いたディレクティブ
  - `on` はシンボルが定義されている側、`off` は定義されていない側を確かめる
- `drop_<中身>_<if|else>`: 捨てる行には、プログラムとして読めない文字の並びも書ける
-/

namespace CmVerify.Items.Cm.Cond01

def show' (s : String) : String := s!"println(\"{s}\");"

/-- `#ifdef` から `#end` までの行（`#else` の側も書く） -/
def choose (sym : String) (yes no : List String) : List String := [s!"#ifdef {sym}"] ++ yes ++ ["#else"] ++ no ++ ["#end"]

/-- `#ifdef` から `#end` までの行（`#else` を書かない） -/
def only (sym : String) (yes : List String) : List String := [s!"#ifdef {sym}"] ++ yes ++ ["#end"]

/-- 場所（名前、`s` を条件のシンボル、`t` を名前に足す字として作る宣言と本体、定義されているときと、いないときの出力） -/
structure Place where
  name : String
  decls : String → String → List (List String) := fun _ _ => []
  body : String → String → List String
  yes : List String
  no : List String
  deriving Inhabited

def places : List Place := [
  { name := "function", decls := fun s t => [choose s [s!"int pick_{t}() \{ return 1; }"] [s!"int pick_{t}() \{ return 2; }"]], body := fun _ t => [show' s!"\{pick_{t}()}"], yes := ["1"], no := ["2"] },
  { name := "function_type", decls := fun s t => [choose s [s!"int"] ["long"] ++ [s!"wide_{t}() \{ return 7; }"]], body := fun _ t => [s!"auto v = wide_{t}();", show' "{sizeof(v)} {v}"], yes := ["4 7"], no := ["8 7"] },
  { name := "parameter", decls := fun s t => [[s!"int sum_{t}(", "    int a"] ++ only s ["    , int b"] ++ [") {", "    int n = a;"] ++ only s ["    n = n + b;"] ++ ["    return n;", "}"]]
    body := fun s t => choose s [show' s!"\{sum_{t}(3, 4)}"] [show' s!"\{sum_{t}(3)}"], yes := ["7"], no := ["3"] },
  { name := "struct", decls := fun s t => [choose s [s!"struct Spot_{t} \{ int x; }"] [s!"struct Spot_{t} \{ int x; long y; }"]], body := fun _ t => [s!"Spot_{t} p;", "p.x = 5;", show' ("{p.x} {sizeof(Spot_" ++ t ++ ")}")], yes := ["5 4"], no := ["5 16"] },
  { name := "field", decls := fun s t => [[s!"struct Card_{t} \{", "    int x;"] ++ only s ["    int y;", "    int z;"] ++ ["    int w;", "}"]], body := fun _ t => [s!"Card_{t} p;", "p.w = 5;", show' ("{p.w} {sizeof(Card_" ++ t ++ ")}")], yes := ["5 16"], no := ["5 8"] },
  { name := "enum_member", decls := fun s t => [[s!"enum Hue_{t} \{", "    Red,"] ++ only s ["    Green,", "    Gold,"] ++ ["    Blue", "}"]], body := fun _ t => [show' ("{Hue_" ++ t ++ "::Blue as int}")], yes := ["3"], no := ["1"] },
  { name := "enum_value", decls := fun s t => [[s!"enum Size_{t} \{", "    Small ="] ++ choose s ["    10"] ["    20"] ++ ["    ,", "    Large", "}"]], body := fun _ t => [show' ("{Size_" ++ t ++ "::Small as int} {Size_" ++ t ++ "::Large as int}")], yes := ["10 11"], no := ["20 21"] },
  { name := "typedef", decls := fun s t => [choose s [s!"typedef Word_{t} = int;"] [s!"typedef Word_{t} = long;"]], body := fun _ t => [s!"Word_{t} v = 9;", show' "{sizeof(v)} {v}"], yes := ["4 9"], no := ["8 9"] },
  { name := "global", decls := fun s t => [[s!"int cell_{t} ="] ++ choose s ["    41"] ["    42"] ++ ["    ;"]], body := fun _ t => [show' s!"\{cell_{t}}"], yes := ["41"], no := ["42"] },
  { name := "const", decls := fun s t => [choose s [s!"const int LIMIT_{t} = 3;"] [s!"const int LIMIT_{t} = 5;"]], body := fun _ t => [s!"int[LIMIT_{t}] a;", show' "{a.len()}"], yes := ["3"], no := ["5"] },
  { name := "macro", decls := fun s t => [choose s [s!"macro int STEP_{t} = 3;"] [s!"macro int STEP_{t} = 5;"]], body := fun _ t => [show' s!"\{STEP_{t}}"], yes := ["3"], no := ["5"] },
  { name := "interface", decls := fun s t => [[s!"interface Probe_{t} \{", "    int base();"] ++ only s ["    int extra();"] ++ ["}"], [s!"struct Unit_{t} \{ int x; }", s!"impl Unit_{t} for Probe_{t} \{", "    int base() { return self.x; }"] ++ only s ["    int extra() { return self.x + 1; }"] ++ ["}"], [s!"int ask_{t}(Probe_{t} p) \{", "    int n = p.base();"] ++ only s ["    n = n * 10 + p.extra();"] ++ ["    return n;", "}"]]
    body := fun _ t => [s!"Unit_{t} u = Unit_{t}\{x: 4};", show' s!"\{ask_{t}(u)}"], yes := ["45"], no := ["4"] },
  { name := "method", decls := fun s t => [[s!"struct Gate_{t} \{ int x; }", s!"impl Gate_{t} \{"] ++ choose s ["    int read() { return self.x; }"] ["    int read() { return 0 - self.x; }"] ++ ["}"]], body := fun _ t => [s!"Gate_{t} g = Gate_{t}\{x: 6};", show' "{g.read()}"], yes := ["6"], no := ["-6"] },
  { name := "destructor", decls := fun s t => [[s!"struct Door_{t} \{ int x; }"] ++ only s [s!"impl Door_{t} \{ ~self() \{ println(\"close \{self.x}\"); } }"]], body := fun _ t => ["{", s!"    Door_{t} d = Door_{t}\{x: 8};", "    " ++ show' "open {d.x}", "}"], yes := ["open 8", "close 8"], no := ["open 8"] },
  { name := "generic", decls := fun s t => [choose s [s!"<T> int count_{t}(T a) \{ return 1; }"] [s!"<T> int count_{t}(T a) \{ return 2; }"]], body := fun _ t => [show' (s!"\{count_{t}(5)} \{count_{t}(1.5)}")], yes := ["1 1"], no := ["2 2"] },
  { name := "namespace", decls := fun s t => [[s!"namespace depot_{t} \{"] ++ choose s ["    int near() { return 1; }"] ["    int near() { return 2; }"] ++ ["}"]], body := fun _ t => [show' s!"\{depot_{t}::near()}"], yes := ["1"], no := ["2"] },
  { name := "extern", decls := fun s _ => [only s ["extern \"C\" int abs(int x);"]], body := fun s _ => choose s [show' "{abs(-3)}"] [show' "none"], yes := ["3"], no := ["none"] },
  { name := "attribute", decls := fun s t => [only s ["#[target(js)]"] ++ [s!"impl Hatch_{t} \{ ~self() \{ println(\"close \{self.x}\"); } }"], [s!"struct Hatch_{t} \{ int x; }"]], body := fun _ t => ["{", s!"    Hatch_{t} d = Hatch_{t}\{x: 8};", "    " ++ show' "open {d.x}", "}"], yes := ["open 8"], no := ["open 8", "close 8"] },
  { name := "modifier", decls := fun s t => [[s!"int calls_{t}() \{"] ++ only s ["    static"] ++ ["    int n = 0;", "    n = n + 1;", "    return n;", "}"]], body := fun _ t => [s!"calls_{t}();", s!"calls_{t}();", show' s!"\{calls_{t}()}"], yes := ["3"], no := ["1"] },
  { name := "literal", body := fun s _ => ["int[] xs = [", "    1"] ++ only s ["    , 2", "    , 3"] ++ ["    , 4", "];", show' "{xs.len()} {xs[1]}"], yes := ["4 2"], no := ["2 4"] },
  { name := "struct_literal", decls := fun _ t => [[s!"struct Pair_{t} \{ int x; int y; }"]], body := fun s t => [s!"Pair_{t} p = Pair_{t}\{", "    x: 1,", "    y:"] ++ choose s ["    2"] ["    3"] ++ ["};", show' "{p.x} {p.y}"], yes := ["1 2"], no := ["1 3"] },
  { name := "argument", decls := fun _ t => [[s!"int join_{t}(int a, int b) \{ return a * 10 + b; }"]], body := fun s t => [s!"int n = join_{t}(", "    4,"] ++ choose s ["    5"] ["    6"] ++ [");", show' "{n}"], yes := ["45"], no := ["46"] },
  { name := "expression", body := fun s _ => ["int n = 10"] ++ only s ["    * 3", "    - 1"] ++ ["    + 2;", show' "{n}"], yes := ["31"], no := ["12"] },
  { name := "operand", body := fun s _ => ["int n = (7"] ++ choose s ["    +"] ["    *"] ++ ["    2);", show' "{n}"], yes := ["9"], no := ["14"] },
  { name := "condition", body := fun s _ => ["int n = 5;", "if (n > 3"] ++ only s ["    && n > 9"] ++ [") { " ++ show' "big" ++ " } else { " ++ show' "small" ++ " }"], yes := ["small"], no := ["big"] },
  { name := "else_part", body := fun s _ => ["int n = 5;", "if (n > 9) { " ++ show' "big" ++ " }"] ++ only s ["else if (n > 3) { " ++ show' "middle" ++ " }"] ++ ["else { " ++ show' "small" ++ " }"], yes := ["middle"], no := ["small"] },
  { name := "brace", body := fun s _ => ["int n = 0;"] ++ choose s ["for (int i = 0; i < 3; i++) {"] ["{"] ++ ["    n = n + 1;", "}", show' "{n}"], yes := ["3"], no := ["1"] },
  { name := "loop_body", body := fun s _ => ["int n = 0;", "for (int i = 0; i < 5; i++) {"] ++ only s ["    if (i == 2) { continue; }"] ++ ["    n = n + i;", "}", show' "{n}"], yes := ["8"], no := ["10"] },
  { name := "match_arm", body := fun s _ => ["int n = 2;", "match (n) {"] ++ only s ["    2 => { " ++ show' "two" ++ " }"] ++ ["    _ => { " ++ show' "other" ++ " }", "}"], yes := ["two"], no := ["other"] },
  { name := "match_value", body := fun s _ => ["int n = 2;", "int v = match (n) {", "    2 =>"] ++ choose s ["    20"] ["    30"] ++ ["    ,", "    _ => 0,", "};", show' "{v}"], yes := ["20"], no := ["30"] },
  { name := "switch_case", body := fun s _ => ["int n = 2;", "switch (n) {"] ++ only s ["    case(2) { " ++ show' "two" ++ " }"] ++ ["    else { " ++ show' "other" ++ " }", "}"], yes := ["two"], no := ["other"] },
  { name := "lambda", body := fun s _ => ["int k = 3;", "auto f = (int x) => {"] ++ choose s ["    return x + k;"] ["    return x * k;"] ++ ["};", show' "{f(5)}"], yes := ["8"], no := ["15"] },
  { name := "chain", body := fun s _ => ["int[] xs = [3, 1, 2];", "int n = xs"] ++ only s ["    .filter((int x) => x > 1)"] ++ ["    .len() as int;", show' "{n}"], yes := ["2"], no := ["3"] },
  { name := "comment", body := fun s _ => ["// 次の行は、コメントの中のディレクティブである", "// #ifdef CMV_OFF"] ++ only s [show' "kept"] ++ ["// #end", show' "after"], yes := ["kept", "after"], no := ["after"] } ]

def placeCases : List ExecCase := places.flatMap fun p => [("on", "__CM__", p.yes), ("off", "CMV_OFF", p.no)].map fun (t, sym, out) =>
  { name := s!"place_{p.name}_{t}", decls := (p.decls sym s!"{p.name}_{t}").map ("\n".intercalate ·), body := p.body sym s!"{p.name}_{t}"
    expect := out.map fun l => .exact l "ディレクティブの行と捨てる行が無いソースと同じになる" }

/-- 捨てる行に書く、プログラムとして読めない文字の並び -/
def garbage : List (String × String) := [
  ("open", "{{{ ((( [[["), ("close", "}}} ))) ]]]"), ("quote", "println(\"never closed);"), ("char", "char c = 'x;"), ("comment", "/* never closed"), ("comment_end", "never opened */"), ("hash", "#foo bar"), ("include", "#include <stdio.h>"),
  ("japanese", "これは文ではない、「」。"), ("words", "int int int while struct"), ("number", "0x 1.2.3 99999999999999999999999999"), ("assembly", "__asm__(\"bad ${"), ("unknown", "missing_function(1, 2);"), ("type", "Missing v = Missing{x: 1};"),
  ("interpolation", "println(\"{{{x\");"), ("symbols", "~ ` \\\\ $ @ ? ::"), ("attribute", "#[target("), ("import", "import ./no_such_file;"), ("main", "int main() { return 3; }"), ("return", "return 9;"), ("semicolon", ";;;"), ("else_word", "else { }"), ("directive_word", "ifdef CMV_ON") ]

def dropCases : List ExecCase := garbage.flatMap fun (n, g) => [
  { name := s!"drop_{n}_if", body := only "CMV_OFF" [g, show' "never", g] ++ [show' "after"], expect := [.exact "after" s!"捨てる行に `{g}` と書いてもよい"] },
  { name := s!"drop_{n}_else", body := choose "__CM__" [show' "kept"] [g, show' "never", g] ++ [show' "after"], expect := [.exact "kept" "`#ifdef` の側の行", .exact "after" s!"捨てる行に `{g}` と書いてもよい"] } ]

end CmVerify.Items.Cm.Cond01
