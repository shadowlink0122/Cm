import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Layout.Union.Test

/-!
# CM-MEM-10 の、変種の型と値

変種の型ごとに、番号（`0` 以上の自然数）で決まる値の作り方、出力の書き方、配置を1つの表（`Kind`）にする。
ユニオンも同じ表で表すので、ユニオンのフィールドを持つ構造体を、同じ作り方で変種にできる。

- 整数の番号 `0` から `5` は、型の境界の値と、上位のビットだけが違う値である
- 構造体のフィールドと配列の要素には、続く番号の値を入れるので、位置を取り違えると、違う値が出る
- Cmでは、番号から値を作る関数（`gen_…`）と、値を文字列にする関数（`show_…`）を型ごとに宣言する
- Leanでは、同じ番号から、型の揃ったリテラル（`lit`）、出力の表記（`shown`）、バイトの並び（`image`）を求める
- 浮動小数はビット列で、ポインタは指す先の値で、集約の型は全てのフィールドで出力する
- 変種の型は、別名を使わずに、元の型の名前で書く
-/

namespace CmVerify.Items.Cm.Mem10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Layout (Ty)
open CmVerify.Spec.Layout.Enum (Image)
open CmVerify.Spec.Layout.Union (Variants)

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行の文字列を出力する文 -/
def out (e : String) : String := s!"println({e});"

/-- 型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 配置（文書が定めていない型は `unspecified`） -/
  lay : Ty := .unspecified
  /-- 型の宣言と、`gen_…`、`show_…` が使う宣言（フィールドの型を、使う型より先に並べる） -/
  uses : List String := []
  /-- `gen_…` の本体（仮引数は `int k`） -/
  gen : List String
  /-- `show_…` の本体（仮引数は `v`） -/
  view : List String
  /-- 番号の値を、型の揃ったリテラルで書いた式 -/
  lit : Nat → String
  /-- リテラルの式を、`as` の左へ直接書けるか（書けない型は、型を書いた変数に入れてから変換する） -/
  direct : Bool := true
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 番号の値のバイトの並び（文書から決まらない型は `none`） -/
  image : Nat → Option Image := fun _ => none
  /-- `match` の型パターンに書けるか -/
  pattern : Bool := true
  /-- 有効な変種かどうかを `is` で調べられるか（今の `cm` で `is` が誤る型は、他の変種が有効でないときに `as` で取り出す） -/
  judged : Bool := true
  deriving Inhabited

/-- 関数の宣言 -/
def func (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

namespace Kind

/-- 値を作って出力するのに要る宣言 -/
def base (k : Kind) : List String :=
  k.uses ++ [func s!"{k.ty} gen_{k.tag}(int k)" k.gen, func s!"string show_{k.tag}({k.ty} v)" k.view]

end Kind

/-! ## 整数、`bool`、`char`、浮動小数 -/

/-- 整数の型の値の決め方（番号 `6` からの値は `k * mul + off`） -/
structure Num where
  name : String
  ty : IntTy
  prim : Layout.Prim
  mul : Nat
  off : Int
  deriving Inhabited

namespace Num

/-- 番号 `0` から `5` の値 -/
def edges (n : Num) : List Int :=
  let w := n.ty.width
  [if n.ty.signed then n.ty.minVal else 2 ^ (w - 1), n.ty.maxVal, if n.ty.signed then -1 else n.ty.maxVal - 1,
    2 ^ (w - 8) + (if w > 8 then 1 else 4), 0, 1]

/-- 番号 `k` の値 -/
def value (n : Num) (k : Nat) : Int := (n.edges[k]?).getD ((k : Int) * n.mul + n.off)

/-- 値 `v` を、型 `n.name` の式で書く（`2^63` 以上の値は、10進では書けないので、16進で書く） -/
def source (n : Num) (v : Int) : String :=
  let digits := if v ≥ 2 ^ 63 then "0x" ++ String.ofList (Nat.toDigits 16 v.toNat) else toString v
  if n.name == "int" && v != n.ty.minVal then digits else s!"({digits} as {n.name})"

def kind (n : Num) : Kind :=
  let wide := if n.ty.signed then "long" else "ulong"
  { tag := n.name, ty := n.name, lay := .prim n.prim
    gen := n.edges.zipIdx.map (fun (v, i) => s!"if (k == {i}) \{ return {n.source v}; }") ++
      [s!"{wide} v = (k as {wide}) * ({n.mul} as {wide}) {if n.off < 0 then "-" else "+"} ({n.off.natAbs} as {wide});",
       if n.name == wide then "return v;" else s!"return v as {n.name};"]
    view := ["return \"{v}\";"]
    lit := fun k => n.source (n.value k), shown := fun k => toString (n.value k)
    image := fun k => some (Layout.Enum.bytes (n.ty.width / 8) ((n.value k) % 2 ^ n.ty.width).toNat) }

end Num

/-- 整数の10個の型 -/
def nums : List Num := [
  ⟨"tiny", .tiny, .tiny, 2, -101⟩, ⟨"utiny", .utiny, .utiny, 2, 101⟩, ⟨"short", .short, .short, 211, -30001⟩,
  ⟨"ushort", .ushort, .ushort, 211, 41001⟩, ⟨"int", .int, .int, 7000003, -1750000763⟩, ⟨"uint", .uint, .uint, 4000037, 2147000000⟩,
  ⟨"long", .long, .long, 30000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, .ulong, 30000000000000019, 9000000000000000000⟩,
  ⟨"isize", .long, .isize, 30000000000000019, -4500000000000002857⟩, ⟨"usize", .ulong, .usize, 30000000000000019, 9000000000000000000⟩]

def tiny : Kind := (nums[0]!).kind
def utiny : Kind := (nums[1]!).kind
def short : Kind := (nums[2]!).kind
def ushort : Kind := (nums[3]!).kind
def int : Kind := (nums[4]!).kind
def uint : Kind := (nums[5]!).kind
def long : Kind := (nums[6]!).kind
def ulong : Kind := (nums[7]!).kind
def isize : Kind := (nums[8]!).kind
def usize : Kind := (nums[9]!).kind

def bool : Kind :=
  { tag := "bool", ty := "bool", lay := .prim .bool, gen := ["return (k % 2) == 0;"], view := ["return \"{v}\";"]
    lit := fun k => toString (k % 2 == 0), shown := fun k => toString (k % 2 == 0) }

/-- `char` の、番号 `0` から `5` の文字コード（境界の値。構造体のフィールドは番号 `2` から始まることがあるので、最上位のビットが立つ値を後ろにも置く） -/
def charEdges : List Nat := [128, 255, 0, 127, 200, 1]

/-- `char` の番号 `k` の値の文字コード -/
def charCode (k : Nat) : Nat := (charEdges[k]?).getD (k + 120)

def char : Kind :=
  { tag := "char", ty := "char", lay := .prim .char
    gen := charEdges.zipIdx.map (fun (c, i) => s!"if (k == {i}) \{ return {c} as char; }") ++ ["return (k + 120) as char;"], view := ["return \"{v as int}\";"]
    lit := fun k => s!"({charCode k} as char)", shown := fun k => toString (charCode k)
    image := fun k => some (Layout.Enum.bytes 1 (charCode k)) }

/-- 浮動小数の、番号 `k` の値の整数の部分（小数の部分は、いつも `0.5`。仮数部の一番下のビットまで使う） -/
def floatWhole (double : Bool) (k : Nat) : Nat := if double then 2 ^ 51 + (k + 1) * 2 ^ 44 else 2 ^ 22 + (k + 1) * 2 ^ 15

/-- 番号 `k` の値のビット列（`1.f * 2^51` か `1.f * 2^22`。符号付きの型は、奇数の番号を負の値にする） -/
def floatBits (double unsigned : Bool) (k : Nat) : Nat :=
  let sign := if !unsigned && k % 2 == 1 then 1 else 0
  if double then sign * 2 ^ 63 + (1023 + 51) * 2 ^ 52 + (k + 1) * 2 ^ 45 + 1
  else sign * 2 ^ 31 + (127 + 22) * 2 ^ 23 + (k + 1) * 2 ^ 16 + 1

#guard [0, 1, 20, 60].all fun k =>
  let s := if k % 2 == 1 then -1 else 1
  floatBits true false k == (s * ((floatWhole true k).toFloat + 0.5)).toBits.toNat
#guard [0, 1, 20, 60].all fun k =>
  let s := if k % 2 == 1 then -1 else 1
  floatBits false false k == (s * ((floatWhole false k).toFloat32 + 0.5)).toBits.toNat

def floating (name : String) (prim : Layout.Prim) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  { tag := name, ty := name, lay := .prim prim
    gen := [s!"double v = {if double then 2 ^ 51 else 2 ^ 22}.5 + ((k + 1) as double) * {if double then 2 ^ 44 else 2 ^ 15}.0;"] ++
      (if unsigned then [] else ["if (k % 2 == 1) { v = 0.0 - v; }"]) ++ [if name == "double" then "return v;" else s!"return v as {name};"]
    view := [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return \"{b}\";"]
    lit := fun k => s!"({if !unsigned && k % 2 == 1 then "-" else ""}{floatWhole double k}.5 as {name})"
    shown := fun k => toString (floatBits double unsigned k)
    image := fun k => some (Layout.Enum.bytes (if double then 8 else 4) (floatBits double unsigned k)) }

def float : Kind := floating "float" .float false false
def ufloat : Kind := floating "ufloat" .ufloat false true
def double : Kind := floating "double" .double true false
def udouble : Kind := floating "udouble" .udouble true true

/-! ## 文字列、ポインタ、関数ポインタ、インターフェース値、別名 -/

/-- `string` の値（空の文字列、日本語、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string", lay := .text
    gen := ["if (k == 0) { return \"\"; }", "if (k % 5 == 1) { return \"あ{k}\"; }", "return \"w{k * k * k}\";"]
    view := ["return \"[{v}]\";"]
    lit := fun k => "\"" ++ word k ++ "\"", shown := fun k => "[" ++ word k ++ "]" }

/-- ポインタの指す先 -/
def pool : String := "int[64] pool = [" ++ ", ".intercalate ((List.range 64).map fun i => toString (5000 + i * 3)) ++ "];"

def ref : Kind :=
  { tag := "ref", ty := "int*", lay := .pointer, uses := [pool], gen := ["return &pool[k];"]
    view := ["int n = *v;", "return \"{n}\";"], lit := fun k => s!"&pool[{k}]", shown := fun k => toString (5000 + k * 3) }

/-- 関数ポインタ（呼んだ結果で見分ける） -/
def fnptr : Kind :=
  let at' (k : Nat) := k % 3
  { tag := "fnptr", ty := "int*(int)", lay := .function, pattern := false
    uses := ["int inc(int x) { return x + 1; }", "int dbl(int x) { return x * 2; }", "int neg(int x) { return 0 - x; }"]
    gen := ["if (k % 3 == 0) { return inc; }", "if (k % 3 == 1) { return dbl; }", "return neg;"]
    view := ["int n = v(5);", "return \"{n}\";"], lit := fun k => ["inc", "dbl", "neg"].getD (at' k) "", direct := false
    shown := fun k => ["6", "10", "-5"].getD (at' k) "" }

def cstr : Kind :=
  let at' (k : Nat) := ["alpha", "beta", "gamma"].getD (k % 3) ""
  { tag := "cstring", ty := "cstring", lay := .text, pattern := false
    gen := ["cstring a = \"alpha\";", "cstring b = \"beta\";", "cstring c = \"gamma\";", "if (k % 3 == 0) { return a; }",
      "if (k % 3 == 1) { return b; }", "return c;"]
    view := ["string s = v as string;", "return s;"], lit := fun k => "\"" ++ at' k ++ "\"", direct := false, shown := at' }

/-- インターフェース値（大きさの違う2つの構造体を、交互に入れる） -/
def speak : Kind :=
  { tag := "speak", ty := "Speak", lay := .interface
    uses := long.base ++ ["interface Speak { long speak(); }", "struct Dog { long v; }", "struct Cat { tiny t; long a; long b; }",
      "impl Dog for Speak { long speak() { return self.v; } }", "impl Cat for Speak { long speak() { return self.a + self.b; } }"]
    gen := ["if (k % 2 == 0) { Dog d = Dog{v: gen_long(k)}; return d as Speak; }",
      "Cat c = Cat{t: 1 as tiny, a: (k as long) * (5000000000 as long), b: k as long};", "return c as Speak;"]
    view := ["long n = v.speak();", "return \"{n}\";"]
    lit := fun k => if k % 2 == 0 then s!"(Dog\{v: {long.lit k}} as Speak)" else s!"(Cat\{t: (1 as tiny), a: ({k * 5000000000} as long), b: ({k} as long)} as Speak)"
    shown := fun k => if k % 2 == 0 then long.shown k else toString (k * 5000000001) }

/-! ## 構造体、固定長配列、スライス -/

/-- フィールドの型と名前 -/
abbrev Fields := List (Kind × String)

/-- 構造体の型（`i` 番目のフィールドには、番号 `k + i` の値を入れる） -/
def record (tag name : String) (fs : Fields) : Kind :=
  let ix := fs.zipIdx
  { tag, ty := name, lay := .struct (fs.map (·.1.lay))
    uses := fs.flatMap (·.1.base) ++ [s!"struct {name} \{ " ++ " ".intercalate (fs.map fun (k, f) => s!"{k.ty} {f};") ++ " }"]
    gen := [s!"return {name}\{" ++ ", ".intercalate (ix.map fun ((k, f), i) => s!"{f}: gen_{k.tag}(k + {i})") ++ "};"]
    view := ["string s = \"(\";"] ++ fs.map (fun (k, f) => s!"s = s + show_{k.tag}(v.{f}) + \",\";") ++ ["return s + \")\";"]
    lit := fun n => name ++ "{" ++ ", ".intercalate (ix.map fun ((k, f), i) => s!"{f}: {k.lit (n + i)}") ++ "}"
    direct := fs.all (·.1.direct)
    shown := fun n => "(" ++ String.join (ix.map fun ((k, _), i) => k.shown (n + i) ++ ",") ++ ")"
    image := fun n => (ix.mapM fun (p : (Kind × String) × Nat) => (p.1.1.image (n + p.2)).map fun im => (p.1.1.lay, im)).bind Layout.Enum.structImage }

/-- `long` か `int` のように、同じ型のフィールドを `n` 個並べた構造体 -/
def same (tag name : String) (k : Kind) (n : Nat) : Kind := record tag name ((List.range n).map fun i => (k, s!"f{i}"))

/-- 要素の並びを角括弧で囲む -/
def listOf (n : Nat) (f : Nat → String) : String := "[" ++ ", ".intercalate ((List.range n).map f) ++ "]"

/-- 固定長配列（`i` 番目の要素は、番号 `k + i` の値。`int[2][3]` は、`int[2]` を3個並べた配列である） -/
def array (tag : String) (k : Kind) (n : Nat) : Kind :=
  { tag, ty := s!"{k.ty}[{n}]", lay := .array k.lay n, uses := k.base
    gen := [s!"{k.ty}[{n}] a = {listOf n fun i => s!"gen_{k.tag}(k + {i})"};", "return a;"]
    view := ["string s = \"<\";", s!"for (int i = 0; i < {n}; i++) \{ s = s + show_{k.tag}(v[i]) + \",\"; }", "return s + \">\";"]
    lit := fun m => listOf n fun i => k.lit (m + i), direct := false, pattern := false
    shown := fun m => "<" ++ String.join ((List.range n).map fun i => k.shown (m + i) ++ ",") ++ ">"
    image := fun m => ((List.range n).mapM fun i => k.image (m + i)).map List.flatten }

/-- スライス（番号 `k` の値の長さは `k % 3 + 1`） -/
def slice (tag : String) (k : Kind) : Kind :=
  let len (m : Nat) := m % 3 + 1
  { tag, ty := s!"{k.ty}[]", lay := .slice, uses := k.base
    gen := [s!"{k.ty}[] a = [];", s!"for (int i = 0; i < k % 3 + 1; i++) \{ a.push(gen_{k.tag}(k + i)); }", "return a;"]
    view := ["string s = \"{v.len()}<\";", s!"for (int i = 0; i < v.len(); i++) \{ s = s + show_{k.tag}(v[i]) + \",\"; }", "return s + \">\";"]
    lit := fun m => listOf (len m) fun i => k.lit (m + i), direct := false, pattern := false
    shown := fun m => s!"{len m}<" ++ String.join ((List.range (len m)).map fun i => k.shown (m + i) ++ ",") ++ ">" }

/-! ## enumと、ユニオン -/

/-- 値だけのenum（バリアントに値を書いたもの） -/
def tones : List (String × Int) := [("Do", 3), ("Re", -10), ("Mi", 70000), ("Fa", 2000000000), ("So", 200)]

def tone : Kind :=
  let at' (k : Nat) := tones.getD (k % 5) ("", 0)
  { tag := "tone", ty := "Tone", lay := Layout.Enum.ty (tones.map fun _ => none)
    uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    gen := tones.zipIdx.map (fun ((n, _), i) => s!"if (k % 5 == {i}) \{ return Tone::{n}; }") ++ ["return Tone::Do;"]
    view := ["return \"{v as int}\";"]
    lit := fun k => s!"Tone::{(at' k).1}", direct := false, pattern := false, judged := false, shown := fun k => toString (at' k).2
    image := fun k => some (Layout.Enum.bytes 4 (((at' k).2) % 2 ^ 32).toNat) }

/--
ユニオンの型と、値の作り方（`none` は `null` の変種）。
番号 `k` の値は、`k % n` 番目の変種で、変種の値の番号は `k / n` である（`n` は変種の数）。
-/
structure Union where
  tag : String
  /-- typedefの名前 -/
  name : String
  arms : List (Option Kind)
  /-- 変種の値の番号を、いくつまで動かすか -/
  rounds : Nat := 6
  deriving Inhabited

namespace Union

/-- 番号 `k` の値の変種の番号と、変種の値の番号 -/
def pick (u : Union) (k : Nat) : Nat × Nat := (k % u.arms.length, k / u.arms.length)

/-- `i` 番目の変種 -/
def arm (u : Union) (i : Nat) : Option Kind := (u.arms[i]?).getD none

/-- ユニオンの宣言を表す、変種の並び -/
def variants (u : Union) : Variants := u.arms.map (·.map (·.lay))

/-- ユニオンの配置 -/
def lay (u : Union) : Ty := Layout.Union.ty u.variants

/-- 出力の表記 -/
def shown (u : Union) (k : Nat) : String :=
  let (i, j) := u.pick k
  match u.arm i with
  | some q => s!"{q.tag}:{q.shown j}"
  | none => "null"

def kind (u : Union) : Kind :=
  let n := u.arms.length
  let one : Option Kind → Nat → String := fun a i =>
    match a with
    | none => s!"return null as {u.name};"
    | some q => s!"{q.ty} p{i} = gen_{q.tag}(k / {n}); return p{i} as {u.name};"
  let read : Kind → Nat → String := fun q i => s!"{q.ty} p{i} = v as {q.ty}; return \"{q.tag}:\" + show_{q.tag}(p{i});"
  let judged := u.arms.zipIdx.filterMap fun (a, i) =>
    match a with
    | none => some "if (v is null) { return \"null\"; }"
    | some q => if q.judged then some s!"if (v is {q.ty}) \{ {read q i} }" else none
  let late := u.arms.zipIdx.filterMap fun (a, i) => a.bind fun q => if q.judged then none else some (read q i)
  { tag := u.tag, ty := u.name, lay := u.lay
    uses := u.arms.flatMap (fun a => (a.map (·.base)).getD []) ++
      [s!"typedef {u.name} = " ++ " | ".intercalate (u.arms.map fun a => (a.map (·.ty)).getD "null") ++ ";"]
    gen := u.arms.zipIdx.map fun (a, i) => if i + 1 == n then one a i else s!"if (k % {n} == {i}) \{ {one a i} }"
    view := judged ++ (if late.isEmpty then ["return \"?\";"] else late)
    lit := fun k => let (i, j) := u.pick k; s!"({((u.arm i).map fun q => q.lit j).getD "null"} as {u.name})"
    direct := u.arms.all fun a => (a.map (·.direct)).getD true
    shown := u.shown
    image := fun k =>
      let (i, j) := u.pick k
      match u.arm i with
      | some q => (q.image j).map (Layout.Union.image u.variants i)
      | none => some (Layout.Union.image u.variants i []) }

end Union

/-! ## 変種に使う構造体など -/

def wide : Kind := record "wide" "Wide" [(long, "a"), (long, "b")]
def trio : Kind := same "trio" "Trio" int 3
def triple : Kind := same "triple" "Triple" long 3
/-- 詰め物の入る構造体（40バイト） -/
def mixed : Kind := record "mixed" "Mixed" [(tiny, "a"), (long, "b"), (short, "c"), (double, "d"), (utiny, "e")]
def named : Kind := record "named" "Named" [(text, "name"), (int, "age")]
/-- 3バイトの構造体 -/
def rgb : Kind := record "rgb" "Rgb" [(utiny, "r"), (tiny, "g"), (char, "b")]
/-- 末尾に詰め物の入る16バイトの構造体 -/
def pad : Kind := record "pad" "Pad" [(long, "a"), (tiny, "b")]

/-- 固定長配列とスライスのフィールドを持つ構造体 -/
def bundle : Kind :=
  { tag := "bundle", ty := "Bundle", uses := ["struct Bundle { short k; int[3] cells; int[] more; tiny t; }"]
    lay := .struct [.prim .short, .array (.prim .int) 3, .slice, .prim .tiny]
    gen := ["int[] m = [k, k * 100000];", "return Bundle{k: k as short, cells: [k + 1, k + 2, k * 7000000], more: m, t: (0 - k) as tiny};"]
    view := ["return \"({v.k},{v.cells[0]},{v.cells[1]},{v.cells[2]},{v.more.len()},{v.more[0]},{v.more[1]},{v.t})\";"]
    lit := fun k => s!"Bundle\{k: ({k} as short), cells: [{k + 1}, {k + 2}, {k * 7000000}], more: [{k}, {k * 100000}], t: (-{k} as tiny)}"
    shown := fun k => s!"({k},{k + 1},{k + 2},{k * 7000000},2,{k},{k * 100000},{-(k : Int)})" }

end CmVerify.Items.Cm.Mem10
