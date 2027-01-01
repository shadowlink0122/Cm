import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Mixed

/-!
# CM-OP-07: 値が同じで、型の幅だけが違う定数の式

同じ変数と、値が同じで幅の違う定数の式を、2つ続けて書く。
狭い方の式だけが、桁あふれで折り返すか、シフトの回数が型の幅を超える値を選ぶので、2つの結果は必ず違う。

- `same_<演算>_<変数の型>_<狭い定数の型>_<広い定数の型>`: 狭い式を先に書く
- `same_literal_<演算>_<変数の型>`: `int` より狭い型の変数と、同じ型の定数の式と、`int` のリテラルの式
- 同じ名前に `_wide_first` を付けたもの: 広い式を先に書く

広い式を先に書く順序では、四則の狭い式の値は、広い式の値の下の桁と同じになる。
そのため、狭い式が広い式の値に置き換わる誤りを見つけられるのは、シフトの式だけである。
-/

namespace CmVerify.Items.Cm.Op07Same

open CmVerify.Spec

/-- 変数の型と、2つの定数の型 -/
structure Types where
  v : IntTy
  narrow : IntTy
  wide : IntTy
  deriving Inhabited

/-- 結果の型（幅が違えば広い方） -/
def resultTy (a b : IntTy) : IntTy := if a.width ≥ b.width then a else b

/-- 結果の型の符号が、仕様で決まっている組（幅が違うか、符号の有無が同じ） -/
def decided (a b : IntTy) : Bool := a.width != b.width || a.signed == b.signed

/-- 広い式の結果が、狭い式の結果より広い型になる、全ての組 -/
def allTypes : List Types :=
  IntTy.arith.flatMap fun v => IntTy.arith.flatMap fun c => IntTy.arith.filterMap fun d =>
    if decided v c && decided v d && (resultTy v c).width < (resultTy v d).width then some { v, narrow := c, wide := d } else none

/-- 3つの型の符号の有無が、全て同じかどうか -/
def Types.sameSign (t : Types) : Bool := t.v.signed == t.narrow.signed && t.v.signed == t.wide.signed

/-- 演算を1回行った結果（桁あふれは、結果の型の幅で折り返す） -/
def value (op : BinOp) (ta tb : IntTy) (x y : Int) : Int :=
  let r := Mixed.intRule ta tb
  let v := (Mixed.intBinop op ta.signed tb.signed r.result r.eval r.width (BitVec.ofInt ta.width x) (BitVec.ofInt tb.width y)).val
  if r.result == .signed then v.toInt else (v.toNat : Int)

/-- 演算を1回行った結果の文字列 -/
def result (op : BinOp) (ta tb : IntTy) (x y : Int) : String := toString (value op ta tb x y)

/-- 式の書き方（`left` は、定数を演算子の左に書く） -/
structure Shape where
  tag : String
  op : BinOp
  left : Bool := false
  /-- 変数の値と、定数の値 -/
  values : Types → Int × Int
  ok : Types → Bool := fun _ => true

def shapes : List Shape := [
  { tag := "add", op := .add, values := fun t => (t.v.maxVal, t.narrow.maxVal) },
  { tag := "sub", op := .sub, values := fun t => (t.v.minVal, t.narrow.maxVal) },
  { tag := "mul", op := .mul, values := fun t => (t.v.maxVal, t.narrow.maxVal) },
  { tag := "shl", op := .shl, values := fun t => (t.v.maxVal, ((resultTy t.v t.narrow).width + 1 : Nat)) },
  { tag := "shr", op := .shr, values := fun t => (t.v.maxVal, ((resultTy t.v t.narrow).width + 1 : Nat)) },
  { tag := "shl_by", op := .shl, left := true, values := fun t => (((resultTy t.v t.narrow).width + 1 : Nat), 1) },
  { tag := "div", op := .div, values := fun t => (t.v.minVal, -1), ok := fun t => t.v.signed && t.narrow.signed && t.wide.signed && t.narrow.width ≤ t.v.width } ]

/-- 変数の値を返す関数（値が定数にならないようにする） -/
def getDecl (t : IntTy) : String := s!"{t.name} same_get_{t.name}({t.name} v) \{ return v; }"

/-- 2つの結果（狭い式、広い式） -/
def values2 (s : Shape) (t : Types) : Int × Int :=
  let (x, c) := s.values t
  let go (d : IntTy) : Int := if s.left then value s.op d t.v c x else value s.op t.v d x c
  (go t.narrow, go t.wide)

def results (s : Shape) (t : Types) : String × String := ((values2 s t).1.repr, (values2 s t).2.repr)

def widthCase (s : Shape) (t : Types) (wideFirst : Bool) : ExecCase :=
  let (x, c) := s.values t
  let e (k : String) : String := if s.left then s!"{k} {s.op.symbol} n" else s!"n {s.op.symbol} {k}"
  let a := s!"{(resultTy t.v t.narrow).name} a = {e "p"};"
  let b := s!"{(resultTy t.v t.wide).name} b = {e "q"};"
  let (ra, rb) := results s t
  { name := s!"same_{s.tag}_{t.v.name}_{t.narrow.name}_{t.wide.name}{if wideFirst then "_wide_first" else ""}"
    decls := [getDecl t.v]
    body := [s!"{t.v.name} n = same_get_{t.v.name}({x});", s!"{t.narrow.name} p = {c};", s!"{t.wide.name} q = {c};"] ++ (if wideFirst then [b, a] else [a, b]) ++ ["println(\"{a} {b}\");"]
    expect := [Line.exact s!"{ra} {rb}" "2つの式の値"] }

/-- 符号の有無が同じ組は、全ての演算と、2つの順序で確かめる -/
def sameSignCases : List ExecCase :=
  (allTypes.filter (·.sameSign)).flatMap fun t => (shapes.filter fun s => s.ok t).flatMap fun s => [widthCase s t false, widthCase s t true]

/-- 狭い式の結果を広い型へ変換しても、広い式の結果と違うかどうか（同じだと、取り違えを見つけられない） -/
def distinct (s : Shape) (t : Types) : Bool :=
  let (a, b) := values2 s t
  let w := (resultTy t.v t.wide).width
  BitVec.ofInt w a != BitVec.ofInt w b

/-- 広い式の結果を狭い型へ変換しても、狭い式の結果と違うかどうか -/
def distinctBack (s : Shape) (t : Types) : Bool :=
  let (a, b) := values2 s t
  let w := (resultTy t.v t.narrow).width
  BitVec.ofInt w a != BitVec.ofInt w b

/-- シフトの式かどうか -/
def Shape.shifts (s : Shape) : Bool := s.op == .shl || s.op == .shr

/-- 符号の有無が混ざる組は、2つの結果が違う演算を、組ごとに1つ選ぶ -/
def mixedSignCases : List ExecCase :=
  (allTypes.filter fun t => !t.sameSign).zipIdx.filterMap fun (t, i) =>
    (((shapes.take 6).rotateLeft i).find? fun s => distinct s t).map fun s => widthCase s t false

/-- `int` より狭い型の変数と、同じ型の定数の式と、`int` のリテラルの式 -/
def literalCases : List ExecCase :=
  [IntTy.tiny, .utiny, .short, .ushort].flatMap fun v => (shapes.take 6).flatMap fun s =>
    let t : Types := { v, narrow := v, wide := .int }
    let (x, c) := s.values t
    let e (k : String) : String := if s.left then s!"{k} {s.op.symbol} n" else s!"n {s.op.symbol} {k}"
    let (a, b) := (s!"{v.name} a = {e "p"};", s!"int b = {e (toString c)};")
    let (ra, rb) := results s t
    [false, true].map fun wideFirst =>
      { name := s!"same_literal_{s.tag}_{v.name}{if wideFirst then "_wide_first" else ""}", decls := [getDecl v]
        body := [s!"{v.name} n = same_get_{v.name}({x});", s!"{v.name} p = {c};"] ++ (if wideFirst then [b, a] else [a, b]) ++ ["println(\"{a} {b}\");"]
        expect := [Line.exact s!"{ra} {rb}" "2つの式の値"] }

#guard (allTypes.filter (·.sameSign)).all fun t => (shapes.filter fun s => s.ok t).all fun s => distinct s t
-- シフトの式は、どちらの順序でも、取り違えを見つけられる
#guard (allTypes.filter (·.sameSign)).all fun t => (shapes.filter fun s => s.ok t && s.shifts).all fun s => distinctBack s t
#guard mixedSignCases.length == (allTypes.filter fun t => !t.sameSign).length

end CmVerify.Items.Cm.Op07Same
