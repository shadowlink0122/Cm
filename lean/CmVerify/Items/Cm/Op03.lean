import CmVerify.Gen.Program

/-!
# CM-OP-03: ビット演算 `&`、`|`、`^`、`~`

演算の表（`CmVerify/Gen/Case.lean`）のうち、この項目に当たる演算を検証する。
意味論は `CmVerify/Spec/Int.lean` にある。
-/

namespace CmVerify.Items.Cm.Op03

/-- 件数の下限は、関数32個の証明と実行の数である -/
def item : Item := Gen.opItem "CM-OP-03" 64

end CmVerify.Items.Cm.Op03
