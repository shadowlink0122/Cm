import CmVerify.Gen.Constant

/-!
# 定数の式から、定理に書く式を作る

定数の式（`CmVerify/Spec/Constant.lean` の `Expr`）から、演算ごとの定義（`Spec.Int`、`Spec.Mixed`、`Spec.Logic`）を組み合わせた、Leanの式の文字列を作る（`CM-OP-16` と `CM-GEN-07` で使う）。

次の形は、定理にしない。

- 浮動小数の式と、名前の参照
- 幅が同じで符号の有無だけが違う整数の組の演算（結果の型の符号が決まらない）
- 除算と剰余を、`&&`、`||`、三項演算子の中に書いた式（評価されない側の除算が実行時エラーにならないことを、式の木から書き分けない）
-/

namespace CmVerify.Gen.Constant

open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 定理に書く式 -/
structure Term where
  /-- 式の型 -/
  ty : Ty
  /-- 値のLeanの式（整数は `BitVec`、`bool` は `Bool`） -/
  val : String
  /-- 実行時エラーになる条件 -/
  panics : List String := []
  /-- 値を規定しない条件 -/
  unspecs : List String := []
  /-- 除算か剰余を含むかどうか -/
  divides : Bool := false
  deriving Repr, Inhabited

/-- `BinOp` の構成子の名前 -/
def binCtor : BinOp → String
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

/-- `UnOp` の構成子の名前 -/
def unCtor : UnOp → String
  | .neg => "neg"
  | .bnot => "bnot"

/-- `Mixed.Sign` の構成子の名前 -/
def signCtor : Mixed.Sign → String
  | .signed => "signed"
  | .unsigned => "unsigned"
  | .undecided => "undecided"

/--
式の木から、定理に書く式を作る（`leaf` は、葉の書き方）。
扱えない式（先頭の注釈に挙げた形）は `none` にする。
-/
def termOf (leaf : Expr → Option String) : Expr → Option Term
  | .num t v => (leaf (.num t v)).map fun s => { ty := .int t, val := s }
  | .bool b => (leaf (.bool b)).map fun s => { ty := .bool, val := s }
  | .flt _ _ => none
  | .ref _ => none
  | .un op a => do
    let x ← termOf leaf a
    match x.ty with
    | .int t => if t == .char then none else some { x with val := s!"(Spec.Int.unop .{unCtor op} {x.val})" }
    | _ => none
  | .lnot a => do
    let x ← termOf leaf a
    if x.ty == .bool then some { x with val := s!"(!{x.val})" } else none
  | .bin op a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    match x.ty, y.ty with
    | .int ta, .int tb =>
      let divides := op == .div || op == .mod
      if ta == .char || tb == .char then none
      else if ta == tb then
        let r := s!"(Spec.Int.binop .{binCtor op} {ta.signed} {x.val} {y.val})"
        some { ty := .int ta, val := s!"{r}.val"
               panics := x.panics ++ y.panics ++ (if divides then [s!"{r}.panic"] else [])
               unspecs := x.unspecs ++ y.unspecs ++ [s!"{r}.unspec"]
               divides := x.divides || y.divides || divides }
      else if ta.width == tb.width then none
      else
        let rule := Mixed.intRule ta tb
        let r := s!"(Spec.Mixed.intBinop .{binCtor op} {ta.signed} {tb.signed} .{signCtor rule.result} .{signCtor rule.eval} {rule.width} {x.val} {y.val})"
        some { ty := .int (if ta.width > tb.width then ta else tb), val := s!"{r}.val"
               panics := x.panics ++ y.panics ++ (if divides then [s!"{r}.panic"] else [])
               unspecs := x.unspecs ++ y.unspecs ++ [s!"{r}.unspec"]
               divides := x.divides || y.divides || divides }
    | _, _ => none
  | .cmp op a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    let both : Term := { ty := .bool, val := "", panics := x.panics ++ y.panics, unspecs := x.unspecs ++ y.unspecs
                         divides := x.divides || y.divides }
    match x.ty, y.ty with
    | .int ta, .int tb =>
      if ta == tb then some { both with val := s!"(Spec.Int.cmp .{op.name} {ta.signed} {x.val} {y.val})" }
      else
        let rule := Mixed.intRule ta tb
        let r := s!"(Spec.Mixed.intCmp .{op.name} {ta.signed} {tb.signed} .{signCtor rule.eval} {rule.width} {x.val} {y.val})"
        some { both with val := s!"{r}.val", unspecs := both.unspecs ++ [s!"{r}.unspec"] }
    | .bool, .bool =>
      match op with
      | .eq => some { both with val := s!"({x.val} == {y.val})" }
      | .ne => some { both with val := s!"({x.val} != {y.val})" }
      | _ => none
    | _, _ => none
  | .land a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    if x.ty == .bool && y.ty == .bool && !x.divides && !y.divides then
      some { ty := .bool, val := s!"(Spec.Logic.land {x.val} {y.val})", unspecs := x.unspecs ++ y.unspecs }
    else none
  | .lor a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    if x.ty == .bool && y.ty == .bool && !x.divides && !y.divides then
      some { ty := .bool, val := s!"(Spec.Logic.lor {x.val} {y.val})", unspecs := x.unspecs ++ y.unspecs }
    else none
  | .cond c a b => do
    let k ← termOf leaf c
    let x ← termOf leaf a
    let y ← termOf leaf b
    if k.ty == .bool && x.ty == y.ty && !k.divides && !x.divides && !y.divides then
      some { ty := x.ty, val := s!"(Spec.Logic.cond {k.val} {x.val} {y.val})", unspecs := k.unspecs ++ x.unspecs ++ y.unspecs }
    else none
  | .cast to a => do
    let x ← termOf leaf a
    match x.ty, to with
    | .int s, .int d => some { x with ty := to, val := s!"(Spec.Int.cast {s.signed} {d.width} {x.val})" }
    | .int _, .bool => some { x with ty := .bool, val := s!"(Spec.Int.toBool {x.val})" }
    | .bool, .int d => some { x with ty := to, val := s!"(Spec.Int.ofBool {d.width} {x.val})" }
    | .bool, .bool => some x
    | _, _ => none

/-- 値を、宣言の型（関数の戻り値の型）へ変換する（`Spec.Constant.store` と同じ決まり） -/
def storeTerm (to : Ty) (x : Term) : Option Term :=
  match to, x.ty with
  | .bool, .bool => some x
  | .int d, .int s =>
    if d == s then some x
    else if d == .char || s == .char then none
    else some { x with ty := to, val := s!"(Spec.Int.cast {s.signed} {d.width} {x.val})" }
  | _, _ => none

/-- 条件の論理和（条件が無ければ、偽） -/
def orAll : List String → String
  | [] => "false"
  | [x] => x
  | xs => "(" ++ " || ".intercalate xs ++ ")"

/-- 葉を、定理の変数にする（`bool` は `b<番号>`、整数は `x<番号>`） -/
def binderOf (l : Expr) (j : Nat) : String :=
  match l with
  | .bool _ => s!"b{j}"
  | _ => s!"x{j}"

/-- 関数を1回呼んで、結果を出力する文（IRに関数を残すため） -/
def callOf (ty : Ty) (name : String) (args : List String) : String :=
  printOf ty s!"{name}({", ".intercalate args})"

/-- 式の中の値の幅の最大（変換は、変換の先の幅も数える） -/
def maxWidth : Expr → Nat
  | .num t _ => t.width
  | .bool _ => 8
  | .flt t _ => t.fmt.width
  | .ref _ => 0
  | .un _ a => maxWidth a
  | .lnot a => maxWidth a
  | .bin _ a b => max (maxWidth a) (maxWidth b)
  | .cmp _ a b => max (maxWidth a) (maxWidth b)
  | .land a b => max (maxWidth a) (maxWidth b)
  | .lor a b => max (maxWidth a) (maxWidth b)
  | .cond c x y => max (maxWidth c) (max (maxWidth x) (maxWidth y))
  | .cast to a =>
    let w := match to with
      | .int t => t.width
      | .bool => 8
      | .flt t => t.fmt.width
    max w (maxWidth a)

/--
式が、幅が `w` ビット以上の乗算を含むかどうか。
乗算は、あふれの判定に2倍の幅の積を使うので、幅が広いと証明に時間がかかる（32ビットで数秒、64ビットで1分を超える）。
-/
def hasWideMul (w : Nat) : Expr → Bool
  | .bin op a b => (op == .mul && max (maxWidth a) (maxWidth b) ≥ w) || hasWideMul w a || hasWideMul w b
  | .un _ a => hasWideMul w a
  | .lnot a => hasWideMul w a
  | .cmp _ a b => hasWideMul w a || hasWideMul w b
  | .land a b => hasWideMul w a || hasWideMul w b
  | .lor a b => hasWideMul w a || hasWideMul w b
  | .cond c x y => hasWideMul w c || hasWideMul w x || hasWideMul w y
  | .cast _ a => hasWideMul w a
  | _ => false

/-- 証明の対象から外す乗算の幅 -/
def mulLimit : Nat := 32

/-- 式の葉を置き換える（`ls` の `j` 番目と同じ葉を、`vs` の `j` 番目にする） -/
def replaceLeaves (ls vs : List Expr) : Expr → Expr
  | .un op a => .un op (replaceLeaves ls vs a)
  | .lnot a => .lnot (replaceLeaves ls vs a)
  | .bin op a b => .bin op (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .cmp op a b => .cmp op (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .land a b => .land (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .lor a b => .lor (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .cond c x y => .cond (replaceLeaves ls vs c) (replaceLeaves ls vs x) (replaceLeaves ls vs y)
  | .cast to a => .cast to (replaceLeaves ls vs a)
  | .ref name => .ref name
  | e =>
    match ls.findIdx? (· == e) with
    | some j => vs.getD j e
    | none => e

/-- 反例の割り当てから、葉の値を読む（値は型の範囲に収める。読めない変数は、`0` と偽にする） -/
def counterLeaf (assign : List (String × String)) (l : Expr) (j : Nat) : Expr :=
  match l with
  | .num t _ =>
    let bits := (counterNat assign s!"x{j}").getD 0 % 2 ^ t.width
    .num t (if t.signed && bits ≥ 2 ^ (t.width - 1) then Int.ofNat bits - Int.ofNat (2 ^ t.width) else Int.ofNat bits)
  | .bool _ => .bool (assign.lookup s!"b{j}" == some "true")
  | e => e

end CmVerify.Gen.Constant
