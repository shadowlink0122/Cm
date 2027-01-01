import CmVerify.Spec.GenericStruct

/-!
# `CmVerify.Spec.GenericStruct` の定理の命題

`lean/CmVerify/Spec/GenericStruct.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.GenericStruct

open CmVerify.Spec.Generic (Ty)
namespace Obj

variable {α : Type}
theorem get_set_same.stmt (o : Obj α) (n : String) (v : α) (h : (o.get n).isSome) : (o.set n v).get n = some v := sorry

theorem get_set_other.stmt (o : Obj α) (n m : String) (v : α) (h : m ≠ n) : (o.set n v).get m = o.get m := sorry

end Obj

theorem expand_app.stmt (as : Aliases) (n : String) (a : Ty) : expand as (.app n a) = .app n (expand as a) := sorry

theorem same_app.stmt (as : Aliases) (n : String) (a b : Ty) (h : same as a b = true) : same as (.app n a) (.app n b) = true := sorry

end CmVerify.Spec.GenericStruct
