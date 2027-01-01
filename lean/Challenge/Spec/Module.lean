import CmVerify.Spec.Module

/-!
# `CmVerify.Spec.Module` の定理の命題

`lean/CmVerify/Spec/Module.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Module

theorem visible_subset.stmt (form : Form) (path : String) (names : List String) (p : String × String) (h : p ∈ visible form path names) : p.2 ∈ names := sorry

theorem chosen_at_most.stmt (items : List (String × String)) (path : String) (names : List String) :
    (visible (.chosen items) path names).length ≤ items.length := sorry

theorem resolve_mem.stmt (files : List File) (u : File) (name : String) (c : Target) (h : resolve files u name = some c) : c ∈ candidates files u name := sorry

theorem resolve_exported.stmt (files : List File) (u : File) (name : String) (c : Target) (h : resolve files u name = some c) (other : c.1 ≠ u.path) :
    ∃ v ∈ files, v.path = c.1 ∧ c.2 ∈ v.exports := sorry

end CmVerify.Spec.Module
