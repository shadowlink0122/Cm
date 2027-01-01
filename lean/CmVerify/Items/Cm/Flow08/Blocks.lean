import CmVerify.Gen.Flow

/-!
# CM-FLOW-08 のうち、ブロックの種類と、ブロックから抜ける方法

`defer` を登録したブロックの種類と、ブロックから抜ける方法を組み合わせて、実行する時機と順序を確かめる。
-/

namespace CmVerify.Items.Cm.Flow08

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Kind)

/-- ブロックの種類 -/
inductive Place where
  | thenPart
  | elsePart
  | elseIf
  | block
  | whileBody
  | forBody
  | inBody
  | arm
  | case
  | must
  deriving Repr, BEq, Inhabited

def Place.all : List (Place × String) :=
  [(.thenPart, "if"), (.elsePart, "else"), (.elseIf, "else_if"), (.block, "block"), (.whileBody, "while"), (.forBody, "for"), (.inBody, "for_in"), (.arm, "arm"), (.case, "case"), (.must, "must")]

/-- ブロックから抜ける方法 -/
inductive Way where
  /-- 最後の文まで進む -/
  | finish
  | ret
  | brk
  | cont
  deriving Repr, BEq, Inhabited

def Way.all : List (Way × String) := [(.finish, "end"), (.ret, "return"), (.brk, "break"), (.cont, "continue")]

def Way.stmts : Way → List Stmt
  | .finish => [.mark "stay"]
  | .ret => [back ("x" * 100)]
  | .brk => [.brk]
  | .cont => [.cont]

/-- 本体が `body` のブロックを持つ文（`x` と `i` は、いつもこのブロックを通るように使う。`tag` は、新しい変数の名前に付ける） -/
def Place.wrap (k : Place) (tag : String) (body : List Stmt) : List Stmt :=
  let w := s!"w{tag}"
  match k with
  | .thenPart => [.branch [(lt "i" 9, body)] (some [.mark "never"])]
  | .elsePart => [.branch [(gt "i" 9, [.mark "never"])] (some body)]
  | .elseIf => [.branch [(gt "i" 9, [.mark "never"]), (lt "i" 9, body)] (some [.mark "never"])]
  | .block => [.block body]
  -- 2回だけ反復する
  | .whileBody => [.decl w 0, .whileLoop (lt w 2) (.step w true :: body)]
  | .forBody => [.forLoop (some (w, 0)) (some (lt w 2)) (some (.step w true)) body]
  | .inBody => [.forIn w (.these .literal [5, 6]) body]
  | .arm => [.matchOn "i" [(.pats [.one 7], none, [.mark "never"]), (.any, none, body)]]
  | .case => [.switchOn "i" [([.one 7], [.mark "never"]), ([.range 0 5], body)] none]
  | .must => [.must body]

/-- `case` の中の `break` は、抜ける先を定めた文書が無い -/
def allowed (k : Place) (w : Way) : Bool := !(k == .case && w == .brk)

/-- 前後に `defer` を持つブロックの本体（`i` が `x` のときだけ、途中で抜ける。抜けた後ろの `defer` は登録されない） -/
def middle (tag : String) (w : Way) : List Stmt :=
  [.defer (.print s!"{tag} first" "i"), .defer (.block [.mark s!"{tag} second", .update "n" .add 1]), when (eq "i" "x") ([.defer (.mark s!"{tag} leaving")] ++ w.stmts),
    .defer (.print s!"{tag} third" "n"), .mark s!"{tag} body"]

/-- 3回反復するループの中に、`inner` を置いた関数を、抜ける反復の番号を変えて呼び出すプログラム -/
def around (name : String) (inner : List Stmt) : Prog :=
  { name, entry := name, inputs := [[-1], [0], [1], [2]]
    fns := [{ name, params := ["x"]
              body := [.decl "n" 0, .defer (.print "function" "n"), countUp "i" 3 ([.defer (.print "loop" "i")] ++ inner ++ [.print "after" "n"]), .defer (.mark "late"), .mark "end", back "n"] }] }

/-- ブロックの種類と、抜ける方法の全ての組 -/
def blockProgs : List Prog :=
  Place.all.flatMap fun (k, kn) => Way.all.filterMap fun (w, wn) => if allowed k w then some (around s!"{kn}_{wn}" (k.wrap "a" (middle "a" w))) else none

/-- 2段のブロックの、内側から抜けるもの（`break` と `continue` は、内側がループでも `case` でもないものだけで、外側のブロックやループから抜ける） -/
def nestedProgs : List Prog :=
  Place.all.flatMap fun (o, on) => Place.all.flatMap fun (k, kn) => [(Way.ret, "return"), (.brk, "break"), (.cont, "continue")].filterMap fun (w, wn) =>
    let passes := k == .thenPart || k == .block || k == .arm || k == .must
    if w != .ret && !passes || !allowed o w then none
    else some (around s!"in_{on}_{kn}_{wn}" (o.wrap "a" ([.defer (.print "outer first" "i")] ++ k.wrap "b" (middle "b" w) ++ [.defer (.print "outer last" "n"), .mark "outer body"])))

/-! ## 関数の本体 -/

/-- 関数の本体に直接書いた `defer` -/
def functionProgs : List Prog :=
  let one := fun (name : String) (body : List Stmt) (inputs : List Int) => ({ name, entry := name, fns := [say, { name, params := ["x"], body }], inputs := inputs.map ([·]) } : Prog)
  [ one "function_order" [.defer (.mark "3rd"), .defer (.mark "2nd"), .defer (.mark "1st"), .mark "start", back "x"] [0, 5],
    -- 途中の `return` では、それまでに登録したものだけを実行する
    one "function_early"
      [.defer (.mark "a"), when (eq "x" 0) [back 10], .defer (.mark "b"), when (eq "x" 1) [back 20], .defer (.mark "c"), when (eq "x" 2) [.defer (.mark "d"), back 30], back 40] [0, 1, 2, 3],
    -- 戻り値の式は、`defer` の前に評価する
    one "function_value" [.decl "r" "x", .defer (.set "r" 100), .defer (.print "r" "r"), .update "r" .add 5, back "r"] [0, 7],
    one "function_value_call" [.defer (.eval (saying 1 0)), back (saying 2 "x")] [0, 7],
    one "function_value_expression" [.decl "r" "x", .defer (.update "r" .mul 0), back (("r" : Expr) * 2 + 1)] [0, 7],
    -- 登録した後に変わった変数は、変わった後の値を読む
    one "function_later_value" [.decl "r" "x", .defer (.print "at exit" "r"), .print "now" "r", .set "r" (("r" : Expr) + 10), .print "now" "r", back 0] [0, 7],
    -- 後に登録した `defer` が変えた変数を、先に登録した `defer` が読む
    one "function_chain" [.decl "r" "x", .defer (.print "third" "r"), .defer (.update "r" .mul 2), .defer (.update "r" .add 3), back "r"] [0, 7],
    -- 実行されなかった分岐の中の `defer` は、登録されない
    one "function_not_taken" [when (gt "x" 100) [.defer (.mark "never")], ifElse (gt "x" 5) [.defer (.mark "big"), .mark "in"] [.defer (.mark "small"), .mark "in"], .mark "end", back "x"] [0, 7, 101],
    -- 呼び出した関数の `defer` は、その関数から戻るときに実行する
    { name := "function_recursive", entry := "function_recursive", inputs := [[0], [3]]
      fns := [{ name := "function_recursive", params := ["x"]
                body := [.defer (.print "leave" "x"), .print "enter" "x", when (le "x" 0) [back 0], .decl "r" (.call "function_recursive" [("x" : Expr) - 1]), back (("r" : Expr) + "x")] }] } ]

/-- 1つのブロックに `n` 個の `defer` を並べた関数（途中の `return` で、登録した数が変わる。実行した順は、グローバル変数の値で見分ける） -/
def manyProg (n : Nat) : Prog :=
  let name := s!"many_{n}"
  let seen := s!"seen_{n}"
  { name, entry := name, globals := [(seen, 0)], inputs := span (-1) (n + 1), calls := .counted
    fns := [{ name := s!"stack_{n}", params := ["x"]
              body := (List.range n).flatMap (fun (k : Nat) => [when (eq "x" (.lit k)) [back (.lit k)], .defer (.set seen ((.var seen : Expr) * 3 % 1000 + .lit k))]) ++ [back (-1)] },
            { name, params := ["x"], body := [.set seen 1, .eval (.call s!"stack_{n}" ["x"]), .print "seen" (.var seen), back 0] }] }

def manyProgs : List Prog := [5, 20, 40].map manyProg

/-! ## `?` による早期の `return` -/

/-- 偶数なら `100` を足した値を返し、奇数なら `10` 倍した値を持つ失敗を返す関数 -/
def checked (kind : Kind) (name : String) : Fn :=
  { name, params := ["v"], kind, body := [.defer (.print "checked" "v"), when (ne (("v" : Expr) % 2) 0) [.fail ("v" * 10)], back (("v" : Expr) + 100)] }

/-- 入れ子のブロックの中の `?` で、関数から抜けるもの -/
def attemptProgs : List Prog :=
  [(Kind.option, "option"), (.result, "result")].flatMap fun (kind, kn) => Place.all.map fun (k, name) =>
    let name := s!"attempt_{kn}_{name}"
    { name, entry := name, inputs := [[0], [1], [2], [5]]
      fns := [checked kind s!"checked_{kn}",
        { name, params := ["x"], kind
          body := [.defer (.mark "function"), .decl "r" 0,
            countUp "i" 2 ([.defer (.print "loop" "i")] ++
              k.wrap "a" [.defer (.print "first" "r"), .set "r" (.attempt s!"checked_{kn}" [("x" : Expr) + "i"]), .defer (.print "second" "r"), .mark "body"] ++ [.print "after" "r"]),
            .defer (.mark "late"), back "r"] }] }

end CmVerify.Items.Cm.Flow08
