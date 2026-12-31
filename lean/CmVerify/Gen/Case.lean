import CmVerify.Spec.Int

/-!
# 検査する演算の表

演算 × 型の組を並べ、それぞれについて次のものを作る。

- Cmの関数の定義（実行と証明の両方で使う）
- 具体的な値での期待値（`Spec` の関数で計算する）
- 全ての入力についての定理の左辺と右辺（`Proof/Emit.lean` で使う）

検証項目のIDは `docs/design/v0.18.0/lean-verification-items.md` の共通の項目に合わせる。
-/

namespace CmVerify.Gen

open CmVerify.Spec

/-- 値の型（整数の型か `bool`） -/
inductive VTy where
  | int (t : IntTy)
  | bool
  deriving Repr, DecidableEq, BEq, Inhabited

namespace VTy

def name : VTy → String
  | .int t => t.name
  | .bool => "bool"

/-- LLVM IRでの幅（`bool` は `i8` の `0` か `1` で表す） -/
def width : VTy → Nat
  | .int t => t.width
  | .bool => 8

def signed : VTy → Bool
  | .int t => t.signed
  | .bool => false

/-- 全ての型 -/
def all : List VTy := (IntTy.all ++ IntTy.sized).map .int ++ [.bool]

end VTy

/-- 具体的な値（整数は型の範囲に収めた数、`bool` は `0` か `1`） -/
structure Val where
  ty : VTy
  v : Int
  deriving Repr, BEq, Inhabited

/-- 型の範囲に収める（2の補数で折り返す） -/
def normalize (t : VTy) (x : Int) : Int :=
  match t with
  | .bool => if x != 0 then 1 else 0
  | .int it =>
    let m : Int := 2 ^ it.width
    let u := x % m
    if it.signed && u > it.maxVal then u - m else u

def Val.mk' (t : VTy) (x : Int) : Val := { ty := t, v := normalize t x }

/-- `BitVec` にする -/
def Val.bits (x : Val) (w : Nat) : BitVec w := BitVec.ofInt w x.v

/-- `BitVec` から値に戻す -/
def ofBits (t : VTy) (b : BitVec w) : Val :=
  Val.mk' t (if t.signed then b.toInt else b.toNat)

/-- Cmのソースでの値の書き方（`char` は整数からの `as` で書く） -/
def Val.literal (x : Val) : String :=
  match x.ty with
  | .bool => if x.v != 0 then "true" else "false"
  | .int .char => s!"{x.v} as char"
  | .int _ => toString x.v

/-- `println` で出したときの表記（`char` は `as int` を付けて数として出す） -/
def Val.format (x : Val) : String :=
  match x.ty with
  | .bool => if x.v != 0 then "true" else "false"
  | .int _ => toString x.v

/-- `BinOp` の構成子の名前 -/
def binOpCtor : BinOp → String
  | .add => "add"
  | .sub => "sub"
  | .mul => "mul"
  | .div => "div"
  | .mod => "mod"
  | .band => "band"
  | .bor => "bor"
  | .bxor => "bxor"
  | .shl => "shl"
  | .shr => "shr"

/-- 演算 -/
inductive Op where
  | bin (o : BinOp) (t : IntTy)
  | cmp (o : CmpOp) (t : IntTy)
  /-- `bool` どうしの `==` と `!=` -/
  | cmpBool (ne : Bool)
  | un (o : UnOp) (t : IntTy)
  /-- `bool` の `!` -/
  | lnot
  /-- `as` による変換 -/
  | cast (src dst : VTy)
  deriving Repr, BEq, Inhabited

namespace Op

/-- 検証項目のID -/
def item : Op → String
  | .bin o _ =>
    match o with
    | .add | .sub | .mul => "CM-OP-01"
    | .div | .mod => "CM-OP-02"
    | .band | .bor | .bxor => "CM-OP-03"
    | .shl | .shr => "CM-OP-04"
  | .cmp _ _ | .cmpBool _ => "CM-OP-05"
  | .un .bnot _ => "CM-OP-03"
  | .un .neg _ | .lnot => "CM-OP-06"
  | .cast s d =>
    if s == .bool || d == .bool then "CM-CONV-03"
    else if s == .int .char || d == .int .char then "CM-CONV-04"
    else "CM-CONV-01"

/-- 生成する関数の名前（IRでの名前と同じ） -/
def fname : Op → String
  | .bin o t => s!"{o.name}_{t.name}"
  | .cmp o t => s!"{o.name}_{t.name}"
  | .cmpBool ne => if ne then "ne_bool" else "eq_bool"
  | .un o t => s!"{o.name}_{t.name}"
  | .lnot => "lnot_bool"
  | .cast s d => s!"cast_{s.name}_{d.name}"

/-- 仮引数の型 -/
def params : Op → List VTy
  | .bin _ t | .cmp _ t => [.int t, .int t]
  | .cmpBool _ => [.bool, .bool]
  | .un _ t => [.int t]
  | .lnot => [.bool]
  | .cast s _ => [s]

/-- 戻り値の型 -/
def ret : Op → VTy
  | .bin _ t | .un _ t => .int t
  | .cmp _ _ | .cmpBool _ | .lnot => .bool
  | .cast _ d => d

/-- Cmの関数の定義 -/
def source : Op → String
  | op@(.bin o t) => s!"{t.name} {op.fname}({t.name} a, {t.name} b) \{ return a {o.symbol} b; }"
  | op@(.cmp o t) => s!"bool {op.fname}({t.name} a, {t.name} b) \{ return a {o.symbol} b; }"
  | op@(.cmpBool ne) => s!"bool {op.fname}(bool a, bool b) \{ return a {if ne then "!=" else "=="} b; }"
  | op@(.un o t) => s!"{t.name} {op.fname}({t.name} a) \{ return {o.symbol}a; }"
  | op@.lnot => s!"bool {op.fname}(bool a) \{ return !a; }"
  | op@(.cast s d) => s!"{d.name} {op.fname}({s.name} a) \{ return a as {d.name}; }"

/-- 実行時エラーになりうるか（別のプログラムで確かめる） -/
def canPanic : Op → Bool
  | .bin .div _ | .bin .mod _ => true
  | _ => false

/-- 具体的な値での期待値 -/
def eval (op : Op) (args : List Val) : Res Val :=
  let ok := fun (v : Val) => ({ panic := false, unspec := false, val := v } : Res Val)
  match op, args with
  | .bin o t, [a, b] =>
    let r := Spec.Int.binop o t.signed (a.bits t.width) (b.bits t.width)
    { panic := r.panic, unspec := r.unspec, val := ofBits (.int t) r.val }
  | .cmp o t, [a, b] =>
    ok (Val.mk' .bool (if Spec.Int.cmp o t.signed (a.bits t.width) (b.bits t.width) then 1 else 0))
  | .cmpBool ne, [a, b] => ok (Val.mk' .bool (if (a.v == b.v) != ne then 1 else 0))
  | .un o t, [a] => ok (ofBits (.int t) (Spec.Int.unop o (a.bits t.width)))
  | .lnot, [a] => ok (Val.mk' .bool (if a.v == 0 then 1 else 0))
  | .cast s d, [a] =>
    match s, d with
    | .int si, .int di => ok (ofBits d (Spec.Int.cast si.signed di.width (a.bits si.width)))
    | .int si, .bool => ok (Val.mk' .bool (if Spec.Int.toBool (a.bits si.width) then 1 else 0))
    | .bool, .int di => ok (ofBits d (Spec.Int.ofBool di.width (a.v != 0)))
    | .bool, .bool => ok a
  | _, _ => { panic := true, unspec := false, val := default }

/-- 定理での仮引数の名前と型（`bool` は `Bool` で量化する） -/
def binders (op : Op) : List (String × String) :=
  op.params.zipIdx.map fun (t, i) =>
    match t with
    | .bool => (s!"b{i}", "Bool")
    | _ => (s!"x{i}", s!"BitVec {t.width}")

/-- 定理でIRの関数に渡す引数（`bool` は `i8` の `0` か `1` にして渡す） -/
def irArgs (op : Op) : List String :=
  op.params.zipIdx.map fun (t, i) =>
    match t with
    | .bool => s!"(Spec.Int.ofBool 8 b{i})"
    | _ => s!"x{i}"

/-- 定理の右辺（実行時エラー、規定しない、値の3つのLeanの式） -/
def specTerms (op : Op) : String × String × String :=
  let ok := fun (v : String) => ("false", "false", v)
  match op with
  | .bin o t =>
    let r := s!"(Spec.Int.binop .{binOpCtor o} {t.signed} x0 x1)"
    (s!"{r}.panic", s!"{r}.unspec", s!"{r}.val")
  | .cmp o t => ok s!"(Spec.Int.ofBool 8 (Spec.Int.cmp .{o.name} {t.signed} x0 x1))"
  | .cmpBool ne => ok s!"(Spec.Int.ofBool 8 ((b0 == b1) != {ne}))"
  | .un o _ => ok s!"(Spec.Int.unop .{if o == .neg then "neg" else "bnot"} x0)"
  | .lnot => ok "(Spec.Int.ofBool 8 (!b0))"
  | .cast s d =>
    match s, d with
    | .int si, .int di => ok s!"(Spec.Int.cast {si.signed} {di.width} x0)"
    | .int _, .bool => ok "(Spec.Int.ofBool 8 (Spec.Int.toBool x0))"
    | .bool, .int di => ok s!"(Spec.Int.ofBool {di.width} b0)"
    | .bool, .bool => ok "(Spec.Int.ofBool 8 b0)"

end Op

/-- 検査する全ての演算 -/
def allOps : List Op :=
  let arith := IntTy.arith ++ IntTy.sized
  let bins := arith.flatMap fun t =>
    [BinOp.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr].map (Op.bin · t)
  let cmps := (IntTy.all ++ IntTy.sized).flatMap fun t => [CmpOp.eq, .ne, .lt, .le, .gt, .ge].map (Op.cmp · t)
  let uns := arith.flatMap fun t => [Op.un .neg t, Op.un .bnot t]
  let casts := VTy.all.flatMap fun s => (VTy.all.filter (· != s)).map (Op.cast s)
  bins ++ cmps ++ [Op.cmpBool false, Op.cmpBool true] ++ uns ++ [Op.lnot] ++ casts

end CmVerify.Gen
