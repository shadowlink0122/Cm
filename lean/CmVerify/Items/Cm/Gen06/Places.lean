import CmVerify.Items.Cm.Gen06.Fields

/-!
# CM-GEN-06 の、指定の書き方と、値の置き場所の検査

- `form_<書き方>_<インターフェース>`: `with`、1つの `#[derive]`、複数の `#[derive]`、併用、ジェネリック構造体での指定
- `alone_<インターフェース>`: 1つのインターフェースだけを自動実装した構造体と、そのネスト
- `at_<場所>_<インターフェース>`: 使う値を、仮引数、ポインタの先、要素、フィールド、戻り値、グローバル変数などに置く

どの検査も、等しい値を別々に作った `x` と `y` と、違う値 `z` で、インターフェースの全ての演算子かメソッドを使う。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Derive (Trait Value)

/-- 構造体の値を読む式（`clone()` の結果の確かめに使う） -/
structure Reader where
  ty : String
  /-- 値を1行にする文字列（`{…}` を含む） -/
  view : String → String
  shown : Value → String

/-- 等しい値 `x`、`y`（値 `a`）と、違う値 `z`（値 `b`）について、インターフェースを使う文と、その出力 -/
def employ (r : Reader) (t : Trait) (x y z : String) (a b : Value) : List (String × Option String) :=
  let run := fun (s : String) => (s, (none : Option String))
  let ask : List (CmpOp × String × String × Value × Value) → String × Option String := fun qs =>
    (say (" ".intercalate (qs.map fun (op, l, m, _, _) => hole s!"{l} {op.symbol} {m}")), some (" ".intercalate (qs.map fun (op, _, _, u, v) => verdict (Derive.cmp op u v))))
  let words : String → (Value → Option String) → List (String × Option String) := fun call f =>
    [(s!"println({x}.{call});", some ((f a).getD "?")), (s!"println({z}.{call});", some ((f b).getD "?"))]
  match t with
  | .eq => [ask [(.eq, x, y, a, a), (.eq, x, z, a, b), (.ne, x, y, a, a), (.ne, z, x, b, a)]]
  | .ord => [ask [(.lt, x, z, a, b), (.lt, z, x, b, a), (.lt, x, y, a, a), (.gt, z, x, b, a)], ask [(.le, x, y, a, a), (.le, z, x, b, a), (.ge, x, y, a, a), (.ge, x, z, a, b)]]
  | .hash => [(say (hole s!"{x}.hash()" ++ " " ++ hole s!"{z}.hash()"), some (" ".intercalate ([a, b].map fun v => ((Derive.hash v).map fun h => toString h.toInt).getD "?")))]
  | .debug => words "debug()" Derive.debug
  | .display => words "toString()" Derive.display
  | .clone => [run s!"{r.ty} copy_x = {x}.clone();", run s!"{r.ty} copy_z = {z}.clone();", (say (r.view "copy_x" ++ " " ++ r.view "copy_z"), some (r.shown a ++ " " ++ r.shown b))]

/-! ## 指定の書き方 -/

/-- 書き方（宣言の、構造体の名前より前と、名前の後ろ） -/
def writings : List (String × String × String) := [
  ("with", "", " with Eq, Ord, Clone, Hash, Debug, Display"),
  ("derive", "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\n", ""),
  ("reversed", "#[derive(Display, Debug, Hash, Clone, Ord, Eq)]\n", ""),
  ("many", "#[derive(Eq)]\n#[derive(Clone, Hash)]\n#[derive(Ord, Debug, Display)]\n", ""),
  ("both", "#[derive(Ord, Hash)]\n#[derive(Display)]\n", " with Eq, Debug, Clone") ]

/-- 2つの整数のフィールドを持つ構造体の値 -/
private def two (name : String) (x y : Int) : Value := .record name ["x", "y"] [.int .int x, .int .long y]

private def twoReader (ty : String) : Reader :=
  { ty, view := fun e => hole s!"{e}.x" ++ "/" ++ hole s!"{e}.y", shown := fun v => match v with | .record _ _ [.int _ x, .int _ y] => s!"{x}/{y}" | _ => "?" }

def formCases : List ExecCase :=
  writings.flatMap fun (tag, before, after) => [false, true].flatMap fun generic => Trait.all.map fun t =>
    let name := if generic then s!"FormOf_{tag}" else s!"Form_{tag}"
    let ty := if generic then s!"{name}<int>" else name
    let word := if generic then s!"generic_{tag}" else tag
    let decl := before ++ (if generic then s!"struct {name}<T>{after} \{ T x; long y; }" else s!"struct {name}{after} \{ int x; long y; }")
    let make := fn s!"{ty} form_{word}(int x, long y)" [s!"if (x > 999) \{ return form_{word}(x - 1000, y); }", s!"{ty} r = \{x: x, y: y}; return r;"]
    let (a, b) := (two name 3 5000000001, two name 3 5000000002)
    let ls := employ (twoReader ty) t "x" "y" "z" a b
    written s!"form_{word}_{t.name.toLower}" [decl, make]
      ([s!"{ty} x = form_{word}(3, 5000000001);", s!"{ty} y = form_{word}(3, 5000000001);", s!"{ty} z = form_{word}(3, 5000000002);"] ++ ls.map (·.1)) (ls.filterMap (·.2))

def aloneCases : List ExecCase := Trait.all.map fun t =>
  let name := s!"Alone_{t.name}"
  let part := s!"Part_{t.name}"
  let value := fun (x p q : Int) => Value.record name ["x", "i"] [.int .int x, .record part ["p", "q"] [.int .short p, .int .long q]]
  let reader : Reader := { ty := name, view := fun e => hole s!"{e}.x" ++ "/" ++ hole s!"{e}.i.p" ++ "/" ++ hole s!"{e}.i.q",
                           shown := fun v => match v with | .record _ _ [.int _ x, .record _ _ [.int _ p, .int _ q]] => s!"{x}/{p}/{q}" | _ => "?" }
  let ls := employ reader t "x" "y" "z" (value 3 (-4) 5000000001) (value 3 (-4) 5000000002)
  written s!"alone_{t.name.toLower}"
    [derived [t] ++ s!"struct {part} \{ short p; long q; }", derived [t] ++ s!"struct {name} \{ int x; {part} i; }",
      fn s!"{name} alone_{t.name.toLower}(int x, long q)" [s!"if (x > 999) \{ return alone_{t.name.toLower}(x - 1000, q); }", s!"return {name}\{x: x, i: {part}\{p: (-4 as short), q: q}};"]]
    ([s!"{name} x = alone_{t.name.toLower}(3, 5000000001);", s!"{name} y = alone_{t.name.toLower}(3, 5000000001);", s!"{name} z = alone_{t.name.toLower}(3, 5000000002);"] ++ ls.map (·.1)) (ls.filterMap (·.2))

/-! ## 値の置き場所 -/

/-- 値の置き場所（`place` は、宣言の名前に付ける語と、値を使う文から、宣言と本体を作る） -/
structure Place where
  tag : String
  x : String
  y : String
  z : String
  place : String → List String → List String × List String

def makeInner : String :=
  fn "Inner make_inner(int p, long q)" ["if (p > 999) { return make_inner(p - 1000, q); }", "return Inner{p: (p as short), q: q};"]

/-- 使う値（`x` と `y` は `p` が3、`q` が5。`z` は `q` だけが違う） -/
private def sameText : String := "make_inner(3, 5)"
private def otherText : String := "make_inner(3, 6)"
private def locals : List String := [s!"Inner a = {sameText};", s!"Inner b = {sameText};", s!"Inner c = {otherText};"]

def places : List Place := [
  { tag := "local", x := "a", y := "b", z := "c", place := fun _ ss => ([], locals ++ ss) },
  { tag := "param", x := "x", y := "y", z := "z",
    place := fun w ss => ([fn s!"void take_{w}(Inner x, Inner y, Inner z)" ss], locals ++ [s!"take_{w}(a, b, c);"]) },
  { tag := "pointer", x := "(*p)", y := "(*q)", z := "(*r)",
    place := fun w ss => ([fn s!"void look_{w}(Inner* p, Inner* q, Inner* r)" ss], locals ++ [s!"look_{w}(&a, &b, &c);"]) },
  { tag := "array", x := "xs[0]", y := "xs[1]", z := "xs[2]", place := fun _ ss => ([], [s!"Inner[3] xs = [{sameText}, {sameText}, {otherText}];"] ++ ss) },
  { tag := "index", x := "xs[i]", y := "xs[i + 1]", z := "xs[i + 2]",
    place := fun w ss => ([fn s!"void walk_{w}(int i)" (s!"Inner[4] xs = [make_inner(0, 0), {sameText}, {sameText}, {otherText}];" :: ss)], [s!"walk_{w}(1);"]) },
  { tag := "slice", x := "xs[0]", y := "xs[1]", z := "xs[2]", place := fun _ ss => ([], ["Inner[] xs;", s!"xs.push({sameText});", s!"xs.push({sameText});", s!"xs.push({otherText});"] ++ ss) },
  { tag := "field", x := "w.x", y := "w.y", z := "w.z",
    place := fun _ ss => (["struct Field { tiny n; Inner x; Inner y; Inner z; }"], [s!"Field w = \{n: 1, x: {sameText}, y: {sameText}, z: {otherText}};"] ++ ss) },
  { tag := "deep", x := "d.w.x", y := "d.w.y", z := "d.w.z",
    place := fun _ ss => (["struct Field { tiny n; Inner x; Inner y; Inner z; }", "struct Deep { char m; Field w; }"],
      [s!"Deep d = \{m: 'm', w: Field\{n: 1, x: {sameText}, y: {sameText}, z: {otherText}}};"] ++ ss) },
  { tag := "row", x := "w.xs[0]", y := "w.xs[1]", z := "w.xs[2]",
    place := fun _ ss => (["struct Row { tiny n; Inner[3] xs; }"], [s!"Row w = \{n: 1, xs: [{sameText}, {sameText}, {otherText}]};"] ++ ss) },
  { tag := "call", x := sameText, y := sameText, z := otherText, place := fun _ ss => ([], ss) },
  { tag := "global", x := s!"global_x", y := "global_y", z := "global_z",
    place := fun _ ss => (["x", "y", "z"].map fun g => s!"Inner global_{g} = Inner\{p: (0 as short), q: 0};", [s!"global_x = {sameText};", s!"global_y = {sameText};", s!"global_z = {otherText};"] ++ ss) },
  { tag := "constant", x := "SAME", y := "AGAIN", z := "OTHER",
    place := fun _ ss => ([("SAME", 5), ("AGAIN", 5), ("OTHER", 6)].map fun ((g, q) : String × Nat) => s!"const Inner {g} = Inner\{p: (3 as short), q: {q}};", ss) },
  { tag := "member", x := "self.x", y := "self.y", z := "self.z",
    place := fun w ss => ([s!"struct Own_{w} \{ tiny n; Inner x; Inner y; Inner z; }", "\n".intercalate ([s!"impl Own_{w} \{"] ++ indent (fn "void show()" ss |>.splitOn "\n") ++ ["}"])],
      [s!"Own_{w} w = \{n: 1, x: {sameText}, y: {sameText}, z: {otherText}};", "w.show();"]) },
  { tag := "forin", x := "v", y := "b", z := "c", place := fun _ ss => ([], locals ++ ["Inner[] vs = [a];", fn "for (Inner v in vs)" ss]) },
  { tag := "payload", x := "v", y := "b", z := "c",
    place := fun _ ss => (["enum Slot { Empty, Full(Inner) }"], locals ++ ["Slot s = Slot::Full(a);", fn "match (s)" (["Slot::Full(v) => {"] ++ indent ss ++ ["},", "Slot::Empty => { println(\"empty\"); },"])]) },
  { tag := "chosen", x := "(k > 0 ? a : c)", y := "(k > 0 ? b : c)", z := "(k > 0 ? c : a)",
    place := fun w ss => ([fn s!"void choose_{w}(int k)" (locals ++ ss)], [s!"choose_{w}(1);"]) },
  { tag := "cloned", x := "a.clone()", y := "b.clone()", z := "c.clone()", place := fun _ ss => ([], locals ++ ss) },
  { tag := "holder", x := "h.v", y := "i.v", z := "j.v",
    place := fun _ ss => (["struct Holder<T> { T v; int n; }"], locals ++ ["Holder<Inner> h = {v: a, n: 1};", "Holder<Inner> i = {v: b, n: 1};", "Holder<Inner> j = {v: c, n: 1};"] ++ ss) } ]

private def innerReader : Reader :=
  { ty := "Inner", view := fun e => hole s!"{e}.p" ++ "/" ++ hole s!"{e}.q", shown := fun v => match v with | .record _ _ [.int _ p, .int _ q] => s!"{p}/{q}" | _ => "?" }

def placeCases : List ExecCase := places.flatMap fun p => Trait.all.map fun t =>
  let ls := employ innerReader t p.x p.y p.z (inner 3 5).2 (inner 3 6).2
  let word := s!"{p.tag}_{t.name.toLower}"
  let (decls, body) := p.place word (ls.map (·.1))
  written s!"at_{word}" ([innerDecl, makeInner] ++ decls) body (ls.filterMap (·.2))

/-- ポインタの `->` で呼ぶメソッド -/
def arrowCases : List ExecCase := [Trait.clone, .hash, .debug, .display].map fun t =>
  let ls := (employ innerReader t "p" "q" "r" (inner 3 5).2 (inner 3 6).2).map fun (s, e) => (["clone()", "hash()", "debug()", "toString()"].foldl (fun (s : String) m => s.replace ("." ++ m) ("->" ++ m)) s, e)
  let word := s!"arrow_{t.name.toLower}"
  written s!"at_{word}" [innerDecl, makeInner, fn s!"void look_{word}(Inner* p, Inner* q, Inner* r)" (ls.map (·.1))] (locals ++ [s!"look_{word}(&a, &b, &c);"]) (ls.filterMap (·.2))

end CmVerify.Items.Cm.Gen06
