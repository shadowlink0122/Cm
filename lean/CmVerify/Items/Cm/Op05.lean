import CmVerify.Gen.Program

/-!
# CM-OP-05: 整数、`bool`、`char` の比較6種

演算の表（`CmVerify/Gen/Case.lean`）のうち、この項目に当たる演算を検証する。
意味論は `CmVerify/Spec/Int.lean` にある。
-/

namespace CmVerify.Items.Cm.Op05

/-- 件数の下限は、関数56個の証明と実行の数である -/
def item : Item := Gen.opItem "CM-OP-05" 112

end CmVerify.Items.Cm.Op05
