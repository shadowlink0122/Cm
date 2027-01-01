import CmVerify.Items.Cm.Conv02.Cases
import CmVerify.Spec.Float.Cast.Test

/-!
# CM-CONV-02 整数と浮動小数の間の `as`

整数と浮動小数の間の `as` と、浮動小数どうしの `as` を、実行の照合で確かめる。
意味論は `CmVerify/Spec/Float/Cast.lean` にあり、`docs/design/CANONICAL_SPEC.md` の10.2節、10.3節、10.19節と、チュートリアルの型の表から書き起こしている。

- 型の組
  - 整数（`tiny` から `ulong` までの8つの型と、`isize`、`usize`）から浮動小数（`float`、`double`、`ufloat`、`udouble`）へ
  - 浮動小数から整数へ
  - 型の違う浮動小数どうし
- 変換を通す経路（`CmVerify/Items/Cm/Conv02/Cases.lean`）
  - 実行時に変換する経路（値の配列をループで回す）
  - 定数を変換する経路（定数の実引数、リテラル、ローカル変数の初期化、ローカル変数、ローカルの定数、グローバルの定数、グローバル変数の初期化子）
- 続けて変換する式（`(a as float) as int` など）も、同じ経路で確かめる
- 浮動小数の値は、ビット列で受け渡す（`CM-OP-08` と同じ）
- 値を規定しない変換（範囲外の値、NaN、無限大、負の値から `ufloat` と `udouble` へ）は、出力の形だけを確かめる
- 浮動小数のIRは証明の仕組みが扱えないので、証明の対象にしない

検査は、変換元の型ごとに1つのプログラムにまとめる。
-/

namespace CmVerify.Items.Cm.Conv02

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- 変換元か変換先になる型（整数10と浮動小数4つ） -/
def numTypes : List NumTy := (IntTy.arith ++ IntTy.sized).map NumTy.int ++ FloatTy.all.map NumTy.flt

/-- 整数と浮動小数の間の変換の対象になる型の組かどうか（整数どうしと、同じ型どうしは対象にしない） -/
def inScope (a b : NumTy) : Bool :=
  match a, b with
  | .int _, .int _ => false
  | _, _ => a != b

/-- 1回だけ変換する並びの全て -/
def singles : List Route :=
  numTypes.flatMap fun a => (numTypes.filter (inScope a)).map fun b => { src := a, steps := [b] }

/--
続けて変換する並び。

- `double` を `float` へ丸めてから、`int`、`long`、`double` へ変換する（まとめて1回で変換すると、結果が変わる）
- `long` を `float` へ丸めてから `double` へ変換する（1回だけ丸める）
- `long` を `double` へ丸めてから `float` へ変換する（2回丸める）
- `int` を `float` へ丸めてから `int` へ戻す
-/
def chains : List Route := [
  { src := .flt .double, steps := [.flt .float, .int .int] },
  { src := .flt .double, steps := [.flt .float, .int .long] },
  { src := .flt .double, steps := [.flt .float, .flt .double] },
  { src := .int .long, steps := [.flt .float, .flt .double] },
  { src := .int .long, steps := [.flt .double, .flt .float] },
  { src := .int .int, steps := [.flt .float, .int .int] } ]

/-- 変換元の型ごとのまとまりと、続けて変換する式のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (numTypes.map fun s =>
    ({ name := s.name, cases := (singles.filter (·.src == s)).flatMap (routeCases · level seed) } : Batch)) ++
  [{ name := "chain", cases := chains.flatMap (routeCases · level seed) }]

/--
件数の下限は、次の合計である。

- 1回だけ変換する並び92組（整数から浮動小数へ40組、浮動小数から整数へ40組、浮動小数どうし12組） × 経路8種
- 倍精度を経由すると結果が変わる値の検査: 64ビットの整数4つから `float` と `ufloat` への8組 × 定数を変換する経路7種
- 続けて変換する並び6組 × 経路8種
-/
def item : Item :=
  { id := "CM-CONV-02"
    minCases := 840
    exec := batches }

end CmVerify.Items.Cm.Conv02
