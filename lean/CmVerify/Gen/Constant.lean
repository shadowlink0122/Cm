import CmVerify.Item
import CmVerify.Spec.Constant

/-!
# 定数の式の書き方と、期待する行

定数の式（`CmVerify/Spec/Constant.lean` の `Expr`）を、Cmのソースに書く（`CM-OP-16` と `CM-GEN-07` で使う）。

- 式の値（葉）は、名前を付けたグローバルの `const`、リテラル、仮引数のどれかで書く
- 演算は、全て括弧で囲んで書く（優先順位と結び付き方は、別の検証項目で確かめる）
- 期待する行は、`Spec.Constant` の定義で求めた値から作る
-/

namespace CmVerify.Gen.Constant

open CmVerify.Spec
open CmVerify.Spec.Constant

/--
整数の値をCmのソースに書く。

- `2^63` 以上の値は16進で書く（10進で書くと `long` の範囲を超える）
- `long` の最小値は、`long` の範囲に収まるリテラルどうしの引き算で書く
-/
def intText (v : Int) : String :=
  if v ≥ 2 ^ 63 then "0x" ++ String.ofList (Nat.toDigits 16 v.toNat)
  else if v == -(2 ^ 63) then "(-9223372036854775807 - 1)"
  else toString v

#guard intText 0 == "0"
#guard intText (-128) == "-128"
#guard intText 4000000000 == "4000000000"
#guard intText (-9223372036854775808) == "(-9223372036854775807 - 1)"
#guard intText 9223372036854775808 == "0x8000000000000000"

/--
分母が2のべきの有理数を、10進の小数として正確に書く（`2.5`、`0.75` の形）。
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

/-- 有限の浮動小数の値の、10進の表記（正確に書く） -/
def floatText (f : Float.Format) (bits : Nat) : String :=
  match Float.decode f bits with
  | .fin s m e =>
    let (p, q) := Float.toRat s m e
    decimalText p q
  | _ => "0.0"

#guard floatText Float.binary64 0x3FF8000000000000 == "1.5"
#guard floatText Float.binary64 0xC002000000000000 == "-2.25"
#guard floatText Float.binary32 0x3F400000 == "0.75"
#guard floatText Float.binary64 0x401C000000000000 == "7.0"

/-- 分母が2のべきの数 `num / 2^k` の、浮動小数のビット列 -/
def dyadic (f : Float.Format) (num : Int) (k : Nat) : Nat := Float.ofRat f num (2 ^ k) false

#guard dyadic Float.binary64 3 1 == 0x3FF8000000000000
#guard dyadic Float.binary64 (-9) 2 == 0xC002000000000000
#guard dyadic Float.binary32 3 2 == 0x3F400000

/-- 浮動小数のビット列を入れる整数の型 -/
def bitsTy (f : Float.FloatTy) : String := if f.fmt.width == 64 then "ulong" else "uint"

/-- 式の値（葉）の型 -/
def leafTy : Expr → Ty
  | .num t _ => .int t
  | .flt t _ => .flt t
  | _ => .bool

/-- 式の値（葉）の名前に使う語 -/
def leafStem : Expr → String
  | .num t v => s!"{t.name}_{if v < 0 then s!"m{v.natAbs}" else toString v}"
  | .bool b => s!"bool_{b}"
  | .flt t bits => s!"{t.name}_{bits}"
  | _ => "x"

/-- 葉を、名前を付けたグローバルの `const` の参照で書く -/
def namedLeaf : Expr → String
  | .ref name => name
  | e => s!"K_{leafStem e}"

/--
名前を付けたグローバルの `const` の宣言。

- 値は、宣言の型の範囲に収まるリテラルで書く
- `char` は、整数からの `as` で書く（文字リテラルで初期化したグローバルの `char` は、別の検査で確かめる）
-/
def leafDecl : Expr → Option String
  | .num .char v => some s!"const char K_char_{v} = {v} as char;"
  | .num t v => some s!"const {t.name} K_{leafStem (.num t v)} = {intText v};"
  | .bool b => some s!"const bool K_bool_{b} = {b};"
  | .flt t bits => some s!"const {t.name} K_{leafStem (.flt t bits)} = {floatText t.fmt bits};"
  | _ => none

#guard leafDecl (.num .uint 4000000000) == some "const uint K_uint_4000000000 = 4000000000;"
#guard leafDecl (.num .int (-2147483648)) == some "const int K_int_m2147483648 = -2147483648;"
#guard leafDecl (.num .long (-9223372036854775808)) == some "const long K_long_m9223372036854775808 = (-9223372036854775807 - 1);"
#guard leafDecl (.num .ulong 18446744073709551615) == some "const ulong K_ulong_18446744073709551615 = 0xffffffffffffffff;"
#guard leafDecl (.num .char 200) == some "const char K_char_200 = 200 as char;"
#guard leafDecl (.bool true) == some "const bool K_bool_true = true;"
#guard leafDecl (.flt .float 0x3F400000) == some "const float K_float_1061158912 = 0.75;"
#guard namedLeaf (.num .tiny (-128)) == "K_tiny_m128"

/--
葉を、リテラルで書く。

- `int` の値は、`int` に収まるリテラルで書く（最小値は、`int` のリテラルどうしの引き算で書く）
- `int` 以外の整数と `char` は、リテラルに `as` を付けて書く
- `double` の値は、小数のリテラルで書き、他の浮動小数の型は `as` を付けて書く
- 負の数は、括弧で囲む
-/
def litLeaf : Expr → String
  | .num .int v =>
    if v == -2147483648 then "(-2147483647 - 1)" else if v < 0 then s!"({v})" else toString v
  | .num t v => s!"({if v < 0 && v != -(2 ^ 63) then s!"({v})" else intText v} as {t.name})"
  | .bool b => toString b
  | .flt .double bits =>
    let s := floatText Float.binary64 bits
    if Float.isNeg Float.binary64 bits then s!"({s})" else s
  | .flt t bits =>
    let s := floatText t.fmt bits
    s!"({if Float.isNeg t.fmt bits then s!"({s})" else s} as {t.name})"
  | .ref name => name
  | _ => ""

#guard litLeaf (.num .int 7) == "7"
#guard litLeaf (.num .int (-7)) == "(-7)"
#guard litLeaf (.num .int (-2147483648)) == "(-2147483647 - 1)"
#guard litLeaf (.num .tiny (-128)) == "((-128) as tiny)"
#guard litLeaf (.num .uint 4000000000) == "(4000000000 as uint)"
#guard litLeaf (.num .ulong 18446744073709551615) == "(0xffffffffffffffff as ulong)"
#guard litLeaf (.num .long (-9223372036854775808)) == "((-9223372036854775807 - 1) as long)"
#guard litLeaf (.num .char 97) == "(97 as char)"
#guard litLeaf (.flt .double 0xC002000000000000) == "(-2.25)"
#guard litLeaf (.flt .float 0x3F400000) == "(0.75 as float)"

/-- 式をCmのソースにする（演算は全て括弧で囲む。葉の書き方は `leaf` で決める） -/
def render (leaf : Expr → String) : Expr → String
  | .un op a => s!"({op.symbol}{render leaf a})"
  | .lnot a => s!"(!{render leaf a})"
  | .bin op a b => s!"({render leaf a} {op.symbol} {render leaf b})"
  | .cmp op a b => s!"({render leaf a} {op.symbol} {render leaf b})"
  | .land a b => s!"({render leaf a} && {render leaf b})"
  | .lor a b => s!"({render leaf a} || {render leaf b})"
  | .cond c x y => s!"({render leaf c} ? {render leaf x} : {render leaf y})"
  | .cast to a => s!"({render leaf a} as {to.name})"
  | e => leaf e

/-- 葉かどうか -/
def isLeaf : Expr → Bool
  | .num _ _ | .bool _ | .flt _ _ | .ref _ => true
  | _ => false

/-- 式をCmのソースにする（いちばん外側の括弧は付けない） -/
def renderTop (leaf : Expr → String) (e : Expr) : String :=
  let s := render leaf e
  if isLeaf e then s else String.ofList ((s.toList.drop 1).take (s.length - 2))

#guard render namedLeaf (.bin .div (.num .int (-2147483648)) (.num .int (-1))) == "(K_int_m2147483648 / K_int_m1)"
#guard renderTop namedLeaf (.bin .div (.num .int (-2147483648)) (.num .int (-1))) == "K_int_m2147483648 / K_int_m1"
#guard renderTop litLeaf (.bin .div (.num .int (-2147483648)) (.num .int (-1))) == "(-2147483647 - 1) / (-1)"
#guard renderTop litLeaf (.un .neg (.num .int (-5))) == "-(-5)"
#guard renderTop litLeaf (.num .int (-5)) == "(-5)"
#guard renderTop namedLeaf (.cond (.cmp .gt (.num .uint 9) (.num .uint 3)) (.num .int 10) (.num .int 20)) ==
  "(K_uint_9 > K_uint_3) ? K_int_10 : K_int_20"
#guard renderTop namedLeaf (.cast (.int .long) (.un .bnot (.num .uint 5))) == "(~K_uint_5) as long"
#guard renderTop namedLeaf (.land (.lnot (.bool false)) (.ref "FLAG")) == "(!K_bool_false) && FLAG"

/-- 式の葉（`const` の参照を除く。出た順） -/
def leavesAll : Expr → List Expr
  | .un _ a => leavesAll a
  | .lnot a => leavesAll a
  | .bin _ a b => leavesAll a ++ leavesAll b
  | .cmp _ a b => leavesAll a ++ leavesAll b
  | .land a b => leavesAll a ++ leavesAll b
  | .lor a b => leavesAll a ++ leavesAll b
  | .cond c x y => leavesAll c ++ leavesAll x ++ leavesAll y
  | .cast _ a => leavesAll a
  | .ref _ => []
  | e => [e]

/-- 式の葉（同じ値は1つにまとめる） -/
def leaves (e : Expr) : List Expr := dedup (leavesAll e)

/-- 葉を、仮引数の名前（`p0`、`p1`、…）で書く -/
def paramLeaf (ls : List Expr) (e : Expr) : String :=
  match e with
  | .ref name => name
  | _ =>
    match ls.findIdx? (· == e) with
    | some j => s!"p{j}"
    | none => "p"

#guard leaves (.bin .add (.bin .mul (.num .int 3) (.num .int 4)) (.num .int 3)) == [.num .int 3, .num .int 4]
#guard
  let e := Expr.bin .add (.bin .mul (.num .int 3) (.num .int 4)) (.num .int 3)
  renderTop (paramLeaf (leaves e)) e == "(p0 * p1) + p0"

/-- 値を出力する式（`char` は数、浮動小数はビット列にする） -/
def shown (ty : Ty) (e : String) : String :=
  match ty with
  | .int .char => s!"{e} as int"
  | .flt f => s!"bits_of_{f.name}({e})"
  | _ => e

/-- 値を出力する文 -/
def printOf (ty : Ty) (e : String) : String := s!"println(\"\{{shown ty e}}\");"

#guard printOf (.int .int) "x" == "println(\"{x}\");"
#guard printOf (.int .char) "x" == "println(\"{x as int}\");"
#guard printOf (.flt .double) "x" == "println(\"{bits_of_double(x)}\");"

/-- 値を出力するのに要る宣言（浮動小数をビット列として読む関数） -/
def helpers (ty : Ty) : List String :=
  match ty with
  | .flt f => [s!"{bitsTy f} bits_of_{f.name}({f.name} d) \{ {bitsTy f}* p = (&d) as {bitsTy f}*; return *p; }"]
  | _ => []

/-- 値を出力したときの表記（符号の扱いが決まっていない整数は、表記が決まらない） -/
def valText : Val → Option String
  | .num (.known t) bits => some (Spec.Int.format t.signed (BitVec.ofNat t.width bits))
  | .num (.loose _) _ => none
  | .bool b => some (toString b)
  | .flt _ bits => some (toString bits)

/-- 型 `ty` の値の表記として読めるかどうか（値を規定しない行の確認に使う） -/
def acceptTy (ty : Ty) (s : String) : Bool :=
  match ty with
  | .int t =>
    match s.toInt? with
    | some v => t.minVal ≤ v && v ≤ t.maxVal
    | none => false
  | .bool => s == "true" || s == "false"
  | .flt f =>
    match s.toNat? with
    | some v => v < 2 ^ f.fmt.width
    | none => false

/-- 期待する1行（値を規定しない式は、宣言の型の値の表記であることだけを確かめる） -/
def lineOf (ty : Ty) (what : String) (o : Out) : Line :=
  match o with
  | .val v =>
    match valText v with
    | some s => Line.exact s what
    | none => Line.unspec s!"{ty.name} の値（規定しない）" (acceptTy ty) what
  | _ => Line.unspec s!"{ty.name} の値（規定しない）" (acceptTy ty) what

#guard (lineOf (.int .int) "" (.val (.num (.known .int) 4294967295))).text == "-1"
#guard (lineOf (.int .uint) "" (.val (.num (.known .uint) 4294967295))).text == "4294967295"
#guard (lineOf (.int .char) "" (.val (.num (.known .char) 200))).text == "200"
#guard (lineOf .bool "" (.val (.bool true))).text == "true"
#guard (lineOf (.int .int) "" .unspec).isUnspec
#guard (lineOf (.int .tiny) "" .unspec).accepts "-128" && !(lineOf (.int .tiny) "" .unspec).accepts "128"
#guard (lineOf .bool "" .unspec).accepts "false" && !(lineOf .bool "" .unspec).accepts "0"

/-- 1つの式と、それを入れる宣言の型 -/
structure Entry where
  /-- 宣言の型 -/
  ty : Ty
  expr : Expr
  deriving Repr, BEq, Inhabited

/-- 1つの検査にまとめる式の並び -/
structure Group where
  /-- 検査の名前に使う語 -/
  name : String
  entries : List Entry
  /--
  スカラのグローバル変数とグローバルの `const` の初期化子にも書くかどうか。
  整数と浮動小数の間の暗黙の変換のうち、今のコンパイラがコンパイルできない形を含むまとまりは、書かない（その形は、1つの式だけの検査に分けて書く）。
  -/
  scalarGlobal : Bool := true
  /--
  コンパイラが、初期化子の値を、コンパイラ自身の割り算で計算する場所にも書くかどうか。
  その場所は、スカラのグローバルの初期化子、グローバル変数の構造体のフィールド、関数の中の `const` の初期化子である。
  `long` の最小値を `-1` で割る式は、書かない（その計算に使うC++の割り算が未定義の動作になり、x86-64の機械ではコンパイラが止まるため）。
  -/
  hostEvaluated : Bool := true
  /--
  グローバル変数の配列の要素にも書くかどうか。
  整数と浮動小数の間の暗黙の変換は、書かない（10.3節が変換を入れる文脈に、配列の要素を挙げていないため）。
  -/
  arrayElem : Bool := true
  deriving Repr, Inhabited

/-- 同じ宣言の型の式を、1つのまとまりにする -/
def groupOf (name : String) (ty : Ty) (exprs : List Expr) : Group :=
  { name, entries := exprs.map fun e => { ty, expr := e } }

/-- 式を、宣言の初期化子に書いたときの値 -/
def Entry.value (e : Entry) : Out := initValue [] e.ty e.expr

/-- 値が決まるか、規定しないかのどちらかである（実行時エラーになる式と、型の合わない式は、検査に入れない） -/
def Entry.usable (e : Entry) : Bool :=
  match e.value with
  | .val v => (valText v).isSome
  | .unspec => true
  | _ => false

/-- 値を規定しない式かどうか -/
def Entry.isUnspec (e : Entry) : Bool := e.value == .unspec

/-- 整数の型の式 -/
def n (t : IntTy) (v : Int) : Expr := .num t v

end CmVerify.Gen.Constant
