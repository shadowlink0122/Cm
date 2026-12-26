import CmVerify.Item
import CmVerify.Str
import CmVerify.Spec.Int
import CmVerify.Spec.Float.Cast
import CmVerify.Spec.Method.Test

/-!
# CM-CALL-03 の引数と戻り値の型

引数、戻り値、フィールドの型ごとに、番号で決まる値の、Cmの式と出力の表記を1つの表（`Kind`）にする。

- 整数は、番号 `0` から `3` が最小値、最大値、`-1`（符号なしの型は最大値の1つ前）、`0` で、番号 `4` からは幅の全体を使う違う値である
- 浮動小数は、丸めの入らない値にして、ビット列で出力する
- ポインタは、指す先の値で出力する
- 集約の型は、中の全ての値を `/` で区切って出力する
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen
open CmVerify.Spec

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 波括弧で囲んだまとまり（関数、`impl`、構造体の宣言） -/
def block (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ (body.flatMap (·.splitOn "\n")).map ("    " ++ ·) ++ ["}"])

/-- 型1つ分の表 -/
structure Kind where
  /-- 検査と宣言の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 式を出力するときの、補間の書き方 -/
  view : String → String := hole
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 検査に使う番号 -/
  picks : List Nat := [0, 1, 4]
  deriving Inhabited

/--
番号から値を作る関数の宣言。
自分を呼ぶ枝（使う番号では通らない）を持つので、最適化でインライン展開されず、値は実行時に決まる。
-/
def Kind.genDecl (k : Kind) : String :=
  block s!"{k.ty} gen_{k.tag}(int k)" (
    [s!"if (k > 999) \{ return gen_{k.tag}(k - 1000); }"] ++
    (k.picks.dropLast.map fun n => s!"if (k == {n}) \{ return {k.lit n}; }") ++ [s!"return {k.lit (k.picks.getLastD 0)};"])

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数の型の、番号 `4` からの値の決め方（`k * mul + base`） -/
structure Num where
  name : String
  ty : IntTy
  mul : Nat
  base : Int
  deriving Inhabited

/-- 整数の8つの型と、`isize`、`usize` -/
def nums : List Num := [
  ⟨"tiny", .tiny, 3, -121⟩, ⟨"utiny", .utiny, 3, 197⟩, ⟨"short", .short, 1211, -32001⟩, ⟨"ushort", .ushort, 1211, 40001⟩,
  ⟨"int", .int, 77000003, -2050000763⟩, ⟨"uint", .uint, 40000037, 2947000000⟩,
  ⟨"long", .long, 170000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, 170000000000000019, 9500000000000000000⟩,
  ⟨"isize", .long, 170000000000000019, -4300000000000002857⟩, ⟨"usize", .ulong, 170000000000000019, 9600000000000000000⟩]

/-- 番号 `k` の値（値の種類が少ない型のために、`16` で折り返す） -/
def Num.value (n : Num) (k : Nat) : Int :=
  let edges : List Int := [n.ty.minVal, n.ty.maxVal, if n.ty.signed then -1 else n.ty.maxVal - 1, 0]
  (edges[k]?).getD (((k % 16 : Nat) : Int) * n.mul + n.base)

/-- 整数の値のリテラル（`int` のほかは、`as` で型を揃える。`long` に収まらない値は、16進で書く） -/
def intLit (name : String) (v : Int) : String :=
  if name == "int" then toString v
  else if v > IntTy.long.maxVal then s!"(0x{String.ofList (Nat.toDigits 16 v.toNat)} as {name})"
  else s!"(({v}) as {name})"

def Num.kind (n : Num) : Kind :=
  { tag := n.name, ty := n.name, lit := fun k => intLit n.name (n.value k), shown := fun k => toString (n.value k), picks := [0, 1, 2, 3, 4] }

/-- 整数の型の表の行 -/
def num (name : String) : Num := (nums.find? (·.name == name)).getD default

def tiny : Kind := (num "tiny").kind
def ushort : Kind := (num "ushort").kind
def int : Kind := (num "int").kind
def long : Kind := (num "long").kind
def ulong : Kind := (num "ulong").kind

def bool : Kind := { tag := "bool", ty := "bool", lit := fun k => toString (k % 2 == 0), shown := fun k => toString (k % 2 == 0), picks := [0, 1] }

/-- `char` の値（英小文字） -/
def charValue (k : Nat) : Char := Char.ofNat (97 + k % 26)

def char : Kind :=
  { tag := "char", ty := "char", lit := fun k => s!"'{charValue k}'", view := fun p => hole s!"{p} as int", shown := fun k => toString (charValue k).toNat }

/-- 浮動小数の値の、`8` を分母にした分子（`float` は24ビット、`double` は53ビットに収まる） -/
def floatNum (t : Float.FloatTy) (k : Nat) : Int :=
  let v : Nat := (k + 1) * (if t.fmt == Float.binary64 then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
  if !t.nonNeg && k % 2 == 1 then -(v : Int) else v

/-- 浮動小数の値のリテラル（`v / 8`。小数部は3桁で、値を正確に表す） -/
def floatLit (t : Float.FloatTy) (v : Int) : String :=
  let s := (if v < 0 then "-" else "") ++ toString (v.natAbs / 8) ++ "." ++ Str.padLeft (toString (v.natAbs % 8 * 125)) 3 '0'
  if t.name == "double" then s else s!"(({s}) as {t.name})"

/-- `v / 8` のビット列 -/
def floatBits (t : Float.FloatTy) (v : Int) : String := toString (Float.ofRat t.fmt v 8 false)

def floating (t : Float.FloatTy) : Kind :=
  let bits := if t.fmt == Float.binary64 then "ulong" else "uint"
  { tag := t.name, ty := t.name
    uses := [block s!"{bits} bits_of_{t.name}({t.name} v)" [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return b;"]]
    lit := fun k => floatLit t (floatNum t k), view := fun p => hole s!"bits_of_{t.name}({p})", shown := fun k => floatBits t (floatNum t k) }

def double : Kind := floating .double
def float : Kind := floating .float

/-- `string` の値（空の文字列と、2バイト以上の文字を含む） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string", lit := fun k => "\"" ++ word k ++ "\"", view := fun p => "[" ++ hole p ++ "]", shown := fun k => "[" ++ word k ++ "]" }

/-- 数値の14の型と、`bool`、`char`、`string` -/
def scalars : List Kind := nums.map Num.kind ++ [bool, char] ++ Float.FloatTy.all.map floating ++ [text]

/-! ## 集約とポインタ -/

/-- 集約の `j` 番目に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 4

/-- 構造体（フィールドは `m0`、`m1`、…。フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let each := fun (f : Kind → Nat → String) => fs.zipIdx.map fun (k, j) => f k j
  { tag, ty := name
    uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (each fun k j => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (each fun f j => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := fun p => "/".intercalate (each fun f j => f.view s!"{p}.m{j}")
    shown := fun k => "/".intercalate (each fun f j => f.shown (slot k j))
    picks := [0, 1] }

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag : String) (e : Kind) (n : Nat) : Kind :=
  { tag, ty := s!"{e.ty}[{n}]", uses := e.uses
    lit := fun k => "[" ++ ", ".intercalate ((List.range n).map fun i => e.lit (slot k i)) ++ "]"
    view := fun p => "/".intercalate ((List.range n).map fun i => e.view s!"{p}[{i}]")
    shown := fun k => "/".intercalate ((List.range n).map fun i => e.shown (slot k i))
    picks := [0, 1] }

/-- スライス（長さは、番号で変わる） -/
def slice (tag : String) (e : Kind) : Kind :=
  let size := fun k => 2 + k % 2
  { tag, ty := s!"{e.ty}[]", uses := e.uses
    lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
    view := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1))
    picks := [0, 1] }

/-- `int` のポインタ（番号ごとに違うグローバルの要素を指す） -/
def ref : Kind :=
  { tag := "ref", ty := "int*", uses := ["int[8] pool = [" ++ ", ".intercalate ((List.range 8).map fun i => toString (5000 + i * 3)) ++ "];"]
    lit := fun k => s!"&pool[{k % 8}]", view := fun p => hole s!"*({p})", shown := fun k => toString (5000 + k % 8 * 3) }

/-- 値だけのenum（値は、番号の並びと違う） -/
def tone : Kind :=
  let tones := [("Do", 3), ("Re", 10), ("Mi", 250), ("Fa", 70000), ("So", 5)]
  let pick := fun k => tones.getD (k % 5) ("Do", 3)
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (pick k).1, view := fun p => hole s!"{p} as int", shown := fun k => toString (pick k).2 }

/-- ペイロード付きenum -/
def shape : Kind :=
  { tag := "shape", ty := "Shape"
    uses := ["enum Shape { Dot, Circle(long), Named(string) }",
      block "string show_shape(Shape s)" [
        "match (s) {", "    Shape::Dot => { return \"dot\"; },", "    Shape::Circle(r) => { return \"circle({r})\"; },",
        "    Shape::Named(n) => { return \"named({n})\"; },", "}", "return \"none\";"]]
    lit := fun k => match k % 3 with
      | 0 => "Shape::Dot"
      | 1 => s!"Shape::Circle({long.lit (k + 5)})"
      | _ => s!"Shape::Named({text.lit (k + 5)})"
    view := fun p => hole s!"show_shape({p})"
    shown := fun k => match k % 3 with
      | 0 => "dot"
      | 1 => s!"circle({long.shown (k + 5)})"
      | _ => s!"named({word (k + 5)})"
    picks := [0, 1, 2] }

/-- 集約とポインタの型（構造体は、大きさが3バイト、16バイト、24バイト、40バイトなど） -/
def aggregates : List Kind := [
  record "t3" [tiny, tiny, tiny], record "li" [long, int], record "df" [double, float], record "sti" [text, int], record "l3" [long, ulong, long],
  record "l5" [long, long, long, long, int], record "arr" [array "" int 3, tiny],
  array "int3" int 3, array "tiny5" tiny 5, array "rec2" (record "pair" [long, int]) 2, slice "ints" int, slice "texts" text, ref, tone, shape]

/-- 検査の対象にする型の全て -/
def kinds : List Kind := scalars ++ aggregates

-- 番号から決まる整数の値は、型の範囲に収まり、番号 `4` から `15` で重ならない
#guard nums.all fun n => (List.range 60).all fun k => n.ty.minVal ≤ n.value k && n.value k ≤ n.ty.maxVal
#guard nums.all fun n => (dedup ((List.range 12).map fun k => n.value (k + 4))).length == 12
-- 番号から決まる浮動小数の値は、丸めが入らずに、その型で表せる
#guard Float.FloatTy.all.all fun t => (List.range 20).all fun k => (floatNum t k).natAbs < 2 ^ (if t.fmt == Float.binary64 then 53 else 24)
-- 型の名前と検査の語は、1対1に対応する
#guard (dedup (kinds.map (·.tag))).length == kinds.length && (dedup (kinds.map (·.ty))).length == kinds.length

end CmVerify.Items.Cm.Call03
