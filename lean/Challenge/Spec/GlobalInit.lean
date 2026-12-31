import CmVerify.Spec.GlobalInit

/-!
# `CmVerify.Spec.GlobalInit` の定理の命題

`lean/CmVerify/Spec/GlobalInit.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.GlobalInit

theorem ready_fixed.stmt {α : Type} (zero : Vals α) {gs : List (Init α)} {k : Nat} {v : α} (h : gs[k]? = some (.fixed v)) : ready zero gs k = v := sorry

theorem ready_run.stmt {α : Type} (zero : Vals α) {gs : List (Init α)} {k : Nat} {f : Vals α → Vals α × α} (h : gs[k]? = some (.run f)) :
    ready zero gs k = zero k := sorry

theorem evalFrom_append.stmt {α : Type} (i : Nat) (xs ys : List (Init α)) (r : Run α) :
    evalFrom i (xs ++ ys) r = evalFrom (i + xs.length) ys (evalFrom i xs r) := sorry

theorem evalFrom_done.stmt {α : Type} (i : Nat) (gs : List (Init α)) (r : Run α) : (evalFrom i gs r).done = r.done ++ runs i gs := sorry

theorem atEntry_done.stmt {α : Type} (zero : Vals α) (gs : List (Init α)) : (atEntry zero gs).done = runs 0 gs := sorry

theorem runs_ge.stmt {α : Type} (i : Nat) (gs : List (Init α)) : ∀ k ∈ runs i gs, i ≤ k := sorry

theorem runs_increasing.stmt {α : Type} (i : Nat) (gs : List (Init α)) : (runs i gs).Pairwise (· < ·) := sorry

theorem atEntry_last.stmt {α : Type} (zero : Vals α) (gs : List (Init α)) (f : Vals α → Vals α × α) :
    (atEntry zero (gs ++ [.run f])).vals gs.length = (f (evalFrom 0 gs { vals := ready zero (gs ++ [.run f]), done := [] }).vals).2 := sorry

theorem evalFrom_fixed.stmt {α : Type} (i : Nat) (vs : List α) (r : Run α) : evalFrom i (vs.map .fixed) r = r := sorry

theorem written_fixed.stmt {α : Type} (zero : Vals α) (f : Vals α → Vals α × α) (v : α) :
    (atEntry zero [.run f, .fixed v]).vals 1 = (f (ready zero [.run f, .fixed v])).1 1 := sorry

theorem written_run.stmt {α : Type} (zero : Vals α) (f g : Vals α → Vals α × α) :
    (atEntry zero [.run f, .run g]).vals 1 = (g (atEntry zero [.run f, .fixed (zero 1)]).vals).2 := sorry

end CmVerify.Spec.GlobalInit
