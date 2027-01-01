import CmVerify.Gen.Flow

/-!
# CM-FLOW-06 のうち、`&&`、`||`、三項演算子の組み合わせ

葉が4つまでの、`&&`、`||`、三項演算子の全ての組み合わせを式にし、葉を評価した順と回数を、葉の真偽の全ての組で確かめる。
項の多い `&&` と `||` の連鎖は、評価した項の数を数えて確かめる。
-/

namespace CmVerify.Items.Cm.Flow06

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Fn Stmt)

/-- 演算子の木 -/
inductive Tree where
  | leaf
  | and (a b : Tree)
  | or (a b : Tree)
  | cond (c a b : Tree)
  deriving Repr, BEq, Inhabited

def Tree.leaves : Tree → Nat
  | .leaf => 1
  | .and a b | .or a b => a.leaves + b.leaves
  | .cond c a b => c.leaves + a.leaves + b.leaves

/-- 葉が `n` 個の、全ての木（`fuel` は、木の深さの上限） -/
def trees (fuel n : Nat) : List Tree :=
  match fuel with
  | 0 => []
  | fuel + 1 =>
    if n ≤ 1 then [.leaf]
    else
      let split := (List.range (n - 1)).map fun i => (i + 1, n - 1 - i)
      split.flatMap (fun (i, j) => (trees fuel i).flatMap fun a => (trees fuel j).flatMap fun b => [.and a b, .or a b]) ++
      split.flatMap fun (i, rest) =>
        (List.range (rest - 1)).flatMap fun k =>
          (trees fuel i).flatMap fun c => (trees fuel (k + 1)).flatMap fun a => (trees fuel (rest - 1 - k)).map fun b => .cond c a b

/-- 木を式にする（葉は、左から順に、番号を出力してから仮引数の真偽を返す呼び出しである。`first` は、最初の葉の番号） -/
def Tree.expr (first : Nat) : Tree → Expr
  | .leaf => ne (saying first (.var s!"x{first}")) 0
  | .and a b => .and (a.expr first) (b.expr (first + a.leaves))
  | .or a b => .or (a.expr first) (b.expr (first + a.leaves))
  | .cond c a b => .cond (c.expr first) (a.expr (first + c.leaves)) (b.expr (first + c.leaves + a.leaves))

/-- `0` と `1` を `n` 個並べた、全ての組 -/
def bits : Nat → List (List Int)
  | 0 => [[]]
  | n + 1 => [0, 1].flatMap fun (b : Int) => (bits n).map (b :: ·)

/-- 式を書く場所を、番号で選ぶ（値は、どの場所でも `1` か `0` になる） -/
def holding (k : Nat) (e : Expr) : List Stmt :=
  match k % 5 with
  | 0 => [ifElse e [back 1] [back 0]]
  | 1 => [back (.cond e 1 0)]
  | 2 => [.decl "r" 0, .whileLoop e [.set "r" 1, .brk], back "r"]
  | 3 => [.decl "r" 1, ifElse (.not e) [.set "r" 0] [], back "r"]
  | _ => [.decl "r" 0, .forLoop none (some e) none [.update "r" .add 1, when (eq "r" 1) [back "r"]], back "r"]

/-- 1つの木の検査 -/
def treeProg (t : Tree) (k : Nat) : Prog :=
  let n := t.leaves
  let name := s!"tree_{n}_{k}"
  { name, fns := [say, { name, params := (List.range n).map fun i => s!"x{i + 1}", body := holding k (t.expr 1) }], entry := name, inputs := bits n
    calls := if n ≥ 4 then .looped else .listed }

def treeProgs : List Prog := [2, 3, 4].flatMap fun n => (trees 4 n).zipIdx.map fun (t, k) => treeProg t (k + 1)

-- 葉が2つから4つの木は、2個、9個、50個である
#guard (trees 4 2).length == 2 && (trees 4 3).length == 9 && (trees 4 4).length == 50
#guard ((trees 4 4).eraseDups).length == 50

/-- 真偽の値を、評価器を使わずに求める（葉の値は、左から順に並べる） -/
def Tree.truth (t : Tree) (xs : List Int) : Bool :=
  match t with
  | .leaf => xs.headD 0 != 0
  | .and a b => a.truth (xs.take a.leaves) && b.truth (xs.drop a.leaves)
  | .or a b => a.truth (xs.take a.leaves) || b.truth (xs.drop a.leaves)
  | .cond c a b => if c.truth (xs.take c.leaves) then a.truth ((xs.drop c.leaves).take a.leaves) else b.truth (xs.drop (c.leaves + a.leaves))

-- 評価器の戻り値は、木から直接求めた真偽と同じである
#guard
  [2, 3, 4].all fun n => (trees 4 n).zipIdx.all fun (t, k) =>
    match (treeProg t (k + 1)).outcomes with
    | some (outs, _) => outs.length == (bits n).length && (outs.zip (bits n)).all fun (ls, xs) => ls.getLast? == some (if t.truth xs then "= 1" else "= 0")
    | none => false

/-! ## 項の多い連鎖 -/

/-- 呼び出した回数を数えて、`x` が `k` より大きければ `1` を、そうでなければ `0` を返す関数 -/
def above : Fn := { name := "above", params := ["x", "k"], body := [.step "g" true, back (.cond (gt "x" "k") 1 0)] }

/-- 項の値 -/
def term (k : Nat) (positive : Bool) : Expr :=
  let e := Expr.call "above" ["x", .lit k]
  if positive then ne e 0 else eq e 0

/-- `n` 個の項を `&&`（`all` が真）か `||` でつないだ式の、評価した項の数と値を返す関数を、`x` を変えて呼び出すプログラム -/
def deepProg (n : Nat) (all : Bool) : Prog :=
  let name := s!"deep_{if all then "and" else "or"}_{n}"
  -- `&&` は `x > k` が偽になる項で、`||` は `x <= k` が真になる項で終わる
  let terms := (List.range n).map (term · all)
  let chain := terms.tail.foldl (fun a b => if all then .and a b else .or a b) (terms.headD (.bool true))
  { name, globals := [("g", 0)], fns := [above, { name, params := ["x"], body := [.set "g" 0, .decl "r" (.cond chain 1 0), back (("g" : Expr) * 10 + "r")] }], entry := name
    inputs := span (-1) (n + 3), calls := .counted }

def deepProgs : List Prog := [12, 60, 120].flatMap fun n => [deepProg n true, deepProg n false]

-- 評価した項の数は、`x` 番目の次の項までか、全ての項である
#guard
  [12, 60].all fun n => [true, false].all fun all =>
    match (deepProg n all).outcomes with
    | some (outs, _) =>
      outs == (span (-1) (n + 3)).map fun args =>
        let x : Int := args.headD 0
        let size : Int := n
        let count := if x < 0 then 1 else if x ≥ size then size else x + 1
        [s!"= {count * 10 + (if (x ≥ size) == all then 1 else 0)}"]
    | none => false

end CmVerify.Items.Cm.Flow06
