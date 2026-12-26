import CmVerify.Item
import CmVerify.Spec.Index

/-!
# CM-MEM-03 の、検査に共通の部品

要素の型、要素に入れる値、添字に使う値、Cmの文の作り方を置く。

配列の要素には、番号（自然数）で決まる値を入れる。
最初に入れる値の番号は、要素の位置である。
位置が違えば値も違うので、違う位置を読むと、出力が変わる。

- 値の種類が足りない型は、決まった個数ごとに同じ値になる（`tiny` は125個、`utiny` は251個、`char` は26個、`bool` と値enumは3個、`short` は30011個ごと）
- どの型も、256個ずれた位置と、隣の位置の値は違う（`bool` だけは、3個のうち1個で同じになる）
- 位置を取り違える誤りは、値の種類の多い `int` や `long` などの検査で、必ず見つかる

- Cmのプログラムでは、番号から値を作る関数（`gen_int(k)` など）を、型ごとに宣言して使う
- Leanでは、同じ式で値を求めて、出力の表記にする（`Elem.shown`）
- 構造体は、フィールドを `/` で区切って出力する

書き込みの検査は、書いた後に、配列の全ての要素を調べて、最初に入れた値と違う要素だけを、位置を付けて出力する。
書いた要素のほかが変わっていれば、出力の行が増える。

期待値は、どの検査でも、`CmVerify/Spec/Index.lean` の定義から求める。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-! ## 文字列の部品 -/

/-- 文字列 `s` が `sub` を含むかどうか -/
def hasText (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- 補間の中に式 `e` を書く（`{e}`） -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 文字列を1行に出力する文（`text` は、補間を含むCmの文字列の中身） -/
def printLine (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def printAll (exprs : List String) : String := printLine (" ".intercalate (exprs.map hole))

/-- 文の並びを、1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- `0` から `n - 1` まで回すループ -/
def loop (var : String) (n : Nat) (body : List String) : List String :=
  [s!"for (int {var} = 0; {var} < {n}; {var}++) \{"] ++ indent body ++ ["}"]

/-! ## 要素の型 -/

/-- 要素の型 -/
inductive Elem where
  | tiny
  | short
  | int
  | long
  /-- 12バイトの構造体 -/
  | tri
  /-- 24バイトの構造体 -/
  | wide
  | utiny
  | ushort
  | uint
  | ulong
  | bool
  | char
  | float
  | double
  /-- `string` -/
  | text
  /-- 値enum -/
  | tone
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 要素の中身 -/
inductive Cell where
  /-- 要素の型のゼロ値 -/
  | zero
  /-- 番号 `k` から作った値 -/
  | num (k : Nat)
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Elem

/-- 大きさの違う6個の型（全ての形の検査に使う） -/
def all : List Elem := [.tiny, .short, .int, .long, .tri, .wide]

/-- その他の型（要素の型ごとに、読み書きの命令や、ランタイムの関数が違うことを確かめる） -/
def others : List Elem := [.utiny, .ushort, .uint, .ulong, .bool, .char, .float, .double, .text, .tone]

/-- 検査の名前に使う名前 -/
def tag : Elem → String
  | .tiny => "tiny"
  | .short => "short"
  | .int => "int"
  | .long => "long"
  | .tri => "tri"
  | .wide => "wide"
  | .utiny => "utiny"
  | .ushort => "ushort"
  | .uint => "uint"
  | .ulong => "ulong"
  | .bool => "bool"
  | .char => "char"
  | .float => "float"
  | .double => "double"
  | .text => "string"
  | .tone => "enum"

/-- Cmのソースでの型の名前 -/
def ty : Elem → String
  | .tri => "Tri"
  | .wide => "Wide"
  | .tone => "Tone"
  | e => e.tag

/-- 要素の大きさ（バイト数。アドレスの計算に使う6個の型だけで使う） -/
def size : Elem → Nat
  | .tiny | .utiny | .bool | .char => 1
  | .short | .ushort => 2
  | .int | .uint | .float | .tone => 4
  | .long | .ulong | .double | .text => 8
  | .tri => 12
  | .wide => 24

/-- 構造体かどうか -/
def isStruct : Elem → Bool
  | .tri | .wide => true
  | _ => false

/-- 型の宣言 -/
def structDecls : Elem → List String
  | .tri => ["struct Tri { int a; int b; int c; }"]
  | .wide => ["struct Wide { long a; long b; long c; }"]
  | .tone => ["enum Tone { Low, Mid, High }"]
  | _ => []

/-- `tiny` の、番号 `k` の値 -/
def tinyValue (k : Nat) : Nat := (k * 3) % 125 + 1
/-- `short` の、番号 `k` の値 -/
def shortValue (k : Nat) : Nat := (k * 211) % 30011 + 1
/-- `int` の、番号 `k` の値 -/
def intValue (k : Nat) : Nat := k * 30011 + 1000003
/-- `long` の、番号 `k` の値 -/
def longValue (k : Nat) : Nat := k * 30000000019 + 7000000001
/-- `uint` の、番号 `k` の値（どれも、最上位のビットが立つ） -/
def uintValue (k : Nat) : Nat := k * 30011 + 2147483653

/-- 番号 `k` の値の、フィールドごとの数（構造体でなければ1個） -/
def values (e : Elem) (k : Nat) : List Nat :=
  match e with
  | .tiny => [tinyValue k]
  | .short => [shortValue k]
  | .int => [intValue k]
  | .long | .ulong => [longValue k]
  | .tri => [intValue k, k, k * 7 + 5]
  | .wide => [longValue k, k, k * 11 + 5]
  | .utiny => [(k * 7) % 251 + 1]
  | .ushort => [(k * 211) % 65521 + 1]
  | .uint => [uintValue k]
  | .bool => [if k % 3 == 1 then 1 else 0]
  | .char => [k % 26 + 65]
  | .float => [k * 3 + 1]
  | .double => [k * 5 + 2]
  | .text => [k]
  | .tone => [k % 3]

/-- 数の並びの出力（構造体は、フィールドを `/` で区切る） -/
def join (vs : List Nat) : String := "/".intercalate (vs.map toString)

/-- 要素の中身の出力 -/
def shown (e : Elem) (c : Cell) : String :=
  let vs := match c with
    | .zero => (e.values 0).map fun _ => 0
    | .num k => e.values k
  match e, vs with
  | .bool, [v] => if v == 1 then "true" else "false"
  | .char, [v] => String.singleton (Char.ofNat v)
  | .text, [v] => s!"s{v}"
  | _, _ => join vs

/-- 番号から値を作る関数 -/
def genDecl : Elem → String
  | .tiny => "tiny gen_tiny(int k) { return ((k * 3) % 125 + 1) as tiny; }"
  | .short => "short gen_short(int k) { return ((k * 211) % 30011 + 1) as short; }"
  | .int => "int gen_int(int k) { return k * 30011 + 1000003; }"
  | .long => "long gen_long(int k) { return (k as long) * 30000000019 + 7000000001; }"
  | .tri => "Tri gen_tri(int k) { return Tri { a: k * 30011 + 1000003, b: k, c: k * 7 + 5 }; }"
  | .wide =>
    "Wide gen_wide(int k) { return Wide { a: (k as long) * 30000000019 + 7000000001, b: k as long, c: (k as long) * 11 + 5 }; }"
  | .utiny => "utiny gen_utiny(int k) { return ((k * 7) % 251 + 1) as utiny; }"
  | .ushort => "ushort gen_ushort(int k) { return ((k * 211) % 65521 + 1) as ushort; }"
  | .uint => "uint gen_uint(int k) { return ((k as long) * 30011 + 2147483653) as uint; }"
  | .ulong => "ulong gen_ulong(int k) { return ((k as long) * 30000000019 + 7000000001) as ulong; }"
  | .bool => "bool gen_bool(int k) { return k % 3 == 1; }"
  | .char => "char gen_char(int k) { return (k % 26 + 65) as char; }"
  | .float => "float gen_float(int k) { return (k * 3 + 1) as float; }"
  | .double => "double gen_double(int k) { return (k * 5 + 2) as double; }"
  | .text => "string gen_string(int k) { return \"s{k}\"; }"
  | .tone =>
    "Tone gen_enum(int k) { if (k % 3 == 0) { return Tone::Low; } if (k % 3 == 1) { return Tone::Mid; } return Tone::High; }"

/-- 値 `x` を文字列にする補間（構造体は、フィールドを `/` で区切る。浮動小数とenumは、整数へ変換して出力する） -/
def pattern (e : Elem) (x : String) : String :=
  match e with
  | .tri | .wide => "/".intercalate (["a", "b", "c"].map fun f => hole s!"{x}.{f}")
  | .float | .double => hole s!"{x} as long"
  | .tone => hole s!"{x} as int"
  | _ => hole x

/-- 値を1行に出力する関数 -/
def showDecl (e : Elem) : String := s!"void show_{e.tag}({e.ty} x) \{ {printLine (e.pattern "x")} }"

/-- 位置と値を1行に出力する関数 -/
def showAtDecl (e : Elem) : String :=
  s!"void show_at_{e.tag}(int s, {e.ty} x) \{ {printLine (hole "s" ++ " " ++ e.pattern "x")} }"

/-- 値が、番号 `k` の値と同じかどうかを返す関数 -/
def sameDecl (e : Elem) : String :=
  let test := if e.isStruct then " && ".intercalate (["a", "b", "c"].map fun f => s!"x.{f} == y.{f}") else "x == y"
  s!"bool same_{e.tag}({e.ty} x, int k) \{ {e.ty} y = gen_{e.tag}(k); return {test}; }"

/-- 値を作って読む検査の宣言 -/
def readDecls (e : Elem) : List String := e.structDecls ++ [e.genDecl, e.showDecl]

/-- 書き込みの後で、配列を調べる検査の宣言 -/
def writeDecls (e : Elem) : List String := e.structDecls ++ [e.genDecl, e.sameDecl, e.showAtDecl]

/-- 値を作る式 -/
def gen (e : Elem) (k : String) : String := s!"gen_{e.tag}({k})"

/-- 値を1行に出力する文 -/
def showStmt (e : Elem) (x : String) : String := s!"show_{e.tag}({x});"

end Elem

-- 使う番号の範囲（最大は `72000` より小さい）で、値が型の範囲に入る
#guard (List.range 125).all fun k => 1 ≤ Elem.tinyValue k && Elem.tinyValue k ≤ 125
#guard [0, 1, 30010, 70000, 72000].all fun k => 1 ≤ Elem.shortValue k && Elem.shortValue k ≤ 30011
#guard Elem.intValue 71500 < 2 ^ 31 && Elem.uintValue 71500 < 2 ^ 32
-- `float` の値は、誤差なしで表せる範囲に収まる
#guard ((Elem.float.values 71500).getD 0 0) < 2 ^ 24
-- `tiny` の値は、256個か65536個ずれた位置と違う
#guard (List.range 125).all fun k =>
  Elem.tinyValue k != Elem.tinyValue (k + 256) && Elem.tinyValue k != Elem.tinyValue (k + 65536)
#guard [0, 1, 200, 4463].all fun k => Elem.shortValue k != Elem.shortValue (k + 65536)
-- 隣の位置と、256個ずれた位置の値は違う（`bool` は、3個のうち1個で同じになる）
#guard (Elem.all ++ Elem.others).all fun e => (List.range 300).all fun k => [1, 256].all fun gap =>
  e.shown (.num k) != e.shown (.num (k + gap)) || (e == .bool && k % 3 == 2)
#guard Elem.showDecl .int == "void show_int(int x) { println(\"{x}\"); }"
#guard Elem.showAtDecl .tri == "void show_at_tri(int s, Tri x) { println(\"{s} {x.a}/{x.b}/{x.c}\"); }"
#guard Elem.sameDecl .long == "bool same_long(long x, int k) { long y = gen_long(k); return x == y; }"
#guard Elem.shown .wide (.num 2) == "67000000039/2/27" && Elem.shown .wide .zero == "0/0/0"

/-! ## 配列の中身 -/

/-- 位置を番号にした、長さ `n` の配列の中身 -/
def cellsOf (n : Nat) : List Cell := (List.range n).map .num

/-- 上位のビットを捨てる誤りを、読み書きで確かめる長い配列の長さ -/
def longLen : Nat := 70000

/-- 長い配列の中身 -/
def longCells : List Cell := cellsOf longLen

/-- `ushort` の、最上位のビットが立った値（`32768` 以上）が届く配列の長さ -/
def ushortLen : Nat := 35000

/-- `ushort` の検査に使う配列の中身 -/
def ushortCells : List Cell := cellsOf ushortLen

/-- 長さ `n` の配列の中身（長い配列は、作り直さない） -/
def cells (n : Nat) : List Cell := if n == longLen then longCells else if n == ushortLen then ushortCells else cellsOf n

/--
書き込みに使う番号（最初に入れる値の番号と重ならない）。
値の種類が少ない `tiny` でも、書く前と後の値が違うように、始まりの番号を選んである（`CmVerify/Items/Cm/Mem03.lean` の末尾で確かめる）。
-/
def fresh (i : Nat) : Nat := 71038 + i

/-- 配列の全ての要素へ、位置から決まる値を書く文 -/
def fill (e : Elem) (array : String) (n : Nat) (var : String := "w") : List String :=
  [s!"for (int {var} = 0; {var} < {n}; {var}++) \{ {array}[{var}] = {e.gen var}; }"]

/-- 最初に入れた値と違う要素だけを、位置を付けて出力する文 -/
def scan (e : Elem) (array : String) (n : Nat) (var : String := "s") : List String :=
  loop var n [s!"if (!same_{e.tag}({array}[{var}], {var})) \{ show_at_{e.tag}({var}, {array}[{var}]); }"]

/-- `scan` の出力（`after` の、`before` と違う要素） -/
def scanLines (e : Elem) (before after : List Cell) (what : String) : List Line :=
  let changed := (before.zip after).zipIdx.filter fun ((b, a), _) => b != a
  (changed.filter fun ((b, a), _) => e.shown b != e.shown a).map fun ((_, a), i) =>
    Line.exact s!"{i} {e.shown a}" s!"{what}の後の、位置 {i} の要素"

/-- 値を定めない行（検査は、値を定めない位置を読まないので、この行が出ることは無い） -/
def undefinedText : String := "（値を定めない）"

/-- 意味論の定義が決めた値を出力する行 -/
def cellLine (e : Elem) (c : Option Cell) (what : String) : Line :=
  Line.exact ((c.map e.shown).getD undefinedText) what

/-! ## 添字に使う値 -/

/-- 自然数の16進の表記（大文字） -/
def hex (n : Nat) : String := "0x" ++ (String.ofList (Nat.toDigits 16 n)).toUpper

/-- 整数の型の変数と配列リテラルに書く表記（`2^63` 以上の値は16進で書く。10進で書くと、`long` の範囲を超えるリテラルになる） -/
def literal (v : Int) : String := if v > 9223372036854775807 then hex v.toNat else toString v

#guard literal 200 == "200" && literal (-9223372036854775808) == "-9223372036854775808"
#guard literal 18446744073709551615 == "0xFFFFFFFFFFFFFFFF" && literal 9223372036854775813 == "0x8000000000000005"

/-- 添字とずらす量の候補（型の境目、配列の長さの境目、上位のビットを捨てると別の位置になる値） -/
def candidates : List Int :=
  [-35000, -32768, -32767, -256, -150, -129, -128, -100, -1, 0, 1, 100, 127, 128, 149, 200, 255, 256, 299,
   32767, 32768, 34999, 40000, 65535, 65536, 65541, 69999]

/-- 型 `t` の値のうち、長さ `n` の配列の、位置 `base` から `n` 要素先が配列の中になるもの -/
def forwards (t : IndexTy) (n : Nat) (base : Nat) : List Int :=
  candidates.filter fun v => t.holds v && 0 ≤ (base : Int) + v && (base : Int) + v < (n : Int)

/-- 型 `t` の値のうち、長さ `n` の配列の、位置 `base` から `n` 要素手前が配列の中になるもの -/
def backwards (t : IndexTy) (n : Nat) (base : Nat) : List Int :=
  candidates.filter fun v => t.holds v && 0 ≤ (base : Int) - v && (base : Int) - v < (n : Int)

/-- 型 `t` の、範囲の外にならない添字 -/
def indexes (t : IndexTy) (n : Nat) : List Int := forwards t n 0

/--
型に合わせた、短い配列の長さ。

- 8ビットの型は、値の種類と同じ256個
- `ushort` は、最上位のビットが立った値が届く35000個（短いと、負の数と取り違える誤りがあっても、出力が変わらない）
- 他の型は300個
-/
def shortLen (t : IndexTy) : Nat := if t.width == 8 then 256 else if t == .ushort then ushortLen else 300

/-- 加算の起点の位置（符号付きの型は真ん中、符号なしの型は先頭） -/
def forwardBase (t : IndexTy) (n : Nat) : Nat := if t.signed then n / 2 else 0

/-- 減算の起点の位置（符号付きの型は真ん中、符号なしの型は末尾） -/
def backwardBase (t : IndexTy) (n : Nat) : Nat := if t.signed then (n - 1) / 2 else n - 1

/-- ポインタを動かす書き方の、起点の位置（`backward` は、手前へ動かす書き方かどうか） -/
def moveBase (backward : Bool) (t : IndexTy) (n : Nat) : Nat := if backward then backwardBase t n else forwardBase t n

/-- `moveBase` の起点から動かした先が、長さ `n` の配列の中になる、型 `t` の値 -/
def moveValues (backward : Bool) (t : IndexTy) (n : Nat) : List Int :=
  if backward then backwards t n (backwardBase t n) else forwards t n (forwardBase t n)

#guard indexes .utiny 256 == [0, 1, 100, 127, 128, 149, 200, 255]
#guard indexes .tiny 256 == [0, 1, 100, 127]
#guard forwards .tiny 256 (forwardBase .tiny 256) == [-128, -100, -1, 0, 1, 100, 127]
#guard backwards .tiny 256 (backwardBase .tiny 256) == [-128, -100, -1, 0, 1, 100, 127]
#guard backwards .utiny 256 (backwardBase .utiny 256) == [0, 1, 100, 127, 128, 149, 200, 255]
#guard (forwards .short longLen (forwardBase .short longLen)).contains (-32768)
#guard (indexes .ushort longLen).contains 65535 && (indexes .uint longLen).contains 69999
-- 符号なしの8ビットと16ビットの型は、短い配列でも、最上位のビットが立った値を使う
#guard [IndexTy.utiny, .ushort].all fun t => [false, true].all fun backward =>
  (moveValues backward t (shortLen t)).any fun v => v ≥ 2 ^ (t.width - 1)

/-- 型 `t` の値の並びを、配列の変数に入れる文 -/
def valuesDecl (t : IndexTy) (name : String) (vs : List Int) : String :=
  s!"{t.name}[{vs.length}] {name} = [{", ".intercalate (vs.map literal)}];"

/-- 型 `t` の値の並びを、1つずつ変数 `n` に入れて回すループ -/
def eachValue (t : IndexTy) (label : String) (vs : List Int) (body : List String) : List String :=
  [valuesDecl t s!"{label}s" vs] ++ loop s!"{label}i" vs.length ([s!"{t.name} {label} = {label}s[{label}i];"] ++ body)

#guard eachValue .utiny "n" [0, 200] ["show_int(a[n]);"] == [
  "utiny[2] ns = [0, 200];",
  "for (int ni = 0; ni < 2; ni++) {",
  "    utiny n = ns[ni];",
  "    show_int(a[n]);",
  "}" ]

end CmVerify.Items.Cm.Mem03
