import CmVerify.Attr

/-!
# Cmの整数、`bool`、`char` の意味論

`docs/design/CANONICAL_SPEC.md` の次の節に対応する。

- 10.1節: シフト量は演算の幅で割った余りを使い、右シフトは符号の有無で埋め方を変える
- 10.3節: 整数どうしの幅の違う変換は2の補数で切り詰めるか拡張する
- 10.8節: `char` は符号なし8ビットである
- 10.10節: 最小値を `-1` で割ると商は被除数、余りは `0` になり、ゼロ除算は実行時エラーで止まる
- 10.11節: 単項の `-` と `~` は型の幅で折り返す
- 10.12節: `x as bool` は `x != 0` であり、`bool` から数値へは `false` が `0`、`true` が `1` になる

整数の値は型の幅の `BitVec` で表し、符号の有無は演算の引数で区別する。
仕様に規則が無い動作は「規定しない」とし、値は比べないが、異常終了と未定義の動作は許さない。
-/

namespace CmVerify.Spec

/-- Cmの整数の型（`char` を含む） -/
inductive IntTy where
  | tiny
  | utiny
  | short
  | ushort
  | int
  | uint
  | long
  | ulong
  | char
  | isize
  | usize
  deriving Repr, DecidableEq, BEq, Inhabited

namespace IntTy

/-- 型の幅（ビット数） -/
def width : IntTy → Nat
  | .tiny | .utiny | .char => 8
  | .short | .ushort => 16
  | .int | .uint => 32
  | .long | .ulong | .isize | .usize => 64

/-- 符号付きかどうか（`char` は符号なし、10.8節） -/
def signed : IntTy → Bool
  | .tiny | .short | .int | .long | .isize => true
  | .utiny | .ushort | .uint | .ulong | .char | .usize => false

/-- Cmのソースでの型の名前 -/
def name : IntTy → String
  | .tiny => "tiny"
  | .utiny => "utiny"
  | .short => "short"
  | .ushort => "ushort"
  | .int => "int"
  | .uint => "uint"
  | .long => "long"
  | .ulong => "ulong"
  | .char => "char"
  | .isize => "isize"
  | .usize => "usize"

/-- 名前で幅が決まる整数の型と `char` -/
def all : List IntTy := [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong, .char]

/-- 算術とビット演算ができる型（`char` は比較と変換だけができる） -/
def arith : List IntTy := [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong]

/-- ポインタの幅の整数の型（`docs/architecture/codegen-native/mir-to-llvm.md` の表のとおり、`i64` にする） -/
def sized : List IntTy := [.isize, .usize]

/-- 最小値 -/
def minVal (t : IntTy) : Int := if t.signed then -(2 ^ (t.width - 1) : Int) else 0

/-- 最大値 -/
def maxVal (t : IntTy) : Int :=
  if t.signed then (2 ^ (t.width - 1) : Int) - 1 else (2 ^ t.width : Int) - 1

end IntTy

/-- 演算の結果 -/
structure Res (α : Type) where
  /-- 実行時エラーで止まる -/
  panic : Bool
  /-- 値を規定しない（異常終了と未定義の動作は許さない） -/
  unspec : Bool
  /-- 結果の値（`panic` と `unspec` が偽のときだけ意味を持つ） -/
  val : α
  deriving Repr

/-- ゼロ除算の実行時エラーのメッセージ（10.10節） -/
def divZeroMsg : String := "integer division by zero"

/-- 整数の二項演算 -/
inductive BinOp where
  | add
  | sub
  | mul
  | div
  | mod
  | band
  | bor
  | bxor
  | shl
  | shr
  deriving Repr, DecidableEq, BEq, Inhabited

/-- 比較の演算 -/
inductive CmpOp where
  | eq
  | ne
  | lt
  | le
  | gt
  | ge
  deriving Repr, DecidableEq, BEq, Inhabited

/-- 整数の単項演算 -/
inductive UnOp where
  | neg
  | bnot
  deriving Repr, DecidableEq, BEq, Inhabited

namespace BinOp

/-- Cmのソースでの演算子 -/
def symbol : BinOp → String
  | .add => "+"
  | .sub => "-"
  | .mul => "*"
  | .div => "/"
  | .mod => "%"
  | .band => "&"
  | .bor => "|"
  | .bxor => "^"
  | .shl => "<<"
  | .shr => ">>"

/-- 名前（生成する関数の名前に使う） -/
def name : BinOp → String
  | .add => "add"
  | .sub => "sub"
  | .mul => "mul"
  | .div => "div"
  | .mod => "mod"
  | .band => "and"
  | .bor => "or"
  | .bxor => "xor"
  | .shl => "shl"
  | .shr => "shr"

end BinOp

namespace CmpOp

/-- Cmのソースでの演算子 -/
def symbol : CmpOp → String
  | .eq => "=="
  | .ne => "!="
  | .lt => "<"
  | .le => "<="
  | .gt => ">"
  | .ge => ">="

/-- 名前（生成する関数の名前に使う） -/
def name : CmpOp → String
  | .eq => "eq"
  | .ne => "ne"
  | .lt => "lt"
  | .le => "le"
  | .gt => "gt"
  | .ge => "ge"

end CmpOp

namespace UnOp

/-- Cmのソースでの演算子 -/
def symbol : UnOp → String
  | .neg => "-"
  | .bnot => "~"

/-- 名前（生成する関数の名前に使う） -/
def name : UnOp → String
  | .neg => "neg"
  | .bnot => "not"

end UnOp

namespace Int

/-- `+` があふれるかどうか（符号付きは `w + 1` ビットへ符号拡張して比べる） -/
@[cm_spec] def addOverflow (s : Bool) (a b : BitVec w) : Bool :=
  if s then a.signExtend (w + 1) + b.signExtend (w + 1) != (a + b).signExtend (w + 1)
  else a.zeroExtend (w + 1) + b.zeroExtend (w + 1) != (a + b).zeroExtend (w + 1)

/-- `-` があふれるかどうか -/
@[cm_spec] def subOverflow (s : Bool) (a b : BitVec w) : Bool :=
  if s then a.signExtend (w + 1) - b.signExtend (w + 1) != (a - b).signExtend (w + 1)
  else a.ult b

/-- `*` があふれるかどうか（`2 * w` ビットへ拡張して比べる） -/
@[cm_spec] def mulOverflow (s : Bool) (a b : BitVec w) : Bool :=
  if s then a.signExtend (2 * w) * b.signExtend (2 * w) != (a * b).signExtend (2 * w)
  else a.zeroExtend (2 * w) * b.zeroExtend (2 * w) != (a * b).zeroExtend (2 * w)

/-- シフト量（型の幅で割った余り、10.1節） -/
@[cm_spec] def shiftAmount (b : BitVec w) : BitVec w := b.umod (BitVec.ofNat w w)

/--
二項演算。
`s` は符号付きかどうかを表す。

- `+`、`-`、`*` のあふれは仕様に規則が無いので規定しない（値は2の補数で折り返したものを入れておく）
- 負のシフト量は仕様に規則が無いので規定しない
-/
@[cm_spec] def binop (op : BinOp) (s : Bool) (a b : BitVec w) : Res (BitVec w) :=
  match op with
  | .add => { panic := false, unspec := addOverflow s a b, val := a + b }
  | .sub => { panic := false, unspec := subOverflow s a b, val := a - b }
  | .mul => { panic := false, unspec := mulOverflow s a b, val := a * b }
  | .div =>
    { panic := b == 0#w
      unspec := false
      -- 最小値を -1 で割ると、商は被除数自身になる（10.10節）
      val := if s && a == BitVec.intMin w && b == -1#w then a
             else if s then a.sdiv b else a.udiv b }
  | .mod =>
    { panic := b == 0#w
      unspec := false
      -- 最小値を -1 で割った余りは 0 になる（10.10節）。余りの符号は被除数に揃う
      val := if s && a == BitVec.intMin w && b == -1#w then 0#w
             else if s then a.srem b else a.umod b }
  | .band => { panic := false, unspec := false, val := a &&& b }
  | .bor => { panic := false, unspec := false, val := a ||| b }
  | .bxor => { panic := false, unspec := false, val := a ^^^ b }
  | .shl => { panic := false, unspec := s && b.msb, val := a <<< shiftAmount b }
  | .shr =>
    { panic := false
      unspec := s && b.msb
      val := if s then a.sshiftRight' (shiftAmount b) else a >>> shiftAmount b }

/-- 比較（符号付きかどうかで大小の比べ方を変える。`char` は符号なし、10.8節） -/
@[cm_spec] def cmp (op : CmpOp) (s : Bool) (a b : BitVec w) : Bool :=
  match op with
  | .eq => a == b
  | .ne => a != b
  | .lt => if s then a.slt b else a.ult b
  | .le => if s then a.sle b else a.ule b
  | .gt => if s then b.slt a else b.ult a
  | .ge => if s then b.sle a else b.ule a

/-- 単項演算（型の幅で折り返す、10.11節） -/
@[cm_spec] def unop (op : UnOp) (a : BitVec w) : BitVec w :=
  match op with
  | .neg => -a
  | .bnot => ~~~a

/-- 整数から整数への `as`（元の型が符号付きなら符号拡張、符号なしならゼロ拡張、狭くなる場合は切り詰め） -/
@[cm_spec] def cast (srcSigned : Bool) (wd : Nat) (a : BitVec ws) : BitVec wd :=
  if srcSigned then a.signExtend wd else a.zeroExtend wd

/-- 整数から `bool` への `as`（`0` 以外が `true`、10.12節） -/
@[cm_spec] def toBool (a : BitVec w) : Bool := a != 0#w

/-- `bool` から整数への `as`（`false` が `0`、`true` が `1`、10.12節） -/
@[cm_spec] def ofBool (w : Nat) (b : Bool) : BitVec w := if b then 1#w else 0#w

/-- 値の10進の表記（符号付きの型は負の数として表示する） -/
def format (s : Bool) (a : BitVec w) : String :=
  if s then toString a.toInt else toString a.toNat

end Int

end CmVerify.Spec
