import CmVerify.Item
import CmVerify.Spec.Compound

/-!
# CM-OP-09 で使う型、値の書き方、期待する行

- 数値の型（整数か浮動小数）と、その値を、1つの型で扱う
- 値は、整数は数として、浮動小数はビット列として持つ
- 期待値は `CmVerify/Spec/Compound.lean` の定義で求める
- 浮動小数の値は、ビット列で受け渡す（文字列にするときの桁の選び方は仕様が決まっていないので、文字列にした結果は比べない）
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- 数値の型（整数か浮動小数） -/
inductive NumTy where
  | int (t : IntTy)
  | flt (t : FloatTy)
  deriving Repr, BEq, Inhabited

namespace NumTy

/-- Cmのソースでの型の名前 -/
def name : NumTy → String
  | .int t => t.name
  | .flt t => t.name

/-- 浮動小数の型かどうか -/
def isFloat : NumTy → Bool
  | .int _ => false
  | .flt _ => true

/-- 値を配列と引数に書くときの型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : NumTy → String
  | .int t => t.name
  | .flt t => if t.fmt.width == 64 then "ulong" else "uint"

/-- 配列と引数に書いた値を、この型の値として読む式 -/
def load (t : NumTy) (e : String) : String :=
  match t with
  | .int _ => e
  | .flt f => s!"{f.name}_of_bits({e})"

/-- この型の値を、出力と戻り値に使う形にする式（浮動小数はビット列にする） -/
def shown (t : NumTy) (e : String) : String :=
  match t with
  | .int _ => e
  | .flt f => s!"bits_of_{f.name}({e})"

/-- ビット列と浮動小数を読み替える関数（整数の型には要らない） -/
def helpers (t : NumTy) : List String :=
  match t with
  | .int _ => []
  | .flt f => [
    s!"{f.name} {f.name}_of_bits({t.storeTy} b) \{ {f.name}* p = (&b) as {f.name}*; return *p; }",
    s!"{t.storeTy} bits_of_{f.name}({f.name} d) \{ {t.storeTy}* p = (&d) as {t.storeTy}*; return *p; }" ]

/-- ゼロの初期値の表記 -/
def zeroLit : NumTy → String
  | .int _ => "0"
  | .flt _ => "0.0"

/-- 算術とビット演算ができる整数の型の全て -/
def ints : List NumTy := IntTy.arith.map .int

/-- 浮動小数の型の全て -/
def floats : List NumTy := FloatTy.all.map .flt

/-- 検査する数値の型の全て -/
def all : List NumTy := ints ++ floats

end NumTy

/-- 型の範囲に収める（2の補数で折り返す） -/
def wrap (t : IntTy) (x : Int) : Int :=
  let m : Int := 2 ^ t.width
  let u := x % m
  if t.signed && u > t.maxVal then u - m else u

/-- 型の値の表記かどうか -/
def acceptsInt (t : IntTy) (s : String) : Bool :=
  match s.toInt? with
  | some v => t.minVal ≤ v && v ≤ t.maxVal
  | none => false

/-- ビット列の16進の表記（説明に使う） -/
def hex (f : Spec.Float.Format) (b : Nat) : String :=
  let ds := Nat.toDigits 16 b
  "0x" ++ String.ofList (List.replicate (f.width / 4 - ds.length) '0' ++ ds)

/-- 出力を数として読み、型の幅に収まっていれば判定する -/
def readBits (t : FloatTy) (ok : Nat → Bool) (s : String) : Bool :=
  match s.toNat? with
  | some n => n < 2 ^ t.fmt.width && ok n
  | none => false

/-- 数値の型の値（整数は数としての値、浮動小数はビット列で持つ） -/
inductive Operand where
  | int (t : IntTy) (v : Int)
  | flt (t : FloatTy) (bits : Nat)
  deriving Repr, BEq, Inhabited

namespace Operand

/-- 値の型 -/
def ty : Operand → NumTy
  | .int t _ => .int t
  | .flt t _ => .flt t

/-- 配列と引数に書く表記（浮動小数はビット列の10進の表記） -/
def store : Operand → String
  | .int _ v => toString v
  | .flt _ bits => toString bits

/-- 説明に使う表記 -/
def describe : Operand → String
  | .int _ v => toString v
  | .flt t bits => hex t.fmt bits

end Operand

/-- 複合代入の全ての演算子（`docs/design/cm_grammar.md` の `assign_op` から `=` を除いたもの） -/
def allOps : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]

/--
型の組で検査する演算子。

- 整数どうしは、10個の全て
- 左辺が整数で右辺が浮動小数の組は、10.2節が挙げる `+=`、`-=`、`*=`、`/=`、`%=`
- 左辺が浮動小数の組は、`+=`、`-=`、`*=`、`/=`（浮動小数の余りは、求め方を定めた文書が無い）
-/
def opsOf (a b : NumTy) : List BinOp :=
  match a, b with
  | .int _, .int _ => allOps
  | .int _, .flt _ => allOps.filter Compound.aligns
  | .flt _, _ => [.add, .sub, .mul, .div]

/-- 意味論の定義で、左辺に入る値を求める（定義の無い組は `none`） -/
def assign (op : BinOp) (a b : Operand) : Option (Res Operand) :=
  match a, b with
  | .int ta x, .int tb y =>
    let r := Compound.intInt op ta tb x y
    some { panic := r.panic, unspec := r.unspec, val := .int ta r.val }
  | .int ta x, .flt tb bits =>
    (Compound.intFloat op ta tb x bits).map fun r => { panic := r.panic, unspec := r.unspec, val := .int ta r.val }
  | .flt ta a, .int tb y =>
    (Compound.floatInt op ta tb a y).map fun r => { panic := r.panic, unspec := r.unspec, val := .flt ta r.val }
  | .flt ta a, .flt tb b =>
    (Compound.floatFloat op ta tb a b).map fun r => { panic := r.panic, unspec := r.unspec, val := .flt ta r.val }

/-- 実行時エラーで止まる組かどうか -/
def panics (op : BinOp) (a b : Operand) : Bool :=
  match assign op a b with
  | some r => r.panic
  | none => false

/--
右辺の値を、値の配列を回す検査に使えるかどうか。

- `/=` と `%=` では、左辺の型へ変換した右辺が `0` になる値を使わない（ゼロ除算は別の検査で確かめる）
- 左辺が整数で右辺が浮動小数の `/=` と `%=` では、変換の結果を規定しない値も使わない（止まるかどうかが決まらない）

止まるかどうかは右辺だけで決まるので、左辺の値は何でもよい。
-/
def usableRhs (op : BinOp) (ta : NumTy) (b : Operand) : Bool :=
  if !Compound.divides op then true
  else
    match ta, b with
    | .int t, .int _ _ => !panics op (.int t 1) b
    | .int t, .flt tb bits => !(Spec.Float.castToInt tb t bits).unspec && !panics op (.int t 1) b
    | .flt _, _ => true

/-- 結果の説明に付ける、結果の表記 -/
def resultNote (r : Operand) : String :=
  match r with
  | .int _ _ => ""
  | .flt t bits => s!" = {hex t.fmt bits}"

/-- 期待する1行 -/
def lineOf (what : String) (a : Operand) (r : Option (Res Operand)) : Line :=
  match r with
  | none => Line.exact "（この組の演算は定義していない）" what
  | some r =>
    if r.panic then Line.exact Spec.divZeroMsg what
    else
      match a.ty, r.val with
      | .int t, .int _ v =>
        if r.unspec then Line.unspec s!"{t.name} の値（規定しない）" (acceptsInt t) what
        else Line.exact (toString v) what
      | .flt t, .flt _ bits =>
        if r.unspec then Line.unspec s!"{t.name} のビット列（規定しない）" (readBits t fun _ => true) what
        else if Spec.Float.isNaN t.fmt bits then
          Line.unspec "NaN（符号とペイロードは規定しない）" (readBits t (Spec.Float.isNaN t.fmt)) what
        else Line.exact (toString bits) s!"{what}{resultNote r.val}"
      | _, _ => Line.exact "（結果の型が左辺の型と違う）" what

/-- 名前の一部（`tiny_ulong` の形） -/
def tag (a b : NumTy) : String := s!"{a.name}_{b.name}"

/-- 左辺の形 -/
inductive Place where
  /-- ローカル変数 -/
  | var
  /-- グローバル変数 -/
  | global
  /-- 構造体のフィールド -/
  | field
  /-- 配列の要素 -/
  | elem
  /-- ポインタ越し -/
  | ptr
  deriving Repr, BEq, Inhabited

namespace Place

/-- 関数の名前の先頭に付ける語（ローカル変数には付けない） -/
def lead : Place → String
  | .var => ""
  | .global => "global_"
  | .field => "field_"
  | .elem => "elem_"
  | .ptr => "ptr_"

/-- ローカル変数でない形の全て -/
def others : List Place := [.global, .field, .elem, .ptr]

end Place

/-- 複合代入1つだけの関数の名前（`add_int_long`、`global_add_int_long` の形） -/
def fname (pl : Place) (op : BinOp) (a b : NumTy) : String := s!"{pl.lead}{op.name}_{tag a b}"

/-- グローバル変数の名前 -/
def globalName (op : BinOp) (a b : NumTy) : String := s!"g_{op.name}_{tag a b}"

/-- フィールドの形で使う構造体の名前 -/
def cellName (a : NumTy) : String := s!"Cell_{a.name}"

/--
複合代入1つだけの関数。

- 引数と戻り値は、整数はその型、浮動小数はビット列を入れる整数の型にする
- 整数どうしのローカル変数の形は `int add_int_long(int a, long b) { a += b; return a; }` で、証明の対象にもする
- 左辺の式には副作用を入れない
-/
def source (pl : Place) (op : BinOp) (a b : NumTy) : String :=
  let name := fname pl op a b
  let sym := Compound.symbol op
  let params := s!"{a.storeTy} a, {b.storeTy} b"
  -- 右辺の値（浮動小数は、ビット列から読んだ変数にする）
  let (loadB, rhs) := match b with
    | .int _ => ("", "b")
    | .flt f => (s!"{f.name} y = {b.load "b"}; ", "y")
  match pl with
  | .var =>
    match a with
    | .int _ => s!"{a.storeTy} {name}({params}) \{ {loadB}a {sym} {rhs}; return a; }"
    | .flt f => s!"{a.storeTy} {name}({params}) \{ {f.name} x = {a.load "a"}; {loadB}x {sym} {rhs}; return {a.shown "x"}; }"
  | .global =>
    let g := globalName op a b
    s!"{a.storeTy} {name}({params}) \{ {loadB}{g} = {a.load "a"}; {g} {sym} {rhs}; return {a.shown g}; }"
  | .field =>
    s!"{a.storeTy} {name}({params}) \{ {loadB}{cellName a} c = {cellName a} \{ head: 1, v: {a.load "a"}, tail: 2 }; c.v {sym} {rhs}; return {a.shown "c.v"}; }"
  | .elem =>
    s!"{a.storeTy} {name}({params}, int i) \{ {loadB}{a.name}[3] arr = [{a.load "a"}, {a.load "a"}, {a.load "a"}]; arr[i] {sym} {rhs}; return {a.shown "arr[i]"}; }"
  | .ptr =>
    s!"{a.storeTy} {name}({params}) \{ {loadB}{a.name} v = {a.load "a"}; {a.name}* p = &v; *p {sym} {rhs}; return {a.shown "v"}; }"

/-- 関数が使う宣言（読み替えの関数、グローバル変数、構造体）と、関数そのもの -/
def decls (pl : Place) (op : BinOp) (a b : NumTy) : List String :=
  let extra := match pl with
    | .global => [s!"{a.name} {globalName op a b} = {a.zeroLit};"]
    | .field => [s!"struct {cellName a} \{ tiny head; {a.name} v; tiny tail; }"]
    | _ => []
  a.helpers ++ b.helpers ++ extra ++ [source pl op a b]

/-- 関数を呼ぶ式（配列の要素の形は、添字を3つ目の引数で渡す） -/
def callExpr (pl : Place) (op : BinOp) (a b : NumTy) (x y : String) : String :=
  match pl with
  | .elem => s!"{fname pl op a b}({x}, {y}, 1)"
  | _ => s!"{fname pl op a b}({x}, {y})"

/-- 何の結果か -/
def describe (pl : Place) (op : BinOp) (x y : Operand) : String :=
  s!"{fname pl op x.ty y.ty}({x.describe}, {y.describe})"

/-- 関数を通したときに期待する1行 -/
def lineFn (pl : Place) (op : BinOp) (x y : Operand) : Line :=
  lineOf (describe pl op x y) x (assign op x y)

end CmVerify.Items.Cm.Op09
