import CmVerify.Spec.Method

/-!
# `CmVerify.Spec.Method` の定理の命題

`lean/CmVerify/Spec/Method.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Method

theorem call_value.stmt [BEq σ] (t : Receiver) (h : passing t = some .value) (m : Method σ α β) (r : σ) (a : α) :
    (call t m r a).2 = some r := sorry

theorem call_record.stmt [BEq σ] (m : Method σ α β) (r : σ) (a : α) : (call .record m r a).2 = some (m r a).2 := sorry

theorem call_return.stmt [BEq σ] (t u : Receiver) (m : Method σ α β) (r : σ) (a : α) : (call t m r a).1 = (call u m r a).1 := sorry

theorem fill_all.stmt (ps : List (Option α)) (as : List α) (h : ps.length = as.length) : fill ps as = some as := sorry

end CmVerify.Spec.Method
