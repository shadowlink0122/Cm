import CmVerify.Items.Cm.Call05.Base
import CmVerify.Spec.Float
import CmVerify.Str

/-!
# CM-CALL-05 の、値の型ごとの検査

キャプチャした値、ラムダの実引数、ラムダの戻り値が、型によらずに正しく届くことを確かめる。

値は、番号 `0`、`1`、`2` で指す。
整数は最小値、最大値、型の幅の全体を使う値で、浮動小数は丸めの入らない値である（ビット列で出力する）。
構造体、配列、スライス、enum、ユニオンは、中の全ての値を `/` で区切って出力する。

確かめたい値の両隣に、`long` の変数のキャプチャと、`long` の仮引数を置く。
キャプチャは先頭の引数として渡されるので、幅や個数の誤りがあると、両隣の値も変わる。
-/

namespace CmVerify.Items.Cm.Call05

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
  /-- ラムダの仮引数の型の書き方（配列とスライスは、`[` から始まる書き方を使う） -/
  param : String := ty
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 変数を出力するときの、補間の書き方 -/
  view : String → String := hole
  /-- ラムダの本体の中で出力するときの書き方（関数を呼ばずに出力できる型だけ） -/
  inside : Option (String → String) := none
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  deriving Inhabited

namespace Kind

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数（番号 `2` 以上は、型の幅の全体を使う値） -/
def integer (name : String) (t : IntTy) (base : Int) (step : Int := 1) : Kind :=
  let value := fun (k : Nat) => if k == 0 then t.minVal else if k == 1 then t.maxVal else base + step * k
  let lit := fun (k : Nat) =>
    let v := value k
    if v > IntTy.long.maxVal then s!"(0x{String.ofList (Nat.toDigits 16 v.toNat)} as {name})" else s!"(({v}) as {name})"
  { tag := name, ty := name, lit, inside := some hole, shown := fun k => toString (value k) }

def tiny : Kind := integer "tiny" .tiny (-100) 3
def utiny : Kind := integer "utiny" .utiny 200 3
def short : Kind := integer "short" .short (-30000) 7
def ushort : Kind := integer "ushort" .ushort 60000 7
def int : Kind := integer "int" .int (-2000000011) 77000003
def uint : Kind := integer "uint" .uint 4000000007 7000003
def long : Kind := integer "long" .long (-5000000000000000021) 70000000000000019
def ulong : Kind := integer "ulong" .ulong 10000000000000000057 70000000000000019
def isize : Kind := integer "isize" .long (-4300000000000002857) 70000000000000019
def usize : Kind := integer "usize" .ulong 9900000000000000031 70000000000000019

def bool : Kind := { tag := "bool", ty := "bool", lit := fun k => toString (k % 2 == 1), inside := some hole, shown := fun k => toString (k % 2 == 1) }

def char : Kind :=
  let c := fun (k : Nat) => String.singleton (Char.ofNat (112 + k))
  { tag := "char", ty := "char", lit := fun k => s!"'{c k}'", inside := some hole, shown := c }

/-- 浮動小数（値は、`8` を分母にした分子で決め、ビット列で出力する） -/
def floating (name : String) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let num := fun (k : Nat) =>
    let v : Nat := (k + 1) * (if double then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
    if !unsigned && k % 2 == 1 then -(v : Int) else v
  let text := fun (v : Int) => (if v < 0 then "-" else "") ++ s!"{v.natAbs / 8}." ++ Str.padLeft (toString (v.natAbs % 8 * 125)) 3 '0'
  { tag := name, ty := name
    uses := [fn s!"{bits} fn_bits_{name}({name} v)" [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return b;"]]
    lit := fun k => if name == "double" then text (num k) else s!"(({text (num k)}) as {name})"
    view := fun p => hole s!"fn_bits_{name}({p})"
    shown := fun k => toString (Float.ofRat (if double then Float.binary64 else Float.binary32) (num k) 8 false) }

def float : Kind := floating "float" false false
def double : Kind := floating "double" true false
def ufloat : Kind := floating "ufloat" false true
def udouble : Kind := floating "udouble" true true

/-- 文字列（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def text : Kind :=
  let word := fun (k : Nat) => if k == 0 then "" else if k == 1 then "あい" else s!"word{k * k * k}"
  let v := fun p => "[" ++ hole p ++ "]"
  { tag := "string", ty := "string", lit := fun k => "\"" ++ word k ++ "\"", view := v, inside := some v, shown := fun k => "[" ++ word k ++ "]" }

/-! ## ポインタと関数ポインタ -/

/-- ポインタ（指す先の値で出力する） -/
def ref : Kind :=
  let v := fun p => hole s!"*({p})"
  { tag := "ref", ty := "int*", inner := "IntRef", uses := ["typedef IntRef = int*;", "int[8] kind_pool = [5000, 5003, 5006, 5009, 5012, 5015, 5018, 5021];"]
    lit := fun k => s!"&kind_pool[{k % 8}]", view := v, inside := some v, shown := fun k => toString (5000 + k % 8 * 3) }

/-- 構造体へのポインタ -/
def nodeRef : Kind :=
  let v := fun p => hole s!"{p}->a" ++ "/" ++ hole s!"{p}->b"
  { tag := "node_ref", ty := "Node*", inner := "NodeRef"
    uses := ["struct Node { long a; int b; }", "typedef NodeRef = Node*;",
      "Node[3] kind_nodes = [Node{a: -5000000001, b: 7}, Node{a: 5000000002, b: 8}, Node{a: 5000000003, b: -9}];"]
    lit := fun k => s!"&kind_nodes[{k % 3}]", view := v, inside := some v
    shown := fun k => ["-5000000001/7", "5000000002/8", "5000000003/-9"].getD (k % 3) "" }

/-! ## 構造体、配列、スライス -/

/-- 中の `j` 番目に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 2

/-- 中の値を `/` で区切った、出力の書き方 -/
def joined (es : List (Kind × String)) (p : String) : String := "/".intercalate (es.map fun (e, at') => e.view (p ++ at'))

/-- 本体の中での書き方（全ての要素が、関数を呼ばずに出力できるときだけ） -/
def joinedInside (es : List (Kind × String)) : Option (String → String) :=
  if es.all (·.1.inside.isSome) then some (joined es) else none

/-- 構造体（フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let fields := fs.zipIdx.map fun (k, j) => (k, s!".m{j}")
  { tag, ty := name
    uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (fs.zipIdx.map fun (k, j) => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (fs.zipIdx.map fun (f, j) => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := joined fields, inside := joinedInside fields
    shown := fun k => "/".intercalate (fs.zipIdx.map fun (f, j) => f.shown (slot k j)) }

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag name : String) (e : Kind) (n : Nat) : Kind :=
  let es := (List.range n).map fun i => (e, s!"[{i}]")
  { tag, ty := s!"{e.ty}[{n}]", inner := name, param := s!"[{e.ty}; {n}]", uses := e.uses ++ [s!"typedef {name} = {e.ty}[{n}];"]
    lit := fun k => "[" ++ ", ".intercalate ((List.range n).map fun i => e.lit (slot k i)) ++ "]"
    view := joined es, inside := joinedInside es
    shown := fun k => "/".intercalate ((List.range n).map fun i => e.shown (slot k i)) }

/-- スライス（長さは、番号で変わる。長さと、両端の要素を出力する） -/
def slice (tag name : String) (e : Kind) : Kind :=
  let size := fun (k : Nat) => 2 + k
  let v := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
  { tag, ty := s!"{e.ty}[]", inner := name, param := s!"[{e.ty}]", uses := e.uses ++ [s!"typedef {name} = {e.ty}[];"]
    lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
    view := v, inside := e.inside.map fun _ => v
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1)) }

/-! ## enumとユニオン -/

/-- 値だけのenum -/
def tone : Kind :=
  let tones := [("Do", "3"), ("Re", "-250"), ("Mi", "70000")]
  let at' := fun k => tones.getD (k % 3) ("Do", "3")
  let v := fun p => hole s!"{p} as int"
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (at' k).1, view := v, inside := some v, shown := fun k => (at' k).2 }

/-- ペイロード付きenum -/
def shape : Kind :=
  { tag := "shape", ty := "Shape"
    uses := ["enum Shape { Dot, Circle(long), Named(string) }",
      fn "string fn_show_shape(Shape s)" ["match (s) {", "    Shape::Dot => { return \"dot\"; }", "    Shape::Circle(r) => { return \"circle({r})\"; }",
        "    Shape::Named(n) => { return \"named({n})\"; }", "}", "return \"none\";"]]
    lit := fun k => ["Shape::Dot", "Shape::Circle(-5000000001)", "Shape::Named(\"nm\")"].getD (k % 3) ""
    view := fun p => hole s!"fn_show_shape({p})", shown := fun k => ["dot", "circle(-5000000001)", "named(nm)"].getD (k % 3) "" }

/-- `typedef` のユニオン -/
def either : Kind :=
  { tag := "either", ty := "Either"
    uses := ["typedef Either = long | string;",
      fn "string fn_show_either(Either u)" ["if (u is long) { long v = u as long; return \"long({v})\"; }", "string t = u as string;", "return \"string({t})\";"]]
    lit := fun k => ["((-5000000001) as Either)", "(\"uv\" as Either)", "((5000000007) as Either)"].getD (k % 3) ""
    view := fun p => hole s!"fn_show_either({p})", shown := fun k => ["long(-5000000001)", "string(uv)", "long(5000000007)"].getD (k % 3) "" }

/-! ## 一覧 -/

/-- 数値、`bool`、`char`、`string` -/
def scalars : List Kind := [tiny, utiny, short, ushort, int, uint, long, ulong, isize, usize, float, double, ufloat, udouble, bool, char, text]

/-- ポインタ、構造体、配列、スライス、enum、ユニオン -/
def objects : List Kind := [ref, nodeRef,
  record "byte" [tiny], record "pair" [long, ulong], record "floats" [float, float, float], record "mix" [tiny, double, short, text],
  record "large" [long, ulong, long, ulong, int],
  array "three_ints" "ThreeInts" int 3, array "two_texts" "TwoTexts" text 2, array "two_pairs" "TwoPairs" (record "duo" [int, long]) 2,
  slice "ints" "Ints" int, slice "texts" "Texts" text, tone, shape, either]

/-- 型の全て -/
def all : List Kind := scalars ++ objects

end Kind

-- 型の名前と検査の語は、1対1に対応する
#guard (dedup (Kind.all.map (·.tag))).length == Kind.all.length && (dedup (Kind.all.map (·.ty))).length == Kind.all.length
-- 番号ごとの表記は、3つとも違う（`bool` は2つの値しか無い）
#guard Kind.all.all fun k => k.tag == "bool" || (dedup ((List.range 3).map k.shown)).length == 3

/-! ## 検査 -/

/--
確かめたい変数 `v` と、両隣の `long` の変数 `left` と `right` をキャプチャして、`v` を返すラムダの文。
ラムダは、受け取った値と両隣を出力する。
-/
def captureLambda (k : Kind) (v : String) : List String :=
  let shown := match k.inside with
    | some view => " " ++ view v
    | none => ""
  braces s!"const {k.inner}*(long) take = (long key) =>" [say (hole "left" ++ shown ++ " " ++ hole "right" ++ " " ++ hole "key"), s!"return {v};"] ";"

/-- `captureLambda` を1回呼び出したときの行 -/
def captureLines (k : Kind) (left right key : Int) (n : Nat) : List String :=
  let shown := if k.inside.isSome then " " ++ k.shown n else ""
  [s!"{left}{shown} {right} {key}", k.shown n]

/-- `captureLambda` の結果を、変数 `r` へ入れて出力する文 -/
def callTake (k : Kind) (r : String) (key : Int) : List String := [s!"{k.ty} {r} = take({key});", say (k.view r)]

/-- キャプチャする変数の場所ごとの検査（呼び出した後に変数を書き換えて、もう一度呼び出す） -/
def placeCases (k : Kind) : List ExecCase :=
  let sides := ["long left = -7000000001;", "long right = 9000000002;"]
  let first := callTake k "r1" 5000000003 ++ ["v = w;", "left = 11;"] ++ callTake k "r2" (-5000000004)
  let lines := fun a b => captureLines k (-7000000001) 9000000002 5000000003 a ++ captureLines k 11 9000000002 (-5000000004) b
  [ -- ローカル変数
    plain s!"capture_{k.tag}_local" (sides ++ [s!"{k.ty} v = {k.lit 0};", s!"{k.ty} w = {k.lit 1};"] ++ captureLambda k "v" ++ first) (lines 0 1) k.uses,
    -- 関数の仮引数
    plain s!"capture_{k.tag}_param" [s!"{k.ty} a = {k.lit 1};", s!"{k.ty} b = {k.lit 2};", s!"fn_capture_{k.tag}(-7000000001, a, b, 9000000002);"]
      (lines 1 2) (k.uses ++ [fn s!"void fn_capture_{k.tag}(long left, {k.ty} v, {k.ty} w, long right)" (captureLambda k "v" ++ first)]),
    -- グローバル変数
    plain s!"capture_{k.tag}_global"
      ([s!"{k.ty} start = {k.lit 2};", s!"g_{k.tag} = start;"] ++ sides ++ captureLambda k s!"g_{k.tag}" ++ callTake k "r1" 5000000003
        ++ [s!"{k.ty} w = {k.lit 0};", s!"g_{k.tag} = w;", "left = 11;"] ++ callTake k "r2" (-5000000004))
      (lines 2 0) (k.uses ++ [s!"{k.ty} g_{k.tag} = {k.lit 1};"])]

/-- 仮引数と戻り値の検査（仮引数を3つにして、順番の誤りも見つける） -/
def argumentCase (k : Kind) : ExecCase :=
  let shown := match k.inside with
    | some view => " " ++ view "v"
    | none => ""
  let line := fun (a z : Int) n => [s!"{a}{if k.inside.isSome then " " ++ k.shown n else ""} {z}", k.shown n]
  plain s!"arg_{k.tag}"
    (braces s!"const {k.inner}*(long, {k.inner}, long) echo = (long a, {k.param} v, long z) =>" [say (hole "a" ++ shown ++ " " ++ hole "z"), "return v;"] ";"
      ++ [s!"{k.ty} x = {k.lit 1};", s!"{k.ty} y = {k.lit 2};", s!"{k.ty} r1 = echo(-7000000001, x, 9000000002);", say (k.view "r1"),
        s!"{k.ty} r2 = echo(5000000003, y, -1);", say (k.view "r2")])
    (line (-7000000001) 9000000002 1 ++ line 5000000003 (-1) 2) k.uses

/-- 入れ子のラムダと、即時の呼び出しの検査（内側のラムダだけが `v` を使う） -/
def nestedCase (k : Kind) : ExecCase :=
  plain s!"nested_{k.tag}"
    ([s!"{k.ty} v = {k.lit 2};", "long left = -7000000001;"]
      ++ braces s!"const {k.inner}*(long) outer = (long key) =>"
        (braces s!"const {k.inner}*(long) deep = (long more) =>" [say (hole "left" ++ " " ++ hole "key" ++ " " ++ hole "more"), "return v;"] ";"
          ++ ["return deep(key + 1);"]) ";"
      ++ [s!"{k.ty} r1 = outer(5000000003);", say (k.view "r1"), s!"{k.ty} w = {k.lit 1};", "v = w;", s!"{k.ty} r2 = outer(8);", say (k.view "r2"),
        s!"{k.ty} r3 = ((long key) => v)(1);", say (k.view "r3")])
    ["-7000000001 5000000003 5000000004", k.shown 2, "-7000000001 8 9", k.shown 1, k.shown 1] k.uses

end CmVerify.Items.Cm.Call05
