import CmVerify.Items.Nat.Abi01.Forms

/-!
# 擬似乱数で作る、引数の並びと戻り値

1個から10個の引数（構造体、数値、`string`、enum、ユニオン）と、戻り値の型を選び、次の2つの関数を作る。

- `inner_<番号>`: 受け取った全ての引数を出力して、引数の1つを返す
- `outer_<番号>`: 逆の順で同じ引数を受け取って、`inner_<番号>` へ渡し直す（引数を受け取るレジスタと、渡すレジスタが変わる）
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Gen CmVerify.Gen.Generic

/-- 引数と戻り値に使う型 -/
def pool : List Kind := shapes.map (·.kind) ++ [tiny, short, int, long, bool, char, float, double, text, shape, either]

/-- 1つの検査（`rs` は、擬似乱数の並び） -/
def random (i : Nat) (rs : List Nat) : ExecCase :=
  let count := 1 + rs.headD 0 % 10
  let picked := ((rs.drop 1).take count).map fun r => (pool[r % pool.length]!, if r / 1000 % 2 == 0 then true else false)
  let params := picked.zipIdx.map fun ((k, late), j) => (k, if late then k.picks.2 else k.picks.1, s!"p{j}")
  let back := params.getD ((rs.getD 11 0) % count) default
  let list := fun (ps : List (Kind × Nat × String)) => ", ".intercalate (ps.map fun (k, _, p) => s!"{k.ty} {p}")
  { name := s!"random_{i}"
    decls := dedup (params.flatMap fun (k, _, _) => k.uses) ++
      [fn s!"{back.1.ty} inner_{i}({list params})" (params.map (fun (k, _, p) => dump k p) ++ [s!"return {back.2.2};"]),
       fn s!"{back.1.ty} outer_{i}({list params.reverse})" [s!"return inner_{i}({", ".intercalate (params.map (·.2.2))});"]]
    body := params.map (fun (k, n, p) => s!"{k.ty} {p} = {k.lit n};") ++ [s!"{back.1.ty} x = outer_{i}({", ".intercalate (params.reverse.map (·.2.2))});", dump back.1 "x"]
    expect := lines (params.map (fun (k, n, _) => k.shown n) ++ [back.1.shown back.2.1]) }

def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let n := match level with | .quick => 40 | .full => 400
  let rs := randoms (seed + 616) (n * 12)
  (List.range n).map fun i => random i ((rs.drop (i * 12)).take 12)

#guard (randomCases .quick 1).length == 40

end CmVerify.Items.Nat.Abi01
