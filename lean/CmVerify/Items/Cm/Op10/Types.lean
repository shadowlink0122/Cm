import CmVerify.Item
import CmVerify.Spec.Step

/-!
# CM-OP-10 で使う型、値の書き方、関数の形、期待する行

- 数値の型（整数か浮動小数）と、その値を、1つの型で扱う
- 値は、整数は数として、浮動小数はビット列として持つ
- 期待値は `CmVerify/Spec/Step.lean` の定義で求める
- 浮動小数の値は、ビット列で受け渡す（文字列にするときの桁の選び方は仕様が決まっていないので、文字列にした結果は比べない）
- `++` か `--` を1つだけ行う関数を、対象の置き場所、前置か後置、演算の向き、確かめる値の種類ごとに作る
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 浮動小数の型 -/
structure FTy where
  /-- Cmの型の名前 -/
  name : String
  fmt : Spec.Float.Format
  /-- 負の値を入れない型（`ufloat` と `udouble`）かどうか -/
  nonNeg : Bool
  deriving Repr, BEq, Inhabited

namespace FTy

def double : FTy := { name := "double", fmt := Spec.Float.binary64, nonNeg := false }
def float : FTy := { name := "float", fmt := Spec.Float.binary32, nonNeg := false }
def udouble : FTy := { name := "udouble", fmt := Spec.Float.binary64, nonNeg := true }
def ufloat : FTy := { name := "ufloat", fmt := Spec.Float.binary32, nonNeg := true }

/-- 浮動小数の型の全て -/
def all : List FTy := [double, float, udouble, ufloat]

/-- ビット列を入れる整数の型 -/
def bitsTy (t : FTy) : String := if t.fmt.width == 64 then "ulong" else "uint"

end FTy

/-- 数値の型（整数か浮動小数） -/
inductive NumTy where
  | int (t : IntTy)
  | flt (t : FTy)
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

/-- 値を配列と引数と戻り値に書くときの型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : NumTy → String
  | .int t => t.name
  | .flt t => t.bitsTy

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
    s!"{f.name} {f.name}_of_bits({f.bitsTy} b) \{ {f.name}* p = (&b) as {f.name}*; return *p; }",
    s!"{f.bitsTy} bits_of_{f.name}({f.name} d) \{ {f.bitsTy}* p = (&d) as {f.bitsTy}*; return *p; }" ]

/-- ゼロの初期値の表記 -/
def zeroLit : NumTy → String
  | .int _ => "0"
  | .flt _ => "0.0"

/-- 検査する整数の型の全て（`char` は数値の型ではない） -/
def intTypes : List IntTy := IntTy.arith ++ IntTy.sized

/-- 検査する整数の型を、数値の型として並べたもの -/
def ints : List NumTy := intTypes.map .int

/-- 検査する浮動小数の型の全て -/
def floats : List NumTy := FTy.all.map .flt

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
def readBits (t : FTy) (ok : Nat → Bool) (s : String) : Bool :=
  match s.toNat? with
  | some n => n < 2 ^ t.fmt.width && ok n
  | none => false

/-- 数値の型の値（整数は数としての値、浮動小数はビット列で持つ） -/
inductive Operand where
  | int (t : IntTy) (v : Int)
  | flt (t : FTy) (bits : Nat)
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

/-- 関数が返す値の種類 -/
inductive Shape where
  /-- 文として書いた `++x;` の後の、変数の値 -/
  | stmt
  /-- 式として使った `y = ++x;` の、式の値 -/
  | value
  /-- 式として使った `y = ++x;` の後の、変数の値 -/
  | after
  deriving Repr, BEq, Inhabited

namespace Shape

/-- 関数の名前に入れる語（文の形には入れない） -/
def mid : Shape → String
  | .stmt => ""
  | .value => "_value"
  | .after => "_after"

/-- 種類の全て -/
def all : List Shape := [.stmt, .value, .after]

end Shape

/-- 演算の後に、対象へ入っている値を、意味論の定義で求める -/
def stored (d : Dir) : Operand → Res Operand
  | .int t v =>
    let r := Step.intStoredOf d t v
    { panic := r.panic, unspec := r.unspec, val := .int t r.val }
  | .flt t bits =>
    let r := Step.floatStored d t.fmt t.nonNeg bits
    { panic := r.panic, unspec := r.unspec, val := .flt t r.val }

/-- 式としての値を、意味論の定義で求める -/
def valued (f : Fix) (d : Dir) : Operand → Res Operand
  | .int t v =>
    let r := Step.intValueOf f d t v
    { panic := r.panic, unspec := r.unspec, val := .int t r.val }
  | .flt t bits =>
    let r := Step.floatValue f d t.fmt t.nonNeg bits
    { panic := r.panic, unspec := r.unspec, val := .flt t r.val }

/-- 関数が返す値を、意味論の定義で求める -/
def result (f : Fix) (d : Dir) (sh : Shape) (x : Operand) : Res Operand :=
  match sh with
  | .value => valued f d x
  | .stmt | .after => stored d x

/-- 期待する1行（整数は10進の表記、浮動小数はビット列の10進の表記） -/
def lineOf (what : String) (r : Res Operand) : Line :=
  match r.val with
  | .int t v =>
    if r.unspec then Line.unspec s!"{t.name} の値（あふれるので規定しない）" (acceptsInt t) what
    else Line.exact (toString v) what
  | .flt t bits =>
    if r.unspec then Line.unspec s!"{t.name} のビット列（負になるので規定しない）" (readBits t fun _ => true) what
    else if Spec.Float.isNaN t.fmt bits then
      Line.unspec "NaN（符号とペイロードは規定しない）" (readBits t (Spec.Float.isNaN t.fmt)) what
    else Line.exact (toString bits) s!"{what} = {hex t.fmt bits}"

/-- `++` と `--` の対象の置き場所 -/
inductive Place where
  /-- 名前に語を付けない形（整数は仮引数、浮動小数はビット列から読んだローカル変数） -/
  | var
  /-- 仮引数の値を入れたローカル変数（整数だけ） -/
  | loc
  /-- 浮動小数の仮引数（浮動小数だけ） -/
  | param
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

/-- 関数の名前の先頭に付ける語 -/
def lead : Place → String
  | .var => ""
  | .loc => "local_"
  | .param => "param_"
  | .global => "global_"
  | .field => "field_"
  | .elem => "elem_"
  | .ptr => "ptr_"

/-- 名前に語を付けない形の他に確かめる置き場所 -/
def others (t : NumTy) : List Place :=
  (if t.isFloat then [.param] else [.loc]) ++ [.global, .field, .elem, .ptr]

end Place

/-- `++` か `--` を1つだけ行う関数の名前（`pre_inc_int`、`global_post_dec_value_long` の形） -/
def fname (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) : String :=
  s!"{pl.lead}{f.name}_{d.name}{sh.mid}_{t.name}"

/-- 式の値を受ける変数の名前（前置は演算の後の値、後置は演算の前の値が入る） -/
def resultVar : Fix → String
  | .pre => "now"
  | .post => "old"

/--
`++` か `--` を1つだけ行う関数と、それが使う宣言。

- 引数と戻り値は、整数はその型、浮動小数はビット列を入れる整数の型にする
- 整数の、名前に語を付けない形は、次の3つで、証明の対象にもする
  - `int pre_inc_int(int a) { ++a; return a; }`
  - `int pre_inc_value_int(int a) { int now = ++a; return now; }`
  - `int pre_inc_after_int(int a) { int now = ++a; return a; }`
- 対象の式には副作用を入れない
- グローバル変数は、関数ごとに別の変数にする（代入する値の型は、変数の型と同じにする）
- ポインタ越しの形は、`++(*p)` と `(*p)++` で書く（`*p++` は、ポインタの方を進める式になる）
-/
def source (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) : List String :=
  let name := fname pl f d sh t
  let st := t.storeTy
  let ty := t.name
  let r := resultVar f
  -- 対象の式 `target` に演算を1つ行い、関数の値を返す文（`read` は、演算の後に対象を読む式）
  let body := fun (target read : String) (ret : String → String) =>
    let e := Step.expr f d target
    match sh with
    | .stmt => s!"{e}; return {ret read};"
    | .value => s!"{ty} {r} = {e}; return {ret r};"
    | .after => s!"{ty} {r} = {e}; return {ret read};"
  match pl with
  | .var =>
    match t with
    | .int _ => [s!"{st} {name}({st} a) \{ {body "a" "a" id} }"]
    | .flt _ => [s!"{st} {name}({st} a) \{ {ty} x = {t.load "a"}; {body "x" "x" t.shown} }"]
  | .loc => [s!"{st} {name}({st} a) \{ {ty} v = {t.load "a"}; {body "v" "v" t.shown} }"]
  | .param => [
    s!"{ty} {name}_core({ty} x) \{ {body "x" "x" id} }",
    s!"{st} {name}({st} a) \{ return {t.shown s!"{name}_core({t.load "a"})"}; }" ]
  | .global =>
    let g := s!"g_{name}"
    [ s!"{ty} {g} = {t.zeroLit};",
      s!"{st} {name}({st} a) \{ {g} = {t.load "a"}; {body g g t.shown} }" ]
  | .field => [
    s!"struct Cell_{ty} \{ tiny head; {ty} v; tiny tail; }",
    s!"{st} {name}({st} a) \{ Cell_{ty} c = Cell_{ty} \{ head: 1, v: {t.load "a"}, tail: 2 }; {body "c.v" "c.v" t.shown} }" ]
  | .elem => [
    s!"{st} {name}({st} a, int i) \{ {ty}[3] arr = [{t.load "a"}, {t.load "a"}, {t.load "a"}]; {body "arr[i]" "arr[i]" t.shown} }" ]
  | .ptr => [
    s!"{st} {name}({st} a) \{ {ty} v = {t.load "a"}; {ty}* p = &v; {body "(*p)" "v" t.shown} }" ]

/-- 関数が使う宣言（読み替えの関数、グローバル変数、構造体）と、関数そのもの -/
def decls (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) : List String :=
  t.helpers ++ source pl f d sh t

/-- 関数を呼ぶ式（配列の要素の形は、添字を2つ目の引数で渡す） -/
def callExpr (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) (x : String) : String :=
  match pl with
  | .elem => s!"{fname pl f d sh t}({x}, 1)"
  | _ => s!"{fname pl f d sh t}({x})"

/-- 何の結果か -/
def describe (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (x : Operand) : String :=
  s!"{fname pl f d sh x.ty}({x.describe})"

/-- 関数を通したときに期待する1行 -/
def lineFn (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (x : Operand) : Line :=
  lineOf (describe pl f d sh x) (result f d sh x)

-- 関数の形（整数の、名前に語を付けない形は、演算1つだけの関数になる）
#guard source .var .pre .inc .stmt (.int .int) == ["int pre_inc_int(int a) { ++a; return a; }"]
#guard source .var .post .inc .value (.int .int) == ["int post_inc_value_int(int a) { int old = a++; return old; }"]
#guard source .var .pre .inc .value (.int .int) == ["int pre_inc_value_int(int a) { int now = ++a; return now; }"]
#guard source .var .post .dec .after (.int .long) == ["long post_dec_after_long(long a) { long old = a--; return a; }"]
#guard source .ptr .post .dec .stmt (.int .tiny) ==
  ["tiny ptr_post_dec_tiny(tiny a) { tiny v = a; tiny* p = &v; (*p)--; return v; }"]
#guard source .var .pre .dec .value (.flt .double) ==
  ["ulong pre_dec_value_double(ulong a) { double x = double_of_bits(a); double now = --x; return bits_of_double(now); }"]

end CmVerify.Items.Cm.Op10
