import CmVerify.Spec.Generic

/-!
# `CmVerify.Spec.Generic` の定理の命題

`lean/CmVerify/Spec/Generic.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Generic

theorem find_snoc.stmt (bs : List Bound) (b : Bound) (q : String) :
    find (bs ++ [b]) q = (find bs q).or (if b.param == q then some b else none) := sorry

theorem unify_keeps.stmt {arg : Nat} {inner : Bool} {p t : Ty} {bs bs' : List Bound} (h : unify arg inner p t bs = .ok bs')
    {q : String} {b : Bound} (hb : find bs q = some b) : find bs' q = some b := sorry

theorem unify_sound.stmt {arg : Nat} {inner : Bool} {p t : Ty} {bs bs' env : List Bound} (hi : inner = true) (h : unify arg inner p t bs = .ok bs')
    (hs : ∀ q b, find bs' q = some b → find env q = some b) : p.subst (envOf env) = t := sorry

theorem unify_subst.stmt {arg : Nat} {p t : Ty} {bs bs' : List Bound} (h : unify arg true p t bs = .ok bs') : p.subst (envOf bs') = t := sorry

end CmVerify.Spec.Generic
