import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-05 のうち、判別式とレシーバを評価する回数

式形式の `match` の判別式と、`Option` と `Result` のメソッドのレシーバに、評価した回数が分かる式を書き、1回だけ評価されることと、束縛した名前が、評価したときの値を持ち続けることを確かめる。
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Head)

/-! ## アームを選ぶ順 -/

/-- 渡した値をグローバル変数 `g` に足して、足した後の値を返す関数 -/
def bump : Fn := { name := "bump", params := ["d"], body := [.update "g" .add "d", back "g"] }

/-- 判別式が `e` の、3つのアームを持つ `match` -/
def three (e : Expr) : Expr :=
  .select e [(.pats [.one 1], none, 10), (.pats [.one 2, .range 4 6], none, 20), (.bind "v", none, "v" * 3)]

/-- 1つの関数を、`x` の値を変えて呼び出すプログラム -/
def scene (name : String) (body : List Stmt) (inputs : List Int := [1, 2, 3, 5]) (globals : List (String × Int) := []) : Prog :=
  { name, globals, fns := (if globals.isEmpty then [say] else [say, bump]) ++ [{ name, params := ["x"], body }], entry := name, inputs := inputs.map ([·]) }

/-- アームの順とガードで、選ばれるアームが変わるもの -/
def orderScenes : List Prog :=
  let to9 : List Int := [0, 1, 3, 5, 6, 9, 10]
  [ scene "order_overlap" [back (.select "x" [(.pats [.range 1 5], none, 10), (.pats [.one 3], none, 20), (.pats [.range 3 9], none, 30), (.any, none, 40)])] to9,
    scene "order_twice" [back (.select "x" [(.pats [.one 1], none, 10), (.pats [.one 1, .one 3], none, 20), (.any, none, 40)])] to9,
    scene "order_any_first" [back (.select "x" [(.any, none, 10), (.pats [.one 1], none, 20)])] to9,
    scene "order_bind_first" [back (.select "x" [(.bind "v", none, "v" + 1000), (.pats [.one 3], none, 3)])] to9,
    scene "order_guard"
      [back (.select "x" [(.bind "v", some (gt "v" 8), 10), (.bind "v", some (gt "v" 4), 20), (.pats [.one 3], some (gt "x" 100), 30), (.pats [.range 1 3], none, 40), (.any, none, 50)])] to9,
    scene "order_guarded_any" [back (.select "x" [(.pats [.one 1], none, 10), (.any, some (gt "x" 5), 20), (.pats [.one 6, .one 5], none, 30), (.any, none, 40)])] to9,
    scene "order_guarded_pats" [back (.select "x" [(.pats [.one 1, .one 3, .range 5 9], some (eq ("x" % 3) 0), 10), (.pats [.range 0 5], none, 20), (.any, none, 30)])] to9,
    -- 選ばれなかったアームの式は評価しない
    scene "order_arm_calls" [back (.select "x" [(.pats [.one 1], none, saying 1 10), (.pats [.range 3 5], none, saying 2 20), (.any, none, saying 3 30)])] to9 ]

/-! ## 判別式を評価する回数 -/

/-- 判別式が関数の呼び出しで、文の直下に書いたもの -/
def callScenes : List Prog :=
  let m := three (saying 1 "x")
  [ scene "call_return" [back m], scene "call_init" [.decl "r" m, back "r"], scene "call_assign" [.decl "r" 0, .set "r" m, back "r"],
    scene "call_print" [.print "r" m, back 7], scene "call_left" [back (m + 1)], scene "call_right" [back (100 - m)],
    scene "call_arg" [back (saying 2 m)], scene "call_update" [.decl "r" 5, .update "r" .add m, back "r"],
    scene "call_if" [ifElse (gt m 15) [.mark "big"] [.mark "small"], back 7],
    -- `else if` の条件は、先の条件が偽のときだけ評価する
    scene "call_else_if" [.branch [(gt "x" 4, [.mark "first"]), (gt m 15, [.mark "second"])] (some [.mark "last"]), back 7],
    scene "call_condition" [back (.cond (gt m 15) 1 2)], scene "call_and_left" [ifElse (.and (gt m 15) (lt "x" 4)) [.mark "yes"] [.mark "no"], back 7],
    scene "call_for_init" [.decl "r" 0, .forLoop (some ("i", m)) (some (lt "i" 25)) (some (.update "i" .add 4)) [.update "r" .add "i"], back "r"],
    scene "call_loop" [.decl "r" 0, countUp "i" 3 [.update "r" .add (three (saying 1 ("x" + "i")))], back "r"],
    scene "call_scrutinee" [back (three (saying 2 (three (saying 1 "x"))))],
    scene "call_guard_order"
      [back (.select (saying 1 "x") [(.bind "a", some (gt (saying 2 "a") 4), saying 3 "a"), (.pats [.one 1, .one 3], some (gt (saying 4 "x") 2), saying 5 8),
        (.bind "b", some (eq (saying 6 "b") 2), saying 7 9), (.any, none, saying 8 0)])] ]

/-- 判別式に使ったグローバル変数を、アームの式とガードの中で変えるもの（束縛とアームの照合は、変える前の値を使う） -/
def laterScenes : List Prog :=
  let g : List (String × Int) := [("g", 5)]
  [ scene "later_arm" [.set "g" "x", back (.select "g" [(.pats [.one 1], none, 10), (.bind "v", none, .call "bump" [100] + "v")])] (globals := g),
    scene "later_guard"
      [.set "g" "x", back (.select "g" [(.pats [.one 2], some (eq (.call "bump" [1]) 0), 1), (.pats [.one 2], none, 2), (.pats [.one 3], none, 3), (.any, none, 4)])]
      (globals := g),
    scene "later_binding_guard"
      [.set "g" "x", back (.select "g" [(.bind "a", some (eq (.call "bump" [10]) "a"), 1), (.bind "b", none, "b")])] (globals := g) ]

/-- 判別式が三項演算子のもの -/
def ternaryScenes : List Prog :=
  [ scene "ternary_variable" [back (three (.cond (gt "x" 1) "x" 1))], scene "ternary_literal" [.decl "r" (three (.cond (gt "x" 2) 2 7)), back "r"],
    -- 呼び出しを含む三項演算子（1回だけ評価する）
    scene "ternary_call" [back (three (.cond (gt (saying 1 "x") 1) (saying 2 "x") (saying 3 9)))] ]

/-- 値が `3` のときに偽になる `match`（ループの条件に使う） -/
def until3 (e : Expr) : Expr := .select e [(.pats [.one 3], none, .bool false), (.any, none, .bool true)]

/-- 判別式が関数の呼び出しで、評価するかどうかが実行時に決まる場所に書いたもの -/
def insideScenes : List Prog :=
  let m := .select (saying 1 "x") [(.pats [.one 1], none, .bool false), (.any, none, .bool true)]
  let n := three (saying 1 "x")
  [ scene "inside_and" [ifElse (.and (gt "x" 0) m) [.mark "yes"] [.mark "no"], back 7],
    scene "inside_or" [ifElse (.or (gt "x" 4) m) [.mark "yes"] [.mark "no"], back 7],
    scene "inside_ternary_yes" [back (.cond (gt "x" 1) n 0)], scene "inside_ternary_no" [back (.cond (gt "x" 2) 0 n)],
    -- 条件が誤っていても、10回で抜ける
    scene "inside_while" [.decl "i" 0, .whileLoop (until3 (saying 1 "i")) [.step "i" true, when (gt "i" 10) [.brk]], back "i"] [1],
    scene "inside_for" [.decl "r" 0, .forLoop (some ("i", 0)) (some (until3 (saying 1 "i"))) (some (.step "i" true)) [.update "r" .add "i", when (gt "i" 10) [.brk]], back "r"] [1],
    scene "inside_update"
      [.decl "r" 0, .forLoop (some ("i", 0)) (some (lt "i" 6)) (some (.set "i" (.select (saying 1 "i") [(.pats [.one 0], none, 2), (.pats [.one 2], none, 5), (.any, none, 9)])))
        [.update "r" .add (("i" : Expr) + 1), when (gt "r" 50) [.brk]], back "r"] [1],
    scene "inside_guard" [back (.select "x" [(.bind "a", some (.select (saying 1 "a") [(.pats [.one 2], none, .bool true), (.any, none, .bool false)]), "a" * 100), (.any, none, 5)])] ]

/-- 判別式が変数で、評価するかどうかが実行時に決まる場所に書いたもの（上の対照） -/
def plainScenes : List Prog :=
  let m := .select "x" [(.pats [.one 1], none, .bool false), (.any, none, .bool true)]
  let n := three "x"
  [ scene "plain_and" [ifElse (.and (gt "x" 0) m) [.mark "yes"] [.mark "no"], back 7],
    scene "plain_or" [ifElse (.or (gt "x" 4) m) [.mark "yes"] [.mark "no"], back 7],
    scene "plain_ternary" [back (.cond (gt "x" 1) n (n + 1))],
    scene "plain_while" [.decl "i" 0, .whileLoop (until3 "i") [.step "i" true], back "i"] [1],
    scene "plain_for" [.decl "r" 0, .forLoop (some ("i", 0)) (some (until3 "i")) (some (.step "i" true)) [.update "r" .add "i"], back "r"] [1],
    scene "plain_update"
      [.decl "r" 0, .forLoop (some ("i", 0)) (some (lt "i" 6)) (some (.set "i" (.select "i" [(.pats [.one 0], none, 2), (.pats [.one 2], none, 5), (.any, none, 9)])))
        [.update "r" .add (("i" : Expr) + 1)], back "r"] [1],
    scene "plain_guard" [back (.select "x" [(.bind "a", some (.select "a" [(.pats [.one 2], none, .bool true), (.any, none, .bool false)]), "a" * 100), (.any, none, 5)])],
    scene "plain_nested" [back (.select "x" [(.pats [.one 1], none, three ("x" + 1)), (.bind "a", none, .select "a" [(.pats [.one 2], none, 22), (.bind "b", none, "a" * 10 + "b")])])] ]

/-! ## アームの数 -/

/-- `n` 個の値のアームを持つ `match`（`mark` は、番号ごとの値） -/
def many (n : Nat) (mark : Nat → Int) (other : Int) : Expr :=
  .select "x" ((List.range n).map (fun k => (.pats [.one k], none, .lit (mark k))) ++ [(.any, none, .lit other)])

/-- 全てのアームと、前後の、どのアームにも当たらない値で呼び出すプログラム -/
def armsProg (name : String) (n : Nat) (e : Expr) : Prog :=
  { name, fns := [{ name, params := ["x"], body := [back e] }], entry := name, inputs := span (-2) (n + 4), calls := .counted }

/-- アームの数を変えたもの（`same` は、全てのアームが同じ値を選ぶ） -/
def armsScenes : List Prog :=
  [2, 12, 60, 130].map (fun n => armsProg s!"arms_{n}" n (many n (fun k => k * 7 + 3) (-1))) ++
  [12, 60, 150].map (fun n => armsProg s!"arms_same_{n}" n (many n (fun _ => 1) 2)) ++
  [ armsProg "arms_ranges" 200 (.select "x" ((List.range 40).map (fun (k : Nat) => (.pats [.range (k * 5) (k * 5 + 3)], none, .lit (k * 7 + 3))) ++ [(.any, none, .lit (-1))])),
    armsProg "arms_alternatives" 120 (.select "x" [(.pats ((List.range 60).map fun (k : Nat) => .one (k * 2)), none, 1), (.any, none, 2)]) ]

end CmVerify.Items.Cm.Flow05
