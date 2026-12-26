import CmVerify.Items.Cm.Life06.Scenes

/-!
# `CM-LIFE-06` の、形ごとの検査（意味論の言語で書けるもの）

一時の値、引数、戻り値、`match` の束縛、フィールドと要素の取り出しと代入、`?` による早期の復帰などの形を、1つずつ並べる。
期待する行は、`CmVerify/Spec/Drop.lean` の評価器で求める。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 一時の値（作った文か条件の終わりに、作られた逆順で破棄する） -/
def tempForms : List Form := [
  -- 入れ子の呼び出しでは、内側の値が先に作られ、後に破棄される
  solo "temp_chain" [.tell "v" (.first (mkBy (.plus (.first (mkBy (.plus (.first (mk 1)) 10))) 20))), .say "last"],
  -- 一時の値のフィールドの読み出し
  solo "temp_field" [.tell "a" (.field (mk 1) []), .tell "b" (.field (call owner 0 2) [0]), .num "k" (.field (call nest 0 10) [1, 1]), .tell "k" (.var "k"), .tell "c" (.field (call nest 0 20) [2, 0]), .say "last"],
  -- 引数の式の中の一時の値は、呼び出した関数の出力の後に破棄する
  { name := "temp_argument"
    fns := [{ name := "temp_argument", body := [.call "temp_argument_show" [.num (.first (mk 1))], .say "one", .call "temp_argument_show" [.num (.plus (.first (mk 2)) 5)], .bind "a" res (mkBy (.first (mk 3))), .call "temp_argument_two" [.own (r 4), .num (.first (mk 5))], .say "last"] },
      { name := "temp_argument_show", params := [("k", none)], body := [.tell "show" (.var "k")] },
      { name := "temp_argument_two", params := [("v", some res), ("k", none)], body := [.tell "two" (.id (at' "v")), .tell "k" (.var "k")] }] },
  -- 代入と複合代入の右辺、番号のフィールドへの代入の右辺
  solo "temp_assign" [.num "k" (.lit 0), .setNum "k" (.first (mk 1)), .tell "k" (.var "k"), .addNum "k" (.first (mk 2)), .tell "k" (.var "k"), local' "a" 3, .setId (at' "a") (.plus (.first (mk 4)) 50), .tell "a" (.id (at' "a")), .set (at' "a") (mkBy (.first (mk 6))), .say "last"],
  -- `if` と `else if` の条件（分岐の前に破棄する）
  solo "temp_if" [.branch (.same (.first (mkBy (.var "n"))) 1) [.say "one"] (some [.branch (.same (.first (mkBy (.plus (.var "n") 10))) 12) [.say "two"] (some [.say "other"])]), .say "last"] [1, 2, 3],
  -- `&&` と `||` の右辺を評価しないときは、右辺の一時の値は作られない
  solo "temp_logic" [.branch (.and (.less (.first (mkBy (.var "n"))) 2) (.less (.first (mkBy (.plus (.var "n") 10))) 11)) [.say "and"] (some [.say "nand"]),
    .branch (.or (.less (.first (mkBy (.plus (.var "n") 20))) 21) (.less (.first (mkBy (.plus (.var "n") 30))) 32)) [.say "or"] (some [.say "nor"]),
    .branch (.not (.and (.not (.same (.first (mkBy (.plus (.var "n") 40))) 41)) (.bool true))) [.say "not"] none, .say "last"] [0, 1, 2],
  -- `while` と `for` の条件（反復ごとに、分岐の前に破棄する。`break` と `continue` があっても同じ）
  solo "temp_loop" [.num "i" (.lit 0), .whileLoop (.less (.first (mkBy (.var "i"))) 3) [.addNum "i" (.lit 1), .branch (.same (.var "i") 2) [.cont] none, .tell "w" (.var "i")],
    .forLoop (.num "j" (.first (mk 10))) (.less (.field (mkBy (.plus (.var "j") 100)) []) 114) (.addNum "j" (.lit 1)) [.branch (.same (.var "j") 12) [.brk] none, .tell "f" (.var "j")], .say "last"],
  -- `switch` と `match` の判別する式
  solo "temp_switch" [.switchOn (.first (mkBy (.var "n"))) [(1, [.say "one"]), (2, [local' "a" 20, .say "two"])] [.say "other"], .matchOn (.first (mkBy (.plus (.var "n") 5))) [(6, [.say "six"]), (7, [local' "b" 30, .say "seven"])] [.say "rest"], .say "last"] [1, 2, 3],
  -- `return` の式（戻り値が決まった後に破棄する）
  solo "temp_return" [local' "a" 1, .branch (.same (.var "n") 0) [.retNum (.first (mk 2))] none, local' "b" 3, .retNum (.plus (.first (mkBy (.plus (.first (mk 4)) 1))) 100)] [0, 1] .num,
  -- `return` の式の一時の値は、`defer` と変数より先に破棄する
  solo "temp_return_defer" [local' "a" 1, .defer (.say "d1"), local' "b" 2, .defer (.say "d2"), .retNum (.first (mk 3))] [] .num,
  -- 値を返す `return` の中の一時の値
  { name := "temp_return_value"
    fns := [{ name := "temp_return_value", body := [.bind "v" res (.call "temp_return_value_of" [.num (.lit 5)]), .tell "v" (.id (at' "v")), .tell "w" (.first (.call "temp_return_value_of" [.num (.lit 7)])), .say "last"] },
      { name := "temp_return_value_of", params := [("n", none)], kind := .own res, body := [local' "a" 1, .retOwn (mkBy (.plus (.first (mkBy (.var "n"))) 100))] }] },
  -- 一時の値を作る関数の中で、一時の値を作る
  { name := "temp_nested"
    fns := [{ name := "temp_nested", body := [.tell "v" (.first (.call "temp_nested_a" [.num (.lit 1)])), .say "last"] },
      { name := "temp_nested_a", params := [("n", none)], kind := .own res, body := [.tell "a" (.first (mkBy (.var "n"))), .bind "v" res (.call "temp_nested_b" [.num (.first (mkBy (.plus (.var "n") 1)))]), .tell "b" (.id (at' "v")), .retOwn (moved "v")] },
      { name := "temp_nested_b", params := [("n", none)], kind := .own res, body := [.discard (mkBy (.plus (.var "n") 20)), .retOwn (mkBy (.plus (.var "n") 30))] }] },
  -- 捨てる値の中の一時の値
  solo "temp_discard" [.discard (mkBy (.first (mk 1))), .say "one", .discard (call owner 0 2), .say "two", .discard (pass pair (call pair 0 10)), .say "three", .discard (call slot 1 20), .discard (call slot 0 30), .say "last"],
  -- 初期化子と、`for` の初期化の宣言
  solo "temp_init" [.bind "a" owner (made owner 0 (.first (mk 1))), .say "one", .forLoop (.bind "b" res (mkBy (.plus (.first (mk 2)) 10))) (.less (.id (at' "b")) 14) (.setId (at' "b") (.plus (.id (at' "b")) 1)) [.tell "b" (.id (at' "b"))], .say "last"]]

/-- 引数（呼び出し先を抜けるときに、呼び出し先の変数の後に、逆順で破棄する） -/
def paramForms : List Form := [
  { name := "param_order"
    fns := [{ name := "param_order", body := [local' "a" 1, local' "b" 2, .call "param_order_of" [.own (r 3), .own (moved "a"), .num (.lit 7), .own (.literal owner 0 (.lit 4))], .say "one", .call "param_order_of" [.own (moved "b"), .own (r 8), .num (.lit 9), .own (.literal owner 0 (.lit 10))], .say "last"] },
      { name := "param_order_of", params := [("x", some res), ("y", some res), ("k", none), ("z", some owner)], body := [local' "u" 50, .tell "k" (.var "k"), local' "v" 51] }] },
  -- 引数の変数への代入（旧い値を、代入の時点で破棄する）
  { name := "param_assign"
    fns := [{ name := "param_assign", body := [.call "param_assign_of" [.own (r 1)], .say "one", local' "a" 2, .call "param_assign_of" [.own (moved "a")], .say "last"] },
      { name := "param_assign_of", params := [("v", some res)], body := [.tell "in" (.id (at' "v")), .set (at' "v") (mk 10), .tell "new" (.id (at' "v")), .set (at' "v") (r 11), .say "out"] }] },
  -- 引数を持つ関数の、早い `return`
  { name := "param_return"
    fns := [{ name := "param_return", params := [("n", none)], body := [.tell "r" (.first (mk 1)), .call "param_return_of" [.own (r 2), .num (.var "n")], .say "last"] },
      { name := "param_return_of", params := [("v", some res), ("k", none)], body := [.branch (.same (.var "k") 0) [.say "zero", .ret] none, local' "a" 3, .forLoop (.num "i" (.lit 0)) (.less (.var "i") 5) (.addNum "i" (.lit 1)) [.branch (.same (.var "k") 1) [local' "b" 4, .ret] none, .tell "i" (.var "i"), .addNum "k" (.lit (-1))], .say "end"] }]
    calls := [[0], [1], [3]] },
  -- 受け取った値を、フィールドへ入れて返す
  { name := "param_store"
    fns := [{ name := "param_store", body := [local' "a" 1, .bind "o" pair (.call "param_store_of" [.own (moved "a"), .own (r 2)]), .tell "x" (.id (at' "o" [0])), .tell "y" (.id (at' "o" [1])), .say "last"] },
      { name := "param_store_of", params := [("x", some res), ("y", some res)], kind := .own pair, body := [.bind "p" pair (.literal pair 0 (.lit 50)), .set (at' "p" [0]) (moved "x"), .say "stored", .set (at' "p" [1]) (moved "y"), .retOwn (moved "p")] }] },
  -- 再帰（呼び出しごとの変数と引数を、深いものから破棄する）
  { name := "param_recursive"
    fns := [{ name := "param_recursive", params := [("n", none)], body := [.bind "a" res (.literal res 0 (.var "n")), .branch (.less (.var "n") 1) [.say "bottom", .ret] none, .call "param_recursive" [.num (.plus (.var "n") (-1))], .tell "up" (.var "n")] }]
    calls := [[0], [4]] },
  { name := "param_hand_down"
    fns := [{ name := "param_hand_down", body := [.call "param_hand_down_of" [.own (r 1), .num (.lit 4)], .say "last"] },
      { name := "param_hand_down_of", params := [("v", some res), ("n", none)], body := [.branch (.less (.var "n") 1) [.say "bottom", .ret] none, .bind "a" res (.literal res 0 (.plus (.var "n") 20)), .call "param_hand_down_of" [.own (moved "v"), .num (.plus (.var "n") (-1))], .tell "up" (.var "n")] }] }]

/-- 値を返す関数（返す値の持ち主は、呼び出した側になる） -/
def returnForms : List Form := [
  -- いくつかの変数の中の1つを返す
  { name := "return_one"
    fns := [{ name := "return_one", params := [("n", none)], body := [.bind "v" res (.call "return_one_of" [.num (.var "n")]), .tell "v" (.id (at' "v")), .say "last"] },
      { name := "return_one_of", params := [("n", none)], kind := .own res, body := [local' "a" 1, local' "b" 2, .branch (.same (.var "n") 0) [local' "c" 3, .retOwn (moved "c")] none, local' "d" 4, .branch (.same (.var "n") 1) [.retOwn (mk 5)] none, .retOwn (moved "b")] }]
    calls := [[0], [1], [2]] },
  -- フィールドや要素を取り出して返す（取り出した場所のゼロ値も破棄する）
  { name := "return_part"
    fns := [{ name := "return_part", params := [("n", none)], body := [.bind "v" res (.call "return_part_of" [.num (.var "n")]), .tell "v" (.id (at' "v")), .say "last"] },
      { name := "return_part_of", params := [("n", none)], kind := .own res, body := [.bind "o" owner (.literal owner 0 (.lit 1)), .bind "xs" (.array 3 res) (.literal (.array 3 res) 0 (.lit 5)), .branch (.same (.var "n") 0) [.bind "p" pair (.literal pair 0 (.lit 20)), .retOwn (.take (at' "p" [1]))] none,
        .bind "q" nest (.literal nest 0 (.lit 30)), .retOwn (.take (at' "q" [1, 0]))] }]
    calls := [[0], [1]] },
  -- 関数を続けて通す
  { name := "return_chain"
    fns := [{ name := "return_chain", body := [local' "a" 1, .bind "b" res (pass res (pass res (pass res (moved "a")))), .tell "b" (.id (at' "b")), .discard (pass res (pass res (mk 2))), .tell "c" (.first (pass res (mk 3))), .say "last"] }] },
  -- 返した値を、別の値の代入に使う
  { name := "return_replace"
    fns := [{ name := "return_replace", body := [.bind "a" res (.call "return_replace_of" [.num (.lit 1)]), .set (at' "a") (.call "return_replace_of" [.num (.lit 10)]), .tell "a" (.id (at' "a")), .forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [.set (at' "a") (.call "return_replace_of" [.num (.plus (.var "i") 20)]), .tell "i" (.var "i")], .say "last"] },
      { name := "return_replace_of", params := [("n", none)], kind := .own res, body := [local' "x" 90, .bind "v" res (mkBy (.var "n")), .set (at' "x") (r 91), .retOwn (moved "v")] }] },
  -- 深いブロックの中から返す
  { name := "return_deep"
    fns := [{ name := "return_deep", params := [("n", none)], body := [.bind "v" pair (.call "return_deep_of" [.num (.var "n")]), .tell "v" (.id (at' "v" [0])), .say "last"] },
      { name := "return_deep_of", params := [("n", none)], kind := .own pair, body := [local' "a" 1, .block [local' "b" 2, .whileLoop (.bool true) [local' "c" 3, .must [local' "d" 4, .switchOn (.var "n") [(1, [.bind "p" pair (.literal pair 0 (.lit 10)), .retOwn (moved "p")]), (2, [local' "e" 5, .say "two"])] [.addNum "n" (.lit 1), .cont]], .retOwn (call pair 0 20)]]] }]
    calls := [[0], [1], [2]] }]

/-- 変数の一部の取り出しと、代入 -/
def placeForms : List Form := [
  -- 1つの変数から取り出すのは、1か所だけにする（取り出した後の変数は、型検査が全体を移動済みとして扱う）
  solo "place_take" [.bind "o" owner (.literal owner 0 (.lit 1)), .bind "a" res (.take (at' "o" [0])), .tell "a" (.id (at' "a")), .bind "n" nest (.literal nest 0 (.lit 10)), .bind "b" res (.take (at' "n" [1, 1])), .tell "b" (.id (at' "b")), .bind "m" nest (.literal nest 0 (.lit 20)), .bind "c" owner (.take (at' "m" [2])), .tell "c" (.id (at' "c")),
    .bind "l" nest (.literal nest 0 (.lit 30)), .bind "d" pair (.take (at' "l" [1])), .tell "d" (.id (at' "d" [1])), .say "last"],
  solo "place_take_element" [.bind "xs" (.array 3 res) (.literal (.array 3 res) 0 (.lit 1)), .bind "a" res (.take (at' "xs" [1])), .tell "a" (.id (at' "a")), .bind "g" (.array 3 (.array 2 res)) (.literal (.array 3 (.array 2 res)) 0 (.lit 10)), .bind "b" res (.take (at' "g" [2, 0])), .tell "b" (.id (at' "b")),
    .bind "k" rack (.literal rack 0 (.lit 30)), .bind "c" res (.take (at' "k" [1, 0, 0])), .tell "c" (.id (at' "c")), .say "last"],
  -- 取り出した値を、引数や、代入の右辺に使う
  solo "place_take_use" [.bind "p" pair (.literal pair 0 (.lit 1)), sink res (.take (at' "p" [0])), .say "one", local' "a" 10, .bind "q" pair (.literal pair 0 (.lit 5)), .set (at' "a") (.take (at' "q" [1])), .tell "a" (.id (at' "a")), .bind "xs" (.array 2 owner) (.literal (.array 2 owner) 0 (.lit 20)), .discard (pass owner (.take (at' "xs" [0]))), .say "last"],
  solo "place_assign" [.bind "o" owner (.literal owner 0 (.lit 1)), .set (at' "o" [0]) (r 10), .tell "o" (.id (at' "o" [0])), .bind "n" nest (.literal nest 0 (.lit 20)), .set (at' "n" [1, 0]) (mk 30), .say "one", .set (at' "n" [1]) (.literal pair 0 (.lit 40)), .say "two", local' "a" 50, .set (at' "n" [2, 0]) (moved "a"), .say "three", .set (at' "n" [2]) (call owner 0 60), .say "last"],
  solo "place_assign_element" [.bind "xs" (.array 3 res) (.literal (.array 3 res) 0 (.lit 1)), .set (at' "xs" [0]) (r 10), .set (at' "xs" [2]) (mk 11), .say "one", .bind "g" (.array 3 (.array 2 res)) (.literal (.array 3 (.array 2 res)) 0 (.lit 20)), .set (at' "g" [1, 1]) (r 30), .say "two",
    .bind "k" rack (.literal rack 0 (.lit 40)), .set (at' "k" [0, 1]) (mk 60), .set (at' "k" [1, 1, 0]) (r 61), .set (at' "k" [1, 0]) (.literal owner 0 (.lit 62)), .say "last"],
  -- 番号のフィールドだけを書き換えても、破棄されるのは1回である
  solo "place_id" [local' "a" 1, .setId (at' "a") (.lit 5), .bind "n" nest (.literal nest 0 (.lit 10)), .setId (at' "n") (.lit 20), .setId (at' "n" [1, 0]) (.lit 21), .setId (at' "n" [2, 0]) (.lit 22), .bind "xs" (.array 2 res) (.literal (.array 2 res) 0 (.lit 30)), .setId (at' "xs" [1]) (.lit 40), .say "last"],
  -- ゼロ値の一部への代入（ゼロ値を、代入の時点で破棄する）
  solo "place_zero" [.zero "n" nest, .set (at' "n" [0]) (r 1), .say "one", .set (at' "n" [1, 1]) (mk 2), .say "two", .zero "xs" (.array 3 res), .set (at' "xs" [1]) (r 3), .say "last"]]

/-- enumの `match`（束縛は値を持たない）と、代入 -/
def enumForms : List Form := [
  solo "enum_look" [.bind "s" slot (lit slot 1 1), .look (at' "s") slot "a", .look (at' "s") slot "b", .bind "t" slot (call slot 3 10), .look (at' "t") slot "c", .bind "u" slot (lit slot 0 0), .look (at' "u") slot "d", .bind "v" slot (lit slot 2 20), .look (at' "v") slot "e", .say "last"],
  -- 照合した後に、`move` で渡す
  solo "enum_look_move" [.bind "s" slot (lit slot 1 1), .look (at' "s") slot "a", sink slot (moved "s"), .say "one", .bind "t" slot (lit slot 3 10), .look (at' "t") slot "b", .bind "u" slot (moved "t"), .look (at' "u") slot "c", .say "last"],
  -- バリアントを変える代入（旧いバリアントのペイロードを破棄する）
  solo "enum_assign" [.bind "s" slot (lit slot 1 1), .set (at' "s") (lit slot 3 10), .look (at' "s") slot "a", .set (at' "s") (lit slot 0 0), .look (at' "s") slot "b", .set (at' "s") (call slot 2 20), .look (at' "s") slot "c", .set (at' "s") (lit slot 4 0), .say "four", .set (at' "s") (lit slot 1 30), .say "last"],
  solo "enum_field" [.bind "c" cabin (.literal cabin 1 (.lit 1)), .look (at' "c" [0]) slot "a", .set (at' "c" [0]) (lit slot 2 10), .look (at' "c" [0]) slot "b", .set (at' "c" [2]) (call slot 3 20), .look (at' "c" [2]) slot "c", .say "last"],
  -- ループの中で、反復ごとにバリアントを変える
  solo "enum_loop" [.bind "s" slot (lit slot 0 0), .forLoop (.num "i" (.lit 0)) (.less (.var "i") 4) (.addNum "i" (.lit 1)) [.branch (.same (.var "i") 2) [.set (at' "s") (lit slot 0 0)] (some [.set (at' "s") (made slot 1 (.plus (.var "i") 10))]), .look (at' "s") slot "s"], .say "last"],
  { name := "enum_param"
    fns := [{ name := "enum_param", body := [.call "enum_param_of" [.own (lit slot 1 1)], .call "enum_param_of" [.own (lit slot 0 0)], .bind "s" slot (lit slot 3 10), .call "enum_param_of" [.own (moved "s")], .say "last"] },
      { name := "enum_param_of", params := [("v", some slot)], body := [.look (at' "v") slot "p", local' "a" 50, .set (at' "v") (lit slot 2 60), .look (at' "v") slot "q"] }] }]

/-- `?` による早期の復帰（変数と引数を破棄してから、`Err` を返す） -/
def attemptForms : List Form :=
  let half : Fn := { name := "half", params := [("n", none)], kind := .result, body := [.bind "h" res (.literal res 0 (.plus (.var "n") 900)), .branch (.less (.var "n") 0) [.fail (.var "n")] none, .retNum (.plus (.var "n") 1)] }
  let get := fun (x : String) (n : Num) => Stmt.attempt x "half" [.num n]
  [{ name := "attempt_plain", calls := [[1], [-1], [-5]]
     fns := [{ name := "attempt_plain", params := [("n", none)], kind := .result, body := [local' "a" 1, get "x" (.var "n"), .bind "b" owner (lit owner 0 2), .tell "x" (.var "x"), get "y" (.plus (.var "n") (-2)), .bind "c" slot (lit slot 1 5), .tell "y" (.var "y"), .retNum (.plus (.var "y") 100)] }, half] },
   { name := "attempt_long", calls := [[7], [1], [-1]]
     fns := [{ name := "attempt_long", params := [("n", none)], kind := .result, body := [local' "a" 1, get "x" (.var "n"), .bind "b" owner (lit owner 0 2), .tell "x" (.var "x"), get "y" (.plus (.var "n") (-2)), .bind "c" slot (lit slot 1 5), .tell "y" (.var "y"), .retNum (.plus (.var "y") 100)] }, half] },
   -- `defer` も、変数より先に実行する
   { name := "attempt_defer", calls := [[7], [1], [-1]]
     fns := [{ name := "attempt_defer", params := [("n", none)], kind := .result, body := [local' "a" 1, .defer (.say "d1"), get "x" (.var "n"), local' "b" 2, .defer (.say "d2"), get "y" (.plus (.var "n") (-2)), local' "c" 3, .defer (.say "d3"), .retNum (.plus (.var "x") 100)] }, half] },
   -- 入れ子のブロックとループの中から抜ける
   { name := "attempt_nested", calls := [[3], [0], [-1]]
     fns := [{ name := "attempt_nested", params := [("n", none)], kind := .result, body := [local' "a" 1, .forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [local' "b" 2, .block [.bind "c" res (.literal res 0 (.plus (.var "i") 10)), .addNum "n" (.lit (-1)), get "x" (.var "n"), .tell "x" (.var "x")], .tell "i" (.var "i")], .bind "d" res (r 4), .retNum (.lit 100)] }, half] },
   -- 引数を持つ関数から抜ける
   { name := "attempt_param", calls := [[1], [-1]]
     fns := [{ name := "attempt_param", params := [("n", none)], kind := .result, body := [local' "a" 1, .attempt "x" "attempt_param_of" [.own (moved "a"), .num (.var "n")], .tell "x" (.var "x"), .retNum (.var "x")] },
       { name := "attempt_param_of", params := [("v", some res), ("n", none)], kind := .result, body := [local' "b" 2, get "y" (.var "n"), .tell "y" (.var "y"), .retNum (.id (at' "v"))] }, half] },
   -- 続けて伝える
   { name := "attempt_chain", calls := [[1], [-1]]
     fns := [{ name := "attempt_chain", params := [("n", none)], kind := .result, body := [local' "a" 1, .attempt "x" "attempt_chain_b" [.num (.var "n")], .bind "z" res (r 9), .retNum (.var "x")] },
       { name := "attempt_chain_b", params := [("n", none)], kind := .result, body := [local' "b" 2, .attempt "x" "attempt_chain_c" [.num (.var "n")], .bind "z" res (r 8), .retNum (.plus (.var "x") 10)] },
       { name := "attempt_chain_c", params := [("n", none)], kind := .result, body := [local' "c" 3, get "x" (.var "n"), .bind "z" res (r 7), .retNum (.plus (.var "x") 10)] }, half] },
   -- 一時の値を含む文が、`?` で抜けないとき
   { name := "attempt_temp", calls := [[1]]
     fns := [{ name := "attempt_temp", params := [("n", none)], kind := .result, body := [local' "a" 1, get "x" (.first (mkBy (.var "n"))), .tell "x" (.var "x"), .retNum (.first (mkBy (.var "x")))] }, half] }]

/-- 変数の値を、`move` でリテラルの部分にする（所有者は、作った値になる） -/
def buildForms : List Form := [
  solo "build_record" [local' "a" 1, .bind "p" pair (.build pair 0 0 [moved "a", mk 2]), .say "one", local' "b" 3, .bind "o" owner (.build owner 0 4 [moved "b"]), local' "c" 5, .bind "m" mixed (.build mixed 0 0 [r 6, .literal wide 0 (.lit 7), moved "c"]), .say "two",
    .bind "n" nest (.build nest 0 8 [mk 9, moved "p", moved "o"]), .tell "n" (.id (at' "n" [1, 0])), .say "last"],
  solo "build_array" [local' "a" 1, local' "b" 2, .bind "xs" (.array 3 res) (.build (.array 3 res) 0 0 [moved "b", mk 3, moved "a"]), .tell "x" (.id (at' "xs" [0])), .bind "o" owner (call owner 0 10), .bind "ys" (.array 2 owner) (.build (.array 2 owner) 0 0 [moved "o", lit owner 0 20]), .say "last"],
  solo "build_enum" [local' "a" 1, .bind "s" slot (.build slot 1 0 [moved "a"]), .look (at' "s") slot "s", local' "b" 2, .bind "t" slot (.build slot 2 0 [.build pair 0 0 [moved "b", r 3]]), .look (at' "t") slot "t", .bind "u" slot (.build slot 3 0 [call owner 0 4]), .set (at' "s") (.build slot 0 0 []), .say "last"],
  -- 作った値を、そのまま引数、戻り値、代入の右辺に使う
  { name := "build_use"
    fns := [{ name := "build_use", body := [local' "a" 1, sink owner (.build owner 0 2 [moved "a"]), .say "one", .bind "p" pair (.call "build_use_of" [.num (.lit 10)]), .tell "p" (.id (at' "p" [0])), local' "b" 3, .set (at' "p") (.build pair 0 0 [moved "b", r 4]), .say "two", local' "c" 5, .discard (pass pair (.build pair 0 0 [moved "c", r 6])), .say "last"] },
      { name := "build_use_of", params := [("n", none)], kind := .own pair, body := [local' "x" 20, .bind "y" res (mkBy (.var "n")), local' "z" 21, .retOwn (.build pair 0 0 [moved "y", moved "x"])] }] }]

/-- `move` を付けない複製（文書は、両方の値のデストラクタが実行されると説明している） -/
def copyForms : List Form := [
  solo "copy_declare" [local' "a" 1, .bind "b" res (.copy (at' "a")), .setId (at' "b") (.lit 2), .bind "p" pair (.literal pair 0 (.lit 3)), .bind "w" pair (.copy (at' "p")), .setId (at' "w" [1]) (.lit 5), .bind "s" slot (lit slot 1 6), .bind "t" slot (.copy (at' "s")), .look (at' "t") slot "t", .say "last"],
  solo "copy_assign" [local' "a" 1, local' "b" 2, .set (at' "b") (.copy (at' "a")), .say "one", .bind "p" pair (.literal pair 0 (.lit 3)), .set (at' "p" [0]) (.copy (at' "a")), .say "two", .bind "c" res (.copy (at' "p" [1])), .setId (at' "c") (.lit 9), .say "last"],
  solo "copy_argument" [local' "a" 1, sink res (.copy (at' "a")), .say "one", .bind "p" pair (.literal pair 0 (.lit 3)), sink pair (.copy (at' "p")), .say "two", .bind "b" res (pass res (.copy (at' "p" [0]))), .setId (at' "b") (.lit 9), .say "last"],
  { name := "copy_return"
    fns := [{ name := "copy_return", body := [.bind "v" res (.call "copy_return_of" [.num (.lit 5)]), .setId (at' "v") (.lit 6), .say "last"] },
      { name := "copy_return_of", params := [("n", none)], kind := .own res, body := [local' "x" 1, .bind "a" res (.literal res 0 (.var "n")), .retOwn (.copy (at' "a"))] }] },
  solo "copy_array" [.bind "xs" (.array 2 res) (.literal (.array 2 res) 0 (.lit 1)), .bind "ys" (.array 2 res) (.copy (at' "xs")), .setId (at' "ys" [0]) (.lit 5), .say "last"]]

/-- 多くの変数と、深い入れ子 -/
def scaleForms : List Form := [
  solo "many_locals" ((List.range 40).map (fun (i : Nat) => local' s!"v{i}" (i + 1)) ++ [.say "last"]),
  solo "deep_blocks" [(List.range 12).foldr (init := Stmt.say "bottom") fun (i : Nat) inner => .block [local' s!"v{i}" (i + 1), inner, .tell "up" (.lit i)]],
  solo "deep_return" [(List.range 12).foldr (init := Stmt.branch (.same (.var "n") 1) [.ret] none) fun (i : Nat) inner => .block [local' s!"v{i}" (i + 1), inner, .tell "up" (.lit i)], .say "last"] [0, 1],
  solo "deep_loops" [local' "a" 1, .forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [.bind "b" res (.literal res 0 (.plus (.var "i") 10)),
    .forLoop (.num "j" (.lit 0)) (.less (.var "j") 3) (.addNum "j" (.lit 1)) [.bind "c" res (.literal res 0 (.plus (.var "j") 20)), .branch (.same (.var "j") 1) [.branch (.same (.var "i") 1) [.brk] none, .cont] none, .bind "d" res (.literal res 0 (.plus (.var "j") 30)), .tell "j" (.var "j")], .tell "i" (.var "i")], .say "last"],
  solo "long_loop" [.num "s" (.lit 0), .forLoop (.num "i" (.lit 0)) (.less (.var "i") 40) (.addNum "i" (.lit 1)) [.bind "a" res (mkBy (.plus (.var "i") 100)), .addNum "s" (.id (at' "a"))], .tell "s" (.var "s")]]

def forms : List Form := tempForms ++ paramForms ++ returnForms ++ placeForms ++ enumForms ++ buildForms ++ copyForms ++ attemptForms ++ scaleForms

def formCases : List ExecCase := forms.map Form.toCase

-- 期待する値を定められなかった検査は無い
#guard formCases.all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
