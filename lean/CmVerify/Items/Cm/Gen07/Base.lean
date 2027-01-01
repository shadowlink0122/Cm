import CmVerify.Gen.Constant
import CmVerify.Spec.Macro
import CmVerify.Spec.Macro.Test

/-!
# CM-GEN-07 で使う、`macro` の宣言の書き方と期待する行

定数マクロの初期化子は、2通りに書く。

- `bare`: リテラルだけ（`macro tiny B_tiny_m128 = -128;`）
- `made`: 宣言の型の値を作る式（`macro tiny C_tiny_m128 = (-128) as tiny;`）

どちらも、値は宣言の型の値で、同じになる。
今のコンパイラは、リテラルだけの初期化子の参照を、使う場所のリテラルに置き換えるので、2つを分けて確かめる。
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 初期化子の書き方 -/
inductive Form where
  | bare
  | made
  deriving Repr, BEq, Inhabited

namespace Form

def all : List Form := [.bare, .made]

/-- 検査の名前に使う語 -/
def tag : Form → String
  | .bare => "bare"
  | .made => "made"

/-- マクロの名前の先頭 -/
def stem : Form → String
  | .bare => "B_"
  | .made => "C_"

end Form

/-- `char` の値のリテラル（表示できる文字だけを使う） -/
def charText (v : Int) : String := s!"'{Char.ofNat v.toNat}'"

/-- 値の初期化子 -/
def initText (f : Form) (e : Expr) : String :=
  match f, e with
  | .bare, .num .char v => charText v
  | .bare, .num _ v => intText v
  | .made, .num t v => s!"{if v < 0 && v != -(2 ^ 63) then s!"({v})" else intText v} as {t.name}"
  | .bare, .bool b => toString b
  | .made, .bool b => if b then "1 < 2" else "2 < 1"
  | .bare, .flt t bits => floatText t.fmt bits
  | .made, .flt t bits =>
    let s := floatText t.fmt bits
    s!"{if Float.isNeg t.fmt bits then s!"({s})" else s} as {t.name}"
  | _, _ => ""

/-- 値を持つマクロの名前 -/
def macroName (f : Form) (e : Expr) : String := f.stem ++ leafStem e

/-- 値を持つマクロの宣言 -/
def macroDecl (f : Form) (e : Expr) : String := s!"macro {(leafTy e).name} {macroName f e} = {initText f e};"

#guard macroDecl .bare (.num .tiny (-128)) == "macro tiny B_tiny_m128 = -128;"
#guard macroDecl .made (.num .tiny (-128)) == "macro tiny C_tiny_m128 = (-128) as tiny;"
#guard macroDecl .bare (.num .ulong 18446744073709551615) == "macro ulong B_ulong_18446744073709551615 = 0xffffffffffffffff;"
#guard macroDecl .made (.num .long (-9223372036854775808)) == "macro long C_long_m9223372036854775808 = (-9223372036854775807 - 1) as long;"
#guard macroDecl .bare (.num .char 65) == "macro char B_char_65 = 'A';"
#guard macroDecl .made (.bool false) == "macro bool C_bool_false = 2 < 1;"
#guard macroDecl .bare (.flt .double 0xC002000000000000) == "macro double B_double_13835621005235585024 = -2.25;"
#guard macroDecl .made (.flt .float 0x3F400000) == "macro float C_float_1061158912 = 0.75 as float;"

/-- 式の中の値を、マクロの参照にする（変数の参照は、そのまま書く） -/
def macroLeaf (f : Form) : Expr → String
  | .ref n => n
  | e => macroName f e

/-- 数を、浮動小数の値にする（`num / 2^k`） -/
def fl (t : Float.FloatTy) (num : Int) (k : Nat := 0) : Expr := .flt t (dyadic t.fmt num k)

/-- 検査する型 -/
def intTypes : List IntTy := IntTy.arith ++ IntTy.sized
def floatTypes : List Float.FloatTy := [.float, .double, .ufloat, .udouble]
def types : List Ty := intTypes.map .int ++ [.int .char, .bool] ++ floatTypes.map .flt

/-- 型ごとの値（整数は、両端と、`0` と `-1` と `7`。どの型も、値ごとに別のマクロを宣言する） -/
def valuesOf : Ty → List Expr
  | .int .char => [65, 122, 48].map (.num .char)
  | .int t => (if t.signed then [t.minVal, -1, 0, 7, t.maxVal] else [0, 7, 2 ^ (t.width - 1), t.maxVal]).map (.num t)
  | .bool => [.bool true, .bool false]
  | .flt t => (if t.nonNeg then [fl t 0, fl t 3 1, fl t 3 2, fl t 1000] else [fl t 0, fl t 3 1, fl t (-9) 2, fl t (-1000)])

/-- 式の値を、環境の下で求める -/
def valueIn (env : Env) (e : Expr) : Out := eval env e

/-- 期待する行 -/
def lineFor (ty : Ty) (e : Expr) : Line := lineOf ty (renderTop litLeaf e) (eval [] e)

-- 値は、どれも決まり、型の範囲に収まる
#guard types.all fun t => (valuesOf t).all fun e => !(lineFor t e).isUnspec
#guard ((valuesOf (.int .tiny)).map fun e => (lineFor (.int .tiny) e).text) == ["-128", "-1", "0", "7", "127"]
#guard ((valuesOf (.int .ulong)).map fun e => (lineFor (.int .ulong) e).text) == ["0", "7", "9223372036854775808", "18446744073709551615"]

end CmVerify.Items.Cm.Gen07
