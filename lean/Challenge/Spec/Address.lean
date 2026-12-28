import CmVerify.Spec.Address

/-!
# `CmVerify.Spec.Address` の定理の命題

`lean/CmVerify/Spec/Address.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Address

theorem load_eq_read.stmt (m : Memory α) (p x : Nat) (hp : m[p]? = some (.ref x)) (hx : x < m.length) :
    step m (.load p 1) = step m (.read x) := sorry

theorem store_eq_write.stmt (m : Memory α) (p x : Nat) (v : α) (hp : m[p]? = some (.ref x)) (hx : x < m.length) :
    step m (.store p 1 v) = step m (.write x v) := sorry

theorem write_other.stmt (m m' : Memory α) (x y : Nat) (v : α) (s : List (Seen α)) (h : step m (.write x v) = some (m', s)) (hy : x ≠ y) :
    m'[y]? = m[y]? := sorry

end CmVerify.Spec.Address
