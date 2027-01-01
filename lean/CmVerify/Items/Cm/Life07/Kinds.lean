import CmVerify.Item

/-!
# CM-LIFE-07 の要素の型と値

スライスの要素の型ごとに、12個の値のリテラルと、その出力の表記を1つの表（`Kind`）にする。

- 値は番号（`0` 以上の自然数）で指し、番号は12で割った余りに直す
- 続く番号の値は違うので（`bool` を除く）、要素の取り違えと、前の中身の残りが見える
- 整数は、型の境界の値と、上位のビットだけが違う値を含む
- Cmでは、番号から値を作る関数（`gen_…`）、値を文字列にする関数（`show_…`）、スライスを1行にする関数（`line_…`）、番号の続く値を並べたスライスを新しく作って返す関数（`make_…`）を、型ごとに宣言する
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen

/-- 要素の型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- グローバル変数の宣言での型の名前 -/
  globalTy : String := ty
  /-- 型の宣言 -/
  uses : List String := []
  /-- 値（リテラルと、出力の表記） -/
  vals : List (String × String)
  /-- `show_…` の本体（仮引数は `v`） -/
  view : List String := ["return \"{v}\";"]
  /-- `map` と `filter` の検査を行うか -/
  hof : Bool := false
  /-- 固定長配列と、変数の宣言の外の配列リテラルを、スライスへ変換する検査を行うか（今の `cm` で誤る型は、別の検査に分ける） -/
  convert : Bool := true
  /-- 末尾の要素を取り除く文に `pop()` を使うか（使わない型は `remove` で書く） -/
  pop : Bool := true
  deriving Inhabited

/-- 値の数 -/
def valueCount : Nat := 12

namespace Kind

def at' (k : Kind) (n : Nat) : String × String := k.vals.getD (n % valueCount) ("?", "?")

/-- 番号の値のリテラル -/
def lit (k : Kind) (n : Nat) : String := (k.at' n).1

/-- 番号の値の、出力の表記 -/
def shown (k : Kind) (n : Nat) : String := (k.at' n).2

/-- 値の並びを、配列リテラルにする -/
def arr (k : Kind) (ns : List Nat) : String := "[" ++ ", ".intercalate (ns.map k.lit) ++ "]"

/-- 長さと全ての要素の、出力の表記 -/
def line (k : Kind) (ns : List Nat) : String := " ".intercalate (s!"len={ns.length}" :: ns.map k.shown)

/-- 関数の宣言 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 値を作って出力するのに要る宣言（`line_…` は、長さが `n` と違うときは、要素を読まない） -/
def decls (k : Kind) : List String :=
  k.uses ++ [
    fn s!"{k.ty} gen_{k.tag}(int k)" ("int i = k % 12;" ::
      ((List.range 11).map fun i => s!"if (i == {i}) \{ return {k.lit i}; }") ++ [s!"return {k.lit 11};"]),
    fn s!"string show_{k.tag}({k.ty} v)" k.view,
    fn s!"string line_{k.tag}({k.ty}[] xs, int n)" [
      "int m = xs.len();", "string s = \"len={m}\";", "if (m != n) { return s; }",
      s!"for (int i = 0; i < m; i++) \{ s = s + \" \" + show_{k.tag}(xs[i]); }", "return s;"],
    fn s!"{k.ty}[] make_{k.tag}(int a, int n)" [
      s!"{k.ty}[] out = [];", s!"for (int i = 0; i < n; i++) \{ out.push(gen_{k.tag}(a + i)); }", "return out;"]]

/-- `map` と `filter` へ渡す関数の宣言（次の番号の値にする `next_…` と、番号を3で割った余りが1でない値を残す `keep_…`） -/
def hofDecls (k : Kind) : List String :=
  let t := k.tag
  [ fn s!"int num_{t}({k.ty} v)" [
      s!"string s = show_{t}(v);", s!"for (int i = 0; i < 12; i++) \{ if (s == show_{t}(gen_{t}(i))) \{ return i; } }", "return -1;"],
    fn s!"{k.ty} next_{t}({k.ty} v)" [s!"return gen_{t}(num_{t}(v) + 1);"],
    fn s!"bool keep_{t}({k.ty} v)" [s!"return num_{t}(v) % 3 != 1;"] ]

end Kind

/-! ## 数値 -/

/-- 値が、そのままの表記で出力される型 -/
def plain (name : String) (vs : List Int) : Kind :=
  { tag := name, ty := name, vals := vs.map fun v => (toString v, toString v), hof := true }

def ints : List Kind := [
  plain "tiny" [-128, 127, -1, 0, 1, 64, -2, 100, -100, 7, -77, 33],
  plain "utiny" [128, 255, 254, 0, 1, 64, 200, 100, 129, 7, 77, 33],
  plain "short" [-32768, 32767, -1, 257, 0, 1, -300, 30000, -30000, 128, 7, 256],
  plain "ushort" [32768, 65535, 65534, 257, 0, 1, 300, 30000, 60000, 128, 7, 256],
  plain "int" [-2147483648, 2147483647, -1, 16777217, 0, 1, -70000, 65536, 2000000000, 300, 7, -2000000000],
  plain "uint" [2147483648, 4294967295, 4294967294, 16777217, 0, 1, 70000, 65536, 4000000000, 300, 7, 3000000000],
  plain "long" [-9223372036854775807, 9223372036854775807, -1, 72057594037927937, 0, 1, -5000000001, 4294967296, 4294967297, 300, 7, -4294967296],
  plain "ulong" [9223372036854775807, 9223372036854775806, 4294967295, 72057594037927937, 0, 1, 5000000001, 4294967296, 4294967297, 300, 7, 8589934592],
  plain "isize" [-9223372036854775807, 9223372036854775807, -1, 72057594037927937, 0, 1, -5000000001, 4294967296, 4294967297, 300, 7, -4294967296],
  plain "usize" [9223372036854775807, 9223372036854775806, 4294967295, 72057594037927937, 0, 1, 5000000001, 4294967296, 4294967297, 300, 7, 8589934592]]

def int : Kind := ints[4]!
def long : Kind := ints[6]!

def bool : Kind :=
  { tag := "bool", ty := "bool"
    vals := [true, false, false, true, true, true, false, true, false, false, true, false].map fun b => (toString b, toString b) }

def char : Kind :=
  { tag := "char", ty := "char", view := ["return \"{v as int}\";"], hof := true
    vals := "aZ0~ m}Qx/Y!".toList.map fun c => (s!"'{c}'", toString c.toNat) }

/-- 浮動小数（値を2倍した整数で出力するので、桁の選び方によらない） -/
def floating (name : String) (neg : Bool) (big : Nat) : Kind :=
  { tag := name, ty := name, hof := true, view := ["double d = (v as double) * 2.0;", "long n = d as long;", "return \"{n}\";"]
    vals := [1, 2, 7, 0, big, 300, 5, 64, 1001, 3, 90001, 12].zipIdx.map fun (n, i) =>
      let sign := if neg && i % 3 == 1 then "-" else ""
      (s!"{sign}{n}.5", s!"{sign}{2 * n + 1}") }

def floats : List Kind := [floating "float" true 4194303, floating "ufloat" false 4194303,
  floating "double" true 1125899906842623, floating "udouble" false 1125899906842623]

/-! ## 文字列、ポインタ、構造体 -/

def text : Kind :=
  { tag := "string", ty := "string", view := ["return \"[{v}]\";"]
    vals := ["", "a", "あい", "a longer string value", "b", "zz", "0", "いろは", "c c", "x1", "x2", "end"].map fun s => (s!"\"{s}\"", s!"[{s}]") }

/-- 番号の並びから、値の表を作る -/
def table (f : Nat → String × String) : List (String × String) := (List.range valueCount).map f

/-- `int` のポインタ（番号ごとに違う要素を指す） -/
def ref : Kind :=
  { tag := "ref", ty := "int*", globalTy := "IntRef"
    uses := ["typedef IntRef = int*;", "int[12] pool = [" ++ ", ".intercalate ((List.range 12).map fun i => toString (5000 + i * 3)) ++ "];"]
    vals := table fun k => (s!"&pool[{k}]", toString (5000 + k * 3)), view := ["int n = *v;", "return \"{n}\";"] }

/-- フィールドが型と名前の並びで決まる構造体 -/
def record (tag name : String) (fs : List (Kind × String)) : Kind :=
  { tag, ty := name
    uses := [s!"struct {name} \{ " ++ " ".intercalate (fs.map fun (k, f) => s!"{k.ty} {f};") ++ " }"]
    view := ["return \"(" ++ ",".intercalate (fs.map fun (_, f) => "{v." ++ f ++ "}") ++ ")\";"]
    vals := table fun i => (name ++ "{" ++ ", ".intercalate (fs.map fun (k, f) => s!"{f}: {k.lit i}") ++ "}",
      "(" ++ ",".intercalate (fs.map fun (k, _) => k.shown i) ++ ")") }

/-- 8バイトの構造体 -/
def duo : Kind := record "duo" "Duo" [(int, "x"), (bool, "y")]
/-- 詰め物の入る構造体（32バイト） -/
def mixed : Kind := record "mixed" "Mixed" [(ints[0]!, "a"), (long, "b"), (ints[2]!, "c"), (long, "d")]
/-- 文字列のフィールドを持つ構造体 -/
def named : Kind := { record "named" "Named" [(text, "name"), (int, "age")] with
  view := ["return \"([{v.name}],{v.age})\";"] }

/-- 固定長配列とスライスのフィールドを持つ構造体 -/
def bundle : Kind :=
  { tag := "bundle", ty := "Bundle", uses := ["struct Bundle { short k; int[3] cells; int[] more; }"]
    view := ["return \"({v.k},{v.cells[0]},{v.cells[2]},{v.more.len()},{v.more[1]})\";"]
    vals := table fun k => (s!"Bundle\{k: {k}, cells: [{k + 1}, 0, {k * 7000000}], more: [{k}, {k * 100000}]}",
      s!"({k},{k + 1},{k * 7000000},2,{k * 100000})") }

/-! ## enum、ユニオン、インターフェース値、別名、入れ子 -/

def tone : Kind :=
  let ns := [("Do", "3"), ("Re", "-10"), ("Mi", "70000"), ("Fa", "2000000000")]
  { tag := "tone", ty := "Tone", uses := ["enum Tone { Do = 3, Re = -10, Mi = 70000, Fa = 2000000000 }"]
    view := ["return \"{v as int}\";"], vals := table fun k => let (n, v) := ns.getD (k % 4) ("", ""); (s!"Tone::{n}", v) }

/-- ペイロードの大きさが違うenum -/
def opt : Kind :=
  { tag := "opt", ty := "Opt", uses := ["enum Opt { None, Some(int), Text(string) }"]
    view := ["match (v) {", "    Opt::None => { return \"none\"; }", "    Opt::Some(n) => { return \"some:{n}\"; }",
      "    Opt::Text(s) => { return \"text:{s}\"; }", "}", "return \"?\";"]
    vals := table fun k => match k % 3 with
      | 0 => ("Opt::None", "none")
      | 1 => (s!"Opt::Some({k * 100000})", s!"some:{k * 100000}")
      | _ => (s!"Opt::Text(\"t{k}\")", s!"text:t{k}") }

def value : Kind :=
  { tag := "value", ty := "Value", uses := ["typedef Value = int | string;"]
    view := ["if (v is int) { int n = v as int; return \"int:{n}\"; }", "string s = v as string;", "return \"string:{s}\";"]
    vals := table fun k => if k % 2 == 0 then (s!"{k * 100000} as Value", s!"int:{k * 100000}") else (s!"\"u{k}\" as Value", s!"string:u{k}") }

/-- インターフェース値（大きさの違う2つの構造体を、交互に入れる） -/
def speak : Kind :=
  { tag := "speak", ty := "Speak"
    uses := ["interface Speak { long speak(); }", "struct Dog { long v; }", "struct Cat { long a; long b; }",
      "impl Dog for Speak { long speak() { return self.v; } }", "impl Cat for Speak { long speak() { return self.a + self.b; } }"]
    view := ["long n = v.speak();", "return \"{n}\";"], convert := false
    vals := table fun k => if k % 2 == 0 then (s!"Dog\{v: {k * 3000000000}} as Speak", toString (k * 3000000000))
      else (s!"Cat\{a: {k * 5000000000}, b: {k}} as Speak", toString (k * 5000000001)) }

/-- `long` の別名 -/
def alias : Kind := { long with tag := "alias", ty := "Id", globalTy := "Id", uses := ["typedef Id = long;"], hof := false }

/-- 固定長配列の要素 -/
def row : Kind :=
  { tag := "row", ty := "int[2]", view := ["return \"<{v[0]},{v[1]}>\";"]
    vals := table fun k => (s!"[{k}, {k * 100000 + 1}]", s!"<{k},{k * 100000 + 1}>") }

/-- スライスの要素 -/
def list : Kind :=
  { tag := "list", ty := "int[]", convert := false, pop := false
    view := ["if (v.len() < 0 || v.len() > 9) { return \"<bad>\"; }", "string s = \"<\";", "for (int i = 0; i < v.len(); i++) { s = s + \"{v[i]};\"; }", "return s + \">\";"]
    vals := table fun k =>
      let ns := (List.range (k % 3 + 1)).map (· * 1000 + k)
      ("[" ++ ", ".intercalate (ns.map toString) ++ "]", "<" ++ String.join (ns.map (s!"{·};")) ++ ">") }

/-- 全ての要素の型 -/
def kinds : List Kind := ints ++ [bool, char] ++ floats ++
  [text, ref, duo, mixed, named, bundle, tone, opt, value, speak, alias, row, list]

-- 型の名前から作る語は重ならず、どの型も12個の値を持つ
#guard (dedup (kinds.map (·.tag))).length == kinds.length && kinds.all (·.vals.length == valueCount)
-- 続く番号の値は、`bool` の他は違う（隣の要素との取り違えが見える）
#guard kinds.all fun q => q.tag == "bool" || (List.range valueCount).all fun k => q.shown k != q.shown (k + 1)
-- `map` と `filter` の検査は、値の出力から番号を求めるので、値が全て違う型だけで行う
#guard kinds.all fun q => !q.hof || (dedup (q.vals.map (·.2))).length == valueCount
#guard int.line [0, 13] == "len=2 -2147483648 2147483647" && list.lit 1 == "[1, 1001]" && list.shown 1 == "<1;1001;>"
#guard (floats[0]!).at' 1 == ("-2.5", "-5") && named.shown 1 == "([a],2147483647)"

end CmVerify.Items.Cm.Life07
