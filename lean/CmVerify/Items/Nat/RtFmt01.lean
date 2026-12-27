import CmVerify.Items.Nat.RtFmt01.Codes
import CmVerify.Items.Nat.RtFmt01.Paths
import CmVerify.Items.Nat.RtFmt01.Random
import CmVerify.Items.Nat.RtFmt01.Sweep

/-!
# NAT-RT-FMT-01: 整数の10進、16進、8進、2進の整形

整数を文字列にするランタイムの関数が、整数の全ての型と、値の範囲の全体で、文書の定める文字列を作ることを確かめる。
文字列を求める規則は `CmVerify/Spec/Format.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/nat-rt-fmt-01.md` にある。

方法は、実行の照合だけである。

- 値の範囲の全体（`Sweep.lean`）
- 幅、整列、埋める文字（`Layout.lean`）
- 文字コード（`Codes.lean`）
- 整形の関数を呼ぶ経路（`Paths.lean`）、擬似乱数の検査（`Random.lean`）
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen

/-- 検査を `n` 個ずつのプログラムにまとめる -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := (rows n cs).zipIdx.map fun (cs, i) => { name := s!"{name}-{i}", cases := cs }

/-- 全ての検査（`part` は、値の範囲の全体の検査で、確かめるまとまりの数を減らす割合） -/
def batches (level : Level) (seed part : Nat) : List Batch :=
  let more := match level with | .quick => 1 | .full => 4
  grouped "every" 14 (everyCases (32 / part)) ++ grouped "sweep" 14 (sweepCases (16 * more / part)) ++ grouped "edge" 5 edgeCases ++
  grouped "width" 20 widthCases ++ grouped "wide" 5 wideCases ++ grouped "fill" 6 fillCases ++ grouped "code" 8 (codeCases (272 / part)) ++
  grouped "path" 65 pathCases ++ grouped "const" 20 constCases ++ grouped "many" 3 manyCases ++ grouped "random" 30 (randomCases level seed)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-RT-FMT-01", minCases := 352, exec := fun level seed => batches level seed 1 }

/-- 検査の名前と数を確かめるための一覧（検査値のまとまりの数だけを減らしたもの） -/
def allCases : List ExecCase := (batches .quick 1 32).flatMap (·.cases)

-- 件数と、プログラムの数
#guard allCases.length == item.minCases && (batches .quick 1 32).length ≤ 22
-- 検査とまとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length && (dedup ((batches .quick 1 32).map (·.name))).length == (batches .quick 1 32).length
-- 生成するソースの名前は、連続したアンダースコアを含まない（埋める文字の `_` は、1つだけ書く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub l "__"
-- 期待する行は、制御文字を含まず、`#` で始まらない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

end CmVerify.Items.Nat.RtFmt01
