import CmVerify.Gen.Basic
import CmVerify.Items.Cm.Builtin06.Script

/-!
# CM-BUILTIN-06 の、疑似乱数の検査

`random_`: 出力、`assert`、`panic`、ループ、分岐を組み合わせた関数を、いくつかの引数で順に呼び出す。
どの呼び出しの、どの文で止まるか（または止まらないか）を、同じ組み立ての動作の並びから求める。
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Assert (Act)

abbrev Roll := StateM Nat
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

/-- ソースの行と、変数の値（`n` と、使えるループの変数）から動作の並びを求める関数 -/
structure Piece where
  code : List String
  acts : (String → Int) → List Act
  deriving Inhabited

/-- 変数と小さい数の比較（式と値） -/
def comparison (vars : List String) : Roll (String × ((String → Int) → Bool)) := do
  let v := vars[← roll vars.length]!
  let k : Int := (← roll 9 : Nat)
  match ← roll 4 with
  | 0 => pure (s!"{v} != {k}", fun env => env v != k)
  | 1 => pure (s!"{v} < {k + 6}", fun env => env v < k + 6)
  | 2 => pure (s!"{v} * 2 >= {k - 4}", fun env => env v * 2 ≥ k - 4)
  | _ => pure (s!"({v} + {k}) % 5 != 4", fun env => (env v + k) % 5 != 4)

/-- 1つの文（`depth` は、あと何段まで入れ子にできるか） -/
def piece (vars : List String) (id : Nat) : Nat → Roll Piece
  | 0 => do
    let v := vars[← roll vars.length]!
    match ← roll 5 with
    | 0 => pure { code := [s!"print(\"{id}:\");"], acts := fun _ => [.out s!"{id}:"] }
    | 1 => pure { code := [s!"println({v});"], acts := fun env => [.out s!"{env v}\n"] }
    | 2 | 3 =>
      let (e, value) ← comparison vars
      pure { code := [s!"assert({e}, \"m{id} \{{v}}\");"], acts := fun env => [.assert (value env) s!"m{id} {env v}"] }
    | _ =>
      let (e, value) ← comparison vars
      pure { code := [s!"if (!({e})) \{", s!"    panic(\"p{id} \{{v}}\");", "}"], acts := fun env => if value env then [] else [.panic s!"p{id} {env v}"] }
  | depth + 1 => do
    match ← roll 4 with
    | 0 =>
      let x := s!"i{id}"
      let count := (← roll 3) + 2
      let a ← piece (x :: vars) (id * 3 + 1) depth
      let b ← piece (x :: vars) (id * 3 + 2) depth
      pure { code := [s!"for (int {x} = 0; {x} < {count}; {x}++) \{"] ++ (a.code ++ b.code).map ("    " ++ ·) ++ ["}"]
             acts := fun env => (List.range count).flatMap fun (i : Nat) => let inner := fun name => if name == x then (i : Int) else env name; a.acts inner ++ b.acts inner }
    | 1 =>
      let (e, value) ← comparison vars
      let a ← piece vars (id * 3 + 1) depth
      let b ← piece vars (id * 3 + 2) depth
      pure { code := [s!"if ({e}) \{"] ++ a.code.map ("    " ++ ·) ++ ["} else {"] ++ b.code.map ("    " ++ ·) ++ ["}"], acts := fun env => if value env then a.acts env else b.acts env }
    | _ =>
      let a ← piece vars (id * 3 + 1) depth
      let b ← piece vars (id * 3 + 2) depth
      pure { code := a.code ++ b.code, acts := fun env => a.acts env ++ b.acts env }

/-- 1つの検査（関数を1つ作り、3つの引数で順に呼び出す） -/
def randomCase (seed k : Nat) : ExecCase :=
  let gen : Roll ExecCase := do
    let mut pieces : List Piece := []
    for j in List.range 3 do
      pieces := pieces ++ [← piece ["n"] (j + 1) 2]
    let first := (← roll 12 : Nat)
    let second := (← roll 12 : Nat)
    let third := (← roll 12 : Nat)
    let name := s!"random_{k}"
    let values : List Int := [first, second, third]
    let acts := values.flatMap (fun n => (pieces.flatMap fun p => p.acts fun _ => n) ++ [.out "done\n"])
    pure (script name [fnOf s!"void {name}(int n)" ((pieces.flatMap (·.code)) ++ ["println(\"done\");"])] (values.map fun n => s!"{name}({n});") acts)
  (gen.run (seed * 1000003 + k * 7919 + 41)).1

def randomBatches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "random", cases := (List.range (match level with | .quick => 24 | .full => 120)).map (randomCase seed) }]

end CmVerify.Items.Cm.Builtin06
