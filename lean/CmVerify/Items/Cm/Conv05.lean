import CmVerify.Items.Cm.Conv05.Examples
import CmVerify.Items.Cm.Conv05.Implicit
import CmVerify.Items.Cm.Conv05.Operands
import CmVerify.Items.Cm.Conv05.Random
import CmVerify.Items.Cm.Conv05.Rejects
import CmVerify.Items.Cm.Conv05.Select
import CmVerify.Items.Cm.Conv05.Undecided
import CmVerify.Spec.Enum.Test

/-!
# CM-CONV-05: enumの値と整数の変換

ペイロードの無いバリアントだけを持つenum（値enum）の、バリアントに割り当てられる値と、整数との変換を確かめる。
意味論の定義は `CmVerify/Spec/Enum.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-05.md` にある。

- 全ての入力についての証明（`CmVerify/Items/Cm/Conv05/Functions.lean`）
  - enumの値を整数の10の型（`isize` と `usize` を含む）へ変換する関数（`as` を書く形と、`int`、`long`、`isize` へ `as` を書かずに変換する形）
  - 整数の10の型の値をenumへ変換する関数（`as` を書く形と、`int` の値を `as` を書かずに変換する形）
  - 変換して元の型へ戻す関数
  - enumの値を、算術と比較の被演算子にする関数
  - バリアントの名前と、整数のリテラルを変換して返す関数
- 実行の照合
  - 同じ関数を、値の配列とループで呼ぶ
  - バリアントに割り当てられる値（`Values.lean`。宣言の形を変えた20のenum）
  - enumの値を `as` で変換する経路（`Paths.lean`）
  - `as` を書かない変換の経路（`Implicit.lean`）
  - 演算子の被演算子と、配列の添字（`Operands.lean`）
  - 整数からenumへの変換（`FromInt.lean`）
  - `switch` と `match` の対象（`Select.lean`）
  - 疑似乱数で作る値enum（`Random.lean`）
  - 型エラーになる変換（`Rejects.lean`）
  - `int` に収まらない値のバリアント（`Undecided.lean`。拒否しても、受理して正しい値になってもよい）
  - チュートリアルの例（`Examples.lean`）
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/--
実行の照合のまとまり。
enumの値を `as` で変換する経路は、経路ごとに1つのプログラムにする。
チュートリアルの例と、型エラーになる変換は、検査ごとに1つのプログラムになるので、同時に動かせるように、まとまりを分ける。
-/
def batches (level : Level) (seed : Nat) : List Batch :=
  [ ({ name := "functions", cases := fnCases } : Batch),
    { name := "values", cases := valueCases } ] ++
  paths.map (fun p => ({ name := s!"path-{p.tag}", cases := pathCases p } : Batch)) ++
  [ { name := "implicit", cases := implicitPathCases },
    { name := "operands-const", cases := operandConstCases },
    { name := "operands-runtime", cases := operandRuntimeCases },
    { name := "into", cases := intoCases },
    { name := "unknown", cases := unknownCases },
    { name := "select", cases := selectCases },
    { name := "random", cases := randomCases level seed },
    { name := "reject-payload", cases := payloadRejects },
    { name := "reject-other-enum", cases := otherEnumRejects },
    { name := "undecided", cases := undecidedCases ++ [lowBitsZero] },
    { name := "examples-values", cases := exampleValueCases },
    { name := "examples-match", cases := exampleMatchCases },
    { name := "examples-switch", cases := exampleSwitchCases } ]

/-- まとまりの検査の数の合計 -/
def execCount (bs : List Batch) : Nat := (bs.map (·.cases.length)).foldl (· + ·) 0

/-- `quick` の検査の数（種によらない） -/
def quickCount : Nat := proofs.length + execCount (batches .quick 1)

def item : Item :=
  { id := "CM-CONV-05"
    minCases := 851
    proof := proofs
    exec := batches }

/-- まとまりの検査の名前の全て -/
def execNames (bs : List Batch) : List String := bs.flatMap (·.cases.map (·.name))

-- 最低の組み合わせの数は、`quick` の検査の数（証明と実行の合計）と同じである
#guard item.minCases == quickCount
-- 検査の数は、種によらない
#guard [0, 2, 3, 20261223].all fun seed =>
  execCount (batches .quick seed) == execCount (batches .quick 1) && execCount (batches .full seed) == execCount (batches .full 1)
-- 実行の照合の検査の名前は重ならない
#guard [Level.quick, Level.full].all fun level =>
  (dedup (execNames (batches level 1))).length == (execNames (batches level 1)).length
-- 証明の対象の名前は重ならず、同じ名前の実行の照合の検査が、関数を値の配列で呼ぶまとまりにある
#guard (dedup (proofs.map (·.name))).length == proofs.length
#guard proofs.map (·.name) == fnCases.map (·.name)
-- まとまりの名前は重ならない
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- チュートリアルの例と、型エラーになる変換は、全てどれかのまとまりに入っている
#guard
  let names := execNames (batches .quick 1)
  (exampleCases ++ rejectCases).all fun c => names.contains c.name
-- `full` は、疑似乱数で作る値enumだけが増える
#guard execCount (batches .full 1) == execCount (batches .quick 1) + (randomCases .full 1).length - (randomCases .quick 1).length

end CmVerify.Items.Cm.Conv05
