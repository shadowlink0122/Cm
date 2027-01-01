import CmVerify.Spec.Macro

/-!
# `CmVerify.Spec.Macro` の定理の命題

`lean/CmVerify/Spec/Macro.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.Macro

open CmVerify.Spec.Constant

theorem eval_inner.stmt (env : Env) (n : String) (v : Val) : eval ((n, v) :: env) (.ref n) = .val v := sorry

theorem eval_unused.stmt (env : Env) (n : String) (v : Val) (e : Expr) (h : n ∉ names e) : eval ((n, v) :: env) e = eval env e := sorry

theorem eval_replace.stmt (env : Env) (n : String) (v : Val) (e body : Expr) (h : eval env e = .val v) :
    eval env (replace n e body) = eval ((n, v) :: env) body := sorry

theorem call_replace.stmt (globals : Env) (p : String) (t result : Ty) (e body : Expr) (v : Val) (h : eval globals e = .val v) (hs : store t v = .val v) :
    call globals ⟨[(p, t)], result, body⟩ [v] = (eval globals (replace p e body)).bind (store result) := sorry

end CmVerify.Spec.Macro
