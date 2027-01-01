import CmVerify.Items.Cm.Builtin02.Extras

/-!
# CM-BUILTIN-02 の、疑似乱数の検査

要素の並びに、`map`、`filter`、`sortBy` を1回から4回続けて適用し、最後に、並びと、`reduce`、`some`、`every`、`findIndex` の結果を出力する。

- コールバックは、決まった形から選び、定数を、リテラルか、キャプチャする変数で書く
- 適用のしかたは、変数に入れる形と、続けて呼ぶ形を混ぜる
- 計算の途中の値が、要素の型の範囲を超えない大きさの値にする
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec

/-- 疑似乱数の検査で使う要素の型（型の名前と、要素の値に掛ける数） -/
def randomTypes : List (Kind × Int) := [(int, 1000003), (long, 1000000000039), ((kinds.find? (·.ty == "short")).getD int, 1), ((kinds.find? (·.ty == "ulong")).getD int, 1)]

/-- 乱数の並びから値を取り出す計算 -/
abbrev Roll := StateM Nat
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)
/-- `-n` から `n` までの整数（符号の無い型では、`0` から `n` まで） -/
def pickInt (k : Kind) (n : Nat) : Roll Int := do let v ← roll (2 * n + 1); pure (if k.ty == "ulong" then (v / 2 : Nat) else (v : Int) - n)

/-- 途中の並び（値と、Cmの式） -/
structure Step where
  /-- ここまでの文 -/
  body : List String
  /-- 並びを表す式 -/
  expr : String
  xs : List Int
  /-- 変数の数 -/
  vars : Nat

/-- 定数 `v` を、リテラルか、キャプチャする変数で書く（宣言の文と、式） -/
def constant (k : Kind) (st : Step) (v : Int) : Roll (Step × String) := do
  let lit := typed k.ty (toString v)
  if (← roll 2) == 0 then pure (st, if v < 0 then s!"({lit})" else lit)
  else pure ({ st with body := st.body ++ [s!"{k.ty} c{st.vars} = {lit};"], vars := st.vars + 1 }, s!"c{st.vars}")

/-- 1回の適用 -/
def apply (k : Kind) (unit : Int) (st : Step) : Roll Step := do
  let kind ← roll 4
  let (st, call, xs) ← match kind with
    | 0 => do
      let add := (← pickInt k 50) * unit
      let (st, e) ← constant k st add
      let twice := (← roll 2) == 1
      let body := if twice then s!"x + x + {e}" else s!"x + {e}"
      pure (st, s!"map(({k.ty} x) => ({body}) as {k.ty})", HigherOrder.map (fun x => (if twice then x + x else x) + add) st.xs)
    | 1 => do
      let bound := (← pickInt k 60) * unit
      let (st, e) ← constant k st bound
      let up := (← roll 2) == 1
      pure (st, s!"filter(({k.ty} x) => x {if up then ">" else "<="} {e})", HigherOrder.filter (fun x => if up then x > bound else x ≤ bound) st.xs)
    | 2 => do
      let up := (← roll 2) == 1
      pure (st, s!"sortBy(({k.ty} a, {k.ty} b) => (a < b ? {if up then "-1" else "1"} : (a > b ? {if up then "1" else "-1"} : 0)))",
        HigherOrder.sortBy (fun a b => if a < b then (if up then -1 else 1) else if a > b then (if up then 1 else -1) else 0) st.xs)
    | _ => do
      let edge := (← pickInt k 40) * unit
      let (st, e) ← constant k st edge
      pure (st, s!"map(({k.ty} x) => x < {e} ? {e} : x)", HigherOrder.map (fun x => if x < edge then edge else x) st.xs)
  -- 半分は変数に入れ、半分は続けて呼ぶ
  if (← roll 2) == 0 then pure { body := st.body ++ [s!"{k.ty}[] v{st.vars} = {st.expr}.{call};"], expr := s!"v{st.vars}", xs, vars := st.vars + 1 }
  else pure { st with expr := s!"{st.expr}.{call}", xs }

def randomCase (seed n : Nat) : ExecCase :=
  let (k, unit) := randomTypes[n % randomTypes.length]!
  let gen : Roll ExecCase := do
    let count := (← roll 12) + (if n % 7 == 0 then 0 else 1)
    let xs ← (List.range count).mapM fun _ => do pure ((← pickInt k 60) * unit)
    let array := (← roll 2) == 1 && count > 0
    let lits := "[" ++ ", ".intercalate (xs.map fun v => typed k.ty (toString v)) ++ "]"
    let first : Step := { body := [s!"{k.ty}[{if array then toString count else ""}] xs = {lits};"], expr := "xs", xs, vars := 0 }
    let last ← (List.range ((← roll 4) + 1)).foldlM (fun st _ => apply k unit st) first
    let bound := (← pickInt k 40) * unit
    let small := fun (x : Int) => x > bound
    let tests := [out s!"r.some(({k.ty} x) => x > bound)", out s!"r.every(({k.ty} x) => x > bound)", out s!"r.findIndex(({k.ty} x) => x > bound)",
      out s!"r.reduce(({k.ty} acc, {k.ty} x) => (acc + (x > bound ? {typed k.ty "2"} : {typed k.ty "1"})) as {k.ty}, {typed k.ty "3"})"]
    pure { name := s!"random_{seed}_{n}", decls := k.decls
           body := last.body ++ [s!"{k.ty}[] r = {last.expr};", s!"println(line_{k.tag}(r));", s!"{k.ty} bound = {typed k.ty (toString bound)};"] ++ (if k.ty == "short" then tests.take 3 else tests)
           expect := exacts ([ints last.xs, toString (HigherOrder.any small last.xs), toString (HigherOrder.all small last.xs), toString (HigherOrder.findIndex small last.xs)] ++
             if k.ty == "short" then [] else [toString (HigherOrder.reduce (fun a x => a + if small x then 2 else 1) (3 : Int) last.xs)]) }
  (gen.run (seed * 1000003 + n * 7919 + 17)).1

def randomCount : Level → Nat
  | .quick => 24
  | .full => 200

end CmVerify.Items.Cm.Builtin02
