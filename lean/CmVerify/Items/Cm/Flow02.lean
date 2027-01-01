import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow02.Stack
import CmVerify.Items.Cm.Flow02.Text

/-!
# CM-FLOW-02 ループと、ループから抜ける文

`while`、`for`、`for-in` が、決まった回数だけ、決まった順に本体を実行し、`break`、`continue`、`return` が、決まった場所へ進むことを確かめる。
期待値は `CmVerify/Spec/Flow.lean` の評価器で求める。

| 検査 | 内容 |
|---|---|
| `example_*` | `docs/tutorials/ja/basics/control-flow.md` の、ループの節の例 |
| `<ループ>_<本体>` | ループの14の書き方（`Loop`）と、本体の12の形（`Jump`）の全ての組み合わせ |
| `<外側>_<内側>_<抜け方>` | 2段のループの、内側か外側で抜ける形 |
| `count_*` | 条件、更新、反復の対象の式を評価する回数 |
| `random_*` | 疑似乱数で作った、ループ、`if`、途中の `return` を組み合わせた関数 |
| `stack_*` | 本体で一時的な値を作る、300万回のループ（`CmVerify/Items/Cm/Flow02/Stack.lean`） |
| その他 | `CmVerify/Items/Cm/Flow02/Text.lean` の表（要素の型、数える変数の型、回数の多いループなど） |
-/

namespace CmVerify.Items.Cm.Flow02

open CmVerify.Gen
open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Kind Form Items Op)

/-- 関数が1つのプログラム（関数の名前は検査の名前と同じにする） -/
def one (name : String) (params : List String) (body : List Stmt) (inputs : List (List Int)) (kind : Kind := .int)
    (calls : Calls := .listed) (more : List Fn := []) : Prog :=
  { name, fns := more ++ [{ name, params, body, kind }], entry := name, inputs, calls }

/-! ## 文書の例 -/

/-- 例のうち、`int` の変数だけで書けるもの（文字列、構造体の配列、`iter()` の例は `Text.lean` に置く） -/
def examples : List Prog :=
  [ one "example_while" ["i"] [.whileLoop (lt "i" 5) [.print "i" "i", .step "i" true]] [[0], [4], [5], [9]] (kind := .void),
    one "example_forever" ["last"]
      [.decl "count" 0, .whileLoop (.bool true) [.print "count" "count", .step "count" true, when (ge "count" "last") [.brk]], .print "after" "count"]
      [[5], [1], [0]] (kind := .void),
    one "example_until" ["limit"]
      [.decl "sum" 0, .decl "i" 0, .whileLoop (lt "sum" "limit") [.update "sum" .add "i", .step "i" true], .print "Sum:" "sum"]
      [[100], [1], [0], [-5]] (kind := .void),
    one "example_for" []
      [countUp "i" 5 [.print "i" "i"], .decl "j" 0, .forLoop none (some (lt "j" 5)) (some (.step "j" true)) [.print "j" "j"], .print "after" "j",
        countUp "i" 3 [.print "again" "i"], .decl "i" 100, .print "i" "i"] [[]] (kind := .void),
    one "example_continue" []
      [countUp "i" 10 [when (ne ("i" % 2) 0) [.cont], .print "i" "i"],
        .decl "n" 0, .whileLoop (lt "n" 10) [.step "n" true, when (ne ("n" % 2) 0) [.cont], .print "n" "n"]] [[]] (kind := .void),
    one "example_break" []
      [.decl "i" 0, .whileLoop (.bool true) [when (ge "i" 5) [.brk], .print "i" "i", .step "i" true],
        countUp "j" 10 [when (eq "j" 5) [.brk], .print "j" "j"]] [[]] (kind := .void),
    one "example_table" ["n"]
      [.forLoop (some ("i", 1)) (some (le "i" "n")) (some (.step "i" true))
        [.forLoop (some ("j", 1)) (some (le "j" "n")) (some (.step "j" true)) [.print "p" ("i" * "j")], .mark ""]] [[3], [1], [0]] (kind := .void),
    one "example_found" ["target"]
      [.decl "found" 0,
        .forLoop (some ("i", 0)) (some (.and (lt "i" 10) (eq "found" 0))) (some (.step "i" true))
          [countUp "j" 10 [when (eq ("i" * "j") "target") [.print "i" "i", .print "j" "j", .set "found" 1, .brk]]], back "found"]
      [[42], [0], [81], [11]],
    one "example_fizzbuzz" ["last"]
      [.forLoop (some ("i", 1)) (some (le "i" "last")) (some (.step "i" true))
        [.branch [(eq ("i" % 15) 0, [.mark "FizzBuzz"]), (eq ("i" % 3) 0, [.mark "Fizz"]), (eq ("i" % 5) 0, [.mark "Buzz"])] (some [.print "i" "i"])]]
      [[31], [0]] (kind := .void),
    one "example_factorial" ["n"]
      [.decl "result" 1, .forLoop (some ("i", 1)) (some (le "i" "n")) (some (.step "i" true)) [.update "result" .mul "i"], back "result"]
      ([5, 10, 12, 1, 0].map ([·])),
    one "example_prime" ["n"]
      [when (lt "n" 2) [back 0],
        .forLoop (some ("i", 2)) (some (le ("i" * "i") "n")) (some (.step "i" true)) [when (eq ("n" % "i") 0) [back 0]], back 1]
      (span (-1) 32) (calls := .counted) ]

/-! ## ループの書き方と、本体の形の組み合わせ -/

/-- `0` から `n - 1` までの整数で反復するループの書き方（`forDown` だけは、逆の順に反復する） -/
inductive Loop where
  /-- `while (i + 1 < n) { i++; … }` -/
  | whileUp
  /-- `while (true) { i++; if (i >= n) { break; } … }` -/
  | whileTrue
  /-- `for (int i = 0; i < n; i++)` -/
  | forUp
  /-- `for (int i = n - 1; i >= 0; i--)` -/
  | forDown
  /-- `for (int i = 0; i < n * 3; i += 3)`（本体では、3で割った数の代わりに、別に数えた番号を使う） -/
  | forStep
  /-- `int i = 0; for (; i < n; i++)` -/
  | forOuter
  /-- `for (int i = 0; ; i++) { if (i >= n) { break; } … }` -/
  | forNoCond
  /-- `for (int i = -1; i + 1 < n; ) { i++; … }` -/
  | forNoNext
  /-- `for (;;) { i++; if (i >= n) { break; } … }` -/
  | forBare
  /-- `for (int i in [0, 1, 2, 3])`（`n` 回を超えたら `break` する） -/
  | inLiteral
  /-- 固定長の配列の変数（`n` 回を超えたら `break` する） -/
  | inArray
  /-- スライスの変数 -/
  | inSlice
  /-- `for (int i in range(0, n))` -/
  | inRange
  /-- `for (int i in Upto { max: n })` -/
  | inIterator
  deriving Repr, BEq

def Loop.all : List (Loop × String) :=
  [(.whileUp, "while"), (.whileTrue, "while_true"), (.forUp, "for"), (.forDown, "for_down"), (.forStep, "for_step"), (.forOuter, "for_outer"),
    (.forNoCond, "for_no_cond"), (.forNoNext, "for_no_next"), (.forBare, "for_bare"), (.inLiteral, "in_literal"), (.inArray, "in_array"),
    (.inSlice, "in_slice"), (.inRange, "in_range"), (.inIterator, "in_iterator")]

/-- 変数 `i` で `n` 回反復する文の並び -/
def Loop.stmts (l : Loop) (i : String) (n : Expr) (body : List Stmt) : List Stmt :=
  let past := when (ge i n) [.brk]
  match l with
  | .whileUp => [.decl i (-1), .whileLoop (lt (i + 1) n) (.step i true :: body)]
  | .whileTrue => [.decl i (-1), .whileLoop (.bool true) (.step i true :: past :: body)]
  | .forUp => [countUp i n body]
  | .forDown => [.forLoop (some (i, n - 1)) (some (ge i 0)) (some (.step i false)) body]
  | .forStep =>
    let k := i ++ "3"
    [.decl i (-1), .forLoop (some (k, 0)) (some (lt k (n * 3))) (some (.update k .add 3)) (.step i true :: body)]
  | .forOuter => [.decl i 0, .forLoop none (some (lt i n)) (some (.step i true)) body]
  | .forNoCond => [.forLoop (some (i, 0)) none (some (.step i true)) (past :: body)]
  | .forNoNext => [.forLoop (some (i, -1)) (some (lt (i + 1) n)) none (.step i true :: body)]
  | .forBare => [.decl i (-1), .forLoop none none none (.step i true :: past :: body)]
  | .inLiteral => [.forIn i (.these .literal [0, 1, 2, 3]) (past :: body)]
  | .inArray => [.forIn i (.these .array [0, 1, 2, 3]) (past :: body)]
  | .inSlice => [.forIn i (.upto .slice n) body]
  | .inRange => [.forIn i (.upto .range n) body]
  | .inIterator => [.forIn i (.upto .iterator n) body]

/-- ループの後でも、数えた変数を読めるかどうか -/
def Loop.outlives : Loop → Bool
  | .whileUp | .whileTrue | .forStep | .forOuter | .forBare => true
  | _ => false

/-- 本体の形（`i` は反復の番号、`k` は抜ける番号） -/
inductive Jump where
  /-- 抜けない -/
  | plain
  /-- 途中で `break` する -/
  | stop
  /-- 途中で `continue` する -/
  | skip
  /-- 途中で `return` する -/
  | leave
  /-- 本体の先頭で `break` する -/
  | stopFirst
  /-- `k` より前は、いつも `continue` する -/
  | skipUntil
  /-- `continue` と `break` の両方を持つ -/
  | both
  /-- `else` の中で `break` する -/
  | elseStop
  /-- `switch` の `case` の中で `continue` と `return` をする -/
  | inSwitch
  /-- `match` のアームの中で `continue` と `break` をする -/
  | inMatch
  /-- いつも `break` する -/
  | always
  /-- 最後の文が `continue` である -/
  | last
  deriving Repr, BEq

def Jump.all : List (Jump × String) :=
  [(.plain, "plain"), (.stop, "stop"), (.skip, "skip"), (.leave, "leave"), (.stopFirst, "stop_first"), (.skipUntil, "skip_until"), (.both, "both"),
    (.elseStop, "else_stop"), (.inSwitch, "in_switch"), (.inMatch, "in_match"), (.always, "always"), (.last, "last")]

def Jump.body : Jump → List Stmt :=
  let top := Stmt.print "top" "i"
  let bottom := Stmt.print "bottom" "i"
  let add := Stmt.update "s" .add ("i" + 1)
  fun
  | .plain => [top, add, bottom]
  | .stop => [top, when (eq "i" "k") [.mark "stop", .brk], add, bottom]
  | .skip => [top, when (eq "i" "k") [.mark "skip", .cont], add, bottom]
  | .leave => [top, when (eq "i" "k") [.mark "leave", back ("s" + 1000)], add, bottom]
  | .stopFirst => [when (eq "i" "k") [.brk], add, bottom]
  | .skipUntil => [top, when (lt "i" "k") [.cont], add, bottom]
  | .both => [when (eq ("i" % 2) 0) [.cont], when (gt "i" "k") [.brk], add, bottom]
  | .elseStop => [ifElse (lt "i" "k") [.mark "below", add] [.mark "stop", .brk], bottom]
  | .inSwitch => [.switchOn ("i" - "k") [([.one 0], [.mark "skip", .cont]), ([.one 2], [back ("s" + 2000)])] (some [.mark "else"]), add, bottom]
  | .inMatch =>
    [.matchOn ("i" - "k") [(.pats [.one 0], none, [.mark "skip", .cont]), (.pats [.one 2], none, [.mark "stop", .brk]), (.any, none, [.mark "other"])],
      add, bottom]
  | .always => [top, add, .brk]
  | .last => [top, add, .cont]

/-- 反復の回数と、抜ける番号の組 -/
def pairs : List (List Int) := [[0, 0], [1, 0], [3, 0], [3, 1], [3, 2], [4, 9], [4, -1]]

def matrix : List Prog :=
  Loop.all.flatMap fun (l, loopName) => Jump.all.zipIdx.map fun ((j, jumpName), at_) =>
    let after := if l.outlives then [Stmt.print "after" "i"] else []
    one s!"{loopName}_{jumpName}" ["n", "k"] ([.decl "s" 0] ++ l.stmts "i" "n" j.body ++ after ++ [back "s"]) pairs
      (calls := if at_ % 2 == 0 then .looped else .listed)

/-! ## 2段のループ -/

/-- 2段のループの、抜ける場所 -/
inductive Nested where
  /-- 内側で `break` する -/
  | innerStop
  /-- 内側で `continue` する -/
  | innerSkip
  /-- 内側で `return` する -/
  | innerLeave
  /-- 内側のループの後で、外側を `break` する -/
  | outerStop
  /-- 内側のループの前で、外側を `continue` する -/
  | outerSkip
  /-- 内側で変数に記録して `break` し、外側で変数を見て `break` する -/
  | flag
  deriving Repr, BEq

def Nested.all : List (Nested × String) :=
  [(.innerStop, "inner_stop"), (.innerSkip, "inner_skip"), (.innerLeave, "inner_leave"), (.outerStop, "outer_stop"), (.outerSkip, "outer_skip"), (.flag, "flag")]

/-- 外側の本体（`inner` は、内側のループにする関数） -/
def Nested.body (inner : List Stmt → List Stmt) : Nested → List Stmt :=
  let cell := Stmt.print "cell" ("i" * 10 + "j")
  let add := Stmt.update "s" .add ("i" * 10 + "j")
  let hit := eq ("i" + "j") "k"
  let row := Stmt.print "row" "i"
  fun
  | .innerStop => inner [when hit [.mark "stop", .brk], cell, add] ++ [row]
  | .innerSkip => inner [when hit [.mark "skip", .cont], cell, add] ++ [row]
  | .innerLeave => inner [when hit [.mark "leave", back ("s" + 1000)], cell, add] ++ [row]
  | .outerStop => inner [cell, add] ++ [when (eq "i" "k") [.mark "stop", .brk], row]
  | .outerSkip => [when (eq "i" "k") [.mark "skip", .cont]] ++ inner [cell, add] ++ [row]
  | .flag => inner [when hit [.set "f" 1, .brk], cell, add] ++ [when (eq "f" 1) [.mark "stop", .brk], row]

def nested : List Prog :=
  let kinds : List (Loop × String) := [(.whileUp, "while"), (.forUp, "for"), (.inSlice, "in")]
  kinds.flatMap fun (o, outer) => kinds.flatMap fun (i, inner) => Nested.all.map fun (n, how) =>
    one s!"{outer}_{inner}_{how}" ["k"]
      ([.decl "s" 0] ++ (if n == .flag then [.decl "f" 0] else []) ++ o.stmts "i" 3 (n.body (i.stmts "j" 3)) ++ [back "s"])
      [[0], [1], [2], [3], [9]] (calls := .looped)

/-! ## 評価する回数 -/

def counts : List Prog :=
  let mk := fun (name : String) (body : List Stmt) => one s!"count_{name}" ["n"] body [[0], [1], [3]] (more := [say])
  [ mk "while_cond" [.decl "i" 0, .whileLoop (lt (saying 1 "i") "n") [.print "i" "i", .step "i" true], back "i"],
    mk "while_break" [.decl "i" 0, .whileLoop (lt (saying 1 "i") "n") [.step "i" true, when (eq "i" 2) [.brk]], back "i"],
    mk "for_parts" [.decl "s" 0, .forLoop (some ("i", saying 1 0)) (some (lt (saying 2 "i") "n")) (some (.update "i" .add (saying 3 1)))
      [.print "i" "i", .update "s" .add "i"], back "s"],
    mk "for_continue" [.forLoop (some ("i", 0)) (some (lt (saying 2 "i") "n")) (some (.update "i" .add (saying 3 1))) [when (eq "i" 1) [.cont], .print "i" "i"], back 7],
    mk "for_break" [.forLoop (some ("i", 0)) (some (lt (saying 2 "i") "n")) (some (.update "i" .add (saying 3 1))) [when (eq "i" 1) [.brk], .print "i" "i"], back 8],
    mk "in_made" [.forIn "i" (.upto .made (saying 1 "n")) [.print "i" "i"], back 9],
    mk "in_range" [.forIn "i" (.upto .range (saying 1 "n")) [.print "i" "i"], back 10],
    mk "in_iterator" [.forIn "i" (.upto .iterator (saying 1 "n")) [.print "i" "i"], back 11] ]

/-! ## 疑似乱数で作る関数 -/

def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { loops := true, early := true }
  match level with
  | .quick => programs g "random" 20261227 60
  | .full => programs g "random" (20261227 + seed) 300

/-! ## まとまり -/

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

def batches (level : Level) (seed : Nat) : List Batch :=
  let of := fun (ps : List Prog) => ps.filterMap (·.toCase)
  [{ name := "examples", cases := of examples }] ++ grouped "matrix" 12 (of matrix) ++ grouped "nested" 18 (of nested) ++
  [{ name := "counts", cases := of counts }, { name := "stack", cases := stackCases }] ++ textBatches ++ grouped "random" 12 (of (randoms level seed))

def item : Item :=
  { id := "CM-FLOW-02"
    minCases := 400
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (examples ++ matrix ++ nested ++ counts).all fun p => p.toCase.isSome
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow02
