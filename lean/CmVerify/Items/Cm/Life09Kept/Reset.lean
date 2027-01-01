import CmVerify.Items.Cm.Life09Kept.Base

/-!
# 2つの代入の間に呼んだ関数が、変数の値を変える

- `kept_reset_<変え方>_<1つ目>_<2つ目>`: グローバル変数を、呼んだ関数がリテラルやほかの変数の値に変える
- `kept_reset_<変え方>_in_<場所>`: ほかの場所の変数
- `kept_flow_<形>`: 2つ目の代入を、分岐、ループ、関数、メソッドの中に書く
-/

namespace CmVerify.Items.Cm.Life09Kept

/-- 変数の変え方 -/
structure Reset where
  tag : String
  decls : String → String → List String
  /-- 1つ目の代入の前に実行する文 -/
  before : String → List String := fun _ => []
  /-- 変えた後の値（前の値から決まる） -/
  value : String → String
  /-- もう1つの変数を読む式と、その値（前の値から決まる） -/
  other : Option ((String → String) × (String → String)) := none

-- 入れ替え（swapped）は、前の値をスライスに控える（グローバル変数の値をローカル変数へ写す形は、`-O1` 以上で、代入の後の値になる）
def resets : List Reset := [
  { tag := "emptied", decls := fun s p => [s!"void reset_{s}() \{ {p} = \"\"; }"], value := fun _ => "" },
  { tag := "literal", decls := fun s p => [s!"void reset_{s}() \{ {p} = \"reset-by-literal\"; }"], value := fun _ => "reset-by-literal" },
  { tag := "constant", decls := fun s p => [s!"const string WORD_{s} = \"reset-by-constant\";", s!"void reset_{s}() \{ {p} = WORD_{s}; }"], value := fun _ => "reset-by-constant" },
  { tag := "replaced", decls := fun s p => [s!"string other_{s} = \"none\";", s!"void reset_{s}() \{ {p} = other_{s}; }"], before := fun s => [s!"other_{s} = kept_make(n);"], value := fun _ => "made-by-function-7"
    other := some (fun s => s!"other_{s}", fun _ => "made-by-function-7") },
  { tag := "swapped", decls := fun s p => [s!"string other_{s} = \"none\";", s!"void reset_{s}() \{ string[] t = [{p}]; {p} = other_{s}; other_{s} = t[0]; }"], before := fun s => [s!"other_{s} = kept_make(n);"], value := fun _ => "made-by-function-7"
    other := some (fun s => s!"other_{s}", fun v => v) },
  { tag := "grown", decls := fun s p => [s!"void reset_{s}() \{ {p} = {p} + \"-grown-by-function\"; }"], value := fun v => v ++ "-grown-by-function" } ]

def reset (name : String) (spot : Spot) (r : Reset) (w1 w2 : Way) : ExecCase :=
  let p := spot.place name
  let v1 := w1.value spot.first one
  let v2 := w2.value (r.value v1) two
  let (shows, lines) := match r.other with
    | some (read, value) => outcome (read name) (value v1) p v2
    | none => (["int filled = kept_fill(n);", s!"println(\"\{{p}}\");", "println(\"{filled}\");"], [Line.exact v2 "変数の値", Line.exact "119" "埋めた領域の数"])
  { name, decls := [fillDecl, makeDecl] ++ spot.decls name ++ r.decls name p
    body := ["int n = 7;"] ++ spot.setup name ++ r.before name ++ [w1.write p one, s!"reset_{name}();", w2.write p two] ++ shows
    expect := lines }

def resetCases : List ExecCase :=
  let global := spots.headD default
  resets.flatMap fun r =>
    ((["append", "fresh"].flatMap fun a => ["append", "plus", "front", "interp", "fresh", "call"].map fun b => (a, b)).map fun (a, b) => reset s!"kept_reset_{r.tag}_{a}_{b}" global r (way a) (way b)) ++
    ((spots.filter fun s => s.reach && s.tag != "global").map fun s => reset s!"kept_reset_{r.tag}_in_{s.tag}" s r (way "append") (way "append"))

/-- 2つ目の代入を置く場所（`t` は変数の名前、`s` は検査ごとの名前） -/
structure Flow where
  tag : String
  decls : String → List String := fun _ => []
  body : String → List String
  /-- 残した値の並びと、変数の値 -/
  held : List String
  last : String

def v0 : String := "start-of-the-text"
def v1 : String := v0 ++ one
def v2 : String := v1 ++ two
def add1 (s : String) : String := s!"text_{s} += \"{one}\";"
def add2 (s : String) : String := s!"text_{s} += \"{two}\";"
def grab (s : String) : String := s!"grab_{s}();"

def flows : List Flow := [
  { tag := "branch", body := fun s => [add1 s, "if (n > 0) {", s!"    {grab s}", s!"    {add2 s}", "}"], held := [v1], last := v2 },
  { tag := "skipped_branch", body := fun s => [add1 s, grab s, "if (n > 100) {", s!"    {add2 s}", "}"], held := [v1], last := v1 },
  { tag := "other_branch", body := fun s => ["if (n > 100) {", s!"    {add2 s}", "} else {", s!"    {add1 s}", "}", grab s, add2 s], held := [v1], last := v2 },
  { tag := "switch", body := fun s => [add1 s, "switch (n) {", s!"    case (7) \{ {grab s} {add2 s} }", "    else { }", "}"], held := [v1], last := v2 },
  { tag := "match", body := fun s => [add1 s, "match (n) {", s!"    7 => \{ {grab s} {add2 s} }", "    _ => { }", "}"], held := [v1], last := v2 },
  { tag := "inner_block", body := fun s => [add1 s, "{", s!"    {grab s}", s!"    {add2 s}", "}"], held := [v1], last := v2 },
  { tag := "for", body := fun s => [add1 s, "for (int i = 0; i < 3; i++) {", s!"    {grab s}", s!"    {add2 s}", "}"], held := [v1, v2, v2 ++ two], last := v2 ++ two ++ two },
  { tag := "for_only", body := fun s => ["for (int i = 0; i < 3; i++) {", s!"    {add1 s}", s!"    {grab s}", "}"], held := [v1, v1 ++ one, v1 ++ one ++ one], last := v1 ++ one ++ one },
  { tag := "while", body := fun s => [add1 s, "int k = 0;", "while (k < 2) {", s!"    {grab s}", s!"    {add2 s}", "    k++;", "}"], held := [v1, v2], last := v2 ++ two },
  { tag := "for_in", body := fun s => [add1 s, "int[] turns = [1, 2];", "for (int turn in turns) {", s!"    {grab s}", s!"    {add2 s}", "}"], held := [v1, v2], last := v2 ++ two },
  { tag := "three", body := fun s => [add1 s, grab s, add2 s, grab s, add1 s, grab s, add2 s], held := [v1, v2, v2 ++ one], last := v2 ++ one ++ two },
  { tag := "helper", decls := fun s => [s!"int work_{s}(int n) \{ {add1 s} {grab s} {add2 s} return n; }"], body := fun s => [s!"int k = work_{s}(n);"], held := [v1], last := v2 },
  { tag := "helper_twice", decls := fun s => [s!"int work_{s}(int n) \{ {add1 s} {grab s} {add2 s} return n; }"], body := fun s => [s!"int k = work_{s}(n);", s!"k = work_{s}(k);"], held := [v1, v2 ++ one], last := v2 ++ one ++ two },
  { tag := "helper_method", decls := fun s => [s!"struct Work_{s}x \{ int k; }", s!"impl Work_{s}x \{ int go(int n) \{ {add1 s} {grab s} {add2 s} return n + self.k; } }"], body := fun s => [s!"Work_{s}x work = Work_{s}x\{k: 1};", "int k = work.go(n);"], held := [v1], last := v2 },
  { tag := "helper_generic", decls := fun s => [s!"<T> T work_{s}(T n) \{ {add1 s} {grab s} {add2 s} return n; }"], body := fun s => [s!"int k = work_{s}(n);"], held := [v1], last := v2 },
  { tag := "apart", decls := fun s => [s!"void add_{s}(string x) \{ text_{s} += x; }"], body := fun s => [s!"add_{s}(\"{one}\");", grab s, s!"add_{s}(\"{two}\");"], held := [v1], last := v2 },
  { tag := "read_here", body := fun s => [add1 s, s!"rows_{s}.push(text_{s});", add2 s], held := [v1], last := v2 } ]

def flowCases : List ExecCase := flows.map fun f =>
  let s := s!"kept_flow_{f.tag}"
  { name := s, decls := [fillDecl, makeDecl, s!"string text_{s} = \"{v0}\";", s!"string[] rows_{s} = [];", s!"void grab_{s}() \{ rows_{s}.push(text_{s}); }"] ++ f.decls s
    body := ["int n = 7;"] ++ f.body s ++ ["int filled = kept_fill(n);", s!"for (string row in rows_{s}) \{ println(row); }", s!"println(\"\{text_{s}}\");", "println(\"{filled}\");"]
    expect := (f.held.map (Line.exact · "残した値")) ++ [.exact f.last "変数の値", .exact "119" "埋めた領域の数"] }

end CmVerify.Items.Cm.Life09Kept
