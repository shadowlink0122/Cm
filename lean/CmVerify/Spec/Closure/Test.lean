import CmVerify.Spec.Closure

/-!
# ラムダとキャプチャの意味論の確認

`CmVerify/Spec/Closure.lean` の定義が、チュートリアルの例と規則のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Closure.Test

open CmVerify.Spec.Closure

/-- 変数の値 -/
def v (x : String) : Expr := .var x
/-- 和 -/
def plus (a b : Expr) : Expr := .bin .add a b
/-- 積 -/
def times (a b : Expr) : Expr := .bin .mul a b

/-! ## チュートリアルの例 -/

/-- 「キャプチャになる変数」の例のラムダの本体 -/
def calcBody : List Stmt := [.declare .int "t" (times (v "v") (.lit 2)), .say (v "base"), .ret (plus (v "t") (v "base"))]

-- `v` と `t` はラムダ自身の変数で、`base` だけがキャプチャになる
#guard captures ["v"] calcBody == ["base"]
-- `base` が `10` のときは `10` と `16`、`20` にした後は `20` と `26` になる
#guard output [] [.declare .int "base" (.lit 10), .bind "calc" false ["v"] calcBody, .say (.call "calc" [.lit 3]),
  .assign "base" (.lit 20), .say (.call "calc" [.lit 3])] == some [10, 16, 20, 26]
-- ポインタのキャプチャ: `*px = 42;` が `x` へ届く
#guard output [] [.declare .int "x" (.lit 1), .declare .ptr "px" (.addr "x"), .bind "f" true [] [.store (v "px") (.lit 42)],
  .invoke (.call "f" []), .say (v "x")] == some [42]
-- 入れ子のラムダ: 内側だけが使う `a` を、外側も推移的にキャプチャする
#guard captures [] [.bind "inner" false [] [.ret (plus (v "a") (.lit 1))], .ret (.call "inner" [])] == ["a"]
#guard output [] [.declare .int "a" (.lit 5),
  .bind "outer" false [] [.bind "inner" false [] [.ret (plus (v "a") (.lit 1))], .ret (.call "inner" [])],
  .say (.call "outer" [])] == some [6]
-- 即時の呼び出しと、宣言の初期化でコピーした変数
#guard output [] [.declare .int "n" (.lit 7), .say (.now ["x"] [.ret (plus (v "x") (v "n"))] [.lit 1]),
  .bind "f" false ["y"] [.ret (plus (v "y") (v "n"))], .copy "g" "f", .say (.call "g" [.lit 1])] == some [8, 8]
-- 「基本構文」と「複数引数」
#guard output [] [.bind "double_it" false ["x"] [.ret (times (v "x") (.lit 2))], .say (.call "double_it" [.lit 5]),
  .bind "add" false ["a", "b"] [.ret (plus (v "a") (v "b"))], .say (.call "add" [.lit 3, .lit 4])] == some [10, 7]

/-! ## 規則 -/

-- 関数の仮引数とグローバル変数も、キャプチャになる
#guard output [("n", 3)] [.bind "f" false [] [.ret (v "n")], .say (.call "f" []), .assign "n" (.lit 4), .say (.call "f" [])] == some [3, 4]
-- キャプチャは使った順に並び、同じ名前は1回だけ現れる
#guard captures ["x"] [.ret (plus (v "b") (plus (v "a") (times (v "b") (v "x"))))] == ["b", "a"]
-- 宣言の前に使った名前は外側の変数で、宣言の後に使った名前は本体のローカル変数である
#guard captures [] [.declare .int "t" (v "u"), .ret (v "t")] == ["u"]
-- 呼び出しの途中の書き込みは、複製には届かない（ポインタ越しに元の変数を書き換えても、本体の `x` は呼び出した時点の値のままである）
#guard output [] [.declare .int "x" (.lit 1), .declare .ptr "p" (.addr "x"),
  .bind "f" false [] [.store (v "p") (.lit 9), .ret (v "x")], .say (.call "f" []), .say (v "x"), .say (.call "f" [])] == some [1, 9, 9]
-- 分岐の中の `return` は、本体を終える
#guard output [] [.bind "f" false ["x"] [.branch (v "x") (.lit 3) [.ret (.lit 1)] [], .ret (.lit 2)],
  .say (.call "f" [.lit 2]), .say (.call "f" [.lit 3])] == some [1, 2]

/-! ## 値を規定しないもの -/

#guard output [] [.say (plus (.lit 2147483647) (.lit 1))] == none
#guard output [] [.say (v "x")] == none
#guard output [] [.bind "f" false ["x"] [.ret (v "x")], .say (.call "f" [])] == none
/-- `x` が負のときだけ `return` する本体 -/
def halfBody : List Stmt := [.branch (v "x") (.lit 0) [.ret (.lit 1)] []]
#guard output [] [.bind "f" false ["x"] halfBody, .say (.call "f" [.lit (-5)])] == some [1]
-- `return` の無い経路で終わった呼び出しの値は、変数を通した呼び出しでも、即時の呼び出しでも、規定しない
#guard output [] [.bind "f" false ["x"] halfBody, .say (.call "f" [.lit 5])] == none
#guard output [] [.say (.now ["x"] halfBody [.lit 5])] == none
-- 値を捨てる呼び出しは、`return` の無い経路で終わってよい
#guard output [] [.bind "f" false ["x"] halfBody, .invoke (.call "f" [.lit 5]), .invoke (.now ["x"] halfBody [.lit 5]), .say (.lit 3)] == some [3]
-- 再代入の後の値は、この定義では扱わない
#guard output [] [.bind "f" false [] [.ret (.lit 1)], .rebind "f" [] [.ret (.lit 2)], .say (.call "f" [])] == none

/-! ## 拒否される形 -/

-- キャプチャした変数への代入
#guard diagnose [] [.declare .int "x" (.lit 1), .bind "f" true [] [.assign "x" (.lit 42)]] == [.assignsCapture "x"]
-- 自分の仮引数とローカル変数へは代入できる
#guard diagnose [] [.bind "f" true ["x"] [.assign "x" (.lit 42), .declare .int "t" (.lit 1), .assign "t" (.lit 2)]] == []
-- 外側で見えている変数と同じ名前の仮引数
#guard diagnose [] [.declare .int "x" (.lit 1), .bind "f" false ["x"] [.ret (times (v "x") (.lit 2))]] == [.redeclares "x"]
-- 後で宣言した変数とは重ならない
#guard diagnose [] [.bind "f" false ["x"] [.ret (v "x")], .declare .int "x" (.lit 1)] == []
-- キャプチャ付きクロージャへの再代入
#guard diagnose [] [.declare .int "two" (.lit 2), .declare .int "three" (.lit 3), .bind "f" false ["x"] [.ret (times (v "x") (v "two"))],
  .rebind "f" ["y"] [.ret (times (v "y") (v "three"))]] == [.rebinds "f"]
-- キャプチャ付きクロージャのキャプチャ（内側のラムダだけが使う形も同じ）
#guard diagnose ["base"] [.bind "g" false ["x"] [.ret (plus (v "x") (v "base"))], .bind "h" false ["y"] [.ret (.call "g" [v "y"])]] == [.capturesClosure "g"]
#guard (diagnose ["base"] [.bind "g" false ["x"] [.ret (plus (v "x") (v "base"))],
  .bind "h" false ["y"] [.bind "i" false ["z"] [.ret (.call "g" [v "z"])], .ret (.call "i" [v "y"])]]).contains (.capturesClosure "g")
-- キャプチャしないラムダは、キャプチャできる
#guard diagnose [] [.bind "g" false ["x"] [.ret (v "x")], .bind "h" false ["y"] [.ret (.call "g" [v "y"])]] == []
#guard Reject.message (.assignsCapture "x") == "Cannot assign to captured variable 'x' inside a closure"
#guard Reject.message (.redeclares "x") == "Variable 'x' is already declared in an enclosing scope"

end CmVerify.Spec.Closure.Test
