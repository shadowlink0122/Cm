import CmVerify.Gen.Program

/-!
# CM-CONV-01: 整数から整数への `as`

演算の表（`CmVerify/Gen/Case.lean`）のうち、この項目に当たる演算を検証する。
意味論は `CmVerify/Spec/Int.lean` にある。
-/

namespace CmVerify.Items.Cm.Conv01

/-- 件数の下限は、関数56個の証明と実行の数である -/
def item : Item := Gen.opItem "CM-CONV-01" 112

end CmVerify.Items.Cm.Conv01
