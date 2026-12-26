import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Grid.Test

/-!
# CM-MEM-02 の、検査に共通の部品

要素の型ごとの、値の作り方と出力の書き方を置く。

配列の要素には、番号（`1` 以上の自然数）で決まる値を入れる。
番号は、要素の位置から決めるので、位置が違えば、番号も値も違う（値の種類が足りない型は、番号を型ごとの周期で折り返す）。
初期化子の無い宣言の要素（ゼロ値）は、番号が無いものとして表す。

- Cmのプログラムでは、番号から値を作る関数（`gen_int(k)` など）を、型ごとに宣言して使う
- Leanでは、同じ式で値を求めて、出力の表記にする（`Elem.shown`）
- 浮動小数は、番号から決めたビット列を値にして、ビット列で出力する
- ポインタは、番号で決まるグローバルの配列の要素を指し、指す先の値で出力する（`null` は `0` と出力する）
- 構造体は、4つのフィールドを `/` で区切って出力する

期待値は、どの検査でも、`Spec/Grid.lean` の配列の値（`Spec.Grid`）から求める。
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列 `s` が `sub` を含むかどうか -/
def hasText (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- 補間の中に式 `e` を書く（`{e}`） -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 文字列を1行に出力する文（`text` は、補間を含むCmの文字列の中身） -/
def printLine (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 文字列を、改行なしで出力する文 -/
def printPart (text : String) : String := "print(\"" ++ text ++ "\");"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def printAll (exprs : List String) : String := printLine (" ".intercalate (exprs.map hole))

/-- 文の並びを、1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 要素の型 -/
inductive Elem where
  | tiny
  | utiny
  | short
  | ushort
  | int
  | uint
  | long
  | ulong
  | bool
  | char
  | float
  | ufloat
  | double
  | udouble
  | text
  | record
  | ref
  | tone
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Elem

/-- 全ての要素の型 -/
def all : List Elem :=
  [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong, .bool, .char,
   .float, .ufloat, .double, .udouble, .text, .record, .ref, .tone]

/-- 整数の8つの型 -/
def integers : List Elem := [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong]

/-- 要素の幅が違う型（1バイト、2バイト、4バイト、8バイト、32バイト） -/
def widths : List Elem := [.tiny, .short, .int, .long, .record]

/-- 検査の名前に使う名前 -/
def tag : Elem → String
  | .tiny => "tiny"
  | .utiny => "utiny"
  | .short => "short"
  | .ushort => "ushort"
  | .int => "int"
  | .uint => "uint"
  | .long => "long"
  | .ulong => "ulong"
  | .bool => "bool"
  | .char => "char"
  | .float => "float"
  | .ufloat => "ufloat"
  | .double => "double"
  | .udouble => "udouble"
  | .text => "string"
  | .record => "struct"
  | .ref => "pointer"
  | .tone => "enum"

/-- Cmのソースでの型の名前（ポインタは `typedef` の別名、構造体とenumは宣言した名前） -/
def ty : Elem → String
  | .text => "string"
  | .record => "Rec"
  | .ref => "IntRef"
  | .tone => "Tone"
  | e => e.tag

/-- 整数の型なら、意味論の定義での型 -/
def intTy : Elem → Option IntTy
  | .tiny => some .tiny
  | .utiny => some .utiny
  | .short => some .short
  | .ushort => some .ushort
  | .int => some .int
  | .uint => some .uint
  | .long => some .long
  | .ulong => some .ulong
  | _ => none

/-- 整数の型の値を決める式（番号 `k` の値は `k * mul + base`） -/
structure Linear where
  mul : Nat
  base : Int
  deriving Repr, BEq, Inhabited

/-- 番号 `k` の値 -/
def Linear.value (f : Linear) (k : Nat) : Int := (k : Int) * (f.mul : Int) + f.base

/-- 整数の型の、値を決める式（正と負の値を持ち、`0` にならず、型の幅の全体を使う） -/
def linear : Elem → Option Linear
  | .tiny => some { mul := 2, base := -101 }
  | .utiny => some { mul := 2, base := 1 }
  | .short => some { mul := 211, base := -30001 }
  | .ushort => some { mul := 211, base := 1001 }
  | .int => some { mul := 7000003, base := -1750000763 }
  | .uint => some { mul := 4000037, base := 2147000000 }
  | .long => some { mul := 30000000000000019, base := -4500000000000002857 }
  | .ulong => some { mul := 30000000000000019, base := 9000000000000000000 }
  | _ => none

/-- 番号の周期（番号は `1` からこの数までを使う。値の種類が足りない型は、この数で折り返す） -/
def period : Elem → Nat
  | .tiny => 114
  | .utiny => 127
  | .short => 297
  | .ushort => 300
  | .int => 500
  | .uint => 500
  | .long => 300
  | .ulong => 300
  | .bool => 500
  | .char => 94
  | .float => 500
  | .ufloat => 500
  | .double => 500
  | .udouble => 500
  | .text => 500
  | .record => 114
  | .ref => 63
  | .tone => 500

/-- `bool` の番号 `k` の値 -/
def boolValue (k : Nat) : Bool := (k * 7 + 3) % 5 < 2

/-- `char` の番号 `k` の値（文字コード。表示できるASCIIの範囲にする） -/
def charCode (k : Nat) : Nat := k + 32

/-- `float` と `ufloat` の番号 `k` の値のビット列（`1.0` より大きい正規化数） -/
def floatBits (k : Nat) : Nat := 1065353216 + k * 4099

/-- `double` と `udouble` の番号 `k` の値のビット列（`1.0` より大きい正規化数） -/
def doubleBits (k : Nat) : Nat := 4607182418800017408 + k * 4503599627370497

/-- `string` の番号 `k` の値 -/
def word (k : Nat) : String := s!"w{k}"

/-- ポインタが指す先の配列の、要素の数 -/
def poolSize : Nat := 64

/-- ポインタが指す先の配列の、`k` 番目の要素の値 -/
def poolValue (k : Nat) : Nat := 5000 + k * 3

/-- enumのバリアントの名前と値 -/
def tones : List (String × Nat) := [("Do", 3), ("Re", 10), ("Mi", 250), ("Fa", 70000), ("So", 5)]

/-- enumの番号 `k` の値（バリアントの名前と値） -/
def toneAt (k : Nat) : String × Nat := tones.getD (k % tones.length) ("Do", 3)

/-- 整数の型の、番号 `k` の値 -/
def intValue (e : Elem) (k : Nat) : Int := (e.linear.map (·.value k)).getD 0

/-- 構造体の番号 `k` の値（4つのフィールド） -/
def recFields (k : Nat) : List Int := [Elem.long.intValue k, Elem.int.intValue k, (k : Int), Elem.tiny.intValue k]

/--
要素の出力の表記。
`none` は、ゼロ値（初期化子の無い宣言の要素）である。
enumのゼロ値は文書に規則が無いので、使わない（`0` を入れておく）。
-/
def shown (e : Elem) (c : Option Nat) : String :=
  match e, c with
  | .bool, some k => toString (boolValue k)
  | .bool, none => "false"
  | .char, some k => toString (charCode k)
  | .float, some k | .ufloat, some k => toString (floatBits k)
  | .double, some k | .udouble, some k => toString (doubleBits k)
  | .text, some k => s!"[{word k}]"
  | .text, none => "[]"
  | .record, some k => "/".intercalate ((recFields k).map toString)
  | .record, none => "0/0/0/0"
  | .ref, some k => toString (poolValue k)
  | .tone, some k => toString (toneAt k).2
  | e, some k => toString (e.intValue k)
  | _, none => "0"

/-- 整数の値を、`long` か `ulong` の式に書く（負の値は、引き算にする） -/
def wideTerm (wide : String) (acc : String) (v : Int) : String :=
  if v < 0 then s!"{acc} - ({v.natAbs} as {wide})" else s!"{acc} + ({v.natAbs} as {wide})"

/-- 整数の型の、番号から値を作る関数 -/
def intGen (e : Elem) : String :=
  match e.linear with
  | none => ""
  | some f =>
    let wide := if e == .ulong then "ulong" else "long"
    let product := s!"(k as {wide}) * ({f.mul} as {wide})"
    let ret := if e == .long || e == .ulong then "return v;" else s!"return v as {e.ty};"
    "\n".intercalate [
      s!"{e.ty} gen_{e.tag}(int k) \{",
      s!"    {wide} v = {wideTerm wide product f.base};",
      s!"    {ret}",
      "}" ]

/-- 浮動小数の型の、ビット列を持つ整数の型 -/
def bitsTy : Elem → String
  | .float | .ufloat => "uint"
  | _ => "ulong"

/-- 浮動小数の型の、番号から値を作る関数と、値のビット列を返す関数 -/
def floatDecls (e : Elem) : List String :=
  let bits := e.bitsTy
  let (mul, base) := if bits == "uint" then (4099, 1065353216) else (4503599627370497, 4607182418800017408)
  [ "\n".intercalate [
      s!"{e.ty} gen_{e.tag}(int k) \{",
      s!"    long v = (k as long) * ({mul} as long) + ({base} as long);",
      s!"    {bits} b = v as {bits};",
      s!"    {bits}* p = &b;",
      s!"    {e.ty}* q = p as {e.ty}*;",
      "    return *q;",
      "}" ],
    "\n".intercalate [
      s!"{bits} bits_of_{e.tag}({e.ty} v) \{",
      s!"    {e.ty}* p = &v;",
      s!"    {bits}* q = p as {bits}*;",
      "    return *q;",
      "}" ] ]

/-- 構造体の宣言（32バイト。幅の違うフィールドを持ち、間に詰め物が入る） -/
def recDecl : String := "struct Rec {\n    long a;\n    int b;\n    long c;\n    tiny d;\n}"

/-- ポインタの型の別名 -/
def refDecl : String := "typedef IntRef = int*;"

/-- ポインタが指す先の配列 -/
def poolDecl : String :=
  s!"int[{poolSize}] ref_pool = [" ++ ", ".intercalate ((List.range poolSize).map fun k => toString (poolValue k)) ++ "];"

/-- enumの宣言 -/
def toneDecl : String :=
  "enum Tone {\n" ++ ",\n".intercalate (tones.map fun (n, v) => s!"    {n} = {v}") ++ "\n}"

/-- 型を使うのに要るトップレベルの宣言（頼る宣言を先に並べる） -/
def decls : Elem → List String
  | .bool => ["bool gen_bool(int k) {\n    return ((k * 7 + 3) % 5) < 2;\n}"]
  | .char => ["char gen_char(int k) {\n    return (k + 32) as char;\n}"]
  | .float => floatDecls .float
  | .ufloat => floatDecls .ufloat
  | .double => floatDecls .double
  | .udouble => floatDecls .udouble
  | .text => ["string gen_string(int k) {\n    return \"w{k}\";\n}"]
  | .record =>
    [recDecl, intGen .long, intGen .int, intGen .tiny,
     "Rec gen_struct(int k) {\n    Rec r;\n    r.a = gen_long(k);\n    r.b = gen_int(k);\n    r.c = k as long;\n    r.d = gen_tiny(k);\n    return r;\n}"]
  | .ref =>
    [refDecl, poolDecl,
     "int* gen_pointer(int k) {\n    return &ref_pool[k];\n}",
     "int ref_code(int* p) {\n    if (p == (null as int*)) {\n        return 0;\n    }\n    return *p;\n}"]
  | .tone =>
    [toneDecl,
     "Tone gen_enum(int k) {\n    int r = k % 5;\n" ++
       String.join ((tones.zipIdx.drop 1).map fun ((n, _), i) => s!"    if (r == {i}) \{\n        return Tone::{n};\n    }\n") ++
       "    return Tone::Do;\n}"]
  | e => [intGen e]

/-- 番号の式 `k` から値を作る式 -/
def gen (e : Elem) (k : String) : String := s!"gen_{e.tag}({k})"

/-- 要素の式 `x` を出力する、文字列の中身（補間を含む） -/
def render (e : Elem) (x : String) : String :=
  match e with
  | .char => hole s!"{x} as int"
  | .float | .ufloat | .double | .udouble => hole s!"bits_of_{e.tag}({x})"
  | .text => "[" ++ hole x ++ "]"
  | .record => "/".intercalate (["a", "b", "c", "d"].map fun f => hole s!"{x}.{f}")
  | .ref => hole s!"ref_code({x})"
  | .tone => hole s!"{x} as int"
  | _ => hole x

/-- 番号 `k` の値を、リテラルで書いた式（浮動小数は、番号から値を作る関数の呼び出しにする） -/
def lit (e : Elem) (k : Nat) : String :=
  match e with
  | .bool => toString (boolValue k)
  | .char =>
    let c := Char.ofNat (charCode k)
    if c == '\'' then "'\\''" else if c == '\\' then "'\\\\'" else s!"'{c}'"
  | .float | .ufloat | .double | .udouble => e.gen (toString k)
  | .text => s!"\"{word k}\""
  | .record =>
    match recFields k with
    | [a, b, c, d] => s!"Rec \{ a: {a}, b: {b}, c: {c}, d: {d} }"
    | _ => ""
  | .ref => s!"&ref_pool[{k}]"
  | .tone => s!"Tone::{(toneAt k).1}"
  | e => toString (e.intValue k)

end Elem

/-- 位置 `p` の要素に入れる番号（`shift` は、同じ配列へ別の値を入れるときにずらす量） -/
def codeAt (e : Elem) (p : Nat) (shift : Nat := 0) : Nat := (p + shift) % e.period + 1

-- 整数の型の値は、番号が周期までのとき、型の範囲に入り、`0` にならず、互いに違う
#guard Elem.integers.all fun e =>
  match e.intTy with
  | some t =>
    (List.range e.period).all fun i =>
      let v := e.intValue (i + 1)
      t.minVal ≤ v && v ≤ t.maxVal && v != 0
  | none => false
#guard Elem.integers.all fun e =>
  (dedup ((List.range e.period).map fun i => e.intValue (i + 1))).length == e.period
-- 符号付きの型は、負の値と正の値の両方を持つ
#guard [Elem.tiny, .short, .int, .long].all fun e =>
  (List.range e.period).any (fun i => e.intValue (i + 1) < 0) && (List.range e.period).any (fun i => e.intValue (i + 1) > 0)
-- 符号なしの型は、同じ幅の符号付きの型に入らない値を持つ
#guard (Elem.utiny.intValue 127 > 127) && (Elem.ushort.intValue 300 > 32767) &&
  (Elem.uint.intValue 1 > 2147483647) && (Elem.ulong.intValue 300 > 9223372036854775807)
-- 値を作る関数の途中の計算は、`long` の範囲に入る（`ulong` は、`ulong` の範囲に入る）
#guard Elem.integers.all fun e =>
  match e.linear with
  | some f => (e.period : Int) * (f.mul : Int) ≤ (if e == .ulong then 18446744073709551615 else 9223372036854775807)
  | none => false
-- 浮動小数のビット列は、型の幅に入り、指数部が全て1にならない（NaNと無限大にならない）
#guard (List.range 500).all fun i => Elem.floatBits (i + 1) < 2139095040
#guard (List.range 500).all fun i => Elem.doubleBits (i + 1) < 9218868437227405312
-- `char` の値は、表示できるASCIIの範囲に入る
#guard (List.range Elem.char.period).all fun i => 33 ≤ Elem.charCode (i + 1) && Elem.charCode (i + 1) ≤ 126
-- ポインタが指す先は、配列の範囲に入り、`0` 番目（`null` と同じ `0` を出力しない値）を使わない
#guard Elem.ref.period < Elem.poolSize
#guard (List.range Elem.poolSize).all fun k => Elem.poolValue k != 0
-- 構造体は、`tiny` のフィールドを持つので、周期は `tiny` と同じである
#guard Elem.record.period == Elem.tiny.period
-- 番号は、`1` から周期までに入る
#guard Elem.all.all fun e => (List.range 1000).all fun p => 1 ≤ codeAt e p && codeAt e p ≤ e.period
-- 値を作る関数の例
#guard Elem.tiny.intGen ==
  "tiny gen_tiny(int k) {\n    long v = (k as long) * (2 as long) - (101 as long);\n    return v as tiny;\n}"
#guard Elem.ulong.intGen ==
  "ulong gen_ulong(int k) {\n    ulong v = (k as ulong) * (30000000000000019 as ulong) + (9000000000000000000 as ulong);\n    return v;\n}"
#guard Elem.int.shown (some 1) == "-1743000760"
#guard Elem.record.shown (some 3) == "-4410000000000002800/-1729000754/3/-95"
#guard Elem.record.lit 3 == "Rec { a: -4410000000000002800, b: -1729000754, c: 3, d: -95 }"
#guard Elem.char.lit 1 == "'!'"
-- 引用符とバックスラッシュは、エスケープして書く
#guard Elem.char.lit 7 == "'\\''" && Elem.char.lit 60 == "'\\\\'"
#guard Elem.text.render "a[0]" == "[{a[0]}]"
#guard Elem.record.render "m[1][2]" == "{m[1][2].a}/{m[1][2].b}/{m[1][2].c}/{m[1][2].d}"

end CmVerify.Items.Cm.Mem02
