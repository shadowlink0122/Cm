import CmVerify.Spec.Float.Cast

/-!
# 数値のリテラルの値と型

ソースに書いた文字の並びから、数値のリテラルの値と型を求める。
根拠にした文書は次のとおりである。

- `docs/bnf/common/lexical.bnf` の「数値」: 字句の形
  - `0x`、`0o`、`0b` は大文字でも書けて、後ろに16進、8進、2進の数字が続く
  - 桁の区切りの `_` は、数字の直前にだけ書ける（`1_000` は書けて、`1_` と `1__0` は書けない）
  - 指数には `_` を書けない
- `docs/tutorials/ja/basics/variables.md` の「整数型」: 桁の区切りは、全ての基数と小数部で使える
- `docs/architecture/codegen/literals/numeric-literals.md`
  - 基数の付いたリテラルは、字句を読む段階で整数の値になる
  - 小数点か指数部を含むリテラルは、小数である
  - 型のサフィックス（`42L`、`10u`）は無い
- `docs/architecture/types/inference.md` の「リテラルの型付け」
  - 整数は、`int` の範囲なら `int`、超えたら `long` である
  - 16進、2進、8進は、`long` の範囲も超えたら `ulong` である
  - 小数は、いつも `double` である
- `docs/design/CANONICAL_SPEC.md` の10.3節: 変数などの型に収まるリテラルは、その型の値になる（`float f = 2.5;`、`ulong u = 0xFFFFFFFFFFFFFFFF;`）

10進の小数は、最も近い値に丸める（`docs/architecture/codegen-native/numeric-and-casts.md` が、`strtod` で元の値に戻る桁数を、表示に使うと説明しているので、同じ丸めにした）。
次のものは値を決めず、`none` にする。

- `long` に収まらない10進の整数を、型の決まっていない所に書いたもの
- 64ビットに収まらない整数
- 数字の無い指数部（`1e`）
-/

namespace CmVerify.Spec.Literal

/-- 読んだリテラル -/
inductive Value where
  | int (radix : Nat) (v : Nat)
  /-- 値は `num / den` -/
  | real (num den : Nat)
  deriving Repr, BEq, Inhabited

/-- 数字の値 -/
def digitOf (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/-- 数字の並びの値と、数字の個数（`_` は、数字の直前に1つだけ書ける） -/
def digits (radix : Nat) (cs : List Char) : Option (Nat × Nat) := go cs false 0 0
where
  go : List Char → Bool → Nat → Nat → Option (Nat × Nat)
    | [], sep, v, n => if sep || n == 0 then none else some (v, n)
    | c :: cs, sep, v, n =>
      if c == '_' then (if sep then none else go cs true v n)
      else match digitOf c with
        | some d => if d < radix then go cs false (v * radix + d) (n + 1) else none
        | none => none

/-- 10進の数字の並び（数字で始まる） -/
def decimal (cs : List Char) : Option (Nat × Nat) := if cs.head? == some '_' then none else digits 10 cs

/-- 指数部（符号の後ろは、区切りの無い数字） -/
def exponent (cs : List Char) : Option Int :=
  let (neg, cs) := match cs with | '-' :: cs => (true, cs) | '+' :: cs => (false, cs) | cs => (false, cs)
  if cs.contains '_' then none else (digits 10 cs).map fun (v, _) => if neg then -(Int.ofNat v) else Int.ofNat v

/-- 小数（`whole.frac e exp`） -/
def real (whole : List Char) (frac : Option (List Char)) (exp : Option (List Char)) : Option Value := do
  let (w, _) ← decimal whole
  let (f, n) ← match frac with | some cs => decimal cs | none => some (0, 0)
  let e ← match exp with | some cs => exponent cs | none => some 0
  let shift : Int := e - n
  let m := w * 10 ^ n + f
  return if shift ≥ 0 then .real (m * 10 ^ shift.toNat) 1 else .real m (10 ^ (-shift).toNat)

/-- リテラルを読む -/
def read (s : String) : Option Value :=
  let cs := s.toList
  let radix := match cs with
    | '0' :: c :: _ => if c == 'x' || c == 'X' then 16 else if c == 'o' || c == 'O' then 8 else if c == 'b' || c == 'B' then 2 else 10
    | _ => 10
  if radix != 10 then (digits radix (cs.drop 2)).map fun (v, _) => .int radix v
  else
    let mantissa := cs.takeWhile fun c => c != 'e' && c != 'E'
    let exp := if mantissa.length < cs.length then some (cs.drop (mantissa.length + 1)) else none
    let whole := mantissa.takeWhile (· != '.')
    let frac := if whole.length < mantissa.length then some (mantissa.drop (whole.length + 1)) else none
    if frac.isNone && exp.isNone then (decimal whole).map fun (v, _) => .int 10 v else real whole frac exp

/-- 型の決まっていない所に書いた整数の型 -/
def intTy (radix v : Nat) : Option IntTy :=
  if Int.ofNat v ≤ IntTy.int.maxVal then some .int
  else if Int.ofNat v ≤ IntTy.long.maxVal then some .long
  else if radix != 10 && Int.ofNat v ≤ IntTy.ulong.maxVal then some .ulong
  else none

/-- 小数のリテラルのビット列 -/
def bits (f : Float.Format) (num den : Nat) : Nat := Float.ofRat f (Int.ofNat num) den false

/-- `float` の値が、初めに `double` へ丸めても変わらないか（2回の丸めで値が変わるリテラルは、文書が決めていないので使わない） -/
def stable (num den : Nat) : Bool :=
  (Float.castFloat .double .float (bits Float.binary64 num den)).val == bits Float.binary32 num den

/-! ## 文書の例 -/

#guard read "1_000_000" == some (.int 10 1000000)
#guard read "0b1010_1010" == some (.int 2 170)
#guard read "0xFF_FF_FF" == some (.int 16 0xFFFFFF)
#guard read "0o755" == some (.int 8 493)
#guard read "0XfF" == some (.int 16 255)
#guard read "3.141_592" == some (.real 3141592 1000000)
#guard read "2.5e3" == some (.real 2500 1)
#guard read "1e-2" == some (.real 1 100)
#guard read "007" == some (.int 10 7)
#guard ["1_", "1__0", "_1", "0x_", "0b2", "0o8", "1._5", "1_.5", "1e5_0", "1e", "1e+", "42L", "10u", "1.5f", "0xG", ""].all fun s => (read s).isNone
#guard (intTy 10 42, intTy 10 3000000000, intTy 16 0xFFFFFFFFF) == (some .int, some .long, some .long)
#guard (intTy 16 0xFFFFFFFFFFFFFFFF, intTy 10 0xFFFFFFFFFFFFFFFF, intTy 2 (2 ^ 64)) == (some .ulong, none, none)
#guard bits Float.binary64 31415 10000 == 0x400921CAC083126F
#guard bits Float.binary32 1 10 == 0x3DCCCCCD

end CmVerify.Spec.Literal
