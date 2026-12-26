import CmVerify.Item
import CmVerify.Str
import CmVerify.Spec.Float.Cast
import CmVerify.Spec.Call.Test

/-!
# CM-CALL-01 の引数と戻り値の型

引数と戻り値の型ごとに、番号（`0` 以上の自然数）で決まる値の、Cmの式と出力の表記を1つの表（`Kind`）にする。

- 番号 `0` から `4` の整数は、最小値、最大値、`-1`（符号なしの型は、最大値の1つ前）、`0`、`1` で、番号 `5` からの整数は、型の幅の全体を使う違う値である
- 浮動小数は、番号ごとに違う、丸めの入らない値にして、ビット列で出力する
- ポインタは、指す先の値で出力する
- 集約の型（構造体、配列、スライス、enum、ユニオン）は、中の全ての値を `/` で区切って出力する
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen
open CmVerify.Spec

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 文の並びを1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ indent body ++ ["}"])

/-- 型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 式を出力するときの、補間の書き方 -/
  view : String → String
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 場所へ、番号の値を書き込む文 -/
  write : String → Nat → List String := fun place k => [s!"{place} = {lit k};"]
  /-- 1つの型だけの検査に使う番号 -/
  picks : List Nat := [0, 5, 8]
  /-- 構造体のフィールドの型（構造体でなければ空） -/
  parts : List Kind := []
  deriving Inhabited

namespace Kind

/--
番号から値を作る関数の宣言。
自分を呼ぶ枝（使う番号では通らない）を持つので、最適化でインライン展開されず、値は実行時に決まる。
-/
def genDecl (k : Kind) (ns : List Nat) : String :=
  fn s!"{k.ty} gen_{k.tag}(int k)" (
    [s!"if (k > 999) \{ return gen_{k.tag}(k - 1000); }"] ++
    (ns.dropLast.map fun n => s!"if (k == {n}) \{ return {k.lit n}; }") ++ [s!"return {k.lit (ns.getLastD 0)};"])

end Kind

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数の型の、番号 `5` からの値の決め方（`k * mul + base`） -/
structure Num where
  name : String
  ty : IntTy
  mul : Nat
  base : Int
  deriving Inhabited

/-- 整数の8つの型と、`isize`、`usize` -/
def nums : List Num := [
  ⟨"tiny", .tiny, 3, -121⟩, ⟨"utiny", .utiny, 3, 97⟩, ⟨"short", .short, 1211, -32001⟩, ⟨"ushort", .ushort, 1211, 2001⟩,
  ⟨"int", .int, 77000003, -2050000763⟩, ⟨"uint", .uint, 40000037, 2147000000⟩,
  ⟨"long", .long, 170000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, 170000000000000019, 9000000000000000000⟩,
  ⟨"isize", .long, 170000000000000019, -4300000000000002857⟩, ⟨"usize", .ulong, 170000000000000019, 9100000000000000000⟩]

/-- 番号 `k` の値（値の種類が足りない型のために、`50` で折り返す） -/
def Num.value (n : Num) (k : Nat) : Int :=
  let edges : List Int := [n.ty.minVal, n.ty.maxVal, if n.ty.signed then -1 else n.ty.maxVal - 1, 0, 1]
  (edges[k]?).getD (((k % 50 : Nat) : Int) * n.mul + n.base)

/-- 16進の表記 -/
def hex (n : Nat) : String := "0x" ++ String.ofList (Nat.toDigits 16 n)

/-- 整数のリテラルの式（`int` のほかは、`as` で型を揃える。`long` に収まらない値は、16進で書く） -/
def Num.lit (n : Num) (k : Nat) : String :=
  let v := n.value k
  if n.name == "int" then toString v
  else if v > IntTy.long.maxVal then s!"({hex v.toNat} as {n.name})"
  else s!"(({v}) as {n.name})"

def Num.kind (n : Num) : Kind :=
  { tag := n.name, ty := n.name, lit := n.lit, view := hole, shown := fun k => toString (n.value k)
    picks := [0, 1, 2, 3, 4, 5, 8] }

def tiny : Kind := (nums[0]!).kind
def utiny : Kind := (nums[1]!).kind
def short : Kind := (nums[2]!).kind
def ushort : Kind := (nums[3]!).kind
def int : Kind := (nums[4]!).kind
def uint : Kind := (nums[5]!).kind
def long : Kind := (nums[6]!).kind
def ulong : Kind := (nums[7]!).kind

/-- `bool` の値（周期5で並ぶ） -/
def boolValue (k : Nat) : Bool := (k * 7 + 3) % 5 < 2

def bool : Kind :=
  { tag := "bool", ty := "bool", lit := fun k => toString (boolValue k), view := hole, shown := fun k => toString (boolValue k)
    picks := [0, 1, 2] }

/-- `char` の値（表示できるASCIIの文字。引用符と逆斜線を避ける） -/
def charValue (k : Nat) : Char := Char.ofNat (97 + k % 26)

def char : Kind :=
  { tag := "char", ty := "char", lit := fun k => s!"'{charValue k}'", view := fun p => hole s!"{p} as int"
    shown := fun k => toString (charValue k).toNat }

/-- 浮動小数の値の、`8` を分母にした分子（`float` は24ビット、`double` は53ビットに収まる） -/
def floatNum (double unsigned : Bool) (k : Nat) : Int :=
  let v : Nat := (k + 1) * (if double then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
  if !unsigned && k % 2 == 1 then -(v : Int) else v

/-- 浮動小数のリテラル（小数部は3桁で、値を正確に表す） -/
def floatLit (v : Int) : String :=
  let frac := toString (v.natAbs % 8 * 125)
  (if v < 0 then "-" else "") ++ toString (v.natAbs / 8) ++ "." ++ Str.padLeft frac 3 '0'

def floating (name : String) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let value := floatNum double unsigned
  { tag := name, ty := name
    uses := [fn s!"{bits} bits_of_{name}({name} v)" [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return b;"]]
    lit := fun k => if name == "double" then floatLit (value k) else s!"(({floatLit (value k)}) as {name})"
    view := fun p => hole s!"bits_of_{name}({p})"
    shown := fun k => toString (Float.ofRat (if double then Float.binary64 else Float.binary32) (value k) 8 false) }

def float : Kind := floating "float" false false
def double : Kind := floating "double" true false
def ufloat : Kind := floating "ufloat" false true
def udouble : Kind := floating "udouble" true true

/-- `string` の値（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string", lit := fun k => "\"" ++ word k ++ "\"", view := fun p => "[" ++ hole p ++ "]"
    shown := fun k => "[" ++ word k ++ "]", picks := [0, 5, 6] }

/-- 数値の12の型と、`bool`、`char`、`string` -/
def scalars : List Kind := nums.map Num.kind ++ [bool, char, float, double, ufloat, udouble, text]

/-! ## ポインタと関数ポインタ -/

/-- `int` のポインタの指す先（番号ごとに違う要素を指す） -/
def pool : String := "int[64] pool = [" ++ ", ".intercalate ((List.range 64).map fun i => toString (5000 + i * 3)) ++ "];"

def ref : Kind :=
  { tag := "ref", ty := "int*", uses := [pool], lit := fun k => s!"&pool[{k % 64}]", view := fun p => hole s!"*({p})"
    shown := fun k => toString (5000 + k % 64 * 3), picks := [0, 1, 5] }

def anyRef : Kind :=
  { tag := "anyref", ty := "void*", uses := [pool], lit := fun k => s!"((&pool[{k % 64}]) as void*)"
    view := fun p => hole s!"*({p} as int*)", shown := fun k => toString (5000 + k % 64 * 3), picks := [0, 1, 5] }

/-- 関数ポインタ（引数に、番号で決まる数を足す3つの関数） -/
def func : Kind :=
  { tag := "func", ty := "int*(int)"
    uses := (List.range 3).map fun i => fn s!"int plus_{i}(int x)" [s!"return x + {i * 100 + 7};"]
    lit := fun k => s!"plus_{k % 3}", view := fun p => hole s!"{p}(1000)", shown := fun k => toString (1007 + k % 3 * 100)
    picks := [0, 1, 2] }

/-! ## 構造体 -/

/-- 構造体のフィールド `j` に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 5

/-- 構造体（フィールドは `m0`、`m1`、…。フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let each := fun (f : Kind → Nat → String) => fs.zipIdx.map fun (k, j) => f k j
  { tag, ty := name
    uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (each fun k j => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (each fun f j => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := fun p => "/".intercalate (each fun f j => f.view s!"{p}.m{j}")
    shown := fun k => "/".intercalate (each fun f j => f.shown (slot k j))
    write := fun p k => fs.zipIdx.flatMap fun (f, j) => f.write s!"{p}.m{j}" (slot k j)
    picks := [0, 1], parts := fs }

/-- 構造体へのポインタ（番号ごとに違うグローバルの配列の要素を指す） -/
def recordRef : Kind :=
  let r := record "target" [long, int]
  { tag := "record_ref", ty := s!"{r.ty}*", uses := r.uses ++ [s!"{r.ty}[4] targets = [" ++ ", ".intercalate ((List.range 4).map r.lit) ++ "];"]
    lit := fun k => s!"&targets[{k % 4}]", view := fun p => hole s!"{p}->m0" ++ "/" ++ hole s!"{p}->m1", shown := fun k => r.shown (k % 4)
    picks := [0, 1, 2] }

/-! ## 配列とスライス -/

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag : String) (e : Kind) (n : Nat) : Kind :=
  let each := fun (f : Nat → String) => (List.range n).map f
  { tag, ty := s!"{e.ty}[{n}]", uses := e.uses
    lit := fun k => "[" ++ ", ".intercalate (each fun i => e.lit (slot k i)) ++ "]"
    view := fun p => "/".intercalate (each fun i => e.view s!"{p}[{i}]")
    shown := fun k => "/".intercalate (each fun i => e.shown (slot k i))
    write := fun p k => (List.range n).flatMap fun i => e.write s!"{p}[{i}]" (slot k i)
    picks := [0, 1] }

/-- `long` の、内側が2個、外側が3個の配列 -/
def grid : Kind := array "grid" (array "row" long 2) 3

/-- スライス（長さは、番号で変わる。書き込みは、別のスライスの変数を代入する） -/
def slice (tag : String) (e : Kind) : Kind :=
  let size := fun k => 2 + k % 2
  let lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
  { tag, ty := s!"{e.ty}[]", uses := e.uses, lit
    view := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1))
    write := fun p k =>
      let fresh := "fresh_" ++ String.ofList (p.toList.filter (·.isAlphanum))
      [s!"{e.ty}[] {fresh} = {lit k};", s!"{p} = {fresh};"]
    picks := [0, 1] }

/-! ## enumとユニオン -/

/-- 値だけのenum（値は、番号の並びと違う） -/
def tone : Kind :=
  let tones := [("Do", "3"), ("Re", "10"), ("Mi", "250"), ("Fa", "70000"), ("So", "5")]
  let at' := fun k => tones.getD (k % 5) ("Do", "3")
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (at' k).1, view := fun p => hole s!"{p} as int", shown := fun k => (at' k).2, picks := [0, 1, 2, 3, 4] }

/-- ペイロード付きenum（ペイロードの無いバリアントと、大きさの違う4つのペイロード） -/
def shape : Kind :=
  let box := record "box" [long, int, double]
  { tag := "shape", ty := "Shape"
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
    view := fun p => hole s!"show_shape({p})"
    shown := fun k => match k % 5 with
      | 0 => "dot"
      | 1 => s!"small({tiny.shown (k + 5)})"
      | 2 => s!"circle({long.shown (k + 5)})"
      | 3 => s!"boxed({box.shown k})"
      | _ => s!"named({word (k + 5)})"
    picks := [0, 1, 2, 3, 4] }

/-- `typedef` のユニオン -/
def either : Kind :=
  let pick := fun k => ([long, text, double])[k % 3]!
  { tag := "either", ty := "Either"
    uses := double.uses ++ ["typedef Either = long | string | double;",
      fn "string show_either(Either u)" [
        "if (u is long) { long v = u as long; return \"long({v})\"; }",
        "if (u is string) { string v = u as string; return \"string({v})\"; }",
        "double d = u as double;",
        "return \"double({bits_of_double(d)})\";" ]]
    lit := fun k => s!"({(pick k).lit (k + 5)} as Either)", view := fun p => hole s!"show_either({p})"
    shown := fun k =>
      let v := (pick k).shown (k + 5)
      if k % 3 == 1 then s!"string({word (k + 5)})" else s!"{(pick k).ty}({v})"
    picks := [0, 1, 2] }

/-- 1つの型だけの検査の対象にする型（まとまりごと。64ビットの整数の配列と、ポインタの配列は、別のプログラムにする） -/
def kindGroups : List (String × List Kind) := [
  ("integer", nums.map Num.kind),
  ("scalar", [bool, char, float, double, ufloat, udouble, text]),
  ("reference", [ref, anyRef, func, recordRef, slice "ints" int, slice "longs" long, slice "texts" text, tone, shape, either]),
  ("array", [array "arr_int3" int 3, array "arr_tiny5" tiny 5, array "arr_double4" double 4, grid, array "arr_rec2" (record "pair" [long, int]) 2,
    array "arr_int40" int 40]),
  ("text-array", [array "arr_text2" text 2]) ]

/-! ## 構造体の大きさと中身 -/

/-- 整数だけの構造体（1バイトから128バイト） -/
def integerShapes : List Kind := [
  record "t1" [tiny], record "t2" [tiny, utiny], record "t3" [tiny, utiny, tiny], record "s2" [short, ushort],
  record "t8" (List.replicate 8 tiny), record "t9" (List.replicate 9 tiny), record "l1" [long], record "it" [int, tiny], record "i3" [int, uint, int],
  record "l2" [long, ulong], record "tl" [tiny, long], record "i4" [int, int, uint, int],
  record "l2t" [long, long, tiny], record "l3" [long, long, long], record "l4" [long, ulong, long, long],
  record "l8" (List.replicate 8 long), record "l16" (List.replicate 16 long), record "t17" (List.replicate 17 tiny) ]

/-- 浮動小数だけの構造体（arm64では、同じ型の4個までが、浮動小数のレジスタで渡る） -/
def floatShapes : List Kind := [
  record "f1" [float], record "f2" [float, float], record "f3" [float, float, float], record "f4" (List.replicate 4 float),
  record "f5" (List.replicate 5 float), record "d1" [double], record "d2" [double, double], record "d3" [double, double, double],
  record "d4" (List.replicate 4 double), record "d5" (List.replicate 5 double), record "fd" [float, double] ]

/-- 整数と浮動小数の混ざった構造体と、集約や `string` をフィールドに持つ構造体 -/
def mixedShapes : List Kind := [
  record "id" [int, double], record "di" [double, int], record "fi" [float, int], record "bcs" [bool, char, short],
  record "mix" [tiny, double, short, float, long, bool],
  record "nest" [record "inner" [tiny, int], double], record "deep" [record "outer" [record "core" [long, tiny], short], record "core" [long, tiny]],
  record "arr" [array "arr_int3" int 3, tiny], record "arrd" [array "arr_double2" double 2], record "grid_in" [grid, short],
  record "txt" [text], record "txt2" [text, int, text], record "slc" [slice "ints" int, long], record "ptr" [ref, int],
  record "tone_in" [tone, bool], record "shape_in" [int, shape] ]

/-- 構造体の形の全て -/
def shapes : List Kind := integerShapes ++ floatShapes ++ mixedShapes

-- 番号から決まる浮動小数の値は、丸めが入らずに、その型で表せる（検査で使う番号は、`127` より小さい）
#guard (List.range 127).all fun k => (floatNum false false k).natAbs < 2 ^ 24 && (floatNum true false k).natAbs < 2 ^ 53
#guard [0, 1, 7].all fun k => (double.shown k) == toString (Float.toBits ((floatNum true false k).natAbs.toFloat / (if k % 2 == 1 then -8 else 8))).toNat
-- 番号から決まる整数の値は、型の範囲に収まり、番号 `5` から `49` で重ならない
#guard nums.all fun n => (List.range 160).all fun k => n.ty.minVal ≤ n.value k && n.value k ≤ n.ty.maxVal
#guard nums.all fun n => (dedup ((List.range 45).map fun k => n.value (k + 5))).length == 45
-- 型の名前と検査の語は、1対1に対応する
#guard
  let ks := kindGroups.flatMap (·.2) ++ shapes
  (dedup (ks.map (·.tag))).length == ks.length && (dedup (ks.map (·.ty))).length == ks.length

end CmVerify.Items.Cm.Call01
