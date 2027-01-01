import CmVerify.Item
import CmVerify.Str
import CmVerify.Spec.Float.Cast
import CmVerify.Spec.Generic
import CmVerify.Spec.Layout

/-!
# ジェネリクスの検査に使う、型引数の表

型引数にする型ごとに、番号（`0` 以上の自然数）で決まる値の、Cmの式と出力の表記を1つの表（`Kind`）にする。

- 番号 `0` から `4` の整数は、最小値、最大値、`-1`（符号なしの型は、最大値の1つ前）、`0`、`1` で、番号 `5` からの整数は、型の幅の全体を使う違う値である
- 浮動小数は、番号ごとに違う、丸めの入らない値にして、ビット列で出力する
- ポインタは、指す先の値で出力する
- 集約の型（構造体、配列、スライス、enum、ユニオン）は、中の全ての値を `/` で区切って出力する
-/

namespace CmVerify.Gen.Generic

open CmVerify.Spec
open CmVerify.Spec.Generic (Ty)

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 文の並びを1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ indent body ++ ["}"])

/-- 期待する行 -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 型引数1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- 型の式 -/
  spec : Ty
  /-- 配置（`__sizeof__` の値を求める） -/
  layout : Layout.Ty
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 式を出力するときの、補間の書き方 -/
  view : String → String
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 検査に使う2つの番号（値が違うもの） -/
  picks : Nat × Nat := (5, 8)
  /-- ゼロ値を出力するときの補間の書き方と、その表記 -/
  zero : (String → String) × String
  deriving Inhabited

namespace Kind

/-- Cmのソースでの型の名前 -/
def ty (k : Kind) : String := k.spec.text

/-- 大きさ（バイト数） -/
def size (k : Kind) : Nat := (Layout.sizeOf k.layout).getD 0

/--
番号から値を作る関数の宣言。
自分を呼ぶ枝（使う番号では通らない）を持つので、最適化でインライン展開されず、値は実行時に決まる。
-/
def genDecl (k : Kind) : String :=
  let (a, b) := k.picks
  fn s!"{k.ty} gen_{k.tag}(int k)" [
    s!"if (k > 999) \{ return gen_{k.tag}(k - 1000); }",
    s!"if (k == {a}) \{ return {k.lit a}; }",
    s!"return {k.lit b};" ]

/-- 型の宣言と、番号から値を作る関数 -/
def decls (k : Kind) : List String := k.uses ++ [k.genDecl]

/-- 実行時に決まる、番号の値の式 -/
def run (k : Kind) (n : Nat) : String := s!"gen_{k.tag}({n})"

end Kind

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数の型の、番号 `5` からの値の決め方（`k * mul + base`） -/
structure Num where
  name : String
  ty : IntTy
  prim : Layout.Prim
  mul : Nat
  base : Int
  deriving Inhabited

/-- 整数の8つの型と、`isize`、`usize` -/
def nums : List Num := [
  ⟨"tiny", .tiny, .tiny, 3, -121⟩, ⟨"utiny", .utiny, .utiny, 3, 197⟩,
  ⟨"short", .short, .short, 1211, -32001⟩, ⟨"ushort", .ushort, .ushort, 1211, 42001⟩,
  ⟨"int", .int, .int, 77000003, -2050000763⟩, ⟨"uint", .uint, .uint, 40000037, 3147000000⟩,
  ⟨"long", .long, .long, 170000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, .ulong, 170000000000000019, 11000000000000000000⟩,
  ⟨"isize", .long, .isize, 170000000000000019, -4300000000000002857⟩, ⟨"usize", .ulong, .usize, 170000000000000019, 12100000000000000000⟩]

/-- 番号 `k` の値（値の種類が足りない型のために、`20` で折り返す） -/
def Num.value (n : Num) (k : Nat) : Int :=
  let edges : List Int := [n.ty.minVal, n.ty.maxVal, if n.ty.signed then -1 else n.ty.maxVal - 1, 0, 1]
  (edges[k]?).getD (((k % 20 : Nat) : Int) * n.mul + n.base)

/-- 16進の表記 -/
def hex (n : Nat) : String := "0x" ++ String.ofList (Nat.toDigits 16 n)

/-- 整数の値の式（`int` のほかは、`as` で型を揃える。`long` に収まらない値は、16進で書く） -/
def intSource (name : String) (v : Int) : String :=
  if name == "int" then toString v
  else if v > IntTy.long.maxVal then s!"({hex v.toNat} as {name})"
  else s!"(({v}) as {name})"

def Num.kind (n : Num) : Kind :=
  { tag := n.name, spec := .named n.name, layout := .prim n.prim
    lit := fun k => intSource n.name (n.value k), view := hole, shown := fun k => toString (n.value k), zero := (hole, "0") }

def tiny : Kind := (nums[0]!).kind
def utiny : Kind := (nums[1]!).kind
def short : Kind := (nums[2]!).kind
def ushort : Kind := (nums[3]!).kind
def int : Kind := (nums[4]!).kind
def uint : Kind := (nums[5]!).kind
def long : Kind := (nums[6]!).kind
def ulong : Kind := (nums[7]!).kind

/-- `bool` の値（偶数の番号が真） -/
def bool : Kind :=
  { tag := "bool", spec := .named "bool", layout := .prim .bool, lit := fun k => toString (k % 2 == 0), view := hole
    shown := fun k => toString (k % 2 == 0), zero := (hole, "false") }

/-- `char` の値（表示できるASCIIの文字。引用符と逆斜線を避ける） -/
def charValue (k : Nat) : Char := Char.ofNat (97 + k % 26)

def char : Kind :=
  let view := fun p => hole s!"{p} as int"
  { tag := "char", spec := .named "char", layout := .prim .char, lit := fun k => s!"'{charValue k}'", view
    shown := fun k => toString (charValue k).toNat, zero := (view, "0") }

/-- 浮動小数の値の、`8` を分母にした分子（`float` は24ビット、`double` は53ビットに収まる） -/
def floatNum (double unsigned : Bool) (k : Nat) : Int :=
  let v : Nat := (k + 1) * (if double then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
  if !unsigned && k % 2 == 1 then -(v : Int) else v

/-- 浮動小数のリテラル（小数部は3桁で、値を正確に表す） -/
def floatLit (v : Int) : String :=
  let frac := toString (v.natAbs % 8 * 125)
  (if v < 0 then "-" else "") ++ toString (v.natAbs / 8) ++ "." ++ Str.padLeft frac 3 '0'

def floating (name : String) (prim : Layout.Prim) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let value := floatNum double unsigned
  let view := fun p => hole s!"bits_of_{name}({p})"
  { tag := name, spec := .named name, layout := .prim prim
    uses := [fn s!"{bits} bits_of_{name}({name} v)" [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return b;"]]
    lit := fun k => if name == "double" then floatLit (value k) else s!"(({floatLit (value k)}) as {name})"
    view, shown := fun k => toString (Float.ofRat (if double then Float.binary64 else Float.binary32) (value k) 8 false)
    zero := (view, "0") }

def float : Kind := floating "float" .float false false
def double : Kind := floating "double" .double true false
def ufloat : Kind := floating "ufloat" .ufloat false true
def udouble : Kind := floating "udouble" .udouble true true

/-- `string` の値（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  let view := fun p => "[" ++ hole p ++ "]"
  { tag := "string", spec := .named "string", layout := .text, lit := fun k => "\"" ++ word k ++ "\"", view
    shown := fun k => "[" ++ word k ++ "]", picks := (6, 9), zero := (view, "[]") }

/-- 数値の14の型と、`bool`、`char`、`string` -/
def scalars : List Kind := nums.map Num.kind ++ [bool, char, float, double, ufloat, udouble, text]

/-! ## ポインタと関数ポインタ -/

/-- ポインタが `null` かどうかの補間 -/
def isNull (p : String) : String := hole s!"{p} == null"

/-- `int` のポインタの指す先（番号ごとに違う要素を指す） -/
def pool : String := "int[32] pool = [" ++ ", ".intercalate ((List.range 32).map fun i => toString (5000 + i * 3)) ++ "];"

def ref : Kind :=
  { tag := "ref", spec := .pointer (.named "int"), layout := .pointer, uses := [pool], lit := fun k => s!"&pool[{k % 32}]"
    view := fun p => hole s!"*({p})", shown := fun k => toString (5000 + k % 32 * 3), zero := (isNull, "true") }

/-- 関数ポインタ（引数に、番号で決まる数を足す3つの関数） -/
def func : Kind :=
  { tag := "func", spec := .func (.named "int") (.named "int"), layout := .function
    uses := (List.range 3).map fun i => fn s!"int plus_{i}(int x)" [s!"return x + {i * 100 + 7};"]
    lit := fun k => s!"plus_{k % 3}", view := fun p => hole s!"{p}(1000)", shown := fun k => toString (1007 + k % 3 * 100)
    picks := (1, 2), zero := (isNull, "true") }

/-! ## 構造体 -/

/-- 構造体のフィールド `j` に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 5

/-- 構造体（フィールドは `m0`、`m1`、…。フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let each := fun (f : Kind → Nat → String) => fs.zipIdx.map fun (k, j) => f k j
  { tag, spec := .named name, layout := .struct (fs.map (·.layout))
    uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (each fun k j => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (each fun f j => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := fun p => "/".intercalate (each fun f j => f.view s!"{p}.m{j}")
    shown := fun k => "/".intercalate (each fun f j => f.shown (slot k j))
    picks := (0, 1)
    zero := (fun p => "/".intercalate (each fun f j => f.zero.1 s!"{p}.m{j}"), "/".intercalate (each fun f _ => f.zero.2)) }

/-- 構造体へのポインタ（番号ごとに違うグローバルの配列の要素を指す） -/
def recordRef : Kind :=
  let r := record "target" [long, int]
  { tag := "record_ref", spec := .pointer r.spec, layout := .pointer
    uses := r.uses ++ [s!"{r.ty}[4] targets = [" ++ ", ".intercalate ((List.range 4).map r.lit) ++ "];"]
    lit := fun k => s!"&targets[{k % 4}]", view := fun p => hole s!"{p}->m0" ++ "/" ++ hole s!"{p}->m1", shown := fun k => r.shown (k % 4)
    picks := (1, 2), zero := (isNull, "true") }

/-! ## 配列とスライス -/

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag : String) (e : Kind) (n : Nat) : Kind :=
  let each := fun (f : Nat → String) => (List.range n).map f
  { tag, spec := .array e.spec n, layout := .array e.layout n, uses := e.uses
    lit := fun k => "[" ++ ", ".intercalate (each fun i => e.lit (slot k i)) ++ "]"
    view := fun p => "/".intercalate (each fun i => e.view s!"{p}[{i}]")
    shown := fun k => "/".intercalate (each fun i => e.shown (slot k i))
    picks := (0, 1)
    zero := (fun p => "/".intercalate (each fun i => e.zero.1 s!"{p}[{i}]"), "/".intercalate (each fun _ => e.zero.2)) }

/-- スライス（長さは、番号で変わる） -/
def slice (tag : String) (e : Kind) : Kind :=
  let size := fun k => 2 + k % 2
  { tag, spec := .slice e.spec, layout := .slice, uses := e.uses
    lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
    view := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1))
    picks := (0, 1), zero := (fun p => hole s!"{p}.len()", "0") }

/-! ## enumとユニオン -/

/-- 値だけのenum（値は、番号の並びと違う） -/
def tone : Kind :=
  let tones := [("Do", "3"), ("Re", "10"), ("Mi", "250"), ("Fa", "70000"), ("So", "5")]
  let pick := fun k => tones.getD (k % 5) ("Do", "3")
  let view := fun p => hole s!"{p} as int"
  { tag := "tone", spec := .named "Tone", layout := .plainEnum, uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (pick k).1, view, shown := fun k => (pick k).2, picks := (1, 3), zero := (view, "0") }

/-- ペイロード付きenum（ペイロードの無いバリアントと、大きさの違う4つのペイロード） -/
def shape : Kind :=
  let box := record "box" [long, int, double]
  let view := fun p => hole s!"show_shape({p})"
  { tag := "shape", spec := .named "Shape", layout := .tagged [tiny.layout, long.layout, box.layout, text.layout]
    uses := box.uses ++ [s!"enum Shape \{ Dot, Small(tiny), Circle(long), Boxed({box.ty}), Named(string) }",
      fn "string show_shape(Shape s)" [
        "match (s) {",
        "    Shape::Dot => { return \"dot\"; },",
        "    Shape::Small(t) => { return \"small({t})\"; },",
        "    Shape::Circle(r) => { return \"circle({r})\"; },",
        s!"    Shape::Boxed(b) => \{ return \"boxed({box.view "b"})\"; },",
        "    Shape::Named(n) => { return \"named({n})\"; },",
        "}",
        "return \"none\";" ],
      -- 使わない構造体の定義が消えないように、値を1つ作る
      fn "void keep_box()" [s!"{box.ty} b = {box.lit 0};", say (box.view "b")]]
    lit := fun k => match k % 5 with
      | 0 => "Shape::Dot"
      | 1 => s!"Shape::Small({tiny.lit (k + 5)})"
      | 2 => s!"Shape::Circle({long.lit (k + 5)})"
      | 3 => s!"Shape::Boxed({box.lit k})"
      | _ => s!"Shape::Named({text.lit (k + 5)})"
    view
    shown := fun k => match k % 5 with
      | 0 => "dot"
      | 1 => s!"small({tiny.shown (k + 5)})"
      | 2 => s!"circle({long.shown (k + 5)})"
      | 3 => s!"boxed({box.shown k})"
      | _ => s!"named({word (k + 5)})"
    picks := (3, 4), zero := (view, "dot") }

/-- `typedef` のユニオン -/
def either : Kind :=
  let pick := fun k => ([long, text, double])[k % 3]!
  let view := fun p => hole s!"show_either({p})"
  { tag := "either", spec := .named "Either", layout := .tagged [long.layout, text.layout, double.layout]
    uses := double.uses ++ ["typedef Either = long | string | double;",
      fn "string show_either(Either u)" [
        "if (u is long) { long v = u as long; return \"long({v})\"; }",
        "if (u is string) { string v = u as string; return \"string({v})\"; }",
        "double d = u as double;",
        "return \"double({bits_of_double(d)})\";" ]]
    lit := fun k => s!"({(pick k).lit (k + 5)} as Either)", view
    shown := fun k =>
      let v := (pick k).shown (k + 5)
      if k % 3 == 1 then s!"string({word (k + 5)})" else s!"{(pick k).ty}({v})"
    picks := (1, 2), zero := (view, "long(0)") }

/-! ## ジェネリック構造体の特殊化 -/

/-- フィールドが1つのジェネリック構造体 -/
def boxDecl : String := "struct Box<A> { A v; }"

/-- フィールドが2つのジェネリック構造体 -/
def pairDecl : String := "struct Pair<A, B> { A first; B second; }"

/-- `Box<e>` -/
def box (tag : String) (e : Kind) : Kind :=
  { tag, spec := .app "Box" e.spec, layout := .struct [e.layout], uses := e.uses ++ [boxDecl]
    lit := fun k => s!"Box<{e.ty}>\{v: {e.lit (slot k 0)}}", view := fun p => e.view s!"{p}.v", shown := fun k => e.shown (slot k 0)
    picks := (0, 1), zero := (fun p => e.zero.1 s!"{p}.v", e.zero.2) }

/-- `Pair<a, b>` -/
def pair (tag : String) (a b : Kind) : Kind :=
  { tag, spec := .app2 "Pair" a.spec b.spec, layout := .struct [a.layout, b.layout], uses := a.uses ++ b.uses ++ [pairDecl]
    lit := fun k => s!"Pair<{a.ty}, {b.ty}>\{first: {a.lit (slot k 0)}, second: {b.lit (slot k 1)}}"
    view := fun p => a.view s!"{p}.first" ++ "/" ++ b.view s!"{p}.second", shown := fun k => a.shown (slot k 0) ++ "/" ++ b.shown (slot k 1)
    picks := (0, 1), zero := (fun p => a.zero.1 s!"{p}.first" ++ "/" ++ b.zero.1 s!"{p}.second", a.zero.2 ++ "/" ++ b.zero.2) }

/-! ## 型の一覧 -/

/-- 構造体（1バイトから64バイト） -/
def records : List Kind := [
  record "t1" [tiny], record "i2" [int, uint], record "li" [long, int], record "l3" [long, ulong, long], record "l8" (List.replicate 8 long),
  record "f2" [float, float], record "d3" [double, double, double], record "mix" [tiny, double, short, float, long, bool],
  record "txt" [text, int, text], record "nest" [record "inner" [tiny, int], double], record "slc" [slice "ints" int, long], record "ptr" [ref, int] ]

/-- 固定長配列をフィールドに持つ構造体 -/
def arrayRecord : Kind := record "arr" [array "arr_int3" int 3, tiny]

def slices : List Kind := [slice "ints" int, slice "longs" long, slice "texts" text, slice "pairs" (record "li" [long, int])]

def arrays : List Kind := [
  array "arr_int3" int 3, array "arr_tiny5" tiny 5, array "arr_double2" double 2, array "arr_text2" text 2, array "arr_rec2" (record "li" [long, int]) 2,
  array "grid" (array "row" long 2) 3 ]

def generics : List Kind := [
  box "box_int" int, box "box_long" long, box "box_text" text, box "box_li" (record "li" [long, int]), pair "pair_tl" tiny long, pair "pair_lt" long tiny,
  pair "pair_it" int text, box "box_box" (box "box_int" int) ]

/-- 固定長配列でない型 -/
def plainKinds : List Kind := scalars ++ [ref, recordRef, func] ++ records ++ [arrayRecord] ++ slices ++ [tone, shape, either] ++ generics

/-- 全ての型 -/
def allKinds : List Kind := plainKinds ++ arrays

-- 番号から決まる浮動小数の値は、丸めが入らずに、その型で表せる
#guard (List.range 127).all fun k => (floatNum false false k).natAbs < 2 ^ 24 && (floatNum true false k).natAbs < 2 ^ 53
-- 番号から決まる整数の値は、型の範囲に収まり、番号 `5` から `19` で重ならない
#guard nums.all fun n => (List.range 60).all fun k => n.ty.minVal ≤ n.value k && n.value k ≤ n.ty.maxVal
#guard nums.all fun n => (dedup ((List.range 15).map fun k => n.value (k + 5))).length == 15
-- 検査に使う2つの番号の値は違い、どちらもゼロ値と違う
#guard allKinds.all fun k => k.shown k.picks.1 != k.shown k.picks.2 && k.shown k.picks.2 != k.zero.2
-- 型の名前と検査の語は、1対1に対応し、大きさが定まっている
#guard (dedup (allKinds.map (·.tag))).length == allKinds.length && (dedup (allKinds.map (·.ty))).length == allKinds.length
#guard allKinds.all fun k => k.size > 0

end CmVerify.Gen.Generic
