import CmVerify.Spec.Format

/-!
# `CmVerify.Spec.Format` の定理の命題

`lean/CmVerify/Spec/Format.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Format

theorem value_digits.stmt (b n : Nat) : value b (digits b n) = n := sorry

theorem digits_lt.stmt (b n : Nat) (hb : 2 ≤ b) : ∀ d ∈ digits b n, d < b := sorry

theorem len_append.stmt (a b : String) : Text.len (a ++ b) = Text.len a + Text.len b := sorry

theorem len_fillOf.stmt (c : Char) (n : Nat) : Text.len (fillOf c n) = n := sorry

theorem len_pad.stmt (s : Spec) (numeric : Bool) (sign body : String) :
    Text.len (pad s numeric sign body) = max s.width (Text.len sign + Text.len body) := sorry

theorem nearest_close.stmt (num den : Nat) (h : 0 < den) :
    2 * num ≤ 2 * (nearest num den * den) + den ∧ 2 * (nearest num den * den) ≤ 2 * num + den := sorry

end CmVerify.Spec.Format
