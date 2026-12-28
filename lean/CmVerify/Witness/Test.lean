import CmVerify.Witness

/-!
# 前提の付いた定理の具体例の検査の確認

ビルドのときに、具体例の無い定理と、`witness` を使わずに書いた具体例を `witnessProblems` が見つけること、前提の数え方、検査の対象から外れる定理を `strays` が見つけること、`witness` が誤った書き方を拒否することを確かめる。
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

-- 名前に `_` で始まる部分のある定理と、Leanが自動で作る定理の名前を使った定理（どちらも、自動で作られた定理と見分けがつかない）
theorem _under (n : Nat) (h : n < 0) : n = 5 := absurd h (Nat.not_lt_zero n)
theorem helper.eq_2 (n : Nat) (h : n < 0) : n = 5 := absurd h (Nat.not_lt_zero n)
def helper (n : Nat) : Nat := n + 1

-- 命令が宣言した定理（ソースの位置を持たない）
open Lean Elab Command in
run_cmd liftCoreM <| addDecl <| .thmDecl {
  name := `WitnessTest.silent, levelParams := [], type := mkConst ``True, value := mkConst ``True.intro }

-- 帰納的に定義した命題（Leanが自動で作る宣言は、検査の対象から外れる書き方にしない）
inductive Even : Nat → Prop where
  | zero : Even 0
  | step (n : Nat) : Even n → Even (n + 2)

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

namespace WitnessCount

-- 前提を、定義の中に書いた定理（結論を展開して数える）
def Below (n : Nat) : Prop := ∀ m, m < n → m < n + 1
theorem folded (n : Nat) : Below n := fun _ h => Nat.lt_succ_of_lt h
theorem unfolded (n : Nat) : Below n := fun _ h => Nat.lt_succ_of_lt h

witness unfolded 1 0 (by decide)

-- 値の無い型の仮引数（命題の前提が成り立たないのと同じで、具体例は書けない）
structure Bound where
  n : Nat
  h : n < 0
class Odd where
  n : Nat
  h : n < 0
def Lifted : Type := PLift (1 = 2)
theorem empty (i : Fin 0) : 1 = 2 := i.elim0
theorem subtype (x : { n : Nat // n < 0 }) : 1 = 2 := absurd x.2 (Nat.not_lt_zero _)
theorem bound (b : Bound) : 1 = 2 := absurd b.h (Nat.not_lt_zero _)
theorem lifted (h : Lifted) : 1 = 2 := h.down
theorem inst [o : Odd] : 1 = 2 := absurd o.h (Nat.not_lt_zero _)
theorem arrow (f : Nat → Fin 0) : 1 = 2 := (f 0).elim0
inductive Evidence : Nat → Type where
  | zero : Evidence 0
theorem indexed (e : Evidence 1) : 1 = 2 := nomatch e

-- 値のある型でも、値のあることが型の形から分からなければ、具体例を書く
theorem bounded (n : Nat) (i : Fin n) : i.val < n := i.isLt

witness bounded 1 0

-- 値のあると分かる型の仮引数は、前提にしない（型の変数、インスタンスのある型、命題の引数を取らない構成子のある型、値のある型への関数）
inductive Shape where
  | dot
  | box (width : Nat) (inner : Shape)
theorem values {α : Type} (x : α) (xs : List α) (s : String) (i : Fin 3) (f : Nat → α) (p : Shape) :
    (x, xs, s, i, f 0, p) = (x, xs, s, i, f 0, p) := rfl

-- Leanの `¬` は展開しない（前提にすると、具体例を書けなくなる）
theorem negated (n : Nat) : ¬ n < 0 := Nat.not_lt_zero n

end WitnessCount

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

#expect_witness_problems WitnessCount 10 [
  "WitnessCount.arrow: 前提を満たす具体例が無い",
  "WitnessCount.bound: 前提を満たす具体例が無い",
  "WitnessCount.empty: 前提を満たす具体例が無い",
  "WitnessCount.folded: 前提を満たす具体例が無い",
  "WitnessCount.indexed: 前提を満たす具体例が無い",
  "WitnessCount.inst: 前提を満たす具体例が無い",
  "WitnessCount.lifted: 前提を満たす具体例が無い",
  "WitnessCount.subtype: 前提を満たす具体例が無い"]

open Lean Elab Command in
/-- `#expect_strays 名前空間 "始まり" [始まり, …]`: 検査の対象から外れる宣言のうち、名前が `"始まり"` で始まるものが、書いたとおりであることを確かめる -/
elab "#expect_strays " ns:ident pre:str " [" expected:str,* "]" : command => do
  let found := (← CmVerify.Theorems.strays ns.getId).filter (·.startsWith pre.getString)
  let want := expected.getElems.map (·.getString)
  unless found.size == want.size && (found.zip want).all (fun (got, w) => got.startsWith w) do
    throwError "期待と違う: {found}"

-- このファイルの定理は、名前空間 `CmVerify` の外にあるので、全て見つかる（`witness` が宣言した `small.witness` は、見つからない）
#expect_strays CmVerify "WitnessTest." [
  "WitnessTest._under: 名前に、`_` で始まる部分がある",
  "WitnessTest.bare: 名前空間 `CmVerify` の外にある",
  "WitnessTest.fake.witness: 名前空間 `CmVerify` の外にある",
  "WitnessTest.fake: 名前空間 `CmVerify` の外にある",
  "WitnessTest.helper.eq_2: Leanが自動で作る定理の名前を使っている",
  "WitnessTest.hidden: `private` が付いている",
  "WitnessTest.plain: 名前空間 `CmVerify` の外にある",
  "WitnessTest.proved: 命題の証明を、`theorem` でなく定義として書いている",
  "WitnessTest.silent: `theorem` で書いていない（命令が宣言した定理である）",
  "WitnessTest.small: 名前空間 `CmVerify` の外にある",
  "WitnessTest.vacuous: 名前空間 `CmVerify` の外にある"]
