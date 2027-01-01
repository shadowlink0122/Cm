import CmVerify.Gen.Program

/-!
# CM-OP-02: 整数の `/`、`%`

演算の表（`CmVerify/Gen/Case.lean`）のうち、この項目に当たる演算を検証する。
意味論は `CmVerify/Spec/Int.lean` にある。
-/

namespace CmVerify.Items.Cm.Op02

/-- 件数の下限は、関数20個の証明と実行、ゼロ除算の実行20件の数である -/
def item : Item := Gen.opItem "CM-OP-02" 60

end CmVerify.Items.Cm.Op02
