import CmVerify.Items.Cm.Gen03.Enums

/-!
# CM-GEN-03 の、擬似乱数で作る入れ子の検査

検査ごとに、`Cell` と `Both` の入れ子の型を1つ作り、2つの変数と、固定長配列の2つの要素への操作の列を作る。

- 入れ子の深さは2から4で、葉は14個までである
- 操作は、葉への代入、リテラルでの作り直し、中の構造体の取り出しと変更と書き戻し、値の複製、関数の受け渡しである

操作のたびに、変えた値の全ての葉を出力し、最後に、4つの値の全ての葉を出力する。
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path)
open Build

namespace Random

/-- 乱数と、組み立て中のプログラム -/
abbrev Gen := StateT Nat Build

/-- `0` 以上 `n` 未満の乱数 -/
def below (n : Nat) : Gen Nat := modifyGet fun s => let s' := lcgNext s; (s' / 2 ^ 24 % n, s')

def pickFrom {α : Type} [Inhabited α] (xs : List α) : Gen α := return xs[← below xs.length]!

/-- 値だけの葉の型 -/
def values : List Kind := [tiny, utiny, short, ushort, int, uint, long, ulong, bool, char, float, double, tone, li, l3, record "f2" [float, float], array "arr_int3" int 3, option int]

/-- ポインタが現れる葉の型と、大きさの違う、値だけの葉の型 -/
def addresses : List Kind := [text, ref, slice "ints" int, record "named" [text, short], tiny, int, long, l3]

/-- 入れ子の型（`d` は、残りの深さ） -/
def tree (pool : List Ty) : Nat → Gen Ty
  | 0 => pickFrom pool
  | d + 1 => do
    match ← below 7 with
    | 0 | 1 | 2 => return .app "Cell" (← tree pool d)
    | 3 => return .app2 "Both" (← tree pool d) (← pickFrom pool)
    | 4 => return .app2 "Both" (← pickFrom pool) (← tree pool d)
    | _ => return .app2 "Both" (← tree pool d) (← tree pool d)

/-- 操作の対象（変数の名前と、Cmでの式） -/
def targets : List (String × String) := [("x", "x"), ("y", "y"), ("r0", "row[0]"), ("r1", "row[1]")]

/-- 全ての葉を出力する（配列の要素は、変数へ写してから読む。`mark` は、写す変数の名前に付ける番号） -/
def reveal (t : Nested) (mark : String) (x place : String) : Build Unit := do
  if place.startsWith "row" then do
    bind t s!"s{mark}" place (← look x)
    display t s!"s{mark}" s!"s{mark}"
  else display t x place

/-- 操作を1つ行う（`i` は、操作の番号） -/
def step (t : Nested) (i : Nat) : Gen Unit := do
  let (x, place) ← pickFrom targets
  let n := 40 * (i + 1)
  match ← below 6 with
  | 0 | 1 => do
    let (p, _) ← pickFrom t.leaves
    put t x place p n ((← below 2) == 0)
  | 2 => do
    make t s!"m{i}" n (if (← below 2) == 0 then .bare else .anon) ((← below 2) == 0)
    save x place [] s!"m{i}"
  | 3 => do
    let p ← pickFrom ([] :: t.inners)
    let part := (t.at? p).getD default
    let (from', source) ← pickFrom targets
    load t s!"p{i}" from' source p
    let (q, _) ← pickFrom part.leaves
    put part s!"p{i}" s!"p{i}" q n true
    save x place p s!"p{i}"
  | 4 => do
    let (_, source) ← pickFrom targets
    let from' := ((targets.find? (·.2 == source)).map (·.1)).getD "x"
    emit [s!"{place} = give_{t.tag}({source});"]
    store x (← look from')
  | _ => do
    let (from', source) ← pickFrom targets
    emit [s!"{place} = {source};"]
    store x (← look from')
  reveal t (toString i) x place

def one (pool : List Kind) (name : String) : Gen Nested := do
  let depth := 2 + (← below 3)
  let ty ← tree (pool.map (·.spec)) (depth - 1)
  let other ← pickFrom pool
  let t : Nested := { tag := name, ty := if (← below 2) == 0 then .app "Cell" ty else .app2 "Both" ty other.spec, known := pool ++ scalars }
  -- 葉が多すぎるときは、内側だけにする
  let t := if t.leaves.length ≤ 14 then t else { t with ty := .app "Cell" (.app2 "Both" (pool.headD int).spec (pool.getLast?.getD int).spec) }
  declare t "x"
  make t "y" 5
  emit [s!"{t.spaced}[2] row;"]
  store "r0" (blank t)
  store "r1" (blank t)
  for i in List.range 7 do step t i
  for (x, place) in targets do reveal t ("_" ++ x) x place
  return t

/-- 種から検査を1つ作る -/
def case (pool : List Kind) (name : String) (seed : Nat) : ExecCase :=
  let ((t, _), w) := ((one pool name).run seed).run {}
  written ("random_" ++ name) (dedup (t.decls ++ [fn s!"{t.text} give_{name}({t.text} v)" [s!"{t.text} r = v;", "return r;"]])) w.src w.out

/-- `n` 個の検査（`values` か `addresses` から、葉の型を選ぶ） -/
def cases (pool : List Kind) (name : String) (seed n : Nat) : List ExecCase :=
  (List.range n).map fun i => case pool s!"{name}{i + 1}" (lcgNext (seed * 1009 + i * 7919 + 13))

end Random

end CmVerify.Items.Cm.Gen03
