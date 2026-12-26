import CmVerify.Gen.Basic
import CmVerify.Spec.Int
import CmVerify.Spec.Text

/-!
# 配列とスライスの要素の型と値の表

配列とスライスのメソッドの検査が、要素の型ごとに使う値の表である。
検査は、値を表の番号で指し、Cmのリテラルと、出力の表記の両方を、同じ表から作る。

- 番号 `0` の値は、型のゼロ値である（空のスライスの `pop()`、`first()`、`last()` の期待値に使う）
- 番号 `1` と `5` の整数は、下位の半分のビットが同じで、値が違う（要素を狭い整数として比べる誤りと、並べる誤りが見える）
- 番号 `2` から `4` は、全てのビットが1の値、最上位のビットだけの値、符号ビットの他が全て1の値である（符号の有無で順序が変わる）
- 浮動小数は値のビット列で、集約の型は全てのフィールドで、インターフェース値はメソッドの戻り値で、ポインタは指す先の値で出力する
- 値を作る関数（`gen_…`）は、値ごとに分岐を分ける（並んだ定数の型の変換が、1つにまとめられない）
-/

namespace CmVerify.Gen.Elements

open CmVerify.Spec

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 要素の値1つ分（Cmのリテラル、出力の表記、大小を決める数） -/
structure Val where
  lit : String
  out : String
  key : Int := 0
  deriving Repr, Inhabited

/-- 要素の型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 型の宣言と、`show_…` が使う宣言 -/
  uses : List String := []
  /-- `show_…` の本体（仮引数は `v`） -/
  view : List String
  vals : List Val
  /-- 文書が、番号 `0` の値を、型のゼロ値と定めているか -/
  zero : Bool := true
  deriving Inhabited

namespace Kind

/-- 番号 `n` の値（表の長さを超える番号は、先頭へ戻す） -/
def val (k : Kind) (n : Nat) : Val := k.vals[n % k.vals.length]!

/-- 番号 `a` の値が、番号 `b` の値と等しいか -/
def eq (k : Kind) (a b : Nat) : Bool := (k.val a).key == (k.val b).key

/-- 番号 `a` の値が、番号 `b` の値より小さいか -/
def lt (k : Kind) (a b : Nat) : Bool := (k.val a).key < (k.val b).key

/-- 番号から値を作る関数の宣言 -/
def genDecl (k : Kind) : String :=
  "\n".intercalate ([s!"{k.ty} gen_{k.tag}(int n) \{"] ++
    k.vals.zipIdx.map (fun (v, i) => s!"    if (n % {k.vals.length} == {i}) \{ {k.ty} r{i} = {v.lit}; return r{i}; }") ++
    [s!"    {k.ty} z = {(k.val 1).lit};", "    return z;", "}"])

/-- 値を文字列にする関数の宣言 -/
def showDecl (k : Kind) : String := "\n".intercalate ([s!"string show_{k.tag}({k.ty} v) \{"] ++ k.view.map ("    " ++ ·) ++ ["}"])

/-- スライスの長さと全ての要素を、1行の文字列にする関数の宣言 -/
def lineDecl (k : Kind) : String :=
  "\n".intercalate [s!"string line_{k.tag}({k.ty}[] xs) \{", "    int n = xs.len();", "    string s = \"{n}:\";", "    for (int i = 0; i < n; i++) {",
    s!"        {k.ty} e = xs[i];", s!"        s = s + \" \" + show_{k.tag}(e);", "    }", "    return s;", "}"]

/-- 検査に要る宣言 -/
def decls (k : Kind) : List String := k.uses ++ [k.genDecl, k.showDecl, k.lineDecl]

/-- 値の並びのリテラル -/
def arr (k : Kind) (ns : List Nat) : String := "[" ++ ", ".intercalate (ns.map fun n => (k.val n).lit) ++ "]"

/-- 長さと全ての要素の、出力の表記 -/
def line (k : Kind) (ns : List Nat) : String := " ".intercalate (s!"{ns.length}:" :: ns.map fun n => (k.val n).out)

end Kind

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数の値の表 -/
def intKind (name : String) (t : IntTy) : Kind :=
  let w := t.width
  let vs : List Int := [0, 5, if t.signed then -1 else t.maxVal, if t.signed then t.minVal else 2 ^ (w - 1),
    if t.signed then t.maxVal else 2 ^ (w - 1) - 1, 2 ^ (w / 2) + 5, 7, 100]
  { tag := name, ty := name, view := ["return \"{v}\";"], vals := vs.map fun v => { lit := toString v, out := toString v, key := v } }

/-- 浮動小数の値（全て、`float` でも正確に表せる） -/
def floats (unsigned : Bool) : List (String × Float) :=
  [("0.0", 0.0), ("1.5", 1.5)] ++ (if unsigned then [("0.25", 0.25), ("300.5", 300.5)] else [("-2.25", -2.25), ("-300.5", -300.5)]) ++
    [("4194304.5", 4194304.5), ("0.001953125", 0.001953125), ("7.0", 7.0), ("65536.25", 65536.25)]

/-- 浮動小数の値の表。

- `double` の側は、`float` では正確に表せない `16777217.0` を足す
- `double` には、`float` にすると `16777217.0` と区別できない `16777216.0` も足す（`udouble` では、リテラルに型の変換が付き、上の桁の同じ2つの定数の変換を、今の `cm` が1つにまとめるので、足さない） -/
def floatKind (name : String) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let vs := floats unsigned ++ (if double then [("16777217.0", 16777217.0)] else []) ++ if double && !unsigned then [("16777216.0", 16777216.0)] else []
  { tag := name, ty := name, view := [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return \"{b}\";"]
    vals := vs.map fun (s, v) =>
      { lit := s, out := toString (if double then v.toBits.toNat else v.toFloat32.toBits.toNat), key := (v * 1024.0).toInt64.toInt } }

def bool : Kind :=
  { tag := "bool", ty := "bool", view := ["return \"{v}\";"], vals := [⟨"false", "false", 0⟩, ⟨"true", "true", 1⟩] }

/-- `char` の値の表（最上位のビットが立つ値は、`as` で作る） -/
def char : Kind :=
  let vs := [("'\\0'", 0), ("'m'", 109), ("'a'", 97), ("200 as char", 200), ("'~'", 126), ("'M'", 77), ("' '", 32), ("255 as char", 255)]
  { tag := "char", ty := "char", view := ["int c = v as int;", "return \"{c}\";"], vals := vs.map fun (s, n) => { lit := s, out := toString n, key := n } }

/-- 文字列の値（片方がもう片方の先頭の部分になる組と、2バイト以上の文字を含む） -/
def words : List String := ["", "pear", "app", "zoo", "あめ", "apple", "Zed", "pea"]

/-- `string` の値の表（大小は、表の中で、前に並ぶ値の数で表す） -/
def text : Kind :=
  { tag := "string", ty := "string", view := ["return \"[{v}]\";"], zero := false
    vals := words.map fun w => { lit := "\"" ++ w ++ "\"", out := "[" ++ w ++ "]", key := (words.filter (Text.lt · w)).length } }

def int : Kind := intKind "int" .int
def long : Kind := intKind "long" .long
def tiny : Kind := intKind "tiny" .tiny
def utiny : Kind := intKind "utiny" .utiny
/-- 幅は `ulong` と同じである -/
def usize : Kind := intKind "usize" .ulong
def double : Kind := floatKind "double" true false
def ufloat : Kind := floatKind "ufloat" false true

/-- 値を比べられる要素の型 -/
def scalars : List Kind :=
  [tiny, utiny, intKind "short" .short, intKind "ushort" .ushort, int, intKind "uint" .uint, long, intKind "ulong" .ulong,
    floatKind "float" false false, ufloat, double, floatKind "udouble" true true, bool, char, text]

/-! ## 集約の型、ポインタ、値だけのenum -/

/-- 8バイトの構造体 -/
def pair : Kind :=
  { tag := "pair", ty := "Pair", uses := ["struct Pair { int x; int y; }"], view := ["return \"({v.x},{v.y})\";"]
    vals := [(0, 0), (1, -2), (70000, 4), (-5, 6), (2147483647, 8), (9, -2147483648)].map fun ((x, y) : Int × Int) =>
      { lit := s!"Pair\{x: {x}, y: {y}}", out := s!"({x},{y})" } }

/-- 24バイトの構造体 -/
def wide : Kind :=
  { tag := "wide", ty := "Wide", uses := ["struct Wide { long a; tiny b; long c; }"], view := ["return \"({v.a},{v.b},{v.c})\";"]
    vals := [(0, 0, 0), (-5000000001, 1, 11), (4294967301, -2, 12), (3, 3, -9000000000000000000), (4, -128, 14), (5, 5, 15)].map fun ((a, b, c) : Int × Int × Int) =>
      { lit := s!"Wide\{a: {a}, b: {b}, c: {c}}", out := s!"({a},{b},{c})" } }

/-- 文字列のフィールドを持つ構造体 -/
def named : Kind :=
  { tag := "named", ty := "Named", uses := ["struct Named { string name; int age; }"], view := ["return \"({v.name},{v.age})\";"]
    vals := [("", 0), ("Alice", 30), ("Bob", -25), ("あき", 35), ("Dan", 70000), ("Eve", 5)].map fun ((s, n) : String × Int) =>
      { lit := "Named{name: \"" ++ s ++ "\", age: " ++ toString n ++ "}", out := s!"({s},{n})" } }

/-- `typedef` のユニオン -/
def value : Kind :=
  { tag := "value", ty := "Value", uses := ["typedef Value = int | string;"]
    view := ["if (v is int) { int n = v as int; return \"int:{n}\"; }", "if (v is string) { string s = v as string; return \"string:{s}\"; }", "return \"?\";"]
    vals := [⟨"0 as Value", "int:0", 0⟩, ⟨"\"hello\" as Value", "string:hello", 0⟩, ⟨"-42 as Value", "int:-42", 0⟩, ⟨"\"あ\" as Value", "string:あ", 0⟩,
      ⟨"70000 as Value", "int:70000", 0⟩, ⟨"\"w\" as Value", "string:w", 0⟩] }

/-- ペイロード付きenum -/
def shape : Kind :=
  { tag := "shape", ty := "Figure", uses := ["enum Figure { Circle(int), Label(string), Empty }"]
    view := ["match (v) {", "    Figure::Circle(r) => { return \"circle:{r}\"; }", "    Figure::Label(s) => { return \"label:{s}\"; }",
      "    Figure::Empty => { return \"empty\"; }", "}", "return \"?\";"]
    vals := [⟨"Figure::Circle(0)", "circle:0", 0⟩, ⟨"Figure::Label(\"x\")", "label:x", 0⟩, ⟨"Figure::Circle(-7)", "circle:-7", 0⟩, ⟨"Figure::Empty", "empty", 0⟩,
      ⟨"Figure::Circle(70000)", "circle:70000", 0⟩, ⟨"Figure::Label(\"yy\")", "label:yy", 0⟩] }

/-- 固定長配列（2番目の要素は、ゼロ値の他は負の数にする） -/
def row : Kind :=
  { tag := "row", ty := "int[3]", view := ["return \"({v[0]},{v[1]},{v[2]})\";"]
    vals := [(0, 0, 0), (1, -2, 3), (4, -5, 6), (7, -8, 9), (70000, -70001, 12), (13, -14, 15)].map fun ((a, b, c) : Int × Int × Int) =>
      { lit := s!"[{a}, {b}, {c}]", out := s!"({a},{b},{c})" } }

/-- インターフェース値（大きさの違う2つの構造体） -/
def speak : Kind :=
  { tag := "speak", ty := "Speak", zero := false
    uses := ["interface Speak { long speak(); }", "struct Dog { long v; }", "struct Cat { tiny t; long a; long b; }",
      "impl Dog for Speak { long speak() { return self.v; } }", "impl Cat for Speak { long speak() { return self.a + self.b; } }"]
    view := ["long n = v.speak();", "return \"{n}\";"]
    vals := (List.range 6).map fun i =>
      if i % 2 == 0 then { lit := s!"Dog\{v: {5000000000 + i}} as Speak", out := toString (5000000000 + i) }
      else { lit := s!"Cat\{t: 1, a: {7000000000 * i}, b: {i}} as Speak", out := toString (7000000001 * i) } }

/-- スライスのスライス（長さの違う行） -/
def nest : Kind :=
  let rows : List (List Int) := [[], [1, 2], [-3], [4, 5, 6], [70000], [7, 8]]
  { tag := "nest", ty := "int[]", zero := false
    view := ["int n = v.len();", "string s = \"<\";", "for (int i = 0; i < n; i++) { int e = v[i]; s = s + \"{e};\"; }", "return s + \">\";"]
    vals := rows.map fun r => { lit := toString r, out := "<" ++ String.join (r.map fun n => s!"{n};") ++ ">" } }

/-- ポインタ -/
def ref : Kind :=
  { tag := "ref", ty := "int*", zero := false, uses := ["int[6] pool = [10, -11, 12, 70000, 14, 15];"], view := ["int n = *v;", "return \"{n}\";"]
    vals := [10, -11, 12, 70000, 14, 15].zipIdx.map fun ((n, i) : Int × Nat) => { lit := s!"&pool[{i}]", out := toString n } }

/-- 値だけのenum（並べる順は、割り当てた値の順） -/
def tone : Kind :=
  let vs : List (String × Int) := [("Do", 0), ("Re", -10), ("Mi", 70000), ("Fa", 2000000000), ("So", 200), ("La", 3)]
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (vs.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    view := ["int n = v as int;", "return \"{n}\";"], vals := vs.map fun (n, v) => { lit := s!"Tone::{n}", out := toString v, key := v } }

/-- 値を比べない要素の型（`tone` だけは、`==` と `<` で比べられる） -/
def groups : List Kind := [pair, wide, named, value, shape, row, speak, nest, ref, tone]

-- 型の名前から作る語は重ならない
#guard (dedup ((scalars ++ groups).map (·.tag))).length == scalars.length + groups.length
-- 1つの表の値は、出力の表記が全て違い、比べられる型では、大小を決める数も全て違う
#guard (scalars ++ groups).all fun k => (dedup (k.vals.map (·.out))).length == k.vals.length
#guard scalars.all fun k => (dedup (k.vals.map (·.key))).length == k.vals.length
-- 整数の番号 `1` と `5` は、下位の半分のビットが同じである
#guard (long.val 5).lit == "4294967301" && (int.val 5).lit == "65541" && (long.val 3).lit == "-9223372036854775808"
-- 文字列の順
#guard (words.mergeSort fun a b => !Text.lt b a) == ["", "Zed", "app", "apple", "pea", "pear", "zoo", "あめ"]
#guard (double.val 1).out == "4609434218613702656" && (ufloat.val 1).out == "1069547520"

end CmVerify.Gen.Elements
