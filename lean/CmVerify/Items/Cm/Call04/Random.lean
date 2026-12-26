import CmVerify.Items.Cm.Call04.Base

/-!
# CM-CALL-04 の、種から作る検査

代入、複製、呼び出し、分岐、ループを、種から決まる順に並べたプログラムを作り、`CmVerify/Spec/FnPtr.lean` の `called` で求めた並びと照合する。

- `random_…`: 構造体のフィールド、配列の要素、グローバル変数、構造体の中の配列の要素と、ローカル変数1つを使う
  - ローカル変数には、関数の名前を直接代入しない（ほかの場所の値だけを代入する）
- `random_local_…`: 3つのローカル変数へ、関数の名前と、変数どうしの複製だけを、上から順に代入する
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen
open CmVerify.Spec.FnPtr

/-- 種から作る計算 -/
abbrev Rand := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def below (n : Nat) : Rand Nat := modifyGet fun s => let s' := lcgNext s; (s' / 2 ^ 16 % n, s')

/-- 種から作るプログラムで使う場所（番号 `4` は、ローカル変数 `held`） -/
def slots : List Place := [.field, .element, .global, .fieldElement]

/-- 代入か呼び出し -/
def genLeaf : Rand Stmt := do
  let p ← below 5
  if (← below 5) < 2 then return .call p
  let r ← below 8
  -- ローカル変数には、ほかの場所の値だけを代入する
  if p == 4 || r < 3 then return .assign p (.place (← below (if p == 4 then 4 else 5)))
  if r == 3 then return .assign p .null
  return .assign p (.name ((← below 4) + 1))

/-- 文（`fuel` は、入れ子の深さの上限） -/
def genStmt : (fuel : Nat) → (inLoop : Bool) → Rand Stmt
  | 0, _ => genLeaf
  | fuel + 1, inLoop => do
    let r ← below 10
    if r < 6 then genLeaf
    else if r < 9 then
      let c : Cond ← do
        let k ← below (if inLoop then 5 else 3)
        let r ← below 3
        pure (if k < 3 then .input (k + 1) else if k == 3 then .round r else .reached)
      let yes := [← genStmt fuel inLoop, ← genStmt fuel inLoop]
      let no := [← genStmt fuel inLoop]
      return .choose c (block yes) (block no)
    else
      let n ← below 2
      let body := [← genStmt fuel true, ← genStmt fuel true, ← genStmt fuel true]
      return .loop (n + 2) (block body)

/-- 文をCmの文にする（`path` は、変数の名前を分ける語、`round` は、いちばん内側のループの変数） -/
def render (at' : Nat → String) (direct : Nat → Bool) : (path round : String) → Stmt → List String
  | _, _, .skip => []
  | _, _, .assign p v => [s!"{at' p} = {match v with | .name n => s!"fn_{n}" | .null => "null as Fn1" | .place q => at' q};"]
  | path, _, .call p =>
    if direct p then [s!"acc = acc * 10 + {at' p}(0);"] else [s!"int*(int) got_{path} = {at' p};", s!"acc = acc * 10 + got_{path}(0);"]
  | path, round, .seq a b => render at' direct (path ++ "a") round a ++ render at' direct (path ++ "b") round b
  | path, round, .choose c yes no =>
    let cond := match c with | .input k => s!"k == {k}" | .round r => s!"{round} == {r}" | .reached => s!"{round} == k"
    [s!"if ({cond}) \{"] ++ indent (render at' direct (path ++ "y") round yes) ++ ["} else {"] ++ indent (render at' direct (path ++ "n") round no) ++ ["}"]
  | path, _, .loop n body =>
    [s!"for (int i_{path} = 0; i_{path} < {n}; i_{path}++) \{"] ++ indent (render at' direct (path ++ "l") s!"i_{path}" body) ++ ["}"]

/-- 最初の中身（場所の番号ごとの、関数の番号） -/
def initial (ns : List Nat) : Store := fun p => ns[p]?

/-- 検査に使えるプログラムかどうか（どの入力でも `null` を呼ばず、結果が `long` に収まる個数だけ呼び、入力で結果が変わる） -/
def usable (init : List Nat) (inputs : List Nat) (varies : Bool) (p : Stmt) : Bool :=
  let rs := inputs.map fun k => called (initial init) k p
  rs.all (fun r => match r with | some calls => 6 ≤ calls.length && calls.length ≤ 17 | none => false) && (!varies || (dedup rs).length > 1)

/-- 種を1つずつ変えて、使えるプログラムを `n` 個集める -/
def collect (gen : Rand Stmt) (ok : Stmt → Bool) (seed n : Nat) : List Stmt :=
  ((List.range (n * 60)).foldl (fun acc i => if acc.length < n then (let p := (gen.run (seed * 1000 + i)).1; if ok p then acc ++ [p] else acc) else acc) [])

/-- 種から作った検査 -/
def randomCase (tag : String) (index : Nat) (decls start : List String) (at' : Nat → String) (direct : Nat → Bool) (init inputs : List Nat) (p : Stmt) : ExecCase :=
  let id := s!"{tag}_{index}"
  { name := id
    decls := dedup ([aliasDecl] ++ fnDecls ++ decls ++ [fn s!"long run_{id}(int deep, int k)" (
      [s!"if (deep > 99) \{ return run_{id}(deep - 100, k); }"] ++ start ++ ["long acc = 0;"] ++ render at' direct "" "k" p ++ ["return acc;"])])
    body := inputs.flatMap fun k => [s!"long r{k} = run_{id}(0, {k});", say (s!"k={k} " ++ hole s!"r{k}")]
    expect := inputs.map fun k => .exact s!"k={k} {digits ((called (initial init) k p).getD [])}" "呼び出した関数の番号の並び" }

/-- メモリにある場所を使う検査 -/
def randomPlaces (seed n : Nat) : List ExecCase :=
  let init := [1, 2, 3, 4, 2]
  let gen : Rand Stmt := do
    let ss ← (List.range 9).mapM fun _ => genStmt 2 false
    return block (ss ++ (List.range 5).map .call)
  (collect gen (usable init [1, 2, 3] true) seed n).zipIdx.map fun (p, i) =>
    let id := s!"random_{i + 1}"
    let place : Nat → Place := fun j => (slots[j]?).getD default
    randomCase "random" (i + 1) (slots.flatMap (·.decls id) ++ Writing.result.decls)
      ((slots.zip init).flatMap (fun (s, m) => s.start id s!"fn_{m}") ++ ["int*(int) held = pick_fn(2);"])
      (fun j => if j == 4 then "held" else (place j).expr id) (fun j => j == 4 || (place j).direct) init [1, 2, 3] p

/-- ローカル変数だけを使う検査 -/
def randomLocals (seed n : Nat) : List ExecCase :=
  let init := [1, 2, 3]
  let gen : Rand Stmt := do
    let ss ← (List.range 16).mapM fun _ => do
      let p ← below 3
      let r ← below 6
      if r < 2 then return Stmt.call p
      if r < 4 then return .assign p (.name ((← below 4) + 1))
      return .assign p (.place (← below 3))
    return block (ss ++ (List.range 3).map .call)
  let names := ["one", "two", "three"]
  (collect gen (usable init [0] false) (seed + 7) n).zipIdx.map fun (p, i) =>
    randomCase "random_local" (i + 1) [] (names.zipIdx.map fun (v, j) => s!"int*(int) {v} = fn_{j + 1};") (fun j => (names[j]?).getD "") (fun _ => true) init [0] p

/-- 種から作る検査の数 -/
def randomCount (level : Level) : Nat := if level == .full then 60 else 12

def randomCases (level : Level) (seed : Nat) : List ExecCase := randomPlaces seed (randomCount level) ++ randomLocals seed (randomCount level)

-- どの量でも、決めた数の検査が集まる
#guard (randomCases .quick 1).length == 24 && (randomCases .full 7).length == 120

end CmVerify.Items.Cm.Call04
