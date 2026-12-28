import CmVerify.Spec.Call

/-!
# `CmVerify.Spec.Call` の定理の命題

`lean/CmVerify/Spec/Call.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Call

theorem value_keeps_caller.stmt (arg : α) (body : α → α) : (call .value arg body).caller = arg := sorry

theorem pointer_shares.stmt (arg : α) (body : α → α) :
    (call .pointer arg body).caller = (call .pointer arg body).callee := sorry

end CmVerify.Spec.Call
