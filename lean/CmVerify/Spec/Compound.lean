import CmVerify.Spec.Int
import CmVerify.Spec.Float
import CmVerify.Spec.Float.Cast

/-!
# 複合代入の意味論

複合代入 `a op= b`（`+=`、`-=`、`*=`、`/=`、`%=`、`&=`、`|=`、`^=`、`<<=`、`>>=`）で、左辺に入る値を書く。
左辺の型、右辺の型、両方の値を渡すと、結果が決まる。
左辺の式は副作用を持たないものとする（左辺の評価の回数は、ここでは扱わない）。

根拠にした文書は次のとおりである。

- `docs/design/cm_grammar.md` の `assign_op`: 複合代入の演算子は、上の10個である
- `docs/tutorials/ja/basics/operators.md` の「複合代入演算子」と「ビット複合代入」: `x += 5` は `x = x + 5`、`x <<= 2` は `x = x << 2` と同じである（例は、左右の型が同じ）
- `docs/design/CANONICAL_SPEC.md` の10.2節: 複合代入（`+= -= *= /= %=`）は、宛先型（左辺）へ右辺を揃える（`double += int` はsitofp、`int += double` はfptosi切り詰め）
- `docs/design/CANONICAL_SPEC.md` の10.3節: 複合代入は代入的文脈であり、整数同士の幅の違う変換は2の補数で折り返す
- `docs/design/CANONICAL_SPEC.md` の10.1節: シフトの演算の幅は、両方の型のうち広い方の幅である。右シフトは、どちらかが符号なしなら論理シフト、両方が符号付きなら算術シフトである
- `docs/design/CANONICAL_SPEC.md` の10.10節: ゼロ除算は実行時エラーで止まり、符号付きの最小値を `-1` で割ると、商は被除数、余りは `0` になる

左右の型が同じときは、同じ型の二項演算 `a op b` の結果になる（整数は `Spec.Int.binop`、浮動小数は `Spec.Float` の四則）。
左右の型が違うときは、演算子の種類で次のように決める。

- `+=`、`-=`、`*=`、`/=`、`%=`（10.2節が挙げる5つ）
  - 右辺を左辺の型へ変換してから、左辺の型で演算する
  - 整数から整数への変換は `Spec.Int.cast`、浮動小数が絡む変換は `Spec.Float` の `castFromInt`、`castToInt`、`castFloat` を使う
  - `/=` と `%=` は、変換した後の右辺が `0` のときにゼロ除算で止まる
- `&=`、`|=`、`^=`
  - 10.2節は挙げていないが、右辺を左辺の型へ変換してから演算した結果と、両方を広い方の幅へ拡張して演算してから左辺の型へ折り返した結果が、同じビット列になる
  - そのビット列を結果にする
- `<<=`、`>>=`
  - 10.2節は挙げていないので、10.1節のシフトの規則をそのまま当てはめる
  - 両方の型のうち広い方の幅で、その幅で割った余りをシフト量にしてシフトする
  - 結果を左辺の型へ折り返す（10.3節）

仕様に規則が無い次の動作は、値を規定しない。

- `+=`、`-=`、`*=` が、左辺の型であふれる場合（`Spec.Int.binop` と同じ）
- 右辺の型が符号付きで、シフト量が負の場合（`Spec.Int.binop` と同じ）
- 浮動小数から整数への変換の結果を規定しない値（NaN、無限大、範囲に収まらない値）を、右辺にした場合
  - `/=` と `%=` では、止まるかどうかも決まらない
- `ufloat` と `udouble` の値が負になる場合
- 結果がNaNのときの、符号とペイロード
- 左辺が浮動小数の `%=`（余りの求め方を定めた文書が無い）
- 浮動小数が絡む `&=`、`|=`、`^=`、`<<=`、`>>=`（受理するかどうかを定めた文書が無い）
-/

namespace CmVerify.Spec.Compound

open CmVerify.Spec.Float (FloatTy)

/-- 複合代入の演算子の表記（`+=` の形） -/
def symbol (op : BinOp) : String := op.symbol ++ "="

/-- 10.2節が「宛先型へ右辺を揃える」と定めている演算子（`+=`、`-=`、`*=`、`/=`、`%=`）かどうか -/
def aligns : BinOp → Bool
  | .add | .sub | .mul | .div | .mod => true
  | .band | .bor | .bxor | .shl | .shr => false

/-- ゼロ除算で止まりうる演算子（`/=`、`%=`）かどうか -/
def divides : BinOp → Bool
  | .div | .mod => true
  | _ => false

/-- シフトの演算の幅（両方の型のうち広い方の幅、10.1節） -/
def shiftWidth (ta tb : IntTy) : Nat := if ta.width ≥ tb.width then ta.width else tb.width

/--
演算の幅への拡張（符号付きは符号拡張、符号なしはゼロ拡張、10.3節）。
広げる向きの `Spec.Int.cast` と同じ値になる。
-/
@[cm_spec] def ext (s : Bool) (w : Nat) (a : BitVec wa) : BitVec w :=
  match s with
  | true => a.signExtend w
  | false => a.zeroExtend w

/--
整数どうしの複合代入 `a op= b` で、左辺に入る値。
`sa` と `sb` は左辺と右辺の型の符号、`w` はシフトの演算の幅（`shiftWidth`）である。

1. `+=`、`-=`、`*=`、`/=`、`%=` は、右辺を左辺の型へ変換してから、左辺の型で演算する（10.2節、10.3節）
2. `&=`、`|=`、`^=` は、右辺を左辺の型へ変換してから演算する（広い方の幅で演算してから折り返しても、同じビット列になる）
3. `<<=`、`>>=` は、両方の値を演算の幅へ拡張し、演算の幅で割った余りをシフト量にしてシフトしてから、左辺の型へ折り返す（10.1節、10.3節）
4. 右シフトは、両方の型が符号付きのときだけ算術シフトにする（10.1節）
5. 右辺の型が符号付きで値が負のシフト量は、規定しない
-/
@[cm_spec] def intAssign (op : BinOp) (sa sb : Bool) (w : Nat) (a : BitVec wa) (b : BitVec wb) :
    Res (BitVec wa) :=
  match op with
  | .add | .sub | .mul | .div | .mod | .band | .bor | .bxor => Int.binop op sa a (Int.cast sb wa b)
  | .shl =>
    { panic := false
      unspec := sb && b.msb
      val := BitVec.setWidth wa (ext sa w a <<< Int.shiftAmount (ext sb w b)) }
  | .shr =>
    { panic := false
      unspec := sb && b.msb
      val :=
        match sa, sb with
        | true, true => BitVec.setWidth wa ((ext sa w a).sshiftRight' (Int.shiftAmount (ext sb w b)))
        | _, _ => BitVec.setWidth wa (ext sa w a >>> Int.shiftAmount (ext sb w b)) }

/-- ビット列を、型の符号で数として読む -/
def valueOf (s : Bool) (a : BitVec w) : Int := if s then a.toInt else a.toNat

/-- 整数どうしの複合代入を、型と、数としての値で求める -/
def intInt (op : BinOp) (ta tb : IntTy) (x y : Int) : Res Int :=
  let r := intAssign op ta.signed tb.signed (shiftWidth ta tb) (BitVec.ofInt ta.width x) (BitVec.ofInt tb.width y)
  { panic := r.panic, unspec := r.unspec, val := valueOf ta.signed r.val }

/--
左辺が整数、右辺が浮動小数の複合代入（`+=`、`-=`、`*=`、`/=`、`%=`）で、左辺に入る値。
`x` は左辺の値、`bits` は右辺の型 `tb` の値のビット列である。

1. 右辺を左辺の型へ変換する（10.2節のfptosi切り詰め）
2. 左辺の型で演算する（`/=` と `%=` は、変換した後の右辺が `0` のときにゼロ除算で止まる）
3. 変換の結果を規定しない値のときは、結果を規定しない（`/=` と `%=` では、止まるかどうかも決まらない）

10.2節が挙げていない演算子（`&=`、`|=`、`^=`、`<<=`、`>>=`）は `none` にする。
-/
def intFloat (op : BinOp) (ta : IntTy) (tb : FloatTy) (x : Int) (bits : Nat) : Option (Res Int) :=
  if !aligns op then none
  else
    let c := Float.castToInt tb ta bits
    if c.unspec then some { panic := false, unspec := true, val := 0 }
    else
      let r := Int.binop op ta.signed (BitVec.ofInt ta.width x) (BitVec.ofInt ta.width c.val)
      some { panic := r.panic, unspec := r.unspec, val := valueOf ta.signed r.val }

/-- 浮動小数の四則（`+=`、`-=`、`*=`、`/=` に当たる演算。それ以外は `none`） -/
def floatOp (f : Float.Format) : BinOp → Option (Nat → Nat → Nat)
  | .add => some (Float.add f)
  | .sub => some (Float.sub f)
  | .mul => some (Float.mul f)
  | .div => some (Float.div f)
  | _ => none

/--
左辺が浮動小数の複合代入で、右辺を左辺の型へ変換した後の演算。
`a` は左辺の値のビット列、`rhs` は左辺の型へ変換した右辺である。

- 左辺の型の形式で演算する
- 左辺の型が `ufloat` か `udouble` で、左辺の値か結果が負になるときは、規定しない
- 結果がNaNのときは、符号とペイロードを規定しない（NaNであることは決まる）
-/
def floatAssign (op : BinOp) (ta : FloatTy) (a : Nat) (rhs : Res Nat) : Option (Res Nat) :=
  (floatOp ta.fmt op).map fun f =>
    let r := f a rhs.val
    { panic := false
      unspec := rhs.unspec || (ta.nonNeg && (Float.isNegative ta.fmt a || Float.isNegative ta.fmt r))
      val := r }

/-- 左辺が浮動小数、右辺が整数の複合代入（右辺を左辺の型へ変換する。10.2節のsitofp） -/
def floatInt (op : BinOp) (ta : FloatTy) (tb : IntTy) (a : Nat) (y : Int) : Option (Res Nat) :=
  floatAssign op ta a (Float.castFromInt tb ta y)

/--
左辺も右辺も浮動小数の複合代入（右辺を左辺の型へ変換する。10.2節、10.3節）。
左右の型が同じときは、右辺の値をそのまま使う。
-/
def floatFloat (op : BinOp) (ta tb : FloatTy) (a b : Nat) : Option (Res Nat) :=
  floatAssign op ta a (Float.castFloat tb ta b)

end CmVerify.Spec.Compound
