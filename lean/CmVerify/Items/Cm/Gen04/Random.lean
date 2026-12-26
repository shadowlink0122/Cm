import CmVerify.Items.Cm.Gen04.Bodies

/-!
# CM-GEN-04 の、擬似乱数で作る本体の検査

検査ごとに、3つの値の仮引数と2つの `bool` の仮引数を持つジェネリック関数の本体を作り、2つの型引数で呼ぶ。

- 本体は、変数の宣言と代入、仮引数が2つまでのラムダの宣言（式の形と、ローカル変数を持つ文の形）を並べたものである
- 式は、変数、ラムダの呼び出し、三項演算子を、3段まで重ねる
- ラムダの本体は、仮引数、その時点で見えている変数、`bool` の仮引数を使う（ほかのラムダは使わない）
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.GenericClosure

namespace Random

/-- 乱数の状態と、見えている名前（値の変数、呼べる関数と引数の数）、次に付ける番号 -/
structure World where
  seed : Nat
  vals : List String
  fns : List (String × Nat)
  next : Nat := 0

abbrev Make := StateM World

/-- `n` より小さい乱数 -/
def below (n : Nat) : Make Nat := modifyGet fun w => ((lcgNext w.seed / 65536) % max n 1, { w with seed := lcgNext w.seed })

def oneOf [Inhabited α] (xs : List α) : Make α := do return xs[← below xs.length]!

def fresh (head : String) : Make String := modifyGet fun w => (s!"{head}{w.next}", { w with next := w.next + 1 })

/-- 値の式（`fns` は、呼べる関数） -/
def term (fns : List (String × Nat)) : Nat → Make Term
  | 0 => do return .var (← oneOf (← get).vals)
  | depth + 1 => do
    match ← below 5 with
    | 0 => return .var (← oneOf (← get).vals)
    | 1 =>
      let yes ← term fns depth
      let no ← term fns depth
      return .pick (← oneOf ["c", "d"]) yes no
    | _ =>
      let (f, n) ← oneOf fns
      match n with
      | 0 => return .call0 f
      | 1 => return .call1 f (← term fns depth)
      | _ =>
        let x ← term fns depth
        let y ← term fns depth
        return .call2 f x y

/-- 変数と三項演算子だけの式 -/
def plainTerm : Make Term := do
  if (← below 2) == 0 then return .var (← oneOf (← get).vals)
  let yes ← oneOf (← get).vals
  let no ← oneOf (← get).vals
  return .pick (← oneOf ["c", "d"]) (.var yes) (.var no)

/-- ラムダの宣言 -/
def lambda : Make Stmt := do
  let f ← fresh "f"
  let ps ← (List.range (← below 3)).mapM fun (_ : Nat) => fresh "p"
  let outer := (← get).vals
  modify fun w => { w with vals := ps ++ ps ++ w.vals }
  let mut body : List Stmt := []
  let count ← below 3
  for _ in List.range count do
    let e ← plainTerm
    let x ← fresh "t"
    body := body ++ [.bind x e]
    modify fun w => { w with vals := x :: w.vals }
  let result ← plainTerm
  modify fun w => { w with vals := outer, fns := (f, ps.length) :: w.fns }
  return .lambda f ps body result

/-- 本体の文を `n` 個作る -/
def stmts (n : Nat) : Make (List Stmt) := do
  let mut out : List Stmt := [← lambda]
  let mut locals : List String := []
  for _ in List.range n do
    match ← below 4 with
    | 0 => out := out ++ [← lambda]
    | 1 =>
      if locals.isEmpty then
        let e ← term (← get).fns 2
        let x ← fresh "v"
        out := out ++ [.bind x e]
        locals := x :: locals
        modify fun w => { w with vals := x :: w.vals }
      else
        let x ← oneOf locals
        out := out ++ [.assign x (← term (← get).fns 2)]
    | _ =>
      let e ← term (← get).fns 2
      let x ← fresh "v"
      out := out ++ [.bind x e]
      locals := x :: locals
      modify fun w => { w with vals := x :: w.vals }
  return out

/-- 4回の呼び出し（条件の全ての組） -/
def calls : List Call := [[true, true], [true, false], [false, true], [false, false]].map fun fs => ⟨[5, 6, 7], fs, []⟩

/-- 種から作る本体 -/
def build (name : String) (seed : Nat) : Shape :=
  let make : Make Shape := do
    let body ← stmts (3 + (← below 4))
    let result ← term (← get).fns 2
    return { name, vals := ["a", "b", "x"], flags := ["c", "d"], body, result }
  (make.run { seed, vals := ["a", "b", "x"], fns := [] }).1

/-- 種から順に作った本体のうち、呼び出しによって結果が変わる、最初のもの -/
def shape (name : String) (seed : Nat) : Shape :=
  let all := (List.range 20).map fun i => build name (seed * 7919 + i * 104729 + 13)
  (all.find? fun s => (dedup (calls.map s.outcome)).length ≥ 3).getD all[0]!

/-- 1つの本体を、2つの型引数で呼ぶ検査を、`n` 個作る -/
def cases (pool : List Kind) (seed n : Nat) : List ExecCase := (List.range n).map fun i =>
  let (a, b) := (pool[(i * 5 + seed) % pool.length]!, pool[(i * 7 + seed + 3) % pool.length]!)
  callCase s!"random{i + 1}" (shape s!"random{i + 1}" (seed * 1000 + i)) calls (if a.tag == b.tag then [a] else [a, b])

end Random

end CmVerify.Items.Cm.Gen04
