import CmVerify.Items.Nat.RtFmt02.Paths
import CmVerify.Items.Nat.RtFmt02.Random

/-!
# NAT-RT-FMT-02: 浮動小数の整形

浮動小数を文字列にするランタイムの関数が、`double` と `float` の値の範囲の全体（非正規化数、最大の値、NaN、無限大を含む）で、文書の定める文字列を作ることを確かめる。
文字列を求める規則は `CmVerify/Spec/Format.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/nat-rt-fmt-02.md` にある。

方法は、実行の照合だけである。

- 名前を付けた値と、全ての書式の組（`Values.lean`）
- 値の範囲の全体（`Sweep.lean`）
- 丸めの境目、表記の境目、2と10のべき乗、桁数、幅（`Edges.lean`）
- 整形の関数を呼ぶ経路（`Paths.lean`）、擬似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen

/-- 検査を `n` 個ずつのプログラムにまとめる -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := (rows n cs).zipIdx.map fun (cs, i) => { name := s!"{name}-{i}", cases := cs }

/-- 全ての検査（`blocks` は、値の範囲の全体の検査で確かめるまとまりの数） -/
def batches (level : Level) (seed blocks : Nat) : List Batch :=
  grouped "value" 30 valueCases ++ grouped "sweep" 15 (sweepCases blocks) ++ grouped "tie" 20 tieCases ++ grouped "switch" 8 switchCases ++ grouped "power" 4 powerCases ++
  grouped "digits" 18 (digitCases ++ longCases) ++ grouped "width" 10 widthCases ++ grouped "path" 50 pathCases ++ grouped "const" 8 constCases ++ grouped "many" 2 manyCases ++ grouped "random" 30 (randomCases level seed)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-RT-FMT-02", minCases := 304, exec := fun level seed => batches level seed (match level with | .quick => 16 | .full => 64) }

/--
検査の一覧の形を確かめる。

- 件数が `count` で、プログラムの数が `most` 以下である
- 検査とまとまりの名前が重ならない
- 生成するソースの名前が、連続したアンダースコアを含まない（埋める文字の `_` は、1つだけ書く）
- 期待する行が、制御文字を含まず、`#` で始まらない
-/
def wellFormed (bs : List Batch) (count most : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && bs.length ≤ most && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => (c.decls ++ c.body).all (fun l => !Str.hasSub l "__") && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

-- 値の範囲の全体の検査は、まとまりの数だけを0にして確かめる
#guard wellFormed (batches .quick 1 0) item.minCases 20

end CmVerify.Items.Nat.RtFmt02
