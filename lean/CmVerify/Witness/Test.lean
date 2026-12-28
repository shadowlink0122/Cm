import CmVerify.Witness

/-!
# 前提の付いた定理の具体例の検査の確認

ビルドのときに、具体例の無い定理と、`witness` を使わずに書いた具体例を `witnessProblems` が見つけることと、`witness` が誤った書き方を拒否することを確かめる。
-/

namespace WitnessTest

-- 具体例のある定理
theorem small (n : Nat) (h : n < 3) : n < 4 := Nat.lt_succ_of_lt h

witness small 1 (by decide)

-- 具体例の無い定理
theorem bare (n : Nat) (h : n < 3) : n < 4 := Nat.lt_succ_of_lt h

-- 前提が成り立たない定理（結論は誤りだが、証明できる。具体例は書けない）
theorem vacuous (n : Nat) (h : n < 0) : n = 5 := absurd h (Nat.not_lt_zero n)

-- 前提の無い定理（具体例は要らない）
theorem plain (n : Nat) : n + 0 = n := rfl

-- `witness` を使わずに書いた具体例
theorem fake (n : Nat) (h : n < 3) : n < 4 := Nat.lt_succ_of_lt h
theorem fake.witness : True := trivial

-- `private` の定理と、`def` で書いた証明（どちらも、検査の対象から外れる）
private theorem hidden (n : Nat) (h : n < 0) : n = 5 := absurd h (Nat.not_lt_zero n)
set_option linter.defProp false in
def proved : 1 + 1 = 2 := rfl

-- 前提の証明を渡していない
/-- error: 仮引数と前提（2 個）を全て渡す（渡したのは 1 個） -/
#guard_msgs in
witness small 1

-- 前提の無い定理
/-- error: WitnessTest.plain には前提が無いので、具体例は要らない -/
#guard_msgs in
witness plain 1

-- 定理でない
/-- error: Nat.succ は定理でない -/
#guard_msgs in
witness Nat.succ 1

-- 成り立たない前提を、証明の無い値で埋める
/-- error: WitnessTest.vacuous.witness: 使ってはいけない公理を使っている: [sorryAx] -/
#guard_msgs (error, drop warning) in
witness vacuous 0 (sorryAx _ false)

end WitnessTest

open Lean Elab Command in
/-- `#expect_witness_problems 名前空間 数 [始まり, …]`: 前提の付いた定理の数と、具体例に問題のあるものが、書いたとおりであることを確かめる -/
elab "#expect_witness_problems " ns:ident count:num " [" expected:str,* "]" : command => do
  let (found, problems) ← CmVerify.Witness.witnessProblems ns.getId
  let want := expected.getElems.map (·.getString)
  unless found == count.getNat && problems.size == want.size && (problems.zip want).all (fun (got, w) => got.startsWith w) do
    throwError "期待と違う: {found} 個、{problems}"

#expect_witness_problems WitnessTest 4 [
  "WitnessTest.bare: 前提を満たす具体例が無い",
  "WitnessTest.fake.witness: 定理 WitnessTest.fake を当てはめた式でない",
  "WitnessTest.vacuous: 前提を満たす具体例が無い"]

open Lean Elab Command in
/-- `#expect_strays 名前空間 [始まり, …]`: 検査の対象から外れる宣言が、書いたとおりであることを確かめる -/
elab "#expect_strays " ns:ident " [" expected:str,* "]" : command => do
  let found ← CmVerify.Theorems.strays ns.getId
  let want := expected.getElems.map (·.getString)
  unless found.size == want.size && (found.zip want).all (fun (got, w) => got.startsWith w) do
    throwError "期待と違う: {found}"

-- このファイルの定理は、名前空間 `CmVerify` の外にあるので、全て見つかる（`witness` が宣言した `small.witness` は、見つからない）
#expect_strays CmVerify [
  "WitnessTest.bare: 名前空間 `CmVerify` の外にある",
  "WitnessTest.fake.witness: 名前空間 `CmVerify` の外にある",
  "WitnessTest.fake: 名前空間 `CmVerify` の外にある",
  "WitnessTest.hidden: `private` が付いている",
  "WitnessTest.plain: 名前空間 `CmVerify` の外にある",
  "WitnessTest.proved: 命題の証明を、`theorem` でなく定義として書いている",
  "WitnessTest.small: 名前空間 `CmVerify` の外にある",
  "WitnessTest.vacuous: 名前空間 `CmVerify` の外にある"]
