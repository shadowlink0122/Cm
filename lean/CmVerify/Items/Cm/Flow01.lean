import CmVerify.Gen.Flow.Random
import CmVerify.Spec.Flow.Test

/-!
# CM-FLOW-01 `if` の連鎖と入れ子

`if`、`else if`、`else`、三項演算子が、条件を上から順に1回ずつ調べ、条件のとおりの枝だけを1回実行することを、浅い形から数百段の深さまで確かめる。
期待値は `CmVerify/Spec/Flow.lean` の評価器で求める。

| 検査 | 内容 |
|---|---|
| `example_*` | `docs/tutorials/ja/basics/control-flow.md` の「if文」と「三項演算子」の例 |
| `tree_*` | 深さ2までの `if` の全ての形（`else` の有無と、入れ子の位置の12通り）。3つの条件の真偽の全ての組で呼び出す |
| `fixed_*` | 値がコンパイルのときに決まる条件を、連鎖と入れ子の中に置いた形 |
| `order_*` | 条件に、出力をする関数や、グローバル変数を変える関数の呼び出しを書いた形（条件を調べる順と回数） |
| `<形>_<段の数>` | 深い連鎖と入れ子（形は `Shape` の表） |
| `random_*` | 疑似乱数で作った、`if`、三項演算子、途中の `return` を組み合わせた関数 |
-/

namespace CmVerify.Items.Cm.Flow01

open CmVerify.Gen
open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Kind)

/-- 関数が1つのプログラム（関数の名前は検査の名前と同じにする） -/
def one (name : String) (params : List String) (body : List Stmt) (inputs : List (List Int)) (kind : Kind := .int)
    (calls : Calls := .listed) : Prog :=
  { name, fns := [{ name, params, body, kind }], entry := name, inputs, calls }

/-! ## 文書の例 -/

def examples : List Prog :=
  [ one "example_grade" ["score"]
      [.branch [(ge "score" 90, [.mark "Grade: A"]), (ge "score" 80, [.mark "Grade: B"]), (ge "score" 70, [.mark "Grade: C"]),
        (ge "score" 60, [.mark "Grade: D"])] (some [.mark "Grade: F"])]
      ([100, 90, 89, 85, 80, 79, 70, 69, 60, 59, 0, -1].map ([·])) (kind := .void) (calls := .looped),
    one "example_conditions" ["x"]
      [when (gt "x" 0) [.mark "Positive"], when (eq ("x" % 2) 0) [.mark "Even"], when (.and (ge "x" 5) (le "x" 15)) [.mark "Between 5 and 15"]]
      ([10, 5, 4, 15, 16, 0, -3, -8].map ([·])) (kind := .void) (calls := .looped),
    one "example_nested" ["age", "license"]
      [ifElse (ge "age" 18) [ifElse (ne "license" 0) [.mark "Can drive"] [.mark "Need license"]] [.mark "Too young"]]
      [[25, 1], [25, 0], [18, 1], [17, 1], [17, 0]] (kind := .void),
    one "example_ternary" ["a", "b"]
      [.decl "max" (.cond (gt "a" "b") "a" "b"), .print "max" "max",
        back (.cond (gt "a" 0) 1 (.cond (lt "a" 0) (-1) 0))]
      [[10, 20], [20, 10], [5, 5], [0, -7], [-5, -6]] ]

/-! ## 深さ2までの全ての形 -/

/-- `if` の木（`none` は `else` が無いことを表す） -/
inductive Tree where
  | leaf
  | node (yes : Tree) (no : Option Tree)

/-- 深さ `d` までの全ての木 -/
def trees : Nat → List Tree
  | 0 => [.leaf]
  | d + 1 =>
    let sub := trees d
    .leaf :: sub.flatMap fun yes => (none :: sub.map some).map (.node yes)

/-- 木をCmの文にする（条件は、段の番号の順に `a`、`b`、`c` を使い、葉では番号を出す） -/
def Tree.stmts : Tree → List Expr → Nat → List Stmt × Nat
  | .leaf, _, k => ([.mark s!"leaf {k}"], k + 1)
  | .node yes no, conds, k =>
    let (ys, k) := yes.stmts (conds.drop 1) k
    let c := ne (conds.headD (.var "a")) 0
    match no with
    | none => ([when c ys, .mark s!"after {k}"], k + 1)
    | some no =>
      let (ns, k) := no.stmts (conds.drop 1 |>.reverse) k
      ([ifElse c ys ns, .mark s!"after {k}"], k + 1)

/-- 3つの条件の真偽の全ての組 -/
def bits3 : List (List Int) := [0, 1].flatMap fun a => [0, 1].flatMap fun b => [0, 1].map fun c => [a, b, c]

/-- 外側の条件は `a`、内側の条件は `then` の側が `b`、`else` の側が `c` である -/
def treeProgs : List Prog :=
  ((trees 2).filter fun t => match t with | .leaf => false | _ => true).zipIdx.map fun (t, i) =>
    one s!"tree_{i + 1}" ["a", "b", "c"] (t.stmts [.var "a", .var "b", .var "c"] 1).1 bits3 (kind := .void) (calls := if i % 2 == 0 then .looped else .listed)

/-! ## 値がコンパイルのときに決まる条件 -/

def fixed : List Prog :=
  let inputs : List (List Int) := [[0], [1], [2], [9]]
  [ -- 先頭の条件が偽
    one "fixed_first_false" ["x"]
      [.branch [(gt 1 2, [.mark "never"]), (eq "x" 1, [.mark "one"])] (some [.mark "other"])] inputs (kind := .void),
    -- 途中の条件が真（後の枝には来ない）
    one "fixed_middle_true" ["x"]
      [.branch [(eq "x" 1, [.mark "one"]), (.bool true, [.mark "rest"]), (eq "x" 2, [.mark "never"])] (some [.mark "never"])] inputs (kind := .void),
    -- 全ての条件が偽で、`else` が無い
    one "fixed_all_false" ["x"]
      [.branch [(.bool false, [.mark "never"]), (lt 3 3, [.mark "never"])] none, .print "x" "x"] inputs (kind := .void),
    -- 変数へ入れた定数で決まる条件
    one "fixed_known_variable" ["x"]
      [.decl "k" 5, ifElse (gt "k" 3) [ifElse (gt "k" "x") [.set "k" ("k" + 1)] [.set "k" ("k" - 1)]] [.set "k" 100], back "k"] inputs,
    -- 中身の無い枝
    one "fixed_empty" ["x"]
      [.branch [(eq "x" 0, []), (eq "x" 1, [.mark "one"])] (some []), ifElse (gt "x" 1) [] [.mark "small"], back ("x" * 2)] inputs,
    -- 同じ条件を2回書く（2つ目の枝には来ない）
    one "fixed_repeated" ["x"]
      [.branch [(gt "x" 1, [.mark "first"]), (gt "x" 1, [.mark "never"])] (some [.mark "small"])] inputs (kind := .void),
    -- 枝の中で、条件に使った変数を変える（後の枝の条件は評価し直さない）
    one "fixed_changed_in_branch" ["x"]
      [.branch [(eq "x" 0, [.set "x" 1]), (eq "x" 1, [.set "x" 2]), (eq "x" 2, [.set "x" 3])] (some [.set "x" 4]),
        when (eq "x" 1) [.set "x" 10], when (eq "x" 10) [.set "x" 20], back "x"] inputs ]

/-! ## 条件を調べる順と回数 -/

/-- グローバル変数 `g` に `d` を足して、足した後の値を返す関数 -/
def bump : Fn := { name := "bump", params := ["d"], body := [.update "g" .add "d", back "g"] }

/-- 真になった条件より後ろの条件は、調べない -/
def order : List Prog :=
  let is := fun (k : Int) (n : Int) => eq (saying k "x") (.lit n)
  let mk := fun (name : String) (body : List Stmt) =>
    ({ name, fns := [say, { name, params := ["x"], body }], entry := name, inputs := [[0], [1], [2], [9]] } : Prog)
  [ mk "order_chain" [.branch [(is 1 0, [.mark "a"]), (is 2 1, [.mark "b"]), (is 3 2, [.mark "c"])] (some [.mark "d"]), back 7],
    mk "order_nested" [ifElse (is 1 0) [.mark "a"] [ifElse (is 2 1) [.mark "b"] [ifElse (is 3 2) [.mark "c"] [.mark "d"]]], back 7],
    { name := "order_count", globals := [("g", 0)]
      fns := [bump, { name := "order_count", params := ["x"], body :=
        [.branch [(eq (.call "bump" [1]) "x", [.mark "first"]), (eq (.call "bump" [1]) "x", [.mark "second"]), (eq (.call "bump" [1]) "x", [.mark "third"])]
          (some [.mark "none"]), back "g"] }]
      entry := "order_count", inputs := [[1], [3], [6], [0], [9]] } ]

/-! ## 深い連鎖と入れ子 -/

/-- 深い形 -/
inductive Shape where
  /-- `else if` の連鎖。枝ごとに違う値を入れる -/
  | chain
  /-- `else if` の連鎖。全ての枝で同じ値を入れ、`else` だけ違う値を入れる -/
  | same
  /-- `else if` の連鎖。枝の中で `return` する -/
  | exits
  /-- `else` の中に `if` を入れ子にする -/
  | elses
  /-- `then` の側に入れ子にし、どの段にも `else` を付ける -/
  | nest
  /-- `then` の側に入れ子にし、`else` を付けない。通った段の数を数える -/
  | count
  /-- 三項演算子の入れ子。段ごとに違う値を選ぶ -/
  | ternary
  /-- 三項演算子の入れ子。全ての段で同じ値を選び、最後だけ違う値を選ぶ -/
  | ternarySame
  deriving Repr, BEq

def Shape.name : Shape → String
  | .chain => "chain"
  | .same => "same"
  | .exits => "exits"
  | .elses => "elses"
  | .nest => "nest"
  | .count => "count"
  | .ternary => "ternary"
  | .ternarySame => "ternary_same"

/-- `k` 番目の枝の値（隣の枝の値、枝の番号、変数の最初の値の `0` の、どれとも違う値にする） -/
def mark (k : Nat) : Expr := .lit (k * 7 + 3)

/-- `n` 段の関数の本体 -/
def Shape.body (s : Shape) (n : Nat) : List Stmt :=
  let ks := List.range n
  let is := fun (k : Nat) => eq "x" (.lit k)
  let over := fun (k : Nat) => gt "x" (.lit k)
  let stored := fun (inner : List Stmt) => [Stmt.decl "r" 0] ++ inner ++ [back "r"]
  match s with
  | .chain => stored [.branch (ks.map fun k => (is k, [.set "r" (mark k)])) (some [.set "r" (-1)])]
  | .same => stored [.branch (ks.map fun k => (is k, [.set "r" 1])) (some [.set "r" 2])]
  | .exits => [.branch (ks.map fun k => (is k, [back (mark k)])) none, back (-1)]
  | .elses => stored (ks.foldr (fun k inner => [ifElse (is k) [.set "r" (mark k)] inner]) [.set "r" (-1)])
  | .nest => stored (ks.foldr (fun k inner => [ifElse (over k) inner [.set "r" (mark k)]]) [.set "r" 9999])
  | .count => stored (ks.foldr (fun k inner => [when (over k) (.step "r" true :: inner)]) [.set "r" ("r" + 1000)])
  | .ternary => [back (ks.foldr (fun k inner => .cond (is k) (mark k) inner) (-1))]
  | .ternarySame => [back (ks.foldr (fun k inner => .cond (is k) 1 inner) 2)]

/-- 全ての段に当たる値と、前後の、どの段にも当たらない値 -/
def Shape.inputs (n : Nat) : List (List Int) := span (-3) (n + 6)

/--
形と段の数（2つ目の並びは、`full` のときだけ足す段の数）。
`-O1` 以上のコンパイルの時間は、段の数の2乗より速く増えるので、100段を超えるものは、形ごとに多くても1つずつにする。
-/
def depths : List (Shape × List Nat × List Nat) :=
  [ (.chain, [2, 12, 60, 130], [200]),
    (.same, [2, 12, 60, 150], [130]),
    (.exits, [2, 12, 60, 200], [300]),
    (.elses, [2, 12, 60], [130]),
    (.nest, [2, 12, 60, 130], [200]),
    (.count, [2, 12, 60], [130]),
    (.ternary, [2, 12, 60, 130], [160]),
    (.ternarySame, [2, 12, 60, 150], [130]) ]

/-- 段の数と、プログラムの組 -/
def deep (level : Level) : List (Nat × Prog) :=
  depths.flatMap fun (s, ns, more) => (match level with | .quick => ns | .full => ns ++ more).map fun n =>
    (n, one s!"{s.name}_{n}" ["x"] (s.body n) (Shape.inputs n) (calls := if n == 2 then .listed else .counted))

/-! ## 疑似乱数で作る関数 -/

/-- `quick` では、いつも同じ関数を使う（種を変えたいときは `full` で動かす） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { ternary := true, early := true }
  match level with
  | .quick => programs g "random" 20261226 60
  | .full => programs g "random" (20261226 + seed) 300

/-! ## まとまり -/

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

def batches (level : Level) (seed : Nat) : List Batch :=
  let small := (deep level).filter (·.1 ≤ 12)
  -- 深いものは、コンパイルに時間がかかるので、1つずつ別のプログラムにする
  let large := (deep level).filter (·.1 > 12)
  [ { name := "examples", cases := examples.filterMap (·.toCase) },
    { name := "trees", cases := treeProgs.filterMap (·.toCase) },
    { name := "fixed", cases := fixed.filterMap (·.toCase) },
    { name := "order", cases := order.filterMap (·.toCase) },
    { name := "shallow", cases := small.filterMap (·.2.toCase) } ] ++
  large.filterMap (fun (_, p) => p.toCase.map fun c => { name := s!"deep-{"-".intercalate (p.name.splitOn "_")}", cases := [c] }) ++
  grouped "random" 12 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-01"
    minCases := 116
    exec := batches }

-- 手で書いたプログラムは、全て評価できる
#guard (examples ++ treeProgs ++ fixed ++ order ++ (deep .full).map (·.2)).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- 深い形の期待値を、評価器を使わずに求めた値と比べる
#guard (Shape.inputs 60).all fun args =>
  let x := args.headD 0
  let within := 0 ≤ x && x < 60
  let result := fun (s : Shape) => (CmVerify.Spec.Flow.run [{ name := "f", params := ["x"], body := s.body 60 }] [] "f" args).bind (·.value)
  result .chain == some (if within then x * 7 + 3 else -1) && result .same == some (if within then 1 else 2) &&
  result .exits == result .chain && result .elses == result .chain && result .ternary == result .chain && result .ternarySame == result .same &&
  result .nest == some (if x ≤ 0 then 3 else if x < 60 then x * 7 + 3 else 9999) &&
  result .count == some (if x ≤ 0 then 0 else if x < 60 then x else 1060)

end CmVerify.Items.Cm.Flow01
