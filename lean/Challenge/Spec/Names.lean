import CmVerify.Spec.Names

/-!
# `CmVerify.Spec.Names` の定理の命題

`lean/CmVerify/Spec/Names.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Names

theorem call_rename.stmt (f : α → β) (a b : String) (x : α) :
    call [⟨a, f⟩] a x = call [⟨b, f⟩] b x := sorry

theorem call_skip.stmt (g : Fn α β) (fns : List (Fn α β)) (name : String) (x : α)
    (h : (g.name == name) = false) : call (g :: fns) name x = call fns name x := sorry

end CmVerify.Spec.Names
