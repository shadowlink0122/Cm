import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Logic

/-!
# CM-OP-11 で使う型、値、式の意味

- 値の型（`bool`、整数、浮動小数）と、その値を、1つの型で扱う
  - 浮動小数は、三項演算子が選ぶ値としてだけ使い、値はビット列で受け渡す（浮動小数の演算はしない）
- 式の意味は、括弧を全て補った形の木（`Term`）で書き、値は `CmVerify/Spec/Logic.lean` の定義で求める
- 木からソースの式を作るときは、`docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」の規則で、要る括弧だけを付ける
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- 浮動小数の型 -/
structure FTy where
  /-- Cmの型の名前 -/
  name : String
  /-- ビット列の幅 -/
  width : Nat
  /-- 負の値を入れない型（`ufloat` と `udouble`）かどうか -/
  nonNeg : Bool
  deriving Repr, BEq, Inhabited

namespace FTy

def double : FTy := { name := "double", width := 64, nonNeg := false }
def float : FTy := { name := "float", width := 32, nonNeg := false }
def udouble : FTy := { name := "udouble", width := 64, nonNeg := true }
def ufloat : FTy := { name := "ufloat", width := 32, nonNeg := true }

/-- 浮動小数の型の全て -/
def all : List FTy := [double, float, udouble, ufloat]

/-- ビット列を入れる整数の型 -/
def bitsTy (t : FTy) : String := if t.width == 64 then "ulong" else "uint"

/-- 仮数部の幅 -/
def fracBits (t : FTy) : Nat := if t.width == 64 then 52 else 23

/-- 指数部の幅 -/
def expBits (t : FTy) : Nat := t.width - 1 - t.fracBits

/-- 符号、指数部、仮数部から、ビット列を作る -/
def pack (t : FTy) (neg : Bool) (exp frac : Nat) : Nat :=
  (if neg then 2 ^ (t.width - 1) else 0) + exp * 2 ^ t.fracBits + frac

/-- 指数部のビットが全て立った値 -/
def expAll (t : FTy) : Nat := 2 ^ t.expBits - 1

/-- 指数が `0` のときの指数部 -/
def bias (t : FTy) : Nat := 2 ^ (t.expBits - 1) - 1

/-- NaNのビット列かどうか（指数部のビットが全て立ち、仮数部が `0` でない） -/
def isNaN (t : FTy) (bits : Nat) : Bool :=
  (bits / 2 ^ t.fracBits) % 2 ^ t.expBits == t.expAll && bits % 2 ^ t.fracBits != 0

/-- `1.5` -/
def onePointFive (t : FTy) : Nat := t.pack false t.bias (2 ^ (t.fracBits - 1))

/-- `-2.5` -/
def minusTwoPointFive (t : FTy) : Nat := t.pack true (t.bias + 1) (2 ^ (t.fracBits - 2))

/-- `2.5` -/
def twoPointFive (t : FTy) : Nat := t.pack false (t.bias + 1) (2 ^ (t.fracBits - 2))

/-- 無限大 -/
def inf (t : FTy) (neg : Bool) : Nat := t.pack neg t.expAll 0

/-- 有限の最大の値 -/
def maxFinite (t : FTy) : Nat := t.pack false (t.expAll - 1) (2 ^ t.fracBits - 1)

/-- 正の最小の値（非正規化数） -/
def minPositive (_ : FTy) : Nat := 1

/-- NaN（仮数部の最上位のビットだけが立ったもの） -/
def nan (t : FTy) : Nat := t.pack false t.expAll (2 ^ (t.fracBits - 1))

/-- 負のゼロ -/
def negZero (t : FTy) : Nat := t.pack true 0 0

end FTy

-- ビット列は、IEEE 754の形式の値である
#guard FTy.double.onePointFive == 0x3FF8000000000000
#guard FTy.float.onePointFive == 0x3FC00000
#guard FTy.double.twoPointFive == 0x4004000000000000
#guard FTy.float.twoPointFive == 0x40200000
#guard FTy.double.minusTwoPointFive == 0xC004000000000000
#guard FTy.float.minusTwoPointFive == 0xC0200000
#guard FTy.double.inf false == 0x7FF0000000000000
#guard FTy.float.inf true == 0xFF800000
#guard FTy.double.maxFinite == 0x7FEFFFFFFFFFFFFF
#guard FTy.float.maxFinite == 0x7F7FFFFF
#guard FTy.double.nan == 0x7FF8000000000000
#guard FTy.float.nan == 0x7FC00000
#guard FTy.double.negZero == 0x8000000000000000
#guard FTy.all.all fun t => t.isNaN t.nan && !t.isNaN (t.inf false) && !t.isNaN (t.inf true) && !t.isNaN t.maxFinite && !t.isNaN 0
#guard FTy.double.isNaN 0x7FF0000000000001 && FTy.double.isNaN 0xFFF8000000000000 && FTy.float.isNaN 0x7F800001

/-- 値の型 -/
inductive ValTy where
  | bool
  | int (t : IntTy)
  | flt (t : FTy)
  deriving Repr, BEq, Inhabited

namespace ValTy

/-- Cmのソースでの型の名前 -/
def name : ValTy → String
  | .bool => "bool"
  | .int t => t.name
  | .flt t => t.name

/-- `bool` かどうか -/
def isBool : ValTy → Bool
  | .bool => true
  | _ => false

/-- 浮動小数の型かどうか -/
def isFloat : ValTy → Bool
  | .flt _ => true
  | _ => false

/-- 値を配列、引数、戻り値に書くときの型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : ValTy → String
  | .flt t => t.bitsTy
  | t => t.name

/-- ビット列と浮動小数を読み替える関数（浮動小数の型だけに要る） -/
def helpers : ValTy → List String
  | .flt f => [
    s!"{f.name} {f.name}_of_bits({f.bitsTy} b) \{ {f.name}* p = (&b) as {f.name}*; return *p; }",
    s!"{f.bitsTy} bits_of_{f.name}({f.name} d) \{ {f.bitsTy}* p = (&d) as {f.bitsTy}*; return *p; }" ]
  | _ => []

/-- 配列と引数に書いた値を、この型の値として読む式 -/
def load (t : ValTy) (e : String) : String :=
  match t with
  | .flt f => s!"{f.name}_of_bits({e})"
  | _ => e

/-- この型の値を、戻り値に使う形にする式（浮動小数はビット列にする） -/
def unload (t : ValTy) (e : String) : String :=
  match t with
  | .flt f => s!"bits_of_{f.name}({e})"
  | _ => e

/-- 出力するときの式（`char` は数として出す） -/
def shown (t : ValTy) (e : String) : String :=
  match t with
  | .int .char => s!"{e} as int"
  | _ => e

/-- LLVM IRでの幅（`bool` は `i8` の `0` か `1` で表す） -/
def width : ValTy → Nat
  | .bool => 8
  | .int t => t.width
  | .flt t => t.width

/-- 整数の8つの型 -/
def ints : List ValTy := IntTy.arith.map .int

/-- 整数の8つの型と `char` -/
def ordered : List ValTy := IntTy.all.map .int

/-- 浮動小数の4つの型 -/
def floats : List ValTy := FTy.all.map .flt

/-- 証明の仕組みが扱える型（整数、`char`、`bool`） -/
def exact : List ValTy := ordered ++ [.bool]

/-- 値の型の全て -/
def all : List ValTy := exact ++ floats

end ValTy

/-- 値（`bool` は真偽、整数は数、浮動小数はビット列） -/
inductive V where
  | b (x : Bool)
  | n (x : Int)
  deriving Repr, BEq, Inhabited

namespace V

/-- 真偽の値として読む -/
def truth : V → Bool
  | .b x => x
  | .n x => x != 0

/-- 数として読む -/
def num : V → Int
  | .b x => if x then 1 else 0
  | .n x => x

/-- 出力したときの表記（`bool` は `true` か `false`、整数は10進、浮動小数はビット列の10進） -/
def text : V → String
  | .b x => toString x
  | .n x => toString x

end V

/-- 値を、Cmのソースに書く表記（配列の要素、変数の初期値、実引数に使う） -/
def ValTy.lit (t : ValTy) (v : V) : String :=
  match t, v with
  | _, .b x => toString x
  | .int .char, .n x => s!"{x} as char"
  | _, .n x => toString x

/-- 期待する1行（NaNのビット列は、NaNであることだけを確かめる） -/
def lineOf (t : ValTy) (what : String) (v : V) : Line :=
  match t, v with
  | .flt f, .n x =>
    if f.isNaN x.toNat then
      Line.unspec "NaN（符号とペイロードは規定しない）" (fun s => match s.toNat? with
        | some k => k < 2 ^ f.width && f.isNaN k
        | none => false) what
    else Line.exact v.text what
  | _, _ => Line.exact v.text what

/-- 型の範囲に収める（2の補数で折り返す） -/
def wrap (t : IntTy) (x : Int) : Int :=
  let m : Int := 2 ^ t.width
  let u := x % m
  if t.signed && u > t.maxVal then u - m else u

/-- 整数の比較（符号の有無は型で決まる） -/
def cmpVal (t : ValTy) (op : CmpOp) (x y : Int) : Bool :=
  match t with
  | .int it => Spec.Int.cmp op it.signed (BitVec.ofInt it.width x) (BitVec.ofInt it.width y)
  | _ => false

/--
式の意味（括弧を全て補った形の木）。
変数は、関数の仮引数か、検査の中の変数を指す。
-/
inductive Term where
  /-- 変数 -/
  | var (name : String)
  /-- `true` -/
  | tt
  /-- `false` -/
  | ff
  /-- 整数のリテラル -/
  | num (v : Int)
  /-- `!a` -/
  | not (a : Term)
  /-- `a && b` -/
  | and (a b : Term)
  /-- `a || b` -/
  | or (a b : Term)
  /-- `bool` どうしの `a == b`（`ne` が真なら `a != b`） -/
  | same (ne : Bool) (a b : Term)
  /-- 整数の比較 -/
  | cmp (op : CmpOp) (a b : Term)
  /-- `c ? a : b` -/
  | cond (c a b : Term)
  deriving Repr, BEq, Inhabited

namespace Term

/-- 式に現れる変数 -/
def vars : Term → List String
  | .var n => [n]
  | .tt | .ff | .num _ => []
  | .not a => a.vars
  | .and a b | .or a b | .same _ a b | .cmp _ a b => a.vars ++ b.vars
  | .cond c a b => c.vars ++ a.vars ++ b.vars

/--
式の値を、意味論の定義で求める。

- `&&`、`||`、三項演算子は `Spec.Logic` の定義
- 整数の比較は `Spec.Int.cmp`
- `!` は否定、`bool` どうしの `==` と `!=` は真偽の一致
-/
def eval (ty : ValTy) (env : List (String × V)) : Term → V
  | .var n => (env.lookup n).getD (.b false)
  | .tt => .b true
  | .ff => .b false
  | .num v => .n v
  | .not a => .b (!(a.eval ty env).truth)
  | .and a b => .b (Logic.land (a.eval ty env).truth (b.eval ty env).truth)
  | .or a b => .b (Logic.lor (a.eval ty env).truth (b.eval ty env).truth)
  | .same ne a b => .b (((a.eval ty env).truth == (b.eval ty env).truth) != ne)
  | .cmp op a b => .b (cmpVal ty op (a.eval ty env).num (b.eval ty env).num)
  | .cond c a b => Logic.cond (c.eval ty env).truth (a.eval ty env) (b.eval ty env)

/--
定理に書く、意味論の定義の式。
`names` は、変数から定理の変数への対応である。
-/
def lean (ty : ValTy) (names : List (String × String)) : Term → String
  | .var n => (names.lookup n).getD "unknown"
  | .tt => "true"
  | .ff => "false"
  | .num v => s!"({(v % (2 ^ ty.width : Int)).toNat}#{ty.width})"
  | .not a => s!"(!{a.lean ty names})"
  | .and a b => s!"(Spec.Logic.land {a.lean ty names} {b.lean ty names})"
  | .or a b => s!"(Spec.Logic.lor {a.lean ty names} {b.lean ty names})"
  | .same ne a b => s!"(({a.lean ty names} == {b.lean ty names}) != {ne})"
  | .cmp op a b =>
    let signed := match ty with
      | .int t => t.signed
      | _ => false
    s!"(Spec.Int.cmp .{op.name} {signed} {a.lean ty names} {b.lean ty names})"
  | .cond c a b => s!"(Spec.Logic.cond {c.lean ty names} {a.lean ty names} {b.lean ty names})"

/--
文法の段（数が大きいほど強く結び付く）。
`docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」の並びを、下から数えたものである。

- `1`: `conditional_expr`
- `2`: `logical_or_expr`
- `3`: `logical_and_expr`
- `4` から `6`: ビットごとの演算
- `7`: `equality_expr`（`==` と `!=`）
- `8`: `relational_expr`（`<`、`>`、`<=`、`>=`）
- `9` から `12`: シフト、加減、乗除、キャスト
- `13`: `unary_expr`
- `15`: `primary_expr`
-/
def level : Term → Nat
  | .cond .. => 1
  | .or .. => 2
  | .and .. => 3
  | .same .. => 7
  | .cmp op .. => if op == .eq || op == .ne then 7 else 8
  | .not _ => 13
  | .num v => if v < 0 then 13 else 15
  | .var _ | .tt | .ff => 15

/--
ソースの式（段が `min` より低い式は、括弧で囲む）。

- `conditional_expr ::= logical_or_expr '?' expression ':' conditional_expr`: 条件は `2` 以上、真の枝は何でもよく、偽の枝は `1` 以上
- `logical_or_expr ::= logical_or_expr '||' logical_and_expr`: 左は `2` 以上、右は `3` 以上
- `logical_and_expr ::= logical_and_expr '&&' inclusive_or_expr`: 左は `3` 以上、右は `4` 以上
- `equality_expr ::= equality_expr ('==' | '!=') relational_expr`: 左は `7` 以上、右は `8` 以上
- `relational_expr ::= relational_expr ('<' | '>' | '<=' | '>=') shift_expr`: 左は `8` 以上、右は `9` 以上
- `unary_expr ::= unary_operator cast_expr`: 被演算子は `12` 以上
-/
def render (min : Nat) (t : Term) : String :=
  let body := match t with
    | .var n => n
    | .tt => "true"
    | .ff => "false"
    | .num v => toString v
    | .not a => s!"!{a.render 12}"
    | .and a b => s!"{a.render 3} && {b.render 4}"
    | .or a b => s!"{a.render 2} || {b.render 3}"
    | .same ne a b => s!"{a.render 7} {if ne then "!=" else "=="} {b.render 8}"
    | .cmp op a b =>
      if op == .eq || op == .ne then s!"{a.render 7} {op.symbol} {b.render 8}" else s!"{a.render 8} {op.symbol} {b.render 9}"
    | .cond c a b => s!"{c.render 2} ? {a.render 0} : {b.render 1}"
  if t.level ≥ min then body else s!"({body})"

/-- 要る括弧だけを付けたソースの式 -/
def source (t : Term) : String := t.render 0

end Term

/-- 識別子に使う文字かどうか -/
def isWordChar (c : Char) : Bool := c.isAlphanum || c == '_'

/-- ソースの式の中の識別子を、対応に従って置き換える（対応に無い識別子と、他の文字は変えない） -/
def substitute (src : String) (map : List (String × String)) : String :=
  let flush := fun (word : List Char) =>
    if word.isEmpty then "" else
      let w := String.ofList word.reverse
      (map.lookup w).getD w
  let (out, word) := src.toList.foldl (init := ("", ([] : List Char))) fun (out, word) c =>
    if isWordChar c then (out, c :: word) else (out ++ flush word ++ String.singleton c, [])
  out ++ flush word

-- 識別子だけを置き換える（数字で始まる語と、対応に無い語は変えない）
#guard substitute "a || b && c" [("a", "true"), ("b", "false"), ("c", "x1")] == "true || false && x1"
#guard substitute "(x > 0) ? 1 : (x < 0) ? -1 : 0" [("x", "v0")] == "(v0 > 0) ? 1 : (v0 < 0) ? -1 : 0"
#guard substitute "lo < x && x < hi" [("x", "k"), ("lo", "a")] == "a < k && k < hi"
#guard substitute "!a ? b : ab" [("a", "p"), ("b", "q")] == "!p ? q : ab"

-- 要る括弧だけが付く
#guard (Term.or (.var "a") (.and (.var "b") (.var "c"))).source == "a || b && c"
#guard (Term.and (.or (.var "a") (.var "b")) (.var "c")).source == "(a || b) && c"
#guard (Term.and (.var "a") (.and (.var "b") (.var "c"))).source == "a && (b && c)"
#guard (Term.and (.and (.var "a") (.var "b")) (.var "c")).source == "a && b && c"
#guard (Term.or (.var "a") (.or (.var "b") (.var "c"))).source == "a || (b || c)"
#guard (Term.not (.and (.var "a") (.var "b"))).source == "!(a && b)"
#guard (Term.and (.not (.var "a")) (.var "b")).source == "!a && b"
#guard (Term.not (.not (.var "a"))).source == "!!a"
#guard (Term.cond (.var "a") (.var "b") (.cond (.var "c") (.var "d") (.var "e"))).source == "a ? b : c ? d : e"
#guard (Term.cond (.cond (.var "a") (.var "b") (.var "c")) (.var "d") (.var "e")).source == "(a ? b : c) ? d : e"
#guard (Term.cond (.var "a") (.cond (.var "b") (.var "c") (.var "d")) (.var "e")).source == "a ? b ? c : d : e"
#guard (Term.cond (.or (.var "a") (.var "b")) (.var "c") (.or (.var "d") (.var "e"))).source == "a || b ? c : d || e"
#guard (Term.or (.var "a") (.cond (.var "b") (.var "c") (.var "d"))).source == "a || (b ? c : d)"
#guard (Term.and (.same false (.var "a") (.var "b")) (.var "c")).source == "a == b && c"
#guard (Term.same true (.var "a") (.and (.var "b") (.var "c"))).source == "a != (b && c)"
#guard (Term.same false (.var "a") (.same false (.var "b") (.var "c"))).source == "a == (b == c)"
#guard (Term.same false (.not (.var "a")) (.var "b")).source == "!a == b"
#guard (Term.and (.cmp .gt (.var "x") (.var "lo")) (.cmp .lt (.var "x") (.var "hi"))).source == "x > lo && x < hi"
#guard (Term.same false (.var "a") (.cmp .eq (.var "x") (.var "y"))).source == "a == (x == y)"
#guard (Term.same false (.var "a") (.cmp .lt (.var "x") (.var "y"))).source == "a == x < y"
#guard (Term.same true (.cmp .eq (.var "x") (.var "y")) (.var "a")).source == "x == y != a"
#guard (Term.same true (.cmp .ge (.var "x") (.var "y")) (.cmp .ne (.var "x") (.num (-1)))).source == "x >= y != (x != -1)"
#guard (Term.not (.cmp .lt (.var "x") (.var "y"))).source == "!(x < y)"
#guard (Term.or (.cmp .eq (.var "x") (.var "a")) (.cmp .eq (.var "x") (.var "b"))).source == "x == a || x == b"
#guard (Term.cond (.cmp .gt (.var "x") (.num 0)) (.num 1) (.cond (.cmp .lt (.var "x") (.num 0)) (.num (-1)) (.num 0))).source ==
  "x > 0 ? 1 : x < 0 ? -1 : 0"

-- 式の値
#guard (Term.or (.var "a") (.and (.var "b") (.var "c"))).eval .bool [("a", .b true), ("b", .b false), ("c", .b false)] == .b true
#guard (Term.and (.or (.var "a") (.var "b")) (.var "c")).eval .bool [("a", .b true), ("b", .b false), ("c", .b false)] == .b false
#guard (Term.cond (.var "c") (.var "x") (.var "y")).eval (.int .int) [("c", .b false), ("x", .n 7), ("y", .n 8)] == .n 8
#guard (Term.cmp .gt (.var "x") (.var "y")).eval (.int .tiny) [("x", .n (-1)), ("y", .n 1)] == .b false
#guard (Term.cmp .gt (.var "x") (.var "y")).eval (.int .utiny) [("x", .n 255), ("y", .n 1)] == .b true
#guard (Term.same true (.var "a") (.var "b")).eval .bool [("a", .b true), ("b", .b false)] == .b true

-- 定理に書く式
#guard (Term.or (.var "a") (.and (.var "b") (.var "c"))).lean .bool [("a", "b0"), ("b", "b1"), ("c", "b2")] ==
  "(Spec.Logic.lor b0 (Spec.Logic.land b1 b2))"
#guard (Term.cond (.cmp .gt (.var "x") (.num 0)) (.num 1) (.num (-1))).lean (.int .int) [("x", "x0")] ==
  "(Spec.Logic.cond (Spec.Int.cmp .gt true x0 (0#32)) (1#32) (4294967295#32))"
#guard (Term.same false (.not (.var "a")) (.var "b")).lean .bool [("a", "b0"), ("b", "b1")] == "(((!b0) == b1) != false)"

end CmVerify.Items.Cm.Op11
