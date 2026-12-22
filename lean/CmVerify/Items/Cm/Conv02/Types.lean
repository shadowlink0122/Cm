import CmVerify.Item
import CmVerify.Spec.Float.Cast

/-!
# CM-CONV-02 で使う型、値の書き方、期待する行

- 数値の型（整数か浮動小数）と、その値を、1つの型で扱う
- 値は、整数は数として、浮動小数はビット列として持つ
- 変換の並び（`long` から `float`、`double` から `float` を経て `int` など）を `Route` で表す
- 期待値は `CmVerify/Spec/Float/Cast.lean` の定義で求める
-/

namespace CmVerify.Items.Cm.Conv02

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float

/-- 数値の型（整数か浮動小数） -/
inductive NumTy where
  | int (t : IntTy)
  | flt (t : FloatTy)
  deriving Repr, BEq, Inhabited

namespace NumTy

/-- Cmのソースでの型の名前 -/
def name : NumTy → String
  | .int t => t.name
  | .flt t => t.name

/-- 値を配列と実引数に書くときの型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : NumTy → String
  | .int t => t.name
  | .flt t => if t.fmt.width == 64 then "ulong" else "uint"

/-- 配列と実引数に書いた値を、この型の値として読む式 -/
def load (t : NumTy) (e : String) : String :=
  match t with
  | .int _ => e
  | .flt f => s!"{f.name}_of_bits({e})"

/-- この型の値を出力する式（浮動小数はビット列にする） -/
def shown (t : NumTy) (e : String) : String :=
  match t with
  | .int _ => e
  | .flt f => s!"bits_of_{f.name}({e})"

/-- ビット列を浮動小数として読む関数 -/
def loadDecls (t : NumTy) : List String :=
  match t with
  | .int _ => []
  | .flt f => [s!"{f.name} {f.name}_of_bits({t.storeTy} b) \{ {f.name}* p = (&b) as {f.name}*; return *p; }"]

/-- 浮動小数をビット列として読む関数 -/
def showDecls (t : NumTy) : List String :=
  match t with
  | .int _ => []
  | .flt f => [s!"{t.storeTy} bits_of_{f.name}({f.name} d) \{ {t.storeTy}* p = (&d) as {t.storeTy}*; return *p; }"]

end NumTy

/-- ビット列の16進の表記（説明に使う） -/
def hex (f : Format) (b : Nat) : String :=
  let ds := Nat.toDigits 16 b
  "0x" ++ String.ofList (List.replicate (f.width / 4 - ds.length) '0' ++ ds)

/--
整数の値をCmのソースに書く。

- `2^63` 以上の値は16進で書く（10進で書くと `long` の範囲を超え、別の値のリテラルになる）
- `long` の最小値は、`long` の範囲に収まるリテラルどうしの引き算で書く（`-9223372036854775808` と書くと、`-` を付ける前のリテラルが `long` の範囲を超える）
-/
def intText (v : Int) : String :=
  if v ≥ 2 ^ 63 then "0x" ++ String.ofList (Nat.toDigits 16 v.toNat)
  else if v == -(2 ^ 63) then "(-9223372036854775807 - 1)"
  else toString v

#guard intText 0 == "0"
#guard intText (-128) == "-128"
#guard intText 9223372036854775807 == "9223372036854775807"
#guard intText (-9223372036854775807) == "-9223372036854775807"
#guard intText (-9223372036854775808) == "(-9223372036854775807 - 1)"
#guard intText 9223372036854775808 == "0x8000000000000000"
#guard intText 18446744073709551615 == "0xffffffffffffffff"

/--
10進の整数のリテラルの型（`int` に収まれば `int`、収まらなければ `long`）。
負の数は、絶対値のリテラルに単項の `-` を付けた式なので、絶対値で決まる。
-/
def literalTy (v : Int) : IntTy := if v.natAbs ≤ 2147483647 then .int else .long

/--
分母が2のべきの有理数を、10進の小数として正確に書く（`2.5`、`16777217.0` の形）。
`num / 2^k = (num × 5^k) / 10^k` なので、小数点以下 `k` 桁で正確に書ける。
-/
def decimalText (num : Int) (den : Nat) : String :=
  let k := Nat.log2 den
  let n := num.natAbs
  let digits := (toString ((n % den) * 5 ^ k)).toList
  let padded := List.replicate (k - digits.length) '0' ++ digits
  let trimmed := (padded.reverse.dropWhile (· == '0')).reverse
  let frac := if trimmed.isEmpty then "0" else String.ofList trimmed
  (if num < 0 then "-" else "") ++ toString (n / den) ++ "." ++ frac

#guard decimalText 0 1 == "0.0"
#guard decimalText 5 2 == "2.5"
#guard decimalText (-5) 2 == "-2.5"
#guard decimalText 1 16 == "0.0625"
#guard decimalText 31 4 == "7.75"
#guard decimalText 4 2 == "2.0"
#guard decimalText 16777217 1 == "16777217.0"
#guard decimalText (2 ^ 24 + 1) (2 ^ 24) == "1.000000059604644775390625"
#guard decimalText (2 ^ 24 - 1) (2 ^ 24) == "0.999999940395355224609375"
#guard decimalText (-(2 ^ 32 - 1)) 2 == "-2147483647.5"

/-- 有限の値の10進の表記（正確に書く）。NaNと無限大は書けない -/
def floatText (f : Format) (bits : Nat) : Option String :=
  match decode f bits with
  | .fin s m e =>
    let (p, q) := toRat s m e
    some ((if s && m == 0 then "-" else "") ++ decimalText p q)
  | _ => none

#guard floatText binary64 0x4004000000000000 == some "2.5"
#guard floatText binary64 0xC004000000000000 == some "-2.5"
#guard floatText binary64 0x8000000000000000 == some "-0.0"
#guard floatText binary32 0x4B800000 == some "16777216.0"
#guard floatText binary32 0x3DCCCCCD == some "0.100000001490116119384765625"
#guard floatText binary64 0x47EFFFFFF0000000 == some "340282356779733661637539395458142568448.0"
#guard floatText binary64 0x7FF0000000000000 == none
#guard floatText binary32 0x7FC00000 == none

/-- 値（整数は数、浮動小数はビット列） -/
inductive Num where
  | int (t : IntTy) (v : Int)
  | flt (t : FloatTy) (bits : Nat)
  deriving Repr, BEq, Inhabited

namespace Num

/-- 値の型 -/
def ty : Num → NumTy
  | .int t _ => .int t
  | .flt t _ => .flt t

/-- 配列と実引数に書く表記（浮動小数はビット列） -/
def store : Num → String
  | .int _ v => intText v
  | .flt _ bits => intText bits

/-- 型を書いた宣言の初期化子に書く表記（浮動小数は10進の小数。有限の値だけに使う） -/
def init : Num → String
  | .int _ v => intText v
  | .flt t bits => (floatText t.fmt bits).getD "0.0"

/--
この型の値を表す、リテラルの式。
整数のリテラルの型は `int` か `long`、小数のリテラルの型は `double` なので、他の型の値は `as` で作る。
-/
def atom (x : Num) : String :=
  let text := x.init
  let lit := if text.startsWith "-" then s!"({text})" else text
  match x with
  | .int t v => if literalTy v == t && v < 2 ^ 63 then lit else s!"({lit} as {t.name})"
  | .flt t _ => if t == .double then lit else s!"({lit} as {t.name})"

/-- リテラルで書ける値かどうか（NaNと無限大は書けない） -/
def writable : Num → Bool
  | .int _ _ => true
  | .flt t bits => (floatText t.fmt bits).isSome

/-- グローバルの定数の名前（型と値で決める） -/
def globalName : Num → String
  | .int t v => s!"g_{t.name}_{if v < 0 then "m" else ""}{v.natAbs}"
  | .flt t bits => s!"g_{t.name}_b{bits}"

/-- 説明に使う表記 -/
def describe : Num → String
  | .int _ v => toString v
  | .flt t bits => hex t.fmt bits

end Num

#guard (Num.int .int 16777217).atom == "16777217"
#guard (Num.int .int (-7)).atom == "(-7)"
#guard (Num.int .int (-2147483648)).atom == "((-2147483648) as int)"
#guard (Num.int .tiny (-128)).atom == "((-128) as tiny)"
#guard (Num.int .long 7).atom == "(7 as long)"
#guard (Num.int .long 9007199791611905).atom == "9007199791611905"
#guard (Num.int .long (-9223372036854775808)).atom == "(-9223372036854775807 - 1)"
#guard (Num.int .ulong 9007199791611905).atom == "(9007199791611905 as ulong)"
#guard (Num.int .ulong 9223372586610589697).atom == "(0x8000008000000001 as ulong)"
#guard (Num.flt .double 0x4004000000000000).atom == "2.5"
#guard (Num.flt .double 0xC004000000000000).atom == "(-2.5)"
#guard (Num.flt .float 0xC0200000).atom == "((-2.5) as float)"
#guard (Num.flt .udouble 0x4004000000000000).atom == "(2.5 as udouble)"
#guard (Num.int .long (-128)).globalName == "g_long_m128"
#guard (Num.flt .float 0x40200000).globalName == "g_float_b1075838976"

/-- 変換の結果 -/
inductive Outcome where
  /-- 値が決まる -/
  | val (x : Num)
  /-- 値を規定しない（理由） -/
  | unspec (why : String)
  deriving Repr, BEq, Inhabited

/-- 値を型 `dst` へ変換した結果を、意味論の定義で求める -/
def convert (x : Num) (dst : NumTy) : Outcome :=
  match x, dst with
  | .int s v, .flt d =>
    let r := castFromInt s d v
    if r.unspec then .unspec s!"負の値を {d.name} へ変換した結果は規定しない" else .val (.flt d r.val)
  | .flt s bits, .int d =>
    let r := castToInt s d bits
    if !r.unspec then .val (.int d r.val)
    else if isNaN s.fmt bits then .unspec "NaNを整数へ変換した結果は規定しない"
    else if (truncate s.fmt bits).isNone then .unspec "無限大を整数へ変換した結果は規定しない"
    else if s.nonNeg && isNegative s.fmt bits then .unspec s!"負の {s.name} の値を変換した結果は規定しない"
    else .unspec s!"{d.name} の範囲に収まらない値を変換した結果は規定しない"
  | .flt s bits, .flt d =>
    let r := castFloat s d bits
    if r.unspec then .unspec s!"負の値を {(if d.nonNeg then d else s).name} として扱った結果は規定しない" else .val (.flt d r.val)
  | .int _ _, .int _ => .unspec "整数どうしの変換は、この検証項目では扱わない"

/-- 変換の並び（変換元の型と、順に変換していく型） -/
structure Route where
  src : NumTy
  steps : List NumTy
  deriving Repr, BEq, Inhabited

namespace Route

/-- 最後の型 -/
def dst (r : Route) : NumTy := r.steps.getLast?.getD r.src

/-- 名前の一部（`long_float`、`double_float_int` の形） -/
def tag (r : Route) : String := "_".intercalate ((r.src :: r.steps).map (·.name))

/-- 式 `e` を順に変換する式（`e as float`、`(e as float) as int` の形） -/
def expr (r : Route) (e : String) : String :=
  match r.steps with
  | [] => e
  | t :: rest => rest.foldl (fun acc u => s!"({acc}) as {u.name}") s!"{e} as {t.name}"

/-- 変換だけを行う関数の名前 -/
def fn (r : Route) : String := s!"cast_{r.tag}"

/-- 変換だけを行う関数 -/
def source (r : Route) : String :=
  s!"{r.dst.name} {r.fn}({r.src.name} a) \{ return {r.expr "a"}; }"

/-- 値を順に変換した結果（途中で規定しない結果になったら、全体を規定しない） -/
def apply (r : Route) (x : Num) : Outcome :=
  r.steps.foldl (init := Outcome.val x) fun acc t =>
    match acc with
    | .val y => convert y t
    | .unspec why => .unspec why

/-- 結果が決まるかどうか -/
def specified (r : Route) (x : Num) : Bool :=
  match r.apply x with
  | .val _ => true
  | .unspec _ => false

end Route

#guard ({ src := .int .long, steps := [.flt .float] } : Route).source == "float cast_long_float(long a) { return a as float; }"
#guard ({ src := .flt .double, steps := [.flt .float, .int .int] } : Route).source ==
  "int cast_double_float_int(double a) { return (a as float) as int; }"
-- 続けて変換するときは、1つ目の変換の結果を2つ目の変換に渡す
#guard ({ src := .flt .double, steps := [.flt .float, .int .int] } : Route).apply (.flt .double 0x4170000010000000) ==
  .val (.int .int 16777216)
#guard ({ src := .int .long, steps := [.flt .double, .flt .float] } : Route).apply (.int .long 9007199791611905) ==
  .val (.flt .float 0x5A000000)
#guard ({ src := .int .long, steps := [.flt .float, .flt .double] } : Route).apply (.int .long 9007199791611905) ==
  .val (.flt .double 0x4340000020000000)
#guard !({ src := .int .int, steps := [.flt .float, .int .int] } : Route).specified (.int .int 2147483647)

/-- 出力を、形式の幅のビット列として読んで判定する -/
def readBits (f : Format) (ok : Nat → Bool) (s : String) : Bool :=
  match s.toNat? with
  | some n => n < 2 ^ f.width && ok n
  | none => false

/-- 型の値の表記かどうか -/
def acceptsInt (t : IntTy) (s : String) : Bool :=
  match s.toInt? with
  | some v => t.minVal ≤ v && v ≤ t.maxVal
  | none => false

/-- 変換の結果として期待する1行 -/
def lineOf (dst : NumTy) (what : String) : Outcome → Line
  | .unspec why =>
    match dst with
    | .int t => Line.unspec s!"{t.name} の値（{why}）" (acceptsInt t) what
    | .flt t => Line.unspec s!"{t.name} のビット列（{why}）" (readBits t.fmt fun _ => true) what
  | .val (.int _ v) => Line.exact (toString v) what
  | .val (.flt t bits) =>
    if isNaN t.fmt bits then
      Line.unspec "NaN（符号とペイロードは規定しない）" (readBits t.fmt (isNaN t.fmt)) what
    else Line.exact (toString bits) s!"{what} = {hex t.fmt bits}"

end CmVerify.Items.Cm.Conv02
