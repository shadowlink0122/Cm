import CmVerify.Items.Nat.RtSort01.Checks
import CmVerify.Items.Nat.RtSort01.Places
import CmVerify.Items.Nat.RtSort01.Random
import CmVerify.Str

/-!
# NAT-RT-SORT-01: スライスの並べ替え

スライスと固定長配列の `sort` と `sortBy` の結果が、どの長さと、どの並びの列でも、整列済みで、元の列の並べ替えになっていることと、元の列が変わらないことを確かめる。
並べた結果の規則は `CmVerify/Spec/SliceOps.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/nat-rt-sort-01.md` にある。

方法は、実行の照合だけである。

- 列の形と要素の型の表（`Kinds.lean`）
- `sort` と `sortBy` の検査（`Checks.lean`）
- 部分スライスなどの、列の置き場所の検査（`Places.lean`）
- 擬似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Nat.RtSort01

open CmVerify.Gen

/-- 検査を `n` 個ずつのプログラムにまとめる -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/-- 全ての検査（`most` は、期待する行を求める列の長さの上限。形だけを確かめるときに小さくする） -/
def batches (level : Level) (seed : Nat) (most : Nat := 100000) : List Batch :=
  let cut (ns : List Nat) := ns.filter (· ≤ most)
  kinds.map (fun k => { name := s!"sort-{k.tag}", cases := sortCases "sort" k (cut lengths) }) ++
  longKinds.map (fun k => { name := s!"long-{k.tag}", cases := sortCases "long" k (cut [1000, 4096]) }) ++
  [{ name := "huge", cases := sortCases "huge" (kindOf "int") (cut [40000]) }] ++
  grouped "array" 49 (arrayCases most) ++ (kinds.filter (·.sortBy)).map (fun k => { name := s!"by-{k.tag}", cases := byCases k (cut byLengths) }) ++
  grouped "special" 4 (specialCases (cut lengths)) ++ grouped "place" 18 (placeCases (most ≥ 100)) ++ grouped "random" 30 (randomCases level seed)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-RT-SORT-01", minCases := 616, exec := fun level seed => batches level seed }

/--
検査の一覧の形を確かめる。

- 件数が `count` で、プログラムの数が `most` 以下である
- 検査とまとまりの名前が重ならない
- 生成するソースの名前が、連続したアンダースコアを含まない
- 期待する行が、制御文字を含まず、`#` で始まらない
-/
def wellFormed (bs : List Batch) (count most : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && bs.length ≤ most && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => (c.decls ++ c.body).all (fun l => !Str.hasSub l "__") && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

-- 長い列の期待する行は、確かめるときには求めない
#guard wellFormed (batches .quick 1 3) item.minCases 46

end CmVerify.Items.Nat.RtSort01
