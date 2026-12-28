import CmVerify.Spec.GenericNest

/-!
# `CmVerify.Spec.GenericNest` の定理の命題

`lean/CmVerify/Spec/GenericNest.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.GenericNest

open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericStruct (Template)
theorem env_map.stmt (t : Template) (args : List Ty) (g : String → Option Ty) (n : String) :
    t.env (args.map (·.subst g)) n = (t.env args n).map (·.subst g) := sorry

theorem subst_subst.stmt (t : Ty) (f g : String → Option Ty) (h : ∀ p ∈ t.params, (f p).isSome) :
    (t.subst f).subst g = t.subst (fun p => (f p).map (·.subst g)) := sorry

theorem fieldsWith_subst.stmt (t : Template) (args : List Ty) (g : String → Option Ty)
    (h : ∀ f ∈ t.fields, ∀ p ∈ f.2.params, (t.env args p).isSome) :
    (t.fieldsWith args).map (fun f => (f.1, f.2.subst g)) = t.fieldsWith (args.map (·.subst g)) := sorry

theorem strip_append.stmt (p q : Path) : strip p (p ++ q) = some q := sorry

theorem strip_disjoint.stmt {p q k r : Path} (h : strip p q = none) (h' : strip q p = none) (hk : strip q k = some r) : strip p k = none := sorry

theorem inner_under.stmt {α : Type} (p : Path) (w : Nest α) : (Nest.under p w).inner p = w := sorry

theorem inner_other.stmt {α : Type} (a b : String) (w : Nest α) (h : a ≠ b) : (Nest.under [a] w).inner [b] = [] := sorry

theorem inner_write_other.stmt {α : Type} (o w : Nest α) (p q : Path) (h : strip p q = none) (h' : strip q p = none) : (o.write p w).inner q = o.inner q := sorry

theorem inner_write_same.stmt {α : Type} (o w : Nest α) (p : Path) (hk : (o.inner p).map (·.1) = w.map (·.1)) (hn : (w.map (·.1)).Nodup) :
    (o.write p w).inner p = w := sorry

end CmVerify.Spec.GenericNest
