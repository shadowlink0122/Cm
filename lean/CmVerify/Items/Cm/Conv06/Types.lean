import CmVerify.Item
import CmVerify.Spec.Implicit

/-!
# CM-CONV-06 で使う型、値の書き方、期待する行

- 数値の型（整数か浮動小数）と、その値を、1つの型で扱う
- 値は、整数は数として、浮動小数はビット列として持つ
- 期待値は `CmVerify/Spec/Implicit.lean` の定義で求める
- 出力の1行は、空白で区切った欄の並びとして扱う（変換の後の値の前後に、変わらないはずの値を出す検査があるため）
-/

namespace CmVerify.Items.Cm.Conv06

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

/-- 対象にする全ての型（整数8つと浮動小数4つ） -/
def all : List NumTy := IntTy.arith.map NumTy.int ++ FloatTy.all.map NumTy.flt

/-- 意味論の定義での型 -/
def spec : NumTy → Implicit.Ty
  | .int t => .int t
  | .flt t => .flt t

/-- 浮動小数の型かどうか -/
def isFlt : NumTy → Bool
  | .int _ => false
  | .flt _ => true

/-- 値を配列と実引数に書くときの型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : NumTy → String
  | .int t => t.name
  | .flt t => if t.fmt.width == 64 then "ulong" else "uint"

/-- 配列と実引数に書いた値を、この型の値として読む式 -/
def load (t : NumTy) (e : String) : String :=
  match t with
  | .int _ => e
  | .flt f => s!"{f.name}_of_bits({e})"

/-- 値を出力するときに、式の前に付ける関数の名前（整数は付けない。浮動小数はビット列にする関数） -/
def showFn : NumTy → String
  | .int _ => ""
  | .flt f => s!"bits_of_{f.name}"

/-- この型の値を出力する式 -/
def shown (t : NumTy) (e : String) : String := s!"{t.showFn}({e})"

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
- `long` の最小値は、`long` の範囲に収まるリテラルどうしの引き算で書く
-/
def intText (v : Int) : String :=
  if v ≥ 2 ^ 63 then "0x" ++ String.ofList (Nat.toDigits 16 v.toNat)
  else if v == -(2 ^ 63) then "(-9223372036854775807 - 1)"
  else toString v

#guard intText (-128) == "-128"
#guard intText (-9223372036854775808) == "(-9223372036854775807 - 1)"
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

#guard decimalText 5 2 == "2.5"
#guard decimalText (-5) 2 == "-2.5"
#guard decimalText 16777217 1 == "16777217.0"
#guard decimalText 1 16 == "0.0625"

/-- 有限の値の10進の表記（正確に書く）。NaNと無限大は書けない -/
def floatText (f : Format) (bits : Nat) : Option String :=
  match decode f bits with
  | .fin s m e =>
    let (p, q) := toRat s m e
    some ((if s && m == 0 then "-" else "") ++ decimalText p q)
  | _ => none

#guard floatText binary64 0x4004000000000000 == some "2.5"
#guard floatText binary32 0x3DCCCCCD == some "0.100000001490116119384765625"
#guard floatText binary64 0x7FF0000000000000 == none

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
この型の値を表す、定数の式。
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

/-- 出力に出るはずの表記（整数は10進、浮動小数はビット列の10進） -/
def text : Num → String
  | .int _ v => toString v
  | .flt _ bits => toString bits

/-- 説明に使う表記 -/
def describe : Num → String
  | .int _ v => toString v
  | .flt t bits => hex t.fmt bits

end Num

#guard (Num.int .int (-7)).atom == "(-7)"
#guard (Num.int .int (-2147483648)).atom == "((-2147483648) as int)"
#guard (Num.int .long 7).atom == "(7 as long)"
#guard (Num.int .long 5000000000).atom == "5000000000"
#guard (Num.int .ulong 9223372586610589697).atom == "(0x8000008000000001 as ulong)"
#guard (Num.int .short 0).atom == "(0 as short)"
#guard (Num.flt .double 0xC004000000000000).atom == "(-2.5)"
#guard (Num.flt .float 0x40200000).atom == "(2.5 as float)"
#guard (Num.flt .udouble 0).atom == "(0.0 as udouble)"

/-- 型 `t` の、値が `n` の定数（`n` は、どの型でも正確に表せる小さな非負の整数） -/
def small (t : NumTy) (n : Nat) : Num :=
  match t with
  | .int it => .int it n
  | .flt ft => .flt ft (ofInt ft.fmt n)

/-- 変換の結果 -/
inductive Outcome where
  /-- 値が決まる -/
  | val (x : Num)
  /-- 値を規定しない（理由） -/
  | unspec (why : String)
  deriving Repr, BEq, Inhabited

/-- 値を型 `dst` の位置へ `as` を書かずに書いたときの、変換の後の値を、意味論の定義で求める -/
def convert (x : Num) (dst : NumTy) : Outcome :=
  match x, dst with
  | .int s v, .int d => .val (.int d (Implicit.intToInt s d v).val)
  | .int s v, .flt d =>
    let r := Implicit.intToFloat s d v
    if r.unspec then .unspec s!"負の値を {d.name} へ変換した結果は規定しない" else .val (.flt d r.val)
  | .flt s bits, .int d =>
    let r := Implicit.floatToInt s d bits
    if !r.unspec then .val (.int d r.val)
    else if isNaN s.fmt bits then .unspec "NaNを整数へ変換した結果は規定しない"
    else if (truncate s.fmt bits).isNone then .unspec "無限大を整数へ変換した結果は規定しない"
    else if s.nonNeg && isNegative s.fmt bits then .unspec s!"負の {s.name} の値を変換した結果は規定しない"
    else .unspec s!"{d.name} の範囲に収まらない値を変換した結果は規定しない"
  | .flt s bits, .flt d =>
    let r := Implicit.floatToFloat s d bits
    if r.unspec then .unspec s!"負の値を {(if d.nonNeg then d else s).name} として扱った結果は規定しない" else .val (.flt d r.val)

/-- 結果が決まるかどうか -/
def specified (x : Num) (dst : NumTy) : Bool :=
  match convert x dst with
  | .val _ => true
  | .unspec _ => false

#guard convert (.int .int (-3)) (.int .long) == .val (.int .long (-3))
#guard convert (.int .long 5000000000) (.int .short) == .val (.int .short (-3584))
#guard convert (.int .int (-3)) (.int .uint) == .val (.int .uint 4294967293)
#guard convert (.int .uint 4000000000) (.flt .double) == .val (.flt .double 0x41EDCD6500000000)
#guard convert (.flt .double 0xC006000000000000) (.int .int) == .val (.int .int (-2))
#guard convert (.flt .double 0x4170000010000000) (.flt .float) == .val (.flt .float 0x4B800000)
#guard !specified (.flt .double 0x7FF8000000000000) (.int .int)
#guard !specified (.int .int (-3)) (.flt .udouble)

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

/-- 出力の1行の中の、1つの欄 -/
inductive Cell where
  /-- この表記と一致する -/
  | exact (s : String)
  /-- 値を規定しない（説明と、受け付けるかどうかの判定） -/
  | any (desc : String) (ok : String → Bool)
  deriving Inhabited

/-- 値の欄 -/
def Cell.ofNum (x : Num) : Cell := .exact x.text

/-- 変換の結果の欄 -/
def cellOf (dst : NumTy) : Outcome → Cell
  | .unspec why =>
    match dst with
    | .int t => .any s!"{t.name} の値（{why}）" (acceptsInt t)
    | .flt t => .any s!"{t.name} のビット列（{why}）" (readBits t.fmt fun _ => true)
  | .val (.int _ v) => .exact (toString v)
  | .val (.flt t bits) =>
    if isNaN t.fmt bits then .any "NaN（符号とペイロードは規定しない）" (readBits t.fmt (isNaN t.fmt))
    else .exact (toString bits)

/-- 欄の並びを、空白で区切った1行にする -/
def lineOfCells (cells : List Cell) (what : String) : Line :=
  let fixed := cells.all fun c =>
    match c with
    | .exact _ => true
    | .any _ _ => false
  let texts := cells.map fun c =>
    match c with
    | .exact s => s
    | .any d _ => d
  if fixed then Line.exact (" ".intercalate texts) what
  else
    Line.unspec (" ".intercalate texts) (what := what) fun s =>
      let toks := s.splitOn " "
      toks.length == cells.length &&
        (cells.zip toks).all fun (c, t) =>
          match c with
          | .exact e => e == t
          | .any _ ok => ok t

#guard (lineOfCells [.exact "11", .exact "-3", .exact "22"] "").accepts "11 -3 22"
#guard !(lineOfCells [.exact "11", .exact "-3", .exact "22"] "").accepts "11 -3 0"
#guard (lineOfCells [.exact "11", cellOf (.int .int) (.unspec "x"), .exact "22"] "").accepts "11 2147483647 22"
#guard !(lineOfCells [.exact "11", cellOf (.int .int) (.unspec "x"), .exact "22"] "").accepts "11 2147483648 22"
#guard !(lineOfCells [.exact "11", cellOf (.int .int) (.unspec "x"), .exact "22"] "").accepts "11 5 0"
#guard !(lineOfCells [.exact "11", cellOf (.int .int) (.unspec "x"), .exact "22"] "").accepts "11 5"

end CmVerify.Items.Cm.Conv06
