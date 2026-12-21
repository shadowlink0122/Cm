import CmVerify.Gen.Program

/-!
# CM-OP-01: 整数の `+`、`-`、`*`

演算の表（`CmVerify/Gen/Case.lean`）のうち、この項目に当たる演算を検証する。
意味論は `CmVerify/Spec/Int.lean` にある。
-/

namespace CmVerify.Items.Cm.Op01

/-- 件数の下限は、関数24個の証明と実行の数である -/
def item : Item := Gen.opItem "CM-OP-01" 48

end CmVerify.Items.Cm.Op01
