import CmVerify.Spec.Int
import CmVerify.Spec.Float

/-!
# 型の異なる数値どうしの二項演算の意味論

左右の型が違う二項演算（算術、ビット演算、シフト、比較）の結果を、`docs/design/CANONICAL_SPEC.md` の次の節から書き起こす。

- 10.1節: シフトの演算の幅は、両方の型のうち広い方の幅である。右シフトは、どちらかが符号なしなら論理シフト、両方が符号付きなら算術シフトである
- 10.2節: 整数どうしの幅の混在は、結果の型がより広い方になる。整数と浮動小数の混在は、整数を浮動小数の側の型へ昇格する（`float` と `double` は `double`）
- 10.3節: 整数の幅の違う変換は、2の補数で拡張する（符号付きは符号拡張、符号なしはゼロ拡張）。`int` から `long`、`uint` から `long`、`int` から `double`、`float` から `double` は値を保つ
- 10.8節: `char` は符号なし8ビットで、整数への変換はゼロ拡張である
- 10.10節: 符号付きの最小値を `-1` で割ると、商は被除数、余りは `0` になる。ゼロ除算は実行時エラーで止まる

仕様に規則が無い次の動作は、値を規定しない。

- 幅が同じで符号の有無だけが違う組の、結果の型（`docs/design/v0.18.0/lean-backend-verification.md` の「先に決める仕様」）
- 符号の有無が違う組の除算、剰余、比較を、符号付きと符号なしのどちらで行うか（10.2節は、符号が混在したときの扱いを書いていない）
- 整数から浮動小数への昇格で、値を正確に表せないときの丸めの向き
- `ufloat` と `udouble` の値が負になる場合

符号の有無が違う組の除算、剰余、比較は、両方の値が符号の解釈によらないとき（演算の幅へ拡張した値の最上位のビットが、どちらも立っていないとき）だけ、結果を期待値にする。
このときは、符号付きで行っても符号なしで行っても、数としての値で行っても、結果が同じになる。
-/

namespace CmVerify.Spec.Mixed

/-- 符号の扱い -/
inductive Sign where
  /-- 符号付き -/
  | signed
  /-- 符号なし -/
  | unsigned
  /-- 仕様が決めていない -/
  | undecided
  deriving Repr, DecidableEq, BEq, Inhabited

/-- `Bool` で表した符号を `Sign` にする -/
def Sign.ofBool (s : Bool) : Sign := if s then .signed else .unsigned

/-- 整数の型の組の、演算の決まり方 -/
structure IntRule where
  /-- 演算の幅（両方の型のうち広い方の幅、10.1節と10.2節） -/
  width : Nat
  /-- 結果の型の符号（`+`、`-`、`*` のあふれの判定と、結果の表示に使う） -/
  result : Sign
  /-- 除算、剰余、比較の符号 -/
  eval : Sign
  deriving Repr, BEq, Inhabited

/--
整数の型の組から、演算の決まり方を求める。

- 幅が違えば、結果の型は広い方である（10.2節）
- 幅が同じで符号の有無も同じなら、その符号で行う（`char` と `utiny` の組）
- 幅が同じで符号の有無が違えば、結果の型は決まっていない
- 除算、剰余、比較の符号は、符号の有無が同じ組でだけ決まる
-/
def intRule (ta tb : IntTy) : IntRule :=
  let wide := if ta.width ≥ tb.width then ta else tb
  { width := wide.width
    result := if ta.width == tb.width && ta.signed != tb.signed then .undecided else Sign.ofBool wide.signed
    eval := if ta.signed == tb.signed then Sign.ofBool ta.signed else .undecided }

/--
演算の幅への拡張（符号付きは符号拡張、符号なしはゼロ拡張、10.3節と10.8節）。
広げる向きの `Spec.Int.cast` と同じ値になる。
-/
@[cm_spec] def ext (s : Bool) (w : Nat) (a : BitVec wa) : BitVec w :=
  match s with
  | true => a.signExtend w
  | false => a.zeroExtend w

/--
整数どうしの二項演算。
`sa` と `sb` は左右の型の符号、`result` と `eval` は `intRule` で決めた符号、`w` は演算の幅である。

1. 左右の値を演算の幅へ拡張する
2. `+`、`-`、`*` は、結果の型の符号であふれを判定する（結果の型が決まっていなければ、どちらかの符号であふれる場合を規定しない）
3. `/`、`%` は、符号が決まっていれば `Spec.Int.binop` と同じで、決まっていなければ、両方の値の最上位のビットが立っていない場合だけ値を規定する
4. `&`、`|`、`^` は、符号によらない
5. シフト量は演算の幅で割った余りを使い、右シフトは両方が符号付きのときだけ算術シフトにする（10.1節）。右の型が符号付きで値が負のシフト量は規定しない
-/
@[cm_spec] def intBinop (op : BinOp) (sa sb : Bool) (result eval : Sign) (w : Nat)
    (a : BitVec wa) (b : BitVec wb) : Res (BitVec w) :=
  match op with
  | .add | .sub | .mul =>
    match result with
    | .signed => Int.binop op true (ext sa w a) (ext sb w b)
    | .unsigned => Int.binop op false (ext sa w a) (ext sb w b)
    | .undecided =>
      { panic := false
        unspec := (Int.binop op true (ext sa w a) (ext sb w b)).unspec ||
          (Int.binop op false (ext sa w a) (ext sb w b)).unspec
        val := (Int.binop op false (ext sa w a) (ext sb w b)).val }
  | .div =>
    match eval with
    | .signed => Int.binop .div true (ext sa w a) (ext sb w b)
    | .unsigned => Int.binop .div false (ext sa w a) (ext sb w b)
    | .undecided =>
      { panic := ext sb w b == 0#w
        unspec := (ext sa w a).msb || (ext sb w b).msb
        val := (ext sa w a).udiv (ext sb w b) }
  | .mod =>
    match eval with
    | .signed => Int.binop .mod true (ext sa w a) (ext sb w b)
    | .unsigned => Int.binop .mod false (ext sa w a) (ext sb w b)
    | .undecided =>
      { panic := ext sb w b == 0#w
        unspec := (ext sa w a).msb || (ext sb w b).msb
        val := (ext sa w a).umod (ext sb w b) }
  | .band => { panic := false, unspec := false, val := ext sa w a &&& ext sb w b }
  | .bor => { panic := false, unspec := false, val := ext sa w a ||| ext sb w b }
  | .bxor => { panic := false, unspec := false, val := ext sa w a ^^^ ext sb w b }
  | .shl =>
    { panic := false
      unspec := sb && b.msb
      val := ext sa w a <<< Int.shiftAmount (ext sb w b) }
  | .shr =>
    { panic := false
      unspec := sb && b.msb
      val :=
        match sa, sb with
        | true, true => (ext sa w a).sshiftRight' (Int.shiftAmount (ext sb w b))
        | _, _ => ext sa w a >>> Int.shiftAmount (ext sb w b) }

/--
整数どうしの比較。

- 符号の有無が同じ組は、演算の幅へ拡張して、その符号で比べる
- 符号の有無が違う組は、両方の値の最上位のビットが立っていない場合だけ値を規定する
-/
@[cm_spec] def intCmp (op : CmpOp) (sa sb : Bool) (eval : Sign) (w : Nat)
    (a : BitVec wa) (b : BitVec wb) : Res Bool :=
  match eval with
  | .signed => { panic := false, unspec := false, val := Int.cmp op true (ext sa w a) (ext sb w b) }
  | .unsigned => { panic := false, unspec := false, val := Int.cmp op false (ext sa w a) (ext sb w b) }
  | .undecided =>
    { panic := false
      unspec := (ext sa w a).msb || (ext sb w b).msb
      val := Int.cmp op false (ext sa w a) (ext sb w b) }

/-- 浮動小数の型 -/
inductive FloatTy where
  | float
  | double
  | ufloat
  | udouble
  deriving Repr, DecidableEq, BEq, Inhabited

namespace FloatTy

/-- Cmのソースでの型の名前 -/
def name : FloatTy → String
  | .float => "float"
  | .double => "double"
  | .ufloat => "ufloat"
  | .udouble => "udouble"

/-- 型の形式（`float` と `ufloat` は単精度、`double` と `udouble` は倍精度） -/
def fmt : FloatTy → Float.Format
  | .float | .ufloat => Float.binary32
  | .double | .udouble => Float.binary64

/-- 負の値を入れない型かどうか -/
def nonNeg : FloatTy → Bool
  | .ufloat | .udouble => true
  | .float | .double => false

/-- 全ての浮動小数の型 -/
def all : List FloatTy := [.float, .double, .ufloat, .udouble]

end FloatTy

/-- 浮動小数の四則 -/
inductive ArithOp where
  | add
  | sub
  | mul
  | div
  deriving Repr, DecidableEq, BEq, Inhabited

namespace ArithOp

/-- Cmのソースでの演算子 -/
def symbol : ArithOp → String
  | .add => "+"
  | .sub => "-"
  | .mul => "*"
  | .div => "/"

/-- 名前（生成する関数の名前に使う） -/
def name : ArithOp → String
  | .add => "add"
  | .sub => "sub"
  | .mul => "mul"
  | .div => "div"

end ArithOp

/-- 浮動小数を含む演算の被演算子（整数は数としての値、浮動小数はビット列で持つ） -/
inductive Operand where
  | int (t : IntTy) (v : _root_.Int)
  | flt (t : FloatTy) (bits : Nat)
  deriving Repr, BEq, Inhabited

namespace Operand

/-- 値が負かどうか（浮動小数は符号のビットで判定する） -/
def isNeg : Operand → Bool
  | .int _ v => v < 0
  | .flt t bits => Float.isNeg t.fmt bits

end Operand

/--
浮動小数を含む組の、演算の形式（10.2節）。

- 整数と浮動小数の組は、浮動小数の側の型の形式である
- 浮動小数どうしの組は、広い方の形式である（`float` と `double` は `double`）
-/
def opFormat : Operand → Operand → Float.Format
  | .flt f _, .flt g _ => if f.fmt.width ≥ g.fmt.width then f.fmt else g.fmt
  | .flt f _, .int _ _ => f.fmt
  | .int _ _, .flt g _ => g.fmt
  -- 整数どうしの組には使わない
  | .int _ _, .int _ _ => Float.binary64

/--
結果の型が、負の値を入れない型（`ufloat`、`udouble`）になりうるかどうか。

- 整数と浮動小数の組は、浮動小数の側の型が結果の型になる
- 幅の違う浮動小数どうしの組は、広い方の型が結果の型になる
- 幅が同じ浮動小数どうしの組（`float` と `ufloat`、`double` と `udouble`）は、どちらが結果の型になるかが決まっていない
-/
def mayBeNonNeg : Operand → Operand → Bool
  | .flt f _, .flt g _ =>
    if f.fmt.width > g.fmt.width then f.nonNeg
    else if g.fmt.width > f.fmt.width then g.nonNeg
    else f.nonNeg || g.nonNeg
  | .flt f _, .int _ _ => f.nonNeg
  | .int _ _, .flt g _ => g.nonNeg
  | .int _ _, .int _ _ => false

/--
被演算子を演算の形式へ昇格する。

- 整数は、正確に表せる値だけを昇格する（正確に表せない値は、丸めの向きが仕様に無いので `none` にする）
- 単精度の値は、値を変えずに倍精度にする（10.3節の `float` から `double`）
-/
def promote (f : Float.Format) : Operand → Option Nat
  | .int _ v => Float.ofIntExact f v
  | .flt t bits => if t.fmt == f then some bits else some (Float.widen bits)

/-- 浮動小数を含む四則の結果 -/
structure FloatRes where
  /-- 値を規定しない -/
  unspec : Bool
  /-- 演算の形式 -/
  fmt : Float.Format
  /-- 結果のビット列（演算の形式。NaNのときは符号とペイロードを規定しない） -/
  bits : Nat
  deriving Repr, BEq, Inhabited

/--
浮動小数を含む四則。

1. 両方の被演算子を演算の形式へ昇格する（10.2節）
2. その形式で、`Spec.Float` の演算を行う
3. 整数を正確に表せないときは、値を規定しない
4. 結果の型が負の値を入れない型（`ufloat`、`udouble`）になりうる組は、被演算子か結果が負になるときに値を規定しない
-/
def floatArith (op : ArithOp) (a b : Operand) : FloatRes :=
  let f := opFormat a b
  match promote f a, promote f b with
  | some x, some y =>
    let r := match op with
      | .add => Float.add f x y
      | .sub => Float.sub f x y
      | .mul => Float.mul f x y
      | .div => Float.div f x y
    { unspec := mayBeNonNeg a b && (a.isNeg || b.isNeg || Float.isNeg f r), fmt := f, bits := r }
  | _, _ => { unspec := true, fmt := f, bits := 0 }

/-- 浮動小数を含む比較（昇格と、値を規定しない条件は `floatArith` と同じ） -/
def floatCmp (op : CmpOp) (a b : Operand) : Res Bool :=
  let f := opFormat a b
  match promote f a, promote f b with
  | some x, some y =>
    let r := match op with
      | .eq => Float.eq f x y
      | .ne => Float.ne f x y
      | .lt => Float.lt f x y
      | .le => Float.le f x y
      | .gt => Float.gt f x y
      | .ge => Float.ge f x y
    { panic := false, unspec := mayBeNonNeg a b && (a.isNeg || b.isNeg), val := r }
  | _, _ => { panic := false, unspec := true, val := false }

end CmVerify.Spec.Mixed
