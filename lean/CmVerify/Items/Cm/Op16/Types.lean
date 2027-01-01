import CmVerify.Gen.Constant

/-!
# CM-OP-16 で使う、式の書き方と期待する行

書き方は、`CmVerify/Gen/Constant.lean` にある。
-/

namespace CmVerify.Items.Cm.Op16

export CmVerify.Gen.Constant (intText decimalText floatText dyadic bitsTy leafTy leafStem namedLeaf leafDecl litLeaf render isLeaf renderTop leavesAll leaves paramLeaf shown printOf helpers valText acceptTy lineOf Entry Group groupOf n)

end CmVerify.Items.Cm.Op16
