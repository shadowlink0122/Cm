import CmVerify.Spec.Memory

/-!
# `CmVerify.Spec.Memory` の定理の命題

`lean/CmVerify/Spec/Memory.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Memory

theorem growth_linear.stmt (start fixed per small large : Int) :
    growth start (start + fixed + per * small) (start + fixed + per * small + fixed + per * large) = per * (large - small) := sorry

theorem verdict_ok.stmt (start fixed small large : Nat) (h : small < large) :
    verdictOf start fixed 0 small large = "ok" := sorry

theorem verdict_grow.stmt (start fixed per small large : Nat) (h : small < large) (hp : minRegion ≤ per) :
    verdictOf start fixed per small large = "grow" := sorry

end CmVerify.Spec.Memory
