import CmVerify.Spec.Flow

/-!
# 制御の流れの意味論の確認

文書の例の出力と、評価器の結果が同じになることを、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Flow.Test

open CmVerify.Spec.Flow

/-- 仮引数が `x` だけの `void` の関数 `f` を呼び出したときの、標準出力の行 -/
def shown (body : List Stmt) (x : Int := 0) (more : List Fn := []) : Option (List String) :=
  (run ({ name := "f", params := ["x"], body, kind := .void } :: more) [] "f" [x]).map (·.lines)

/-- 仮引数が `x` だけの、`int` を返す関数 `f` の戻り値 -/
def value (body : List Stmt) (x : Int := 0) (more : List Fn := []) : Option Int :=
  (run ({ name := "f", params := ["x"], body } :: more) [] "f" [x]).bind (·.value)

/-- 上から順の整数で数える `for (int i = 0; i < limit; i++)` -/
def upTo (limit : Int) (body : List Stmt) : Stmt :=
  .forLoop (some ("i", .lit 0)) (some (.bin .lt (.var "i") (.lit limit))) (some (.step "i" true)) body

def x : Expr := .var "x"
def i : Expr := .var "i"
def say (k v : Int) : Expr := .call "say" [.lit k, .lit v]
def sayFn : Fn := { name := "say", params := ["k", "v"], body := [.print "say" (.var "k"), .ret (some (.var "v"))] }

/-! ## 分岐（`docs/tutorials/ja/basics/control-flow.md`） -/

/-- 「基本的なif文」の例 -/
def grade : List Stmt :=
  [.branch [(.bin .ge x (.lit 90), [.mark "A"]), (.bin .ge x (.lit 80), [.mark "B"]), (.bin .ge x (.lit 70), [.mark "C"])] (some [.mark "F"])]

#guard shown grade 95 == some ["A"]
#guard shown grade 90 == some ["A"]
#guard shown grade 89 == some ["B"]
#guard shown grade 70 == some ["C"]
#guard shown grade 69 == some ["F"]
-- `else` が無く、どの条件も偽なら、何も実行しない
#guard shown [.branch [(.bin .gt x (.lit 0), [.mark "Positive"])] none, .mark "end"] (-1) == some ["end"]
/-- 「三項演算子」の例（ネスト） -/
def sign : List Stmt :=
  [.ret (some (.cond (.bin .gt x (.lit 0)) (.lit 1) (.cond (.bin .lt x (.lit 0)) (.lit (-1)) (.lit 0))))]

#guard [5, 0, -5].map (value sign ·) == [some 1, some 0, some (-1)]

/-! ## ループ -/

-- 「基本的なwhile」の例
#guard shown [.decl "i" (.lit 0), .whileLoop (.bin .lt i (.lit 5)) [.print "i" i, .step "i" true]] ==
  some ["i 0", "i 1", "i 2", "i 3", "i 4"]
-- 「無限ループ」の例
#guard shown [.decl "i" (.lit 0), .whileLoop (.bool true) [.print "i" i, .step "i" true, .branch [(.bin .ge i (.lit 3), [.brk])] none], .mark "end"] ==
  some ["i 0", "i 1", "i 2", "end"]
-- 「continue」の例（`for` では、次の反復の前に `i++` を実行する）
#guard shown [upTo 6 [.branch [(.bin .ne (.bin .mod i (.lit 2)) (.lit 0), [.cont])] none, .print "i" i]] == some ["i 0", "i 2", "i 4"]
-- 「初期化式なし」の例と、条件と更新を省いた形
#guard shown [.decl "i" (.lit 0), .forLoop none (some (.bin .lt i (.lit 3))) (some (.step "i" true)) [.print "i" i], .print "end" i] ==
  some ["i 0", "i 1", "i 2", "end 3"]
#guard shown [.forLoop (some ("i", .lit 0)) none none [.branch [(.bin .ge i (.lit 2), [.brk])] none, .print "i" i, .step "i" true]] == some ["i 0", "i 1"]
-- 「範囲ベースfor」（反復の対象の式は、1回だけ評価する）
#guard shown [.forIn "i" (.these .literal [10, 20, 30]) [.branch [(.bin .eq i (.lit 20), [.cont])] none, .print "i" i]] == some ["i 10", "i 30"]
#guard shown [.forIn "i" (.upto .made (say 1 2)) [.print "i" i]] 0 [sayFn] == some ["say 1", "i 0", "i 1"]
#guard shown [.forIn "i" (.upto .range x) [.print "i" i], .mark "end"] 0 == some ["end"]
-- 内側の `break` は、内側のループだけを抜ける
#guard shown [upTo 2 [.whileLoop (.bool true) [.mark "in", .brk], .print "i" i]] == some ["in", "i 0", "in", "i 1"]
-- ループの中の `return`
#guard value [.whileLoop (.bool true) [.step "x" true, .branch [(.bin .gt x (.lit 9), [.ret (some x)])] none]] 3 == some 10
-- 終わらないループは評価できない
#guard shown [.whileLoop (.bool true) []] == none

/-! ## `switch` と `match` -/

/-- 「複合パターン」の例 -/
def compound : List Stmt :=
  [.switchOn x [([.range 1 5, .one 10, .range 20 30], [.mark "Matched"])] (some [.mark "Not matched"])]

#guard [0, 1, 5, 6, 10, 19, 20, 30, 31].map (shown compound ·) ==
  [0, 1, 1, 0, 1, 0, 1, 1, 0].map fun k => some [if k == 1 then "Matched" else "Not matched"]
-- 先に書いた `case` だけを実行し、次の `case` へは進まない
#guard shown [.switchOn x [([.one 1], [.mark "One"]), ([.one 1, .one 2], [.mark "Two"])] none] 1 == some ["One"]
#guard shown [.switchOn x [([.one 1], [.mark "One"])] none, .mark "end"] 7 == some ["end"]
/-- 10.15節の例 -/
def size : List Stmt :=
  [.matchOn x [(.pats [.one 1], none, [.mark "one"]), (.bind "n", some (.bin .gt (.var "n") (.lit 100)), [.print "big" (.var "n")]),
    (.any, none, [.mark "small"])]]

#guard [1, 200, 3].map (shown size ·) == [some ["one"], some ["big 200"], some ["small"]]

/-- 式形式の `match`（`match.md` の「評価順と束縛」の `clamp` の形） -/
def clamp : Expr :=
  .select (say 1 0) [(.pats [.one 5], none, .lit 50), (.bind "v", some (.bin .gt x (.lit 100)), .lit 100), (.bind "v", none, .bin .add (.var "v") x)]

-- 判別式は1回だけ評価し、ガードが偽なら次のアームへ進む（束縛の名前は、外側の変数と重ならない）
#guard shown [.print "r" clamp] 250 [sayFn] == some ["say 1", "r 100"]
#guard shown [.print "r" clamp] 42 [sayFn] == some ["say 1", "r 42"]
#guard value [.ret (some (.select x [(.pats [.one 1, .range 3 5], none, .lit 7), (.any, none, .lit 8)]))] 4 == some 7

-- アームの値の中に置ける式形式の `match` は、判別式が呼び出しを含まないものだけである
#guard value [.ret (some (.select x [(.pats [.one 1], none, .select x [(.any, none, .lit 7)]), (.any, none, .lit 8)]))] 1 == some 7
#guard value [.ret (some (.select x [(.pats [.one 1], none, .select (say 1 2) [(.any, none, .lit 7)]), (.any, none, .lit 8)]))] 1 [sayFn] == none

/-! ## `&&`、`||`、三項演算子が評価する側 -/

#guard shown [.branch [(.and (say 1 0) (say 2 1), [.mark "yes"])] (some [.mark "no"])] 0 [sayFn] == some ["say 1", "no"]
#guard shown [.branch [(.and (say 1 1) (say 2 1), [.mark "yes"])] (some [.mark "no"])] 0 [sayFn] == some ["say 1", "say 2", "yes"]
#guard shown [.branch [(.or (say 1 1) (say 2 0), [.mark "yes"])] (some [.mark "no"])] 0 [sayFn] == some ["say 1", "yes"]
#guard shown [.set "x" (.cond (say 1 0) (say 2 5) (say 3 6)), .print "x" x] 0 [sayFn] == some ["say 1", "say 3", "x 6"]

/-! ## `defer`（`control-flow.md` の「defer文」と、`CANONICAL_SPEC.md` の10.5節） -/

#guard shown [.defer (.mark "3rd"), .defer (.mark "2nd"), .defer (.mark "1st"), .mark "Start"] == some ["Start", "1st", "2nd", "3rd"]

/-- 「分岐内のdefer」の例 -/
def branchDefer : List Stmt :=
  [.branch [(.bin .gt x (.lit 0), [.defer (.mark "positive done"), .mark "positive"])] none, .mark "end"]

#guard shown branchDefer 1 == some ["positive", "positive done", "end"]
#guard shown branchDefer (-1) == some ["end"]
-- 早期の脱出では、内側のブロックから順に実行する。戻り値の式は、`defer` の前に評価する
#guard run [{ name := "f", params := ["x"], body :=
    [.defer (.print "outer" x), .defer (.set "x" (.lit 100)), .block [.defer (.print "inner" x), .ret (some x)]] }] [] "f" [7] ==
  some { lines := ["inner 7", "outer 100"], outcome := .value 7, globals := [] }
-- ループの本体の `defer` は、反復ごとに実行する
#guard shown [upTo 3 [.defer (.print "d" i), .branch [(.bin .eq i (.lit 1), [.cont])] none, .print "i" i]] ==
  some ["i 0", "d 0", "d 1", "i 2", "d 2"]
-- `must` の本体も、ブロックである
#guard shown [.must [.defer (.mark "d"), .set "x" (.lit 5)], .print "x" x] == some ["d", "x 5"]

/-! ## `?` 演算子（`docs/tutorials/ja/types/enums.md`） -/

/-- 「Result型」の例の `safe_divide` の形（`0` で割るときに `Err` を返す） -/
def checked (kind : Kind) : Fn :=
  { name := "checked", params := ["v"], kind
    body := [.branch [(.bin .eq (.var "v") (.lit 0), [.fail (.lit 9)])] none, .ret (some (.bin .add (.var "v") (.lit 1)))] }

/-- 「?演算子（エラー伝播）」の例の `calc` の形（途中で返すときも、登録した `defer` を実行する） -/
def chained (kind : Kind) (x : Int) : Option Result :=
  run [{ name := "f", params := ["x"], kind, body :=
    [.defer (.mark "done"), .decl "q" (.attempt "checked" [.var "x"]), .print "q" (.var "q"),
      .block [.defer (.mark "inner"), .set "q" (.attempt "checked" [.bin .sub (.var "q") (.lit 5)])], .ret (some (.bin .mul (.var "q") (.lit 10)))] },
    checked kind] [] "f" [x]

#guard chained .result 0 == some { lines := ["done"], outcome := .fail 9, globals := [] }
#guard chained .result 4 == some { lines := ["q 5", "inner", "done"], outcome := .fail 9, globals := [] }
#guard chained .result 7 == some { lines := ["q 8", "inner", "done"], outcome := .value 40, globals := [] }
-- `None` は、中の値を持たない
#guard chained .option 4 == some { lines := ["q 5", "inner", "done"], outcome := .fail 0, globals := [] }
-- `int` を返す関数の中では使えない
#guard chained .int 7 == none
-- `Option` を返す関数の `?` は、`Result` を返す関数の中では使えない（逆も同じである）
#guard [(Kind.option, Kind.result), (.result, .option), (.result, .result)].map (fun (inner, outer) =>
    (run [{ name := "f", params := ["x"], kind := outer, body := [.ret (some (.attempt "checked" [x]))] }, checked inner] [] "f" [1]).isSome) ==
  [false, false, true]

/-! ## 戻り値と、評価できない場合 -/

-- 10.13節: `return` を実行せずに末尾へ到達したときの戻り値
#guard value [.branch [(.bin .gt x (.lit 0), [.ret (some (.lit 5))])] none] 1 == some 5
#guard value [.branch [(.bin .gt x (.lit 0), [.ret (some (.lit 5))])] none] 0 == some 0
-- `int` のあふれ
#guard value [.ret (some (.bin .add x (.lit 1)))] 2147483647 == none
#guard value [.ret (some (.bin .add x (.lit 1)))] 2147483646 == some 2147483647
-- 左右のどちらを先に評価するかで、出力の順が変わる式
#guard value [.ret (some (.bin .add (say 1 2) (say 3 4)))] 0 [sayFn] == none
#guard value [.ret (some (.bin .add (say 1 2) x))] 5 [sayFn] == some 7
-- 余りの符号は、被除数と同じである
#guard [(7, 3), (-7, 3), (7, -3), (-7, -3)].map (fun (a, b) => value [.ret (some (.bin .mod x (.lit b)))] a) == [some 1, some (-1), some 1, some (-1)]
#guard value [.ret (some (.bin .mod x (.lit (-1))))] (-2147483648) == some 0
#guard value [.ret (some (.bin .mod x (.lit 0)))] 5 == none
-- 見えている変数と同じ名前の宣言（隣のブロックで使った名前は、もう一度使える）
#guard shown [.decl "y" (.lit 1), .block [.decl "y" (.lit 2)]] == none
#guard shown [.block [.decl "y" (.lit 1), .print "y" (.var "y")], .decl "y" (.lit 2), .print "y" (.var "y")] == some ["y 1", "y 2"]
-- `for` の更新に書けない文
#guard shown [.forLoop none (some (.bin .lt x (.lit 1))) (some (.block [.step "x" true])) []] == none
-- `case` の中の `break`
#guard shown [.whileLoop (.bool true) [.switchOn x [([.one 1], [.brk])] none]] 1 == none

end CmVerify.Spec.Flow.Test
