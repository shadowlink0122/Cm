import CmVerify.Spec.Int
import CmVerify.Spec.Float

/-!
# 整数と浮動小数の間の変換と、浮動小数どうしの変換の意味論

`as` と、代入の文脈に挿入される数値の変換のうち、浮動小数が関わるものの結果を書く。
変換元の型、変換先の型、値を渡すと、結果が決まる。

- 整数から浮動小数（`castFromInt`）
- 浮動小数から整数（`castToInt`）
- 浮動小数どうし（`castFloat`）

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.2節: `double += int` はsitofp、`int += double` はfptosi切り詰めである
- `docs/design/CANONICAL_SPEC.md` の10.3節: `int` から `float` と `double`、`float` から `double` は値を保つ拡大で、`double` から `float`、`double` と `float` から `int` は情報を失いうる縮小である。浮動小数が絡む変換には、sitofp、fptrunc、fptosiに相当する変換が入る
- `docs/design/CANONICAL_SPEC.md` の10.19節: 定数だけで決まるグローバル変数の初期化子の中の `as` は、実行時に変換した場合と同じ値になる（コンパイル時に計算する場合も、ここに書く値になる）
- `docs/tutorials/ja/basics/variables.md`: `float` はIEEE 754単精度、`double` はIEEE 754倍精度、`ufloat` と `udouble` は非負の単精度と倍精度である。`pi as int` は `3` になる
- `docs/tutorials/ja/compiler/sv/types.md`: 浮動小数から整数への縮小の変換は、ゼロの方向への切り捨てである

仕様に規則が無い次の動作は、値を規定しない。

- 浮動小数から整数への変換で、NaN、無限大、小数部を切り捨てた値が変換先の型の範囲に収まらない値（`docs/design/v0.18.0/lean-backend-verification.md` の「先に決める仕様」）
- `ufloat` と `udouble` へ、負の値を変換した結果（`docs/tutorials/ja/basics/variables.md` は、実行時に負になる値を検査しないと書くだけで、値を定めていない）
- `ufloat` と `udouble` の値が負のときの、その値からの変換
- `char` と浮動小数の間の変換（10.8節は、`char` と整数の間の変換だけを定めている）
- 結果がNaNのときの、符号とペイロード

値を正確に表せないときの丸めは、最も近い値を選び、同じ近さなら仮数が偶数の方を選ぶ。
10.2節と10.3節が名前を挙げているsitofpとfptruncは、既定の丸め方（最も近い値、同じ近さなら偶数）で1回だけ丸める変換であり、IEEE 754 の既定の丸め方とも同じである。
整数は、別の形式を経由せずに、変換先の形式へ直接丸める。
-/

namespace CmVerify.Spec.Float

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
def fmt : FloatTy → Format
  | .float | .ufloat => binary32
  | .double | .udouble => binary64

/-- 負の値を入れない型かどうか -/
def nonNeg : FloatTy → Bool
  | .ufloat | .udouble => true
  | .float | .double => false

/-- 全ての浮動小数の型 -/
def all : List FloatTy := [.float, .double, .ufloat, .udouble]

end FloatTy

/-- 負の値かどうか（符号のビットが立った、NaNでない値。負のゼロも含める） -/
def isNegative (f : Format) (bits : Nat) : Bool := isNeg f bits && !isNaN f bits

/--
整数の値を、形式 `f` へ丸めたビット列。
正確に表せない値は、最も近い値（同じ近さなら仮数が偶数の方）へ、1回で丸める。
`0` は正のゼロになる。
-/
def ofInt (f : Format) (v : Int) : Nat := ofRat f v 1 false

/--
小数部を切り捨てた整数（ゼロの方向へ切り捨てる）。
NaNと無限大は `none` にする。
-/
def truncate (f : Format) (bits : Nat) : Option Int :=
  match decode f bits with
  | .fin s m e =>
    let (p, d) := toRat s m e
    some (p.tdiv (d : Int))
  | _ => none

/--
倍精度のビット列を、単精度へ丸めたビット列にする。

- 最も近い値（同じ近さなら仮数が偶数の方）へ丸める
- 単精度の最大の有限の値を超えて丸められる値は、同じ符号の無限大になる
- 単精度の最小の非正規化数より小さい側へ丸められる値は、同じ符号のゼロになる
- NaNは代表のビット列にする
-/
def narrow (bits : Nat) : Nat :=
  match decode binary64 bits with
  | .nan => nanBits binary32
  | .inf s => infBits binary32 s
  | .fin s m e =>
    let (p, d) := toRat s m e
    ofRat binary32 p d s

/--
整数から浮動小数への変換。
`v` は、変換元の型 `src` の値である。

- 値を変換先の形式へ丸める（10.2節と10.3節のsitofp。符号なしの型の値は、符号なしの値として変換する）
- 変換先が `ufloat` か `udouble` で、値が負のときは、規定しない
- 変換元が `char` のときは、規定しない
-/
def castFromInt (src : IntTy) (dst : FloatTy) (v : Int) : Res Nat :=
  { panic := false
    unspec := src == .char || (dst.nonNeg && v < 0)
    val := ofInt dst.fmt v }

/--
浮動小数から整数への変換。
`bits` は、変換元の型 `src` の値のビット列である。

- 小数部を切り捨てる（10.2節のfptosi切り詰め）
- 切り捨てた値が変換先の型の範囲に収まれば、その値になる（`-0.5` を符号なしの型へ変換すると `0` になる）
- NaN、無限大、切り捨てた値が範囲に収まらない値は、規定しない
- 変換元が `ufloat` か `udouble` で、値が負のときは、規定しない
- 変換先が `char` のときは、規定しない
-/
def castToInt (src : FloatTy) (dst : IntTy) (bits : Nat) : Res Int :=
  match truncate src.fmt bits with
  | some v =>
    { panic := false
      unspec := dst == .char || (src.nonNeg && isNegative src.fmt bits) || v < dst.minVal || v > dst.maxVal
      val := v }
  | none => { panic := false, unspec := true, val := 0 }

/--
浮動小数どうしの変換。
`bits` は、変換元の型 `src` の値のビット列で、結果は変換先の型 `dst` の形式のビット列である。

- 単精度から倍精度へは、値を変えない（10.3節の拡大）
- 倍精度から単精度へは、丸める（10.3節のfptrunc）
- 形式が同じ組（`float` と `ufloat`、`double` と `udouble`）は、ビット列を変えない
- 変換元か変換先が `ufloat` か `udouble` で、値が負のときは、規定しない
- NaNの結果はNaNで、符号とペイロードは規定しない
-/
def castFloat (src dst : FloatTy) (bits : Nat) : Res Nat :=
  { panic := false
    unspec := (src.nonNeg || dst.nonNeg) && isNegative src.fmt bits
    val :=
      if src.fmt.width < dst.fmt.width then widen bits
      else if src.fmt.width > dst.fmt.width then narrow bits
      else bits }

end CmVerify.Spec.Float
