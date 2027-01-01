import CmVerify.Items.Cm.Flow02.Stack

/-!
# CM-FLOW-02 への追加: ループの中で、外の変数を使うラムダを渡しても、スタックの使用量が増えないこと

`docs/architecture/lowering/closures.md` は、外の変数の値を渡すための領域を、関数の入り口に置くと定めている（呼び出すたびに置くと、反復の回数だけスタックが伸びる）。

| 名前の始まり | 形 |
|---|---|
| `closure_<メソッド>_<入れ物>_<個数>` | 高階メソッドへ、外の変数を1個から5個使うラムダを渡す |
| `closure_call_` | ラムダを変数に入れて呼ぶ |

回数は、外の変数1つあたり8バイトでも、スタックの上限（8MB）を越える数にする。
-/

namespace CmVerify.Items.Cm.Flow02Closure

open CmVerify.Items.Cm.Flow02 (stackLoop odds)

/-- 本体で作る外の変数（`v0` は `i % 2`、`v1` は `1`、それより後は `0` である） -/
def outer (k : Nat) : List String := (List.range k).map fun j => s!"int v{j} = {if j == 0 then "i % 2" else if j == 1 then "1 - i % 1" else s!"i / {4000000 + j}"};"

/-- 外の変数の合計（奇数の反復では `k` が1なら `1`、2以上なら `2`、偶数の反復では `0` か `1`） -/
def total (k : Nat) : String := " + ".intercalate ((List.range k).map fun j => s!"v{j}")

/-- 全ての反復での、外の変数の合計の総和 -/
def sumAll (k : Nat) : Nat := odds + (if k ≥ 2 then CmVerify.Items.Cm.Flow02.stackRounds else 0)

/-- 高階メソッド（名前、`@` を外の変数の合計にした、整数になる式、値が合計の何倍と、定数の和になるか） -/
def methods : List (String × String × Nat × Nat) := [
  ("reduce", "xs.reduce((int t, int x) => t + x * (@), 0)", 6, 0), ("some", "(xs.some((int x) => x + (@) > 3) ? 1 : 0)", 0, 0), ("every", "(xs.every((int x) => x + (@) < 4) ? 1 : 0)", 0, 0),
  ("find_index", "(xs.findIndex((int x) => x + (@) == 3) as int)", 0, 0) ]

/-- 1回の反復の値（`v` は外の変数の合計） -/
def each (m : String) (v : Nat) : Nat :=
  match m with
  | "reduce" => 6 * v
  | "some" => if 3 + v > 3 then 1 else 0
  | "every" => if 3 + v < 4 then 1 else 0
  | _ => 2 - v

/-- 偶数と奇数の反復の値の総和 -/
def sumOf (m : String) (k : Nat) : Nat :=
  let even := if k ≥ 2 then 1 else 0
  odds * (each m even + each m (even + 1))

def boxes : List (String × String) := [("slice", "int[] xs = [1, 2, 3];"), ("array", "int[3] xs = [1, 2, 3];")]

def methodCases : List ExecCase :=
  methods.flatMap fun (m, e, _, _) => boxes.flatMap fun (b, decl) => [1, 2, 5].map fun k =>
    let c := stackLoop "x" [] [decl, "long acc = 0;"] (outer k ++ [s!"acc = acc + {e.replace "@" (total k)};"]) "acc" (sumOf m k)
    { c with name := s!"closure_{m}_{b}_{k}" }

def callCases : List ExecCase := [1, 2, 5].map fun k =>
  let c := stackLoop "x" [] ["long acc = 0;"] (outer k ++ [s!"auto f = (int x) => x * ({total k});", "acc = acc + f(3);"]) "acc" (3 * sumAll k)
  { c with name := s!"closure_call_{k}" }

def cases : List ExecCase := methodCases ++ callCases

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "closure", cases }]

def item : Item := { id := "CM-FLOW-02", minCases := 27, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Flow02Closure
