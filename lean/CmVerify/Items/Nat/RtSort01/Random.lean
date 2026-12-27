import CmVerify.Items.Nat.RtSort01.Checks

/-!
# NAT-RT-SORT-01 の、擬似乱数の検査

型、長さ、値の種類の数、並べ方を、種から決める。
列の値は、Cmのプログラムの中で、64ビットの線形合同法で作る（あふれは折り返す）。
-/

namespace CmVerify.Items.Nat.RtSort01

open CmVerify.Gen

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

/-- 列の値を作る線形合同法の、次の状態 -/
def step (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

/-- 線形合同法で作る順位の並び（先頭の `sorted` 個は、位置をそのまま使う） -/
def rolled (start n variety sorted : Nat) : List Nat := ((List.range n).foldl (fun (s, out) i => let s := step s; (s, (if i < sorted then i else s / 2 ^ 33 % variety) :: out)) (start, [])).2.reverse

/-- 並べ方（文と、並べた列の期待する順） -/
def methods (k : Kind) : List (String × (List Nat → List Nat)) :=
  [("xs.sort()", id), ("xs.reverse().sort()", id), ("xs.sort().sort()", id), ("xs.sort().reverse()", List.reverse)] ++
  if k.sortBy && k.lambda then [(s!"xs.sortBy(({k.ty} a, {k.ty} b) => {compare "1" "-1"})", List.reverse), (s!"xs.sortBy(({k.ty} a, {k.ty} b) => {compare "-1" "1"})", id)] else []

def randomCase (seed i : Nat) : ExecCase :=
  let gen : Roll ExecCase := do
    let k ← choose kinds
    let n ← roll 200
    let start ← roll 65536
    let variety ← choose [2, 3, 10, n + 1, n + 1]
    let variety := min variety (n + 1)
    let sorted ← roll (n + 1)
    let sorted := if start % 3 == 0 then sorted else 0
    let (method, order) ← choose (methods k)
    let name := s!"random_{i}"
    let (before, after) := k.codes (rolled start n variety sorted) n
    return written k name [s!"void {name}() \{\n    int n = {n};\n    ulong state = {start};\n    {k.ty}[] xs = [];\n    for (int i = 0; i < n; i++) \{\n        state = state * (6364136223846793005 as ulong) + (1442695040888963407 as ulong);\n" ++
        s!"        ulong rank = i < {sorted} ? (i as ulong) : (state >> 33) % ({variety} as ulong);\n        xs.push(make_{k.tag}(rank, n as ulong));\n    }\n    {k.ty}[] ys = {method};\n" ++ mixing k "before" "xs" "    " ++ mixing k "after" "ys" "    " ++
        "    println(\"{ys.len()} {before} {after}\");\n}"] [s!"{name}();"] [s!"{n} {mix before} {mix (order after)}"]
  (gen.run (seed * 1000003 + i * 7919 + 29)).1

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 60 | .full => 400)).map (randomCase seed)

end CmVerify.Items.Nat.RtSort01
