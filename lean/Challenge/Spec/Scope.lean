import CmVerify.Spec.Scope

/-!
# `CmVerify.Spec.Scope` の定理の命題

`lean/CmVerify/Spec/Scope.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Scope

theorem resolve_top.stmt (t : Table α) (name : Path) : resolve t [] name = t.lookup name := sorry

theorem resolve_here.stmt (t u : Table α) (at' name : Path) (d : α) (h : t.lookup (at' ++ name) = some d) : resolve (t ++ u) at' name = some d := sorry

theorem resolve_full.stmt (t : Table α) (at' name : Path) (h : ∀ s ∈ scopes at', s ≠ [] → t.lookup (s ++ name) = none) :
    resolve t at' name = t.lookup name := sorry

theorem number_nested.stmt (next : Int) (xs ys : List EnumItem) (decl : String) : number next (xs ++ .nested decl :: ys) = number next (xs ++ ys) := sorry

end CmVerify.Spec.Scope
