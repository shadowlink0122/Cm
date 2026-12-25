import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Float
import CmVerify.Spec.SliceCopy

/-!
# CM-CONV-07 の要素の型と値

配列とスライスの要素の型、検査に使う要素の値、値をCmのソースに書く形、スライスと配列の中身を1行にして出力する関数を置く。

- 要素の型は、整数の8つの型、`char`、`bool`、浮動小数の4つの型、`string`、構造体、ポインタである
- 要素の値は、型ごとに6つ用意し、番号（`0` から `5`）で指す（`bool` は2つの値を繰り返す）
  - 配列の中身は、番号 `0` からの値を順に並べたものにし、書き換えに使う値は、番号 `3` からの値にする
- スライスの中身は、長さと全ての要素を1行にして出力する（`len=3 0 1 2147483647`）
  - 長さが期待と違うときは、長さだけを出力する（壊れた長さのスライスの要素を読まない）
  - 浮動小数の要素はビット列で、`string` の要素は角括弧で囲んで、構造体の要素はフィールドを丸括弧で囲んで、ポインタの要素は指す先の値で出力する
- 固定長の配列の中身は、全ての要素を1行にして出力する（`arr 0 1 2147483647`）
-/

namespace CmVerify.Items.Cm.Conv07

open CmVerify.Gen
open CmVerify.Spec

/-- 浮動小数の型 -/
inductive FTy where
  | double
  | float
  | udouble
  | ufloat
  deriving Repr, BEq, DecidableEq, Inhabited

namespace FTy

/-- Cmのソースでの型の名前 -/
def name : FTy → String
  | .double => "double"
  | .float => "float"
  | .udouble => "udouble"
  | .ufloat => "ufloat"

/-- 値の形式 -/
def fmt : FTy → Float.Format
  | .double | .udouble => Float.binary64
  | .float | .ufloat => Float.binary32

/-- 負の値を入れない型（`ufloat` と `udouble`）かどうか -/
def nonNeg : FTy → Bool
  | .udouble | .ufloat => true
  | .double | .float => false

/-- ビット列を受け渡す整数の型 -/
def bitsTy (t : FTy) : String := if t.fmt.width == 64 then "ulong" else "uint"

/-- 全ての浮動小数の型 -/
def all : List FTy := [.double, .float, .udouble, .ufloat]

/-- 値をビット列として読む関数（ポインタの変換で読み替える） -/
def helper (t : FTy) : String :=
  s!"{t.bitsTy} bits_of_{t.name}({t.name} d) \{ {t.bitsTy}* p = (&d) as {t.bitsTy}*; return *p; }"

end FTy

#guard FTy.double.helper == "ulong bits_of_double(double d) { ulong* p = (&d) as ulong*; return *p; }"
#guard FTy.ufloat.helper == "uint bits_of_ufloat(ufloat d) { uint* p = (&d) as uint*; return *p; }"

/-- `m × 2^e` のビット列（正確に表せる値だけに使う） -/
def dyadicBits (f : Float.Format) (neg : Bool) (m : Nat) (e : Int) : Nat :=
  let num : Int := if neg then -(m : Int) else (m : Int)
  if e ≥ 0 then Float.ofRat f (num * 2 ^ e.toNat) 1 false else Float.ofRat f num (2 ^ (-e).toNat) false

/-- `m × 2^e` の10進の表記（小数点を必ず付ける） -/
def dyadicText (neg : Bool) (m : Nat) (e : Int) : String :=
  let sign := if neg then "-" else ""
  if e ≥ 0 then s!"{sign}{m * 2 ^ e.toNat}.0"
  else
    let k := (-e).toNat
    let digits := (toString (m * 5 ^ k)).toList
    let padded := List.replicate (k + 1 - digits.length) '0' ++ digits
    let whole := String.ofList (padded.take (padded.length - k))
    let part := String.ofList (padded.drop (padded.length - k))
    s!"{sign}{whole}.{part}"

#guard dyadicText false 3 (-1) == "1.5" && dyadicText true 5 (-1) == "-2.5" && dyadicText false 1 (-2) == "0.25"
#guard dyadicText false 0 0 == "0.0" && dyadicText false 5 15 == "163840.0" && dyadicText true 1 10 == "-1024.0"
-- ビット列は、Leanの `Float` と `Float32` が同じ値に付けるビット列と一致する
#guard dyadicBits Float.binary64 false 3 (-1) == (1.5 : Float).toBits.toNat
#guard dyadicBits Float.binary64 true 5 (-1) == (-2.5 : Float).toBits.toNat
#guard dyadicBits Float.binary64 false 1 (-2) == (0.25 : Float).toBits.toNat
#guard dyadicBits Float.binary64 false 5 15 == (163840.0 : Float).toBits.toNat
#guard dyadicBits Float.binary64 true 1 10 == (-1024.0 : Float).toBits.toNat
#guard dyadicBits Float.binary64 false 0 0 == 0
#guard dyadicBits Float.binary32 false 3 (-1) == (1.5 : Float32).toBits.toNat
#guard dyadicBits Float.binary32 true 5 (-1) == (-2.5 : Float32).toBits.toNat
#guard dyadicBits Float.binary32 false 5 15 == (163840.0 : Float32).toBits.toNat
#guard dyadicBits Float.binary32 true 1 10 == (-1024.0 : Float32).toBits.toNat
#guard dyadicBits Float.binary64 false 3 (-1) == 0x3FF8000000000000 && dyadicBits Float.binary32 false 3 (-1) == 0x3FC00000

/-- 要素の型 -/
inductive Elem where
  /-- 整数と `char` -/
  | int (t : IntTy)
  | bool
  | float (t : FTy)
  /-- `string` -/
  | text
  /-- 幅の違う2つの整数のフィールドを持つ構造体（`struct Duo { tiny small; long big; }`） -/
  | record
  /-- `int` へのポインタ（グローバル変数の配列 `pcells` の要素を指す） -/
  | ptr
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 要素の値 -/
inductive Atom where
  /-- 整数と `char` の値 -/
  | n (v : Int)
  | b (v : Bool)
  /-- 浮動小数の値（ビット列と、同じ値のリテラル） -/
  | f (bits : Nat) (lit : String)
  /-- 文字列の値 -/
  | s (v : String)
  /-- 構造体の値（2つのフィールドの値） -/
  | r (small big : Int)
  /-- ポインタの値（指す先の、`pcells` の中の番号） -/
  | p (cell : Nat)
  deriving Repr, BEq, Inhabited

/-- 1文字を、Cmの文字列リテラルの中に書く形にする（全ての文字列リテラルが補間のテンプレートになるので、波括弧と `$` も逃がす） -/
def litChar (c : Char) : String :=
  let n := c.toNat
  if n == 0x5C then "\\\\"
  else if n == 0x22 then "\\\""
  else if n == 0x7B then "\\{"
  else if n == 0x7D then "\\}"
  else if n == 0x24 then "\\$"
  else String.singleton c

/-- 文字列の値を、Cmの文字列リテラルにする（制御文字を含まない値だけに使う） -/
def textLit (s : String) : String := "\"" ++ String.join (s.toList.map litChar) ++ "\""

#guard textLit "" == "\"\"" && textLit "ab" == "\"ab\"" && textLit "あい" == "\"あい\""
#guard textLit "a{b}$" == "\"a\\{b\\}\\$\""

/-- 整数の型ごとの値（`0`、`1`、最大値、最小値か最上位のビットだけの値、最上位のバイトだけが `1` と違う値、全てのビットが1の値かその隣の値） -/
def intValues (t : IntTy) : List Int :=
  let w := t.width
  [0, 1, t.maxVal,
    if t.signed then t.minVal else 2 ^ (w - 1),
    if w > 8 then 1 + 2 ^ (w - 8) else 3,
    if t.signed then -1 else t.maxVal - 1]

/-- `char` の値（英数字のコード） -/
def charValues : List Int := [97, 98, 122, 65, 48, 57]

/-- 浮動小数の値（符号、`m`、`e` の組で、値は `m × 2^e`）。負の値を入れない型では、負の値の代わりに別の正の値を使う -/
def floatValues (t : FTy) : List (Bool × Nat × Int) :=
  [(false, 0, 0), (false, 3, -1), (false, 5, -1),
    if t.nonNeg then (false, 5, 15) else (true, 5, -1),
    (false, 1, -2),
    if t.nonNeg then (false, 1, 10) else (true, 1, 10)]

/-- `string` の値（空の文字列と、2バイト以上の文字を含める） -/
def textValues : List String := ["ab", "cd", "", "abc", "あい", "aB"]

/-- 構造体の値（`tiny` のフィールドと `long` のフィールドの、最大値と最小値を含める） -/
def recValues : List (Int × Int) :=
  [(1, 2), (-128, 9223372036854775807), (127, -9223372036854775807), (3, 4), (-1, 5000000000), (0, -1)]

/-- ポインタの指す先に置く値（グローバル変数の配列 `pcells` の中身） -/
def cellValues : List Int := [10, 20, 30, 40, 50, 60]

namespace Atom

/-- 値を出力したときの表記 -/
def shown : Atom → String
  | .n v => toString v
  | .b v => if v then "true" else "false"
  | .f bits _ => toString bits
  | .s v => "[" ++ v ++ "]"
  | .r lo hi => s!"({lo},{hi})"
  | .p c => toString (cellValues.getD c 0)

end Atom

namespace Elem

/-- Cmのソースでの型の名前 -/
def name : Elem → String
  | .int t => t.name
  | .bool => "bool"
  | .float t => t.name
  | .text => "string"
  | .record => "Duo"
  | .ptr => "int*"

/-- 関数や変数の名前の一部にする語 -/
def tag : Elem → String
  | .record => "duo"
  | .ptr => "ptr"
  | e => e.name

/-- スライスの型の表記 -/
def sliceTy (e : Elem) : String := s!"{e.name}[]"

/-- 固定長の配列の型の表記 -/
def arrayTy (e : Elem) (n : Nat) : String := s!"{e.name}[{n}]"

/-- 要素の値（`bool` は2つの値の繰り返し、他の型は互いに違う6つ） -/
def atoms : Elem → List Atom
  | .int .char => charValues.map .n
  | .int t => (intValues t).map .n
  | .bool => [.b false, .b true, .b false, .b true, .b false, .b true]
  | .float t => (floatValues t).map fun (neg, m, e) => .f (dyadicBits t.fmt neg m e) (dyadicText neg m e)
  | .text => textValues.map .s
  | .record => recValues.map fun (lo, hi) => .r lo hi
  | .ptr => (List.range 6).map .p

/-- 番号の指す値（6で割った余りの番号の値） -/
def atom (e : Elem) (i : Nat) : Atom := e.atoms.getD (i % 6) default

/-- 長さ `n` の配列の中身（番号 `0` からの値を順に並べる） -/
def base (e : Elem) (n : Nat) : List Atom := (List.range n).map e.atom

/-- 値を、Cmのリテラル（構造体は構造体リテラル、ポインタは `pcells` の要素のアドレス）で書く -/
def lit (e : Elem) (x : Atom) : String :=
  match e, x with
  | .int .char, .n v => s!"'{Char.ofNat v.toNat}'"
  | _, .n v => toString v
  | _, .b v => if v then "true" else "false"
  | _, .f _ l => l
  | _, .s v => textLit v
  | _, .r lo hi => s!"Duo\{small: {lo}, big: {hi}}"
  | _, .p c => s!"&pcells[{c}]"

/-- 値の並びを、配列リテラルで書く -/
def arrLit (e : Elem) (xs : List Atom) : String := "[" ++ ", ".intercalate (xs.map e.lit) ++ "]"

/-- 式 `x` の値を、出力する行 `line` の末尾へ足す文 -/
def append (e : Elem) (x : String) : String :=
  match e with
  | .int .char => s!"int code = {x} as int; line = line + \" \{code}\";"
  | .int _ | .bool => s!"line = line + \" \{{x}}\";"
  | .float t => s!"{t.bitsTy} bits = bits_of_{t.name}({x}); line = line + \" \{bits}\";"
  | .text => s!"line = line + \" [\{{x}}]\";"
  | .record => s!"Duo item = {x}; line = line + \" (\{item.small},\{item.big})\";"
  | .ptr => s!"int* cell = {x}; int seen = *cell; line = line + \" \{seen}\";"

/-- 型ごとに要る宣言（浮動小数をビット列として読む関数、構造体の宣言、ポインタの指す先） -/
def typeDecls : Elem → List String
  | .float t => [t.helper]
  | .record => ["struct Duo { tiny small; long big; }"]
  | .ptr => [s!"int[6] pcells = [{", ".intercalate (cellValues.map toString)}];"]
  | _ => []

/-- スライスの中身を1行にする関数の名前 -/
def showFn (e : Elem) : String := s!"show_{e.tag}"

/-- スライスの中身を1行にする関数（長さが `n` と違うときは、長さだけを返す） -/
def showDecl (e : Elem) : String :=
  "\n".intercalate [
    s!"string {e.showFn}({e.sliceTy} s, int n) \{",
    "    int count = s.len();",
    "    if (count != n) { return \"len={count}\"; }",
    "    string line = \"len={count}\";",
    s!"    for (int i = 0; i < count; i++) \{ {e.append "s[i]"} }",
    "    return line;",
    "}" ]

/-- 固定長の配列の中身を1行にする関数の名前 -/
def arrFn (e : Elem) (n : Nat) : String := s!"arr{n}_{e.tag}"

/-- 固定長の配列の中身を1行にする関数 -/
def arrDecl (e : Elem) (n : Nat) : String :=
  "\n".intercalate [
    s!"string {e.arrFn n}({e.arrayTy n} a) \{",
    "    string line = \"arr\";",
    s!"    for (int i = 0; i < {n}; i++) \{ {e.append "a[i]"} }",
    "    return line;",
    "}" ]

/-- スライスの中身を出力したときの表記 -/
def render (xs : List Atom) : String :=
  s!"len={SliceCopy.len xs}" ++ String.join (xs.map fun x => " " ++ x.shown)

/-- 固定長の配列の中身を出力したときの表記 -/
def renderArr (xs : List Atom) : String := "arr" ++ String.join (xs.map fun x => " " ++ x.shown)

/-- 整数の8つの型 -/
def ints : List Elem := IntTy.arith.map .int

/-- 浮動小数の4つの型 -/
def floats : List Elem := FTy.all.map .float

/-- 全ての要素の型（整数の8つの型、`bool`、`char`、浮動小数の4つの型、`string`、構造体、ポインタ） -/
def all : List Elem := ints ++ [.bool, .int .char] ++ floats ++ [.text, .record, .ptr]

/-- 要素の大きさの違う型と、`string`（表の場所のうち、全ての要素の型では確かめない場所と、配列の長さを変える検査に使う） -/
def few : List Elem := [.int .int, .int .tiny, .int .long, .text]

end Elem

-- 値は、型ごとに6つあり、`bool` の他は全て違う
#guard Elem.all.all fun e => e.atoms.length == 6
#guard Elem.all.all fun e => e == .bool || (dedup e.atoms).length == 6
-- 書き換えに使う値（番号 `3` と `4`）は、同じ位置の元の値（番号 `0` と `1`）と違う
#guard Elem.all.all fun e => e.atom 3 != e.atom 0 && e.atom 4 != e.atom 1
-- 浮動小数のリテラルは、先頭の3文字までで互いに違う（近い値のリテラルを続けて書かない）
#guard Elem.floats.all fun e =>
  let heads := e.atoms.map fun x => String.ofList ((e.lit x).toList.take 3)
  (dedup heads).length == heads.length
-- 型の名前から作る語は重ならない
#guard (dedup (Elem.all.map (·.tag))).length == Elem.all.length
-- リテラルの形
#guard (Elem.int .int).arrLit ((Elem.int .int).base 3) == "[0, 1, 2147483647]"
#guard (Elem.int .tiny).arrLit ((Elem.int .tiny).base 6) == "[0, 1, 127, -128, 3, -1]"
#guard (Elem.int .ulong).arrLit ((Elem.int .ulong).base 3) == "[0, 1, 18446744073709551615]"
#guard (Elem.int .char).arrLit ((Elem.int .char).base 3) == "['a', 'b', 'z']"
#guard Elem.bool.arrLit (Elem.bool.base 3) == "[false, true, false]"
#guard (Elem.float .double).arrLit ((Elem.float .double).base 6) == "[0.0, 1.5, 2.5, -2.5, 0.25, -1024.0]"
#guard (Elem.float .ufloat).arrLit ((Elem.float .ufloat).base 6) == "[0.0, 1.5, 2.5, 163840.0, 0.25, 1024.0]"
#guard Elem.text.arrLit (Elem.text.base 3) == "[\"ab\", \"cd\", \"\"]"
#guard Elem.record.arrLit (Elem.record.base 2) == "[Duo{small: 1, big: 2}, Duo{small: -128, big: 9223372036854775807}]"
#guard Elem.ptr.arrLit (Elem.ptr.base 3) == "[&pcells[0], &pcells[1], &pcells[2]]"
-- 出力の形
#guard Elem.render ((Elem.int .int).base 3) == "len=3 0 1 2147483647"
#guard Elem.render ([] : List Atom) == "len=0"
#guard Elem.render (Elem.text.base 3) == "len=3 [ab] [cd] []"
#guard Elem.render ((Elem.float .double).base 2) == "len=2 0 4609434218613702656"
#guard Elem.render (Elem.record.base 2) == "len=2 (1,2) (-128,9223372036854775807)"
#guard Elem.render (Elem.ptr.base 3) == "len=3 10 20 30"
#guard Elem.renderArr ((Elem.int .char).base 3) == "arr 97 98 122"
#guard Elem.renderArr (Elem.bool.base 3) == "arr false true false"
-- 出力する関数の形
#guard (Elem.int .int).showDecl ==
  "string show_int(int[] s, int n) {\n    int count = s.len();\n    if (count != n) { return \"len={count}\"; }\n    string line = \"len={count}\";\n    for (int i = 0; i < count; i++) { line = line + \" {s[i]}\"; }\n    return line;\n}"
#guard Elem.text.arrDecl 3 ==
  "string arr3_string(string[3] a) {\n    string line = \"arr\";\n    for (int i = 0; i < 3; i++) { line = line + \" [{a[i]}]\"; }\n    return line;\n}"

end CmVerify.Items.Cm.Conv07
