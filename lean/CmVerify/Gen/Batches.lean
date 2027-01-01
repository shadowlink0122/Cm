import CmVerify.Gen.Basic
import CmVerify.Item

/-!
# 検査のまとまり

検査の並びを、決まった件数のまとまりに分ける関数と、まとまりの形を確かめる関数である。
-/

namespace CmVerify.Gen

/-- `n` 個ずつのまとまりにする -/
def batched (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/--
検査の一覧の形を確かめる。

- 件数が `count` である
- 検査とまとまりの名前が重ならない
- 期待する行があり、制御文字を含まず、`#` で始まらない
-/
def batchesOk (bs : List Batch) (count : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => !c.expect.isEmpty && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

end CmVerify.Gen
