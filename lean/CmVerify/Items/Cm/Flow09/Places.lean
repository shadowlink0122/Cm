import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow09.Values

/-!
# CM-FLOW-09 のうち、`?` を書く場所と、途中で復帰するブロック

`int` だけで書けるものは、期待値を `CmVerify/Spec/Flow.lean` の評価器で求める。
同じ関数を、`Option` を返すものと `Result` を返すものの2通りに書く。

- `at_*`: `?` を書く場所（宣言、代入、条件、実引数、添字など）
- `stop_*`: 入れ子のブロックの中の `?` で、関数から抜けるもの
- `chain_*`: 続けて書いた `?` と、関数を何段も通る失敗
-/

namespace CmVerify.Items.Cm.Flow09

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Head Kind Items)

/-! ## 小さい言語で書く検査 -/

/-- 番号を出力し、負の値なら失敗して、他の値はそのまま返す関数（`Result` の失敗の値は、番号と値で決まる） -/
def checkFn (kind : Kind) : Fn :=
  { name := if kind == .option then "find" else "check", params := ["k", "v"], kind, body := [.print "try" "k", when (lt "v" 0) [.fail ((("k" : Expr) * 100) - "v")], back "v"] }

/-- `x` を受け取る関数の本体を、`?` を付けた呼び出しの作り方から組み立てる -/
abbrev Body := (Expr → Expr → Expr) → List Stmt

/-- 同じ本体を、`Option` を返す関数と、`Result` を返す関数にする -/
def both (name : String) (body : Body) (inputs : List Int := [3, -3, 0]) (globals : List (String × Int) := []) : List Prog :=
  [(Kind.option, "option"), (.result, "result")].map fun (kind, kn) =>
    let name := s!"{name}_{kn}"
    let check := checkFn kind
    { name, globals, fns := [say, check, { name, params := ["x"], kind, body := body fun k e => .attempt check.name [k, e] }], entry := name, inputs := inputs.map ([·]) }

/-- 値を出力してから返す -/
def answer (e : Expr) : List Stmt := [.print "end" e, back e]

def atProgs : List Prog :=
  both "at_decl" (fun t => .decl "a" (t 1 "x") :: answer "a") ++ both "at_assign" (fun t => [.decl "a" 9, .set "a" (t 1 "x")] ++ answer "a") ++
  both "at_compound" (fun t => [.decl "a" 9, .update "a" .add (t 1 "x"), .update "a" .sub (t 2 ("x" - 1)), .update "a" .mul (t 3 "a")] ++ answer "a") [3, -3, 0, 1] ++
  both "at_operand" (fun t => [.decl "a" (t 1 "x" + 1), .decl "b" ("a" * t 2 ("x" - 1)), .decl "c" (.bin .mod (t 3 "b") 5)] ++ answer "c") [3, -3, 0, 7] ++
  -- `-` の右側に書く（左側の直後に書く形は、別の検査にする）
  both "at_subtract" (fun t => answer (10 - t 1 "x")) ++ both "at_return" (fun t => [back (t 1 "x")]) ++ both "at_return_failure" (fun t => [.fail (t 1 "x")]) ++
  both "at_statement" (fun t => [.eval (t 1 "x"), .mark "after", back 5]) ++ both "at_print" (fun t => [.print "value" (t 1 "x"), back 5]) ++
  both "at_argument" (fun t => answer (.call "say" [8, t 1 "x"])) ++ both "at_nested" (fun t => answer (t 2 (t 1 "x" - 4))) [7, 3, -3] ++
  both "at_nested_deep" (fun t => answer (t 3 (3 - t 2 (t 1 "x" - 4)))) [5, 8, 3, -3] ++
  -- 条件
  both "at_if" (fun t => [ifElse (gt (t 1 "x") 1) [.mark "yes"] [.mark "no"], back 5]) ++
  both "at_else_if" (fun t => [.branch [(gt "x" 5, [.mark "large"]), (gt (t 1 "x") 1, [.mark "middle"]), (eq (t 2 "x") 0, [.mark "zero"])] (some [.mark "other"]), back 5]) [9, 3, 1, 0, -3] ++
  both "at_and" (fun t => [ifElse (.and (gt "x" 0) (lt (t 1 ("x" - 5)) 2)) [.mark "yes"] [.mark "no"], back 5]) [-1, 3, 6, 9] ++
  both "at_or" (fun t => [ifElse (.or (gt "x" 0) (eq (t 1 ("x" + 3)) 2)) [.mark "yes"] [.mark "no"], back 5]) [1, -1, -2, -5] ++
  both "at_and_left" (fun t => [ifElse (.and (gt (t 1 "x") 1) (gt (.call "say" [2, "x"]) 2)) [.mark "yes"] [.mark "no"], back 5]) [3, 2, 1, -3] ++
  both "at_not" (fun t => [ifElse (.not (gt (t 1 "x") 1)) [.mark "yes"] [.mark "no"], back 5]) ++
  -- 選ばれない側の `?` は評価しない
  both "at_ternary" (fun t => answer (.cond (gt "x" 0) (t 1 ("x" - 2)) (t 2 ("x" + 2)))) [3, 1, -1, -3] ++ both "at_ternary_condition" (fun t => answer (.cond (gt (t 1 "x") 1) 7 8)) ++
  -- ループの、初期化、条件、更新
  both "at_while" (fun t => [.decl "i" 0, .whileLoop (gt (t 1 ("x" - "i")) 1) [.step "i" true, .print "i" "i"], back "i"]) [3, 0, -3] ++
  both "at_while_later" (fun t => [.decl "i" 0, .whileLoop (ne (t 1 ("x" - "i")) 100) [.step "i" true, .print "i" "i"], back "i"]) [2, -1] ++
  both "at_for_first" (fun t => [.decl "r" 0, .forLoop (some ("i", t 1 "x")) (some (lt "i" 5)) (some (.step "i" true)) [.update "r" .add "i"], back "r"]) ++
  both "at_for_condition" (fun t => [.decl "r" 0, .forLoop (some ("i", 0)) (some (lt "i" (t 1 ("x" - "i")))) (some (.step "i" true)) [.update "r" .add 10], back "r"]) [5, 0, -3] ++
  both "at_for_step" (fun t => [.decl "r" 0, .forLoop (some ("i", 0)) (some (lt "i" 6)) (some (.update "i" .add (.bin .mod (t 1 ("x" - "i")) 3 + 1))) [.print "i" "i", .update "r" .add 10], back "r"]) [7, 4, -3] ++
  -- `for-in` の反復の対象
  both "at_forin" (fun t => [.decl "r" 0, .forIn "w" (.upto .made (t 1 "x")) [.update "r" .add ("w" + 1)], back "r"]) ++
  -- 判別式、アームの値、ガード
  both "at_switch" (fun t => [.switchOn (t 1 "x") [([.one 3], [.mark "three"])] (some [.mark "other"]), back 5]) ++
  both "at_match" (fun t => [.matchOn (t 1 "x") [(.pats [.one 3], none, [.mark "three"]), (.bind "v", none, [.print "v" "v"])], back 5]) ++
  both "at_match_guard" (fun t => [.matchOn "x" [(.pats [.range (-9) 3], some (gt (t 1 ("x" - 1)) 1), [.mark "guarded"]), (.bind "v", some (eq (t 2 "v") 1), [.print "v" "v"]), (.any, none, [.mark "rest"])], back 5]) [3, 1, 0, 4, -3] ++
  both "at_select" (fun t => answer (.select (t 1 "x") [(.pats [.one 3], none, 30), (.bind "v", none, "v" + 1)])) ++
  both "at_select_arm" (fun t => answer (.select "x" [(.pats [.one 3], none, t 1 "x"), (.pats [.range (-9) (-1)], none, t 2 "x"), (.any, none, 40)])) [3, -3, 0] ++
  -- グローバル変数への代入は、失敗したときには行わない
  both "at_global" (fun t => [.set "g_kept" 7, .set "g_kept" (t 1 "x"), .update "g_kept" .add 1, back "g_kept"]) (globals := [("g_kept", 0)])

/-- 失敗したときに、ブロックの残りと、その外側の文を実行しないこと（`x` で、失敗する反復を選ぶ） -/
def stopProgs : List Prog :=
  let trace := fun (body : List Stmt) => [Stmt.decl "r" 0] ++ body ++ [.mark "end", back "r"]
  let g : List (String × Int) := [("g_steps", 0)]
  let step : Stmt := .update "g_steps" .add 1
  both "stop_block" (fun t => trace [.block [.mark "in", .set "r" (t 1 "x"), .mark "rest"], .mark "out"]) ++
  both "stop_must" (fun t => trace [.must [.set "r" (t 1 "x"), .mark "rest"], .mark "out"]) ++
  both "stop_if" (fun t => trace [ifElse (gt "x" 0) [.set "r" (t 1 ("x" - 2)), .mark "yes"] [.set "r" (t 2 ("x" + 2)), .mark "no"], .mark "out"]) [3, 1, -1, -3] ++
  both "stop_while" (fun t => [.set "g_steps" 0] ++ trace [.decl "i" 0, .whileLoop (lt "i" 4) [step, .update "r" .add (t 1 ("x" - "i")), .step "i" true]]) [5, 2, 0, -1] g ++
  both "stop_for" (fun t => [.set "g_steps" 0] ++ trace [countUp "i" 4 [step, .update "r" .add (t 1 ("x" - "i"))]]) [5, 2, 0, -1] g ++
  both "stop_forin" (fun t => [.set "g_steps" 0] ++ trace [.forIn "i" (.these .literal [4, 1, 7]) [step, .update "r" .add (t 1 ("x" - "i"))]]) [9, 5, 2] g ++
  both "stop_case" (fun t => trace [.switchOn ("x" + 10) [([.one 13], [.set "r" (t 1 "x"), .mark "three"]), ([.range 1 9], [.set "r" (t 2 "x"), .mark "minus"])] (some [.mark "other"]), .mark "out"]) ++
  both "stop_arm" (fun t => trace [.matchOn "x" [(.pats [.one 3], none, [.set "r" (t 1 "x"), .mark "three"]), (.pats [.range (-9) (-1)], none, [.set "r" (t 2 "x"), .mark "minus"]), (.any, none, [.mark "other"])], .mark "out"]) ++
  -- 3段のループを一度に抜ける
  both "stop_nested" (fun t => [.set "g_steps" 0] ++ trace [countUp "i" 3 [countUp "j" 3 [.decl "k" 0, .whileLoop (lt "k" 2) [step, .update "r" .add (t 1 (("x" - "i" * 9) - ("j" * 3 + "k"))), .step "k" true]], .print "i" "i"]]) [99, 13, 4, 0, -1] g ++
  -- `break` と `continue` で抜けた反復の `?` は評価しない
  both "stop_skipped" (fun t => trace [countUp "i" 6 [when (eq "i" 1) [.cont], when (eq "i" 4) [.brk], .update "r" .add (t "i" ("x" - "i"))]]) [9, 3, 2, -1]

/-! ## 続けて書いた `?` と、何段もの関数 -/

/-- 失敗するものが無いか、`k` 番目で失敗する、`n` 個の `?` を並べた関数 -/
def manyProgs : List Prog :=
  both "chain_many" (fun t => .decl "r" 0 :: (List.range 40).map (fun (k : Nat) => .update "r" .add (t (.lit k) (("x" : Expr) - .lit k))) ++ answer "r") [100, 39, 38, 20, 1, 0, -1]

/-- `n` 段の関数を通して、いちばん内側の失敗か値を渡す（段ごとに、値に `1` を足す） -/
def levelProgs (n : Nat) : List Prog :=
  [(Kind.option, "option"), (.result, "result")].map fun (kind, kn) =>
    let check := checkFn kind
    let name := fun (k : Nat) => s!"level_{n}_{kn}_{k}"
    let first : Fn := { name := name 0, params := ["x"], kind, body := [.decl "a" (.attempt check.name [1, "x"]), back (("a" : Expr) + 1)] }
    let next := fun (k : Nat) => ({ name := name (k + 1), params := ["x"], kind, body := [.decl "a" (.attempt (name k) ["x"]), back (("a" : Expr) + 1)] } : Fn)
    { name := s!"chain_levels_{n}_{kn}", fns := [check, first] ++ (List.range (n - 1)).map next, entry := name (n - 1), inputs := [[3], [-3], [0]] }

/-- 再帰の関数の、いちばん深い呼び出しの失敗を渡す -/
def recursiveProgs : List Prog :=
  [(Kind.option, "option"), (.result, "result")].map fun (kind, kn) =>
    let check := checkFn kind
    let name := s!"chain_recursive_{kn}"
    { name, entry := name, inputs := [[0, 5], [0, -5], [3, 5], [3, -5], [200, 5], [200, -5]]
      fns := [check, { name, params := ["n", "x"], kind
                       body := [when (eq "n" 0) [.decl "b" (.attempt check.name [1, "x"]), back "b"], .decl "a" (.attempt name [("n" : Expr) - 1, "x"]), back (("a" : Expr) + 1)] }] }

def chainProgs : List Prog := manyProgs ++ levelProgs 2 ++ levelProgs 10 ++ levelProgs 50 ++ recursiveProgs

end CmVerify.Items.Cm.Flow09
