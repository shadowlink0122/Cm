import CmVerify.Spec.GenericClosure

/-!
# ジェネリックの本体の中のラムダの意味論の確認
-/

namespace CmVerify.Spec.GenericClosure.Test

open CmVerify.Spec.GenericClosure

/-- 変数 `a` と `b`、条件 `c`、実引数をそのまま返す関数 `same` が見える状態 -/
def env (c : Bool) : Env Nat where
  vars := fun x => [("a", 1), ("b", 2)].lookup x
  flags := fun x => if x == "c" then some c else none
  fns := fun f => if f == "same" then some (.named fun xs => xs.head?) else none

def v (x : String) : Term := .var x

/-- 結果（`c` が真のときと、偽のとき） -/
def both (body : List Stmt) (result : Term) : Option Nat × Option Nat := (run 30 (env true) body result, run 30 (env false) body result)

-- 仮引数を返すラムダと、キャプチャした変数を返すラムダ
#guard both [.lambda "f" ["y"] [] (v "y")] (.call1 "f" (v "b")) == (some 2, some 2)
#guard both [.lambda "f" [] [] (v "b")] (.call0 "f") == (some 2, some 2)

-- キャプチャした値は、呼び出した時点の値である
#guard both [.bind "w" (v "a"), .lambda "f" [] [] (v "w"), .assign "w" (v "b")] (.call0 "f") == (some 2, some 2)
#guard both [.bind "w" (v "a"), .lambda "f" [] [] (v "w"), .bind "r" (.call0 "f"), .assign "w" (v "b")] (v "r") == (some 1, some 1)

-- 三項演算子は、条件の仮引数で選ぶ
#guard both [.lambda "f" ["p", "q"] [] (.pick "c" (v "p") (v "q"))] (.call2 "f" (v "a") (v "b")) == (some 1, some 2)

-- ラムダの本体の宣言と代入は、外側の変数を変えない
#guard both [.lambda "f" ["y"] [.bind "t" (v "y"), .assign "t" (v "b")] (v "t"), .bind "r" (.call1 "f" (v "a"))] (v "a") == (some 1, some 1)

-- 内側のラムダは、外側のラムダの仮引数をキャプチャする
#guard both [.lambda "f" ["y"] [.lambda "g" [] [] (v "y")] (.call0 "g")] (.call1 "f" (v "b")) == (some 2, some 2)

-- 名前の付いた関数を、ラムダの中から呼ぶ
#guard both [.lambda "f" ["y"] [] (.call1 "same" (v "y"))] (.call1 "f" (v "b")) == (some 2, some 2)

-- 見えない名前、個数の合わない実引数、宣言の無い変数への代入の結果は、定めない
#guard both [] (v "z") == (none, none)
#guard both [] (.call0 "f") == (none, none)
#guard both [.lambda "f" ["y"] [] (v "y")] (.call0 "f") == (none, none)
#guard both [.assign "z" (v "a")] (v "a") == (none, none)
#guard both [.lambda "f" ["y"] [.bind "t" (v "y")] (v "t")] (v "t") == (none, none)

end CmVerify.Spec.GenericClosure.Test
