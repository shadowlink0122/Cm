import CmVerify.Items.Cm.Call04.Base
import CmVerify.Spec.Float.Cast
import CmVerify.Str

/-!
# CM-CALL-04 の引数と戻り値の型

引数と戻り値の型ごとに、番号で決まる値の、Cmの式と出力の表記を1つの表（`Kind`）にする。

- 番号 `0` から `2` の整数は、最小値、最大値、`-1`（符号なしの型は、最大値の1つ前）で、番号 `3` からの整数は、型の幅の全体を使う違う値である
- 浮動小数は、番号ごとに違う、丸めの入らない値にして、ビット列で出力する
- ポインタは、指す先の値で出力する
- 構造体、配列、スライス、enum、ユニオンは、中の全ての値を `/` で区切って出力する
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen
open CmVerify.Spec

/-- 型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 関数ポインタの型の中に書く名前（配列、スライス、ポインタの型は、別名を使う） -/
  inner : String := ty
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 式を出力するときの、補間の書き方 -/
  view : String → String := hole
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 検査に使う番号 -/
  picks : List Nat := [0, 1, 3]
  deriving Inhabited

namespace Kind

/-- 別名を付けた型 -/
def named (k : Kind) (name : String) : Kind := { k with inner := name, uses := k.uses ++ [s!"typedef {name} = {k.ty};"] }

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数の番号 `3` からの値は `k * mul + base` である -/
def integer (name : String) (t : IntTy) (mul : Nat) (base : Int) : Kind :=
  let value := fun (k : Nat) => (([t.minVal, t.maxVal, if t.signed then -1 else t.maxVal - 1] : List Int)[k]?).getD ((k : Int) * mul + base)
  let lit := fun (k : Nat) =>
    let v := value k
    if name == "int" then toString v
    else if v > IntTy.long.maxVal then s!"(0x{String.ofList (Nat.toDigits 16 v.toNat)} as {name})"
    else s!"(({v}) as {name})"
  { tag := name, ty := name, lit, shown := fun k => toString (value k), picks := [0, 1, 2, 3] }

def tiny : Kind := integer "tiny" .tiny 3 (-121)
def utiny : Kind := integer "utiny" .utiny 3 197
def short : Kind := integer "short" .short 1211 (-32001)
def ushort : Kind := integer "ushort" .ushort 1211 52001
def int : Kind := integer "int" .int 77000003 (-2050000763)
def uint : Kind := integer "uint" .uint 40000037 3147000000
def long : Kind := integer "long" .long 170000000000000019 (-4500000000000002857)
def ulong : Kind := integer "ulong" .ulong 170000000000000019 10000000000000000000
def isize : Kind := integer "isize" .long 170000000000000019 (-4300000000000002857)
def usize : Kind := integer "usize" .ulong 170000000000000019 9900000000000000000

def bool : Kind := { tag := "bool", ty := "bool", lit := fun k => toString (k % 2 == 1), shown := fun k => toString (k % 2 == 1) }

def char : Kind :=
  { tag := "char", ty := "char", lit := fun k => s!"'{Char.ofNat (97 + k % 26)}'", shown := fun k => String.singleton (Char.ofNat (97 + k % 26)) }

/-- 浮動小数の値の、`8` を分母にした分子（`float` は24ビット、`double` は53ビットに収まる） -/
def floatNum (double unsigned : Bool) (k : Nat) : Int :=
  let v : Nat := (k + 1) * (if double then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
  if !unsigned && k % 2 == 1 then -(v : Int) else v

/-- 浮動小数のリテラル（小数部は3桁で、値を正確に表す） -/
def floatLit (v : Int) : String :=
  (if v < 0 then "-" else "") ++ toString (v.natAbs / 8) ++ "." ++ Str.padLeft (toString (v.natAbs % 8 * 125)) 3 '0'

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
def word (k : Nat) : String := if k == 0 then "" else if k == 1 then "あい" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string", lit := fun k => "\"" ++ word k ++ "\"", view := fun p => "[" ++ hole p ++ "]", shown := fun k => "[" ++ word k ++ "]" }

/-! ## ポインタと関数ポインタ -/

/-- ポインタの指す先 -/
def pool : String := "int[8] kind_pool = [5000, 5003, 5006, 5009, 5012, 5015, 5018, 5021];"

def ref : Kind :=
  { tag := "ref", ty := "int*", uses := [pool], lit := fun k => s!"&kind_pool[{k % 8}]", view := fun p => hole s!"*({p})"
    shown := fun k => toString (5000 + k % 8 * 3) : Kind }.named "IntRef"

def anyRef : Kind :=
  { tag := "anyref", ty := "void*", uses := [pool], lit := fun k => s!"((&kind_pool[{k % 8}]) as void*)", view := fun p => hole s!"*({p} as int*)"
    shown := fun k => toString (5000 + k % 8 * 3) : Kind }.named "AnyRef"

/-- 関数ポインタ -/
def func : Kind :=
  { tag := "func", ty := "int*(int)", uses := fnDecls, lit := fun k => s!"fn_{k % 4 + 1}", view := fun p => hole s!"{p}(9)", shown := fun k => s!"9{k % 4 + 1}" : Kind }.named "FnValue"

/-! ## 構造体 -/

/-- 中の `j` 番目に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 3

/-- 構造体（フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let each := fun (f : Kind → Nat → String) => fs.zipIdx.map fun (k, j) => f k j
  { tag, ty := name
    uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (each fun k j => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (each fun f j => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := fun p => "/".intercalate (each fun f j => f.view s!"{p}.m{j}")
    shown := fun k => "/".intercalate (each fun f j => f.shown (slot k j)), picks := [0, 1] }

/-- 構造体へのポインタ -/
def recordRef : Kind :=
  let r := record "target" [long, int]
  { tag := "record_ref", ty := s!"{r.ty}*", uses := r.uses ++ [s!"{r.ty}[3] kind_targets = [" ++ ", ".intercalate ([0, 1, 2].map r.lit) ++ "];"]
    lit := fun k => s!"&kind_targets[{k % 3}]", view := fun p => hole s!"{p}->m0" ++ "/" ++ hole s!"{p}->m1", shown := fun k => r.shown (k % 3)
    picks := [0, 1, 2] : Kind }.named "TargetRef"

/-! ## 配列とスライス -/

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag name : String) (e : Kind) (n : Nat) : Kind :=
  let each := fun (f : Nat → String) => (List.range n).map f
  { tag, ty := s!"{e.ty}[{n}]", uses := e.uses, lit := fun k => "[" ++ ", ".intercalate (each fun i => e.lit (slot k i)) ++ "]"
    view := fun p => "/".intercalate (each fun i => e.view s!"{p}[{i}]"), shown := fun k => "/".intercalate (each fun i => e.shown (slot k i))
    picks := [0, 1] : Kind }.named name

/-- スライス（長さは、番号で変わる） -/
def slice (tag name : String) (e : Kind) : Kind :=
  let size := fun k => 2 + k % 2
  { tag, ty := s!"{e.ty}[]", uses := e.uses, lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
    view := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1)), picks := [0, 1] : Kind }.named name

/-! ## enumとユニオン -/

/-- 値だけのenum -/
def tone : Kind :=
  let tones := [("Do", "3"), ("Re", "10"), ("Mi", "250"), ("Fa", "70000")]
  let at' := fun k => tones.getD (k % 4) ("Do", "3")
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (at' k).1, view := fun p => hole s!"{p} as int", shown := fun k => (at' k).2, picks := [0, 1, 2, 3] }

/-- ペイロード付きenum -/
def shape : Kind :=
  { tag := "shape", ty := "Shape"
    uses := ["enum Shape { Dot, Circle(long), Named(string) }",
      fn "string show_shape(Shape s)" ["match (s) {", "    Shape::Dot => { return \"dot\"; }", "    Shape::Circle(r) => { return \"circle({r})\"; }",
        "    Shape::Named(n) => { return \"named({n})\"; }", "}", "return \"none\";"]]
    lit := fun k => match k % 3 with | 0 => "Shape::Dot" | 1 => s!"Shape::Circle({long.lit (k + 3)})" | _ => s!"Shape::Named({text.lit (k + 3)})"
    view := fun p => hole s!"show_shape({p})"
    shown := fun k => match k % 3 with | 0 => "dot" | 1 => s!"circle({long.shown (k + 3)})" | _ => s!"named({word (k + 3)})"
    picks := [0, 1, 2] }

/-- `typedef` のユニオン -/
def either : Kind :=
  { tag := "either", ty := "Either"
    uses := ["typedef Either = long | string;",
      fn "string show_either(Either u)" ["if (u is long) { long v = u as long; return \"long({v})\"; }", "string t = u as string;", "return \"string({t})\";"]]
    lit := fun k => if k % 2 == 0 then s!"({long.lit (k + 3)} as Either)" else s!"({text.lit (k + 3)} as Either)"
    view := fun p => hole s!"show_either({p})"
    shown := fun k => if k % 2 == 0 then s!"long({long.shown (k + 3)})" else s!"string({word (k + 3)})", picks := [0, 1] }

/-! ## まとまり -/

/-- 整数、浮動小数、`bool`、`char`、`string` -/
def scalars : List Kind := [tiny, utiny, short, ushort, int, uint, long, ulong, isize, usize, float, double, ufloat, udouble, bool, char, text]

/-- ポインタ、関数ポインタ、スライス、値だけのenum -/
def references : List Kind := [ref, anyRef, func, recordRef, slice "ints" "Ints" int, slice "texts" "Texts" text, tone]

/-- フィールドが `int` 1つだけの構造体 -/
def single : Kind := record "single" [int]

/-- 16バイトの構造体（レジスタ2つで渡る） -/
def pair : Kind := record "pair" [long, ulong]

/-- 浮動小数3つの構造体（arm64では、浮動小数のレジスタ3つで渡る） -/
def floats : Kind := record "floats" [float, float, float]

/-- 24バイトの構造体（arm64では、場所を指すポインタで渡る） -/
def triple : Kind := record "triple" [long, long, long]

/-- 128バイトの構造体 -/
def large : Kind := record "large" (List.replicate 16 long)

def threeInts : Kind := array "three_ints" "ThreeInts" int 3

/-- 値で受け渡しする、2つ以上の値を持つ型 -/
def aggregates : List Kind := [
  record "byte" [tiny], single, pair, floats, triple, record "mix" [tiny, double, short, text], large,
  threeInts, shape, either]

/-- 型の全て -/
def all : List Kind := scalars ++ references ++ aggregates

end Kind

-- 番号から決まる浮動小数の値は、丸めが入らずに、その型で表せる（検査で使う番号は、`30` より小さい）
#guard (List.range 30).all fun k => (Kind.floatNum false false k).natAbs < 2 ^ 24 && (Kind.floatNum true false k).natAbs < 2 ^ 53
-- 型の名前と検査の語は、1対1に対応する
#guard (dedup (Kind.all.map (·.tag))).length == Kind.all.length && (dedup (Kind.all.map (·.ty))).length == Kind.all.length
-- 番号ごとの表記は、使う番号の中で重ならない（`bool` は2つの値しか無い）
#guard Kind.all.all fun k => k.tag == "bool" || (dedup (k.picks.map k.shown)).length == k.picks.length

end CmVerify.Items.Cm.Call04
