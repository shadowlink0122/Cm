import CmVerify.Gen.Flow

/-!
# CM-FLOW-10 のうち、末尾へ到達する経路の形

`int` を返す関数で、値を返さずに末尾へ到達する経路を、いろいろな文で作る。
期待値は、`CmVerify/Spec/Flow.lean` の評価器で求める（末尾へ到達したときの戻り値は `0` である）。

- `path_*`: 末尾へ到達する直前の文
- `after_*`: 末尾へ到達する前に計算した値が、戻り値に混ざらないこと
- `use_*`: 末尾へ到達した関数の戻り値を使う場所
-/

namespace CmVerify.Items.Cm.Flow10

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Head Kind Items)

/-- `x` を受け取る関数 `name` の検査 -/
def path (name : String) (body : List Stmt) (inputs : List Int) (others : List Fn := []) (globals : List (String × Int) := []) : Prog :=
  { name, globals, fns := others ++ [{ name, params := ["x"], body }], entry := name, inputs := inputs.map ([·]) }

/-- 値を1つの文で返す -/
def give (v : Int) : List Stmt := [back (.lit v)]

/-- 番号を出力し、正の値だけを返す関数（他の値では、末尾へ到達する） -/
def positive : Fn := { name := "positive", params := ["k", "v"], body := [.print "call" "k", when (gt "v" 0) [back "v"]] }

/-- `positive` の呼び出し -/
def posi (k e : Expr) : Expr := .call "positive" [k, e]

def pathProgs : List Prog := [
  path "path_if" [when (gt "x" 0) (give 7)] [1, 0, -1],
  path "path_if_mark" [when (gt "x" 0) (give 7), .mark "end"] [1, -1],
  path "path_else" [ifElse (gt "x" 0) [.mark "yes"] (give 8)] [1, -1],
  path "path_then" [ifElse (gt "x" 0) (give 8) [.mark "no"]] [1, -1],
  path "path_chain" [.branch [(eq "x" 1, give 11), (eq "x" 2, [.mark "two"]), (eq "x" 3, give 13), (gt "x" 9, [])] none] [1, 2, 3, 4, 10],
  path "path_chain_else" [.branch [(eq "x" 1, give 11), (eq "x" 2, give 12)] (some [.print "x" "x"])] [1, 2, 3],
  path "path_nested" [when (gt "x" 0) [when (gt "x" 5) (give 5), .mark "small"], .mark "end"] [6, 3, 0],
  path "path_deep" [when (gt "x" 0) [when (gt "x" 1) [when (gt "x" 2) [when (gt "x" 3) [when (gt "x" 4) (give 5)]]]]] [5, 4, 3, 2, 1, 0],
  path "path_block" [.block [.block [when (gt "x" 0) (give 4)]]] [1, 0],
  path "path_must" [.must [when (gt "x" 0) (give 4), .mark "in"]] [1, 0],
  path "path_while" [.decl "i" 0, .whileLoop (lt "i" "x") [when (eq "i" 3) [back ("i" * 100)], .step "i" true]] [9, 3, 2, 0],
  path "path_while_break" [.decl "i" 0, .whileLoop (lt "i" 9) [when (eq "i" "x") [.brk], when (eq "i" 4) (give 44), .step "i" true]] [2, 4, 7, -1],
  path "path_forever" [.decl "i" 0, .whileLoop (.bool true) [.step "i" true, when (gt "i" 3) [.brk], when (eq "i" "x") [back ("i" + 50)]]] [2, 3, 4, 0],
  path "path_for" [countUp "i" "x" [when (eq "i" 3) [back ("i" * 10)]]] [9, 4, 3, 0],
  path "path_for_break" [countUp "i" 9 [when (gt "i" "x") [.brk], when (eq "i" 5) (give 55)]] [3, 5, 8, -1],
  path "path_for_continue" [countUp "i" 6 [when (eq "i" "x") [.cont], when (eq "i" 5) (give 55), .print "i" "i"]] [5, 0],
  path "path_for_no_condition" [.forLoop (some ("i", 0)) none (some (.step "i" true)) [when (gt "i" 3) [.brk], when (eq "i" "x") (give 6)]] [2, 9],
  path "path_forin" [.forIn "v" (.these .literal [4, 7, 9]) [when (eq "v" "x") [back ("v" * 2)]]] [4, 9, 5],
  path "path_forin_empty" [.forIn "v" (.upto .made "x") [when (eq "v" 2) [back 21]]] [0, 2, 3],
  path "path_forin_range" [.forIn "v" (.upto .range "x") [when (eq "v" 2) [back 22]]] [0, 2, 3],
  path "path_nested_loops" [countUp "i" 3 [countUp "j" 3 [when (eq ("i" * 3 + "j") "x") [back ("x" + 60)], when (eq "j" "i") [.brk]]]] [0, 3, 4, 5, 8, 9],
  path "path_switch" [.switchOn "x" [([.one 1], give 31), ([.one 2], [.mark "two"]), ([.range 5 7], give 35)] none] [1, 2, 3, 6],
  path "path_switch_else" [.switchOn "x" [([.one 1], give 31), ([.one 2, .one 3], give 32)] (some [.mark "other"])] [1, 3, 4],
  path "path_switch_first" [.switchOn "x" [([.one 1], [.mark "one"]), ([.one 2], give 32)] (some (give 33))] [1, 2, 3],
  path "path_match" [.matchOn "x" [(.pats [.one 1], none, give 41), (.pats [.one 2, .one 3], none, [.mark "few"]), (.any, none, give 43)]] [1, 2, 3, 4],
  path "path_match_any" [.matchOn "x" [(.pats [.one 1], none, give 41), (.any, none, [.mark "rest"])]] [1, 2],
  path "path_match_guard" [.matchOn "x" [(.bind "v", some (gt "v" 5), [back ("v" * 3)]), (.bind "v", none, [.print "v" "v"])]] [6, 5],
  path "path_defer" [.defer (.mark "later"), when (gt "x" 0) (give 5), .mark "end"] [1, 0],
  path "path_defer_block" [.block [.defer (.mark "inner"), when (gt "x" 0) (give 5)], .defer (.mark "outer")] [1, 0]]

def afterProgs : List Prog := [
  -- 最後の文が作った値は、戻り値にならない
  path "after_expression" [when (gt "x" 9) (give 1), .eval ("x" + 5)] [10, 3],
  path "after_call" [when (gt "x" 9) (give 1), .eval (.call "say" [3, "x" + 40])] [10, 3] [say],
  path "after_assignment" [.decl "r" 5, when (gt "x" 9) [back "r"], .set "r" ("x" * 7), .print "r" "r"] [10, 3],
  path "after_compound" [.decl "r" 5, when (gt "x" 9) [back "r"], .update "r" .add "x", .step "r" true] [10, 3],
  path "after_condition" [.decl "r" 5, when (gt "x" 9) [back "r"], when (eq (.call "say" [3, "x"]) 100) [.mark "never"]] [10, 3] [say],
  path "after_global" [when (gt "x" 9) [back "g_last"], .set "g_last" ("x" + 1)] [3, 10, 4, 11] [] [("g_last", 0)],
  path "after_defer_value" [.decl "r" 5, .defer (.set "r" 77), when (gt "x" 9) [back "r"]] [10, 3],
  path "after_defer_call" [.defer (.eval (.call "say" [8, "x" + 1])), when (gt "x" 9) (give 6)] [10, 3] [say],
  -- 値を返さなかった関数の呼び出しで終わる
  path "after_falling_call" [when (gt "x" 9) (give 1), .eval (posi 2 "x")] [10, 3, -3] [positive],
  path "after_many_calls" [countUp "i" 4 [.eval (posi "i" ("x" - "i"))], when (gt "x" 8) (give 1)] [2, 9] [positive],
  -- 変数の多い関数と、`return` の多い関数
  path "after_many_locals" ((List.range 40).map (fun (i : Nat) => Stmt.decl s!"v{i}" (.bin .mul "x" (.lit (i + 1)))) ++
    [.decl "sum" 0] ++ (List.range 40).map (fun (i : Nat) => Stmt.update "sum" .add (.var s!"v{i}")) ++ [.print "sum" "sum", when (gt "x" 9) [back "sum"]]) [10, 3],
  path "after_many_returns" ((List.range 30).map fun (i : Nat) => when (eq "x" (.lit (3 * i))) (give (1000 + i))) [0, 1, 45, 46, 87, 88, 90]]

/-- `positive` を呼び出す関数の検査 -/
def used (name : String) (body : List Stmt) (inputs : List Int := [6, -6]) : Prog := path s!"use_{name}" body inputs [positive, say]

/-- 値を返す呼び出しと、末尾へ到達する呼び出しの両方を、いろいろな場所に書く -/
def useProgs : List Prog :=
  [ used "return" [back (posi 1 "x")], used "decl" [.decl "a" (posi 1 "x"), back ("a" + 1)], used "assign" [.decl "a" 9, .set "a" (posi 1 "x"), back "a"],
    used "compound" [.decl "a" 9, .update "a" .add (posi 1 "x"), .update "a" .sub (posi 2 ("x" - 9)), .update "a" .mul (posi 3 "x" + 2), back "a"],
    used "operand" [back (posi 1 "x" * 10 + 3)], used "right_operand" [back (100 - posi 1 "x")], used "argument" [back (.call "say" [5, posi 1 "x"])],
    used "argument_falling" [back (posi 2 (posi 1 "x" - 3))] [6, 2, -6], used "print" [.print "value" (posi 1 "x")],
    used "if" [ifElse (eq (posi 1 "x") 0) [.mark "zero"] [.mark "other"]], used "and" [ifElse (.and (gt "x" (-9)) (ne (posi 1 "x") 0)) [.mark "yes"] [.mark "no"]] [6, -6, -10],
    used "or" [ifElse (.or (gt "x" 3) (eq (posi 1 "x") 0)) [.mark "yes"] [.mark "no"]] [6, 2, -6], used "not" [ifElse (.not (gt (posi 1 "x") 3)) [.mark "yes"] [.mark "no"]] [6, 2, -6],
    used "ternary" [back (.cond (gt (posi 1 "x") 0) 70 80)], used "ternary_branch" [back (.cond (gt "x" 0) (posi 1 ("x" - 3)) (posi 2 ("x" + 9)))] [6, 2, -6, -9],
    used "while" [.decl "i" 0, .whileLoop (ne (posi 1 ("x" - "i")) 0) [.step "i" true], back "i"] [3, 0, -6], used "for_limit" [.decl "r" 0, countUp "i" (posi 1 "x") [.update "r" .add 10], back "r"] [2, -2],
    used "forin" [.decl "r" 0, .forIn "w" (.upto .made (posi 1 "x")) [.update "r" .add ("w" + 1)], back "r"],
    used "switch" [.switchOn (posi 1 "x") [([.one 0], [.mark "zero"]), ([.one 6], [.mark "six"])] (some [.mark "other"])] [6, 5, -6],
    used "match" [.matchOn (posi 1 "x") [(.pats [.one 0], none, [.mark "zero"]), (.bind "v", none, [.print "v" "v"])]],
    used "select" [back (.select (posi 1 "x") [(.pats [.one 0], none, 90), (.bind "v", none, "v" + 1)])],
    path "use_recursion" [when (gt "x" 1) [back ("x" * .call "use_recursion" ["x" - 1])], when (eq "x" 1) (give 1)] [5, 1, 0, -1],
    path "use_recursion_sum" [when (gt "x" 0) [back (.call "use_recursion_sum" ["x" - 1] + "x")]] [6, 1, 0],
    { name := "use_mutual", fns := [{ name := "odd_steps", params := ["x"], body := [when (gt "x" 0) [back (.call "even_steps" ["x" - 1] + 1)]] },
        { name := "even_steps", params := ["x"], body := [when (gt "x" 0) [back (.call "odd_steps" ["x" - 1] + 100)]] }], entry := "even_steps", inputs := span 0 5 },
    -- 値を返す呼び出しと、末尾へ到達する呼び出しを、1か所から交互に行う
    { name := "use_alternate", fns := [{ name := "pick", params := ["x"], body := [when (eq (.bin .mod "x" 2) 1) [back ("x" * 11)]] }], entry := "pick", inputs := span 0 8, calls := .counted } ]

end CmVerify.Items.Cm.Flow10
