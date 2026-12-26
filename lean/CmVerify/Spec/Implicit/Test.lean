import CmVerify.Spec.Implicit

/-!
# 数値の暗黙の変換の意味論の確認

`CmVerify/Spec/Implicit.lean` の定義が、根拠にした文書の例と同じ結果になることを確かめる。
-/

namespace CmVerify.Spec.Implicit.Test

open CmVerify.Spec
open CmVerify.Spec.Float

-- 10.3節の分類表の「拡大」の例: `int→long`、`short→int`、`uint→long`、`int→float/double`、`float→double`
#guard classify (.int .int) (.int .long) == some .widen
#guard classify (.int .short) (.int .int) == some .widen
#guard classify (.int .uint) (.int .long) == some .widen
#guard classify (.int .int) (.flt .float) == some .widen
#guard classify (.int .int) (.flt .double) == some .widen
#guard classify (.flt .float) (.flt .double) == some .widen

-- 「縮小」の例: `long→int`、`int→short`、`double→float`、`double/float→int`
#guard classify (.int .long) (.int .int) == some .narrow
#guard classify (.int .int) (.int .short) == some .narrow
#guard classify (.flt .double) (.flt .float) == some .narrow
#guard classify (.flt .double) (.int .int) == some .narrow
#guard classify (.flt .float) (.int .int) == some .narrow

-- 「符号解釈の変化」の例: `int→uint`、`int→ulong`
#guard classify (.int .int) (.int .uint) == some .signChange
#guard classify (.int .int) (.int .ulong) == some .signChange

-- 「符号なし→符号付き整数」の例: `uint→int`（`usize→int` は、幅が狭くなる組なので、`ulong→int` で確かめる）
#guard classify (.int .uint) (.int .int) == some .toSigned
#guard classify (.int .ulong) (.int .int) == some .toSigned

-- 「意味変化」の例: `int↔char`、`int↔bool`、`数値↔string`
#guard classify (.int .int) (.int .char) == some .meaning
#guard classify (.int .char) (.int .int) == some .meaning
#guard classify (.int .int) .bool == some .meaning
#guard classify .bool (.int .int) == some .meaning
#guard classify (.int .int) .string == some .meaning
#guard classify .string (.int .int) == some .meaning
#guard classify (.flt .double) .string == some .meaning
#guard classify .string (.flt .double) == some .meaning

-- 意味変化の組だけが、`as` を書かないと受理されない
#guard accepts (.int .int) (.int .long)
#guard accepts (.int .long) (.int .int)
#guard accepts (.int .int) (.int .uint)
#guard accepts (.int .uint) (.int .int)
#guard accepts (.flt .double) (.int .int)
#guard !accepts (.int .int) (.int .char)
#guard !accepts (.int .char) (.int .int)
#guard !accepts (.int .int) .bool
#guard !accepts .bool (.int .int)
#guard !accepts (.int .int) .string

-- 表に例の無い組の分け方（定義で決めた点）
#guard classify (.int .int) (.int .utiny) == some .narrow
#guard classify (.int .tiny) (.int .ushort) == some .signChange
#guard classify (.int .utiny) (.int .int) == some .widen
#guard classify (.int .uint) (.int .short) == some .toSigned
#guard classify (.int .utiny) (.int .tiny) == some .toSigned
#guard classify (.int .long) (.flt .float) == some .widen
#guard classify (.int .ulong) (.flt .double) == some .widen
#guard classify (.flt .float) (.int .ulong) == some .narrow
#guard classify (.flt .float) (.flt .ufloat) == some .same
#guard classify (.flt .udouble) (.flt .double) == some .same
#guard classify (.flt .ufloat) (.flt .double) == some .widen
#guard classify (.flt .float) (.flt .udouble) == some .widen
#guard classify (.flt .udouble) (.flt .float) == some .narrow
#guard classify (.flt .double) (.flt .ufloat) == some .narrow
#guard classify (.flt .double) .bool == some .meaning
#guard classify (.flt .double) (.int .char) == some .meaning
#guard classify (.int .long) (.int .char) == some .meaning

-- 同じ型は、変換しない
#guard classify (.int .int) (.int .int) == some .same
#guard classify (.flt .double) (.flt .double) == some .same
#guard classify .bool .bool == some .same

-- 表に行が無い組は、分類しない
#guard classify (.int .char) .bool == none
#guard classify .bool (.int .char) == none
#guard classify (.int .char) .string == none
#guard classify .bool .string == none
#guard !accepts .bool .string

-- 数値の型の全ての組（12 × 12）が受理される
#guard
  let tys := IntTy.arith.map Ty.int ++ FloatTy.all.map Ty.flt
  tys.all fun s => tys.all fun d => accepts s d

-- 数値の型と `char`、`bool`、`string` の間は、どの向きも受理されない
#guard
  let nums := IntTy.arith.map Ty.int ++ FloatTy.all.map Ty.flt
  let others := [Ty.int .char, Ty.bool, Ty.string]
  nums.all fun n => others.all fun o => !accepts n o && !accepts o n

-- 整数どうしの変換の後の値は、2の補数で切り詰めるか拡張した値である（10.3節）
-- 拡大は値を保存する（チュートリアルの `int i = 10; long l = i;`）
#guard (intToInt .int .long 10).val == 10
#guard (intToInt .int .long (-3)).val == -3
#guard (intToInt .short .int (-32768)).val == -32768
#guard (intToInt .uint .long 4000000000).val == 4000000000
#guard (intToInt .utiny .int 200).val == 200
-- 縮小は下位のビットを残す
#guard (intToInt .long .int 5000000000).val == 705032704
#guard (intToInt .int .short 70000).val == 4464
#guard (intToInt .long .short 5000000000).val == -3584
#guard (intToInt .int .utiny (-3)).val == 253
#guard (intToInt .int .utiny 300).val == 44
-- 符号解釈の変化と、符号なしから符号付きは、ビット列を読み替える
#guard (intToInt .int .uint (-1)).val == 4294967295
#guard (intToInt .int .ulong (-3)).val == 18446744073709551613
#guard (intToInt .uint .int 4294967295).val == -1
#guard (intToInt .uint .int 4000000000).val == -294967296
#guard (intToInt .ulong .long 18446744073709551615).val == -1
-- 同じ型は値を変えない
#guard (intToInt .int .int (-2147483648)).val == -2147483648
-- 整数どうしの変換は、値を規定しない場合が無い
#guard IntTy.arith.all fun s => IntTy.arith.all fun d => !(intToInt s d s.minVal).unspec && !(intToInt s d s.maxVal).unspec

-- 変換の後のビット列は、`as` のビット列と同じである
#guard intBits true 64 (0xFFFFFFFD#32) == 0xFFFFFFFFFFFFFFFD#64
#guard intBits false 64 (0xFFFFFFFD#32) == 0x00000000FFFFFFFD#64
#guard intBits true 16 (0x000000012A05F200#64) == 0xF200#16
#guard intBits true 32 (0x80000000#32) == CmVerify.Spec.Int.cast true 32 (0x80000000#32)

-- 値とビット列の対応
#guard bitsOf .int (-3) == 0xFFFFFFFD#32
#guard bitsOf .utiny 253 == 0xFD#8
#guard valueOf .int (0xFFFFFFFD#32) == -3
#guard valueOf .uint (0xFFFFFFFD#32) == 4294967293

-- 整数から浮動小数（チュートリアルの `int i = 10; double d = i;`）
#guard (intToFloat .int .double 10).val == 0x4024000000000000
#guard (intToFloat .int .double (-3)).val == 0xC008000000000000
-- `float` で表せない整数は、最も近い値へ丸める
#guard (intToFloat .int .float 16777217).val == 0x4B800000
#guard (intToFloat .long .float 16777217).val == 0x4B800000
-- 符号なしの型の値は、符号なしの値として変換する
#guard (intToFloat .uint .double 4000000000).val == 0x41EDCD6500000000
#guard (intToFloat .ulong .double 18446744073709551615).val == 0x43F0000000000000
-- 負の値を `ufloat` と `udouble` へ変換した結果は、規定しない
#guard (intToFloat .int .udouble (-3)).unspec
#guard !(intToFloat .int .udouble 3).unspec

-- 浮動小数から整数は、小数部を切り捨てる（チュートリアルの `pi as int` は `3`）
#guard (floatToInt .double .int 0x400921F9F01B866E).val == 3
#guard (floatToInt .double .int 0xC006000000000000).val == -2
#guard (floatToInt .float .long 0xC0300000).val == -2
#guard !(floatToInt .double .int 0xC006000000000000).unspec
-- 範囲に収まらない値、NaN、無限大は、規定しない
#guard (floatToInt .double .int 0x41E0000000000000).unspec
#guard (floatToInt .double .int 0x7FF8000000000000).unspec
#guard (floatToInt .double .int 0x7FF0000000000000).unspec
#guard (floatToInt .double .uint 0xBFF0000000000000).unspec
-- `-0.5` を符号なしの型へ変換すると、切り捨てた `0` になる
#guard (floatToInt .double .uint 0xBFE0000000000000).val == 0
#guard !(floatToInt .double .uint 0xBFE0000000000000).unspec

-- 浮動小数どうし（`float` から `double` は値を保存し、`double` から `float` は丸める）
#guard (floatToFloat .float .double 0x3DCCCCCD).val == 0x3FB99999A0000000
#guard (floatToFloat .double .float 0x3FB999999999999A).val == 0x3DCCCCCD
#guard (floatToFloat .double .float 0x4170000010000000).val == 0x4B800000
-- 形式が同じ組は、ビット列を変えない
#guard (floatToFloat .float .ufloat 0x40200000).val == 0x40200000
#guard (floatToFloat .udouble .double 0x4004000000000000).val == 0x4004000000000000
-- 負の値を `ufloat` と `udouble` として扱った結果は、規定しない
#guard (floatToFloat .float .ufloat 0xC0200000).unspec
#guard (floatToFloat .float .udouble 0xC0200000).unspec
#guard !(floatToFloat .float .udouble 0x40200000).unspec

-- 値enumは `int` として扱う（10.16節）
#guard enumSource == .int

end CmVerify.Spec.Implicit.Test
