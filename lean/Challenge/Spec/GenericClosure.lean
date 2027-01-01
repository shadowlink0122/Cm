import CmVerify.Spec.GenericClosure

/-!
# `CmVerify.Spec.GenericClosure` の定理の命題

`lean/CmVerify/Spec/GenericClosure.lean` で証明した定理が、ここに書いた命題と同じであることを、`lake comparator` が確かめる（証明は書かない）。
-/

namespace CmVerify.Spec.GenericClosure

theorem Env.related.put.stmt {h : α → β} {e : Env α} {e' : Env β} (r : e.related h e') (x : String) (v : α) : (e.put x v).related h (e'.put x (h v)) := sorry

theorem Env.related.define.stmt {h : α → β} {e : Env α} {e' : Env β} (r : e.related h e') (f : String) {a : Fn α} {b : Fn β} (hf : a.related h b) :
    (e.define f a).related h (e'.define f b) := sorry

theorem Env.related.enter.stmt {h : α → β} (ps : List String) : ∀ (vs : List α) {e : Env α} {e' : Env β}, e.related h e' → agree h (e.enter ps vs) (e'.enter ps (vs.map h)) := sorry

theorem eval_map.stmt (h : α → β) (fuel : Nat) :
    (∀ (e : Env α) (e' : Env β) (t : Term), e.related h e' → eval fuel e' t = (eval fuel e t).map h) ∧
    (∀ (e : Env α) (e' : Env β) (f : String) (args : List α), e.related h e' → apply fuel e' f (args.map h) = (apply fuel e f args).map h) ∧
    (∀ (e : Env α) (e' : Env β) (ss : List Stmt), e.related h e' → agree h (exec fuel e ss) (exec fuel e' ss)) := sorry

theorem run_map.stmt (h : α → β) (fuel : Nat) (e : Env α) (e' : Env β) (body : List Stmt) (result : Term) (r : e.related h e') :
    run fuel e' body result = (run fuel e body result).map h := sorry

end CmVerify.Spec.GenericClosure
