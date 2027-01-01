import CmVerify.Items.Cm.Life08.Base
import CmVerify.Spec.Int

/-!
# CM-LIFE-08 の変数の型の表と、型ごとの検査

型ごとに4つの値を用意して、番号で指す。
番号から値を返す関数 `gen_` と、値を文字列にする関数 `show_` を型ごとに作り、同じ番号の並びから、呼び出しと期待する行の両方を作る。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-- `static` 変数の型 -/
structure Kind where
  /-- 名前に使う短い表記 -/
  tag : String
  /-- Cmの型 -/
  ty : String
  /-- 型の宣言と、`show_` が使う宣言 -/
  types : List String := []
  /-- 4つの値の式（番号の順。`static` の初期化子には、先頭の式を書く） -/
  exprs : List String
  /-- `show_` の本体（仮引数の名前は `v`） -/
  view : String
  /-- 4つの値を `show_` で表した文字列（番号の順） -/
  shown : List String
  /-- ゼロ値を `show_` で表した文字列（文書がゼロ値を定めていない型と、別の検証項目が扱う型は `none`） -/
  zero : Option String := none
  deriving Inhabited

namespace Kind

/-- `gen_` と `show_` の宣言 -/
def decls (k : Kind) : List String :=
  k.types ++ [
    s!"{k.ty} gen_{k.tag}(int k) \{ {pick k.exprs} }",
    s!"string show_{k.tag}({k.ty} v) \{ {k.view} }"]

/-- 番号の値の表記 -/
def text (k : Kind) (i : Int) : String := k.shown.getD i.toNat "?"

end Kind

/-- 整数の型の4つの値（最上位のビットが立つ値、最大値、`1`、最小値の1つ上） -/
def intValues (t : IntTy) : List Int :=
  let high := if t.signed then t.minVal + t.maxVal / 5 else t.maxVal - t.maxVal / 5
  [high, t.maxVal, 1, t.minVal + 1]

/-- 整数の値の、型を付けた式（`long` に収まらない値は、16進で書く） -/
def intLit (t : String) (v : Int) : String :=
  if v < 0 then s!"(({v}) as {t})"
  else if v > IntTy.long.maxVal then s!"(0x{String.ofList (Nat.toDigits 16 v.toNat)} as {t})"
  else s!"({v} as {t})"

/-- 整数の型の種類（`isize` と `usize` は、同じ幅の `long` と `ulong` の値を使う） -/
def intKind (name : String) (t : IntTy) : Kind :=
  { tag := name, ty := name, exprs := (intValues t).map (intLit name), view := "return \"{v}\";"
    shown := (intValues t).map toString, zero := some "0" }

/-- 浮動小数の型の種類（値は、正確に表せる `0.25` の倍数にして、4倍した整数で出力する。`wide` は64ビットの型で、4つの値は、どれも32ビットの型では正確に表せない） -/
def floatKind (name : String) (neg wide : Bool) : Kind :=
  let s := if neg then "-" else ""
  let (exprs, shown) := if wide then
      (["16777217.25", s ++ "33554433.75", "4503599627370497.0", s ++ "1073741825.5"], ["67108869", s ++ "134217735", "18014398509481988", s ++ "4294967302"])
    else (["2.5", s ++ "0.75", "1024.25", s ++ "96.5"], ["10", s ++ "3", "4097", s ++ "386"])
  { tag := name, ty := name, exprs, shown, zero := some "0"
    view := "double d = v as double; long q = (d * 4.0) as long; return \"{q}\";" }

/-- 4つの `int` を1行にする式 -/
def joined (es : List String) : String := "\"" ++ " ".intercalate (es.map fun e => "{" ++ e ++ "}") ++ "\""

/-- スカラーと `string` の種類 -/
def scalars : List Kind :=
  IntTy.arith.map (fun t => intKind t.name t) ++ [intKind "isize" .long, intKind "usize" .ulong,
    floatKind "float" true false, floatKind "double" true true, floatKind "ufloat" false false, floatKind "udouble" false true,
    { tag := "bool", ty := "bool", exprs := ["true", "false", "true", "false"], view := "return \"{v}\";"
      shown := ["true", "false", "true", "false"], zero := some "false" },
    { tag := "char", ty := "char", exprs := ["'q'", "'~'", "' '", "'A'"], view := "return \"{v as int}\";"
      shown := ["113", "126", "32", "65"], zero := some "0" },
    { tag := "string", ty := "string", exprs := ["\"ab\"", "\"\"", "\"日本語\"", "\"0123456789012345678901234567890123456789\" + \"z\""]
      view := "return \"[\" + v + \"]\";"
      shown := ["[ab]", "[]", "[日本語]", "[0123456789012345678901234567890123456789z]"], zero := some "[]" }]

/-- 構造体の種類 -/
def structs : List Kind := [
  { tag := "mixed", ty := "Mixed", types := ["struct Mixed { tiny a; long b; string c; bool d; }"]
    exprs := ["Mixed{a: -100, b: -5000000001, c: \"ab\", d: true}", "Mixed{a: 7, b: 1, c: \"\", d: false}",
      "Mixed{a: 127, b: 9000000000, c: \"xyz\", d: false}", "Mixed{a: 0, b: -1 as long, c: \"q\", d: true}"]
    view := "return \"{v.a} {v.b} [{v.c}] {v.d}\";"
    shown := ["-100 -5000000001 [ab] true", "7 1 [] false", "127 9000000000 [xyz] false", "0 -1 [q] true"], zero := some "0 0 [] false" },
  { tag := "pack", ty := "Pack", types := ["struct Pack { tiny a; utiny b; }"]
    exprs := ["Pack{a: -100, b: 200}", "Pack{a: 7, b: 0}", "Pack{a: 0, b: 255}", "Pack{a: 127, b: 128}"]
    view := "return \"{v.a} {v.b}\";", shown := ["-100 200", "7 0", "0 255", "127 128"], zero := some "0 0" },
  { tag := "wide", ty := "Wide", types := ["struct Wide { long a; long b; long c; long d; long e; }"]
    exprs := (List.range 4).map fun i => "Wide{" ++ ", ".intercalate (["a", "b", "c", "d", "e"].zipIdx.map fun (f, j) => s!"{f}: {5000000000 * (i + 1) + j}") ++ "}"
    view := "return \"{v.a} {v.b} {v.c} {v.d} {v.e}\";"
    shown := (List.range 4).map fun i => " ".intercalate ((List.range 5).map fun j => toString (5000000000 * (i + 1) + j)), zero := some "0 0 0 0 0" },
  { tag := "nest", ty := "Outer", types := ["struct Inner { short x; long y; }", "struct Outer { Inner i; int[3] m; Inner j; }"]
    exprs := (List.range 4).map fun i => s!"Outer\{i: Inner\{x: {i + 300}, y: {i + 5000000000}}, m: [{i}, {i + 10}, {i + 20}], j: Inner\{x: {i + 600}, y: {i + 6000000000}}}"
    view := "return \"{v.i.x} {v.i.y} {v.m[0]} {v.m[1]} {v.m[2]} {v.j.x} {v.j.y}\";"
    shown := (List.range 4).map fun i => s!"{i + 300} {i + 5000000000} {i} {i + 10} {i + 20} {i + 600} {i + 6000000000}", zero := some "0 0 0 0 0 0 0" }]

/-- 固定長配列の種類を作る（`n` は1次元の要素の数、`es` は4つの値の要素） -/
def arrayKind (tag ty : String) (n : Nat) (es : List (List String)) (zero : String) (types : List String := []) : Kind :=
  { tag, ty, types, exprs := es.map fun e => "[" ++ ", ".intercalate e ++ "]"
    view := "return " ++ joined ((List.range n).map fun i => s!"v[{i}]") ++ ";"
    shown := es.map (" ".intercalate ·), zero := some (" ".intercalate (List.replicate n zero)) }

/-- 固定長配列の種類 -/
def arrays : List Kind := [
  arrayKind "arrint" "int[4]" 4 [["-2000000000", "1", "2", "3"], ["9", "8", "7", "6"], ["0", "0", "0", "5"], ["4", "0", "2147483647", "0"]] "0",
  arrayKind "arrtiny" "tiny[3]" 3 [["-100", "1", "127"], ["9", "8", "7"], ["0", "0", "5"], ["-1", "-2", "-3"]] "0",
  { arrayKind "arrstr" "string[3]" 3 [["\"a\"", "\"\"", "\"ccc\""], ["\"x\"", "\"yy\"", "\"\""], ["\"1\"", "\"2\"", "\"3\""], ["\"\"", "\"\"", "\"w\""]] "" with
    view := "return \"[{v[0]}][{v[1]}][{v[2]}]\";", shown := ["[a][][ccc]", "[x][yy][]", "[1][2][3]", "[][][w]"], zero := some "[][][]" },
  { tag := "arrlong2", ty := "long[2][3]"
    exprs := (List.range 4).map fun i => s!"[[{i + 5000000000}, {i + 1}], [{i + 2}, {i + 6000000000}], [{i + 4}, {i + 7000000000}]]"
    view := "return \"{v[0][0]} {v[0][1]} {v[1][0]} {v[1][1]} {v[2][0]} {v[2][1]}\";"
    shown := (List.range 4).map fun i => s!"{i + 5000000000} {i + 1} {i + 2} {i + 6000000000} {i + 4} {i + 7000000000}", zero := some "0 0 0 0 0 0" },
  { tag := "arrstruct", ty := "Pair[2]", types := ["struct Pair { short p; long q; }"]
    exprs := (List.range 4).map fun i => s!"[Pair\{p: {i + 300}, q: {i + 5000000000}}, Pair\{p: {i + 600}, q: {i + 6000000000}}]"
    view := "return \"{v[0].p} {v[0].q} {v[1].p} {v[1].q}\";"
    shown := (List.range 4).map fun i => s!"{i + 300} {i + 5000000000} {i + 600} {i + 6000000000}", zero := some "0 0 0 0" }]

/-- 参照と、値の種類を持つ型 -/
def objects : List Kind := [
  { tag := "ptr", ty := "int*", types := (List.range 4).map fun i => s!"int g_cell{i} = {i * 11 + 7};"
    exprs := (List.range 4).map fun i => s!"&g_cell{i}"
    -- 指す先の番号と、指す先の値（変数を入れ替える代わりに、指す先へ書き込む誤りを見分ける）
    view := "if (v == null) { return \"null\"; } int at = v == &g_cell0 ? 0 : v == &g_cell1 ? 1 : v == &g_cell2 ? 2 : v == &g_cell3 ? 3 : -1; return \"{at} {*v}\";"
    shown := ["0 7", "1 18", "2 29", "3 40"], zero := some "null" },
  { tag := "enum", ty := "Color", types := ["enum Color { Red, Green = 5, Blue, Gray = -3 }"]
    exprs := ["Color::Blue", "Color::Red", "Color::Gray", "Color::Green"]
    view := "return match (v) { Color::Red => \"red\", Color::Green => \"green\", Color::Blue => \"blue\", Color::Gray => \"gray\" };"
    shown := ["blue", "red", "gray", "green"] },
  { tag := "payload", ty := "Shape", types := ["enum Shape { Dot, Circle(long), Name(string) }"]
    exprs := ["Shape::Circle(5000000001)", "Shape::Dot", "Shape::Name(\"abc\")", "Shape::Circle(7000000000)"]
    view := "return match (v) { Shape::Dot => \"dot\", Shape::Circle(r) => \"circle {r}\", Shape::Name(n) => \"name \" + n };"
    shown := ["circle 5000000001", "dot", "name abc", "circle 7000000000"] },
  { tag := "union", ty := "Item", types := ["typedef Item = int | string | double;"]
    exprs := ["-7 as Item", "\"abc\" as Item", "2.5 as Item", "2000000000 as Item"]
    view := "if (v is int) { int n = v as int; return \"int {n}\"; } if (v is string) { string s = v as string; return \"string \" + s; } double d = v as double; long q = (d * 4.0) as long; return \"double {q}\";"
    shown := ["int -7", "string abc", "double 10", "int 2000000000"] },
  { tag := "iface", ty := "Named"
    types := ["interface Named { string label(); }", "struct Dog { long id; }", "impl Dog for Named { string label() { return \"dog {self.id}\"; } }",
      "struct Cat { string s; }", "impl Cat for Named { string label() { return \"cat \" + self.s; } }",
      "Named dog_of(long n) { Dog d = Dog{id: n}; return d; }", "Named cat_of(string t) { Cat c = Cat{s: t}; return c; }"]
    exprs := ["dog_of(5000000001)", "cat_of(\"tama\")", "dog_of(3)", "cat_of(\"\")"], view := "return v.label();"
    shown := ["dog 5000000001", "cat tama", "dog 3", "cat "] },
  { tag := "log", ty := "Log", types := ["struct Log { int n; int[] items; }"]
    exprs := ["Log{n: 1, items: [4, 5]}", "Log{n: 2, items: []}", "Log{n: 3, items: [6]}", "Log{n: 4, items: [7, 8, 9]}"]
    view := "string s = \"{v.n}:\"; for (int i = 0; i < v.items.len() as int; i++) { int x = v.items[i]; s = s + \" {x}\"; } return s;"
    shown := ["1: 4 5", "2:", "3: 6", "4: 7 8 9"] }]

/-- スライスの種類 -/
def slices : List Kind := [
  { tag := "slint", ty := "int[]", exprs := ["[4, 5]", "[]", "[6]", "[7, 8, 9]"]
    view := "string s = \"len={v.len()}\"; for (int i = 0; i < v.len() as int; i++) { int x = v[i]; s = s + \" {x}\"; } return s;"
    shown := ["len=2 4 5", "len=0", "len=1 6", "len=3 7 8 9"], zero := some "len=0" },
  { tag := "slstr", ty := "string[]", exprs := ["[\"a\", \"bc\"]", "[]", "[\"d\"]", "[\"\", \"e\", \"f\"]"]
    view := "string s = \"len={v.len()}\"; for (int i = 0; i < v.len() as int; i++) { string x = v[i]; s = s + \" [\" + x + \"]\"; } return s;"
    shown := ["len=2 [a] [bc]", "len=0", "len=1 [d]", "len=3 [] [e] [f]"], zero := some "len=0" }]

/-- 全ての種類 -/
def kinds : List Kind := scalars ++ structs ++ arrays ++ objects ++ slices

/-! ## 型ごとの検査 -/

/-- 今の値を返して、実引数が `0` でなければ、その番号の値を入れる関数の動き（`shown` は値の表記） -/
def replaceFn (init : Int → Int) (shown : Int → String) : Static.Fn Int Int String :=
  fun a => .decl (init a) fun s => (if a == 0 then s else a, shown s)

/-- 今の値を返して、値を入れ替える本体 -/
def replaceBody (k : Kind) : String := s!"string r = show_{k.tag}(s); if (k != 0) \{ s = gen_{k.tag}(k); } return r;"

/-- 定数の式で初期化する -/
def keepCase (k : Kind) : ExecCase :=
  seqCase s!"keep_{k.tag}" (k.decls ++ [s!"string keep_{k.tag}(int k) \{ static {k.ty} s = {k.exprs.headD ""}; {replaceBody k} }"])
    (fun a => s!"keep_{k.tag}({a})") (replaceFn (fun _ => 0) k.text) [0, 0, 1, 0, 2, 3, 0, 0]

/-- 仮引数を渡した関数の呼び出しで初期化する（初期化子が評価された回数も出力する） -/
def dynCase (k : Kind) : ExecCase :=
  let f := replaceFn id k.text
  let args : List Int := [2, 0, 3, 0, 1, 0]
  let c := seqCase s!"dyn_{k.tag}" (k.decls ++ [s!"int g_made_{k.tag} = 0;",
      s!"{k.ty} made_{k.tag}(int k) \{ g_made_{k.tag} = g_made_{k.tag} + 1; return gen_{k.tag}(k); }",
      s!"string dyn_{k.tag}(int k) \{ static {k.ty} s = made_{k.tag}(k); {replaceBody k} }"])
    (fun a => s!"dyn_{k.tag}({a})") f args
  { c with body := c.body ++ [out (hole s!"g_made_{k.tag}")], expect := c.expect ++ exacts [toString (Static.inits f args)] }

/-- 初期化子を書かない（ゼロ値から始まる。番号 `-1` をゼロ値に使う） -/
def zeroCase (k : Kind) (zero : String) : ExecCase :=
  seqCase s!"zero_{k.tag}" (k.decls ++ [s!"string zero_{k.tag}(int k) \{ static {k.ty} s; {replaceBody k} }"])
    (fun a => s!"zero_{k.tag}({a})") (replaceFn (fun _ => -1) fun i => if i < 0 then zero else k.text i) [0, 1, 0, 3, 2, 0]

/-- 1つの型の検査 -/
def kindCases (k : Kind) : List ExecCase := [keepCase k, dynCase k] ++ (k.zero.map (zeroCase k)).toList

-- 値と表記は、どの種類も4つずつある
#guard kinds.all fun k => k.exprs.length == 4 && k.shown.length == 4
-- 番号 `0` の値は、ゼロ値と違う表記になる（初期化子が無視された誤りを見分けられる）
#guard kinds.all fun k => k.zero != k.shown.head?
#guard (kinds.map (·.tag)).eraseDups.length == kinds.length
#guard intValues .utiny == [204, 255, 1, 1] && intValues .tiny == [-103, 127, 1, -127]
#guard intLit "ulong" 9223372036854775813 == "(0x8000000000000005 as ulong)" && intLit "tiny" (-100) == "((-100) as tiny)"

end CmVerify.Items.Cm.Life08
