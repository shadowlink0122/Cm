import CmVerify.Backend.Native.Shard

/-!
# 検証項目の組分けの確認

ビルドのときに、組の指定の読み方、重さの見積もり、分け方を確かめる。
-/

namespace CmVerify.Backend.Native.Shard.Test

open CmVerify.Backend.Native CmVerify.Report

#guard Shard.parse "2/4" == some { index := 2, count := 4 }
#guard Shard.parse "1/1" == some { index := 1, count := 1 }
#guard ["0/4", "5/4", "0/0", "1/0", "", "2", "/", "2/", "/4", "1/2/4", "a/4", "-1/4", "1.5/4", " 1/4"].all (Shard.parse · == none)
#guard ({ index := 2, count := 4 } : Shard).label == "2/4"

/-- 検査の例（`alone` なら、単独で動かす） -/
def case (name : String) (alone : Bool := false) : ExecCase :=
  { name, expect := [], ending := if alone then .abort else .normal }

#guard batchPrograms [] { name := "b", cases := [case "a", case "b", case "c"] } == 1
#guard batchPrograms [] { name := "b", cases := [case "a", case "b" true, case "c" true] } == 3
#guard batchPrograms ["b"] { name := "b", cases := [case "a", case "b"] } == 2
#guard batchPrograms ["a", "b", "c"] { name := "b", cases := [case "a", case "b", case "c"] } == 1
#guard batchPrograms ["a"] { name := "b", cases := [case "a" true] } == 1

/-- 既知の失敗の例 -/
def known (item : String) (opt : List Nat) (method : Option Method := none) (platform : List String := []) : Known :=
  { item, case := "a", opt, issue := 1, method, platform }

/-- 1つのまとまり（検査 `a` と `b`）を持つ項目の重さ -/
def weigh (opts : List Nat) (ks : List Known) (proofs : Nat := 0) : Nat :=
  itemWeight opts ks [] { id := "X", minCases := 1, proof := List.replicate proofs default } [{ name := "m", cases := [case "a", case "b"] }]

#guard weigh [0, 3] [] == 2
-- 登録は、その最適化レベルの実行の照合だけを重くする
#guard weigh [0, 3] [known "X" [3]] == 3
#guard weigh [0, 3] [known "X" [0, 3] (some .proof), known "Y" [0, 3]] == 2
-- 他の機械だけで使う登録でも、分け方は変わらない
#guard weigh [0, 3] [known "X" [3] none ["linux-arm64"]] == weigh [0, 3] [known "X" [3] none ["macos-x86_64"]]
#guard weigh [0] [] (proofs := chunkSize) == 1 + proofFileWeight
#guard weigh [0] [] (proofs := chunkSize + 1) == 1 + 2 * proofFileWeight
#guard itemWeight [0, 3] [] [] { id := "X", minCases := 1 } [] == 1

#guard assign 2 [1, 5, 3, 3] == [1, 1, 2, 2]
#guard assign 3 [7, 7, 7] == [1, 2, 3]
#guard assign 4 [] == []

/-- 重さの並びの例（同じ重さ、`0`、飛び抜けて重いものを含む） -/
def samples : List (List Nat) :=
  [[], [0], [4], [2, 2, 2, 2, 2], [0, 0, 0], [900, 1, 1, 1, 1], (List.range 99).map fun i => (i * 7919 + 13) % 401]

/-- 組 `1` から `count` の項目を順に並べる -/
def gather (count : Nat) (weights : List Nat) : List Nat :=
  (List.range count).flatMap fun k => (((assign count weights).zipIdx).filter (·.1 == k + 1)).map (·.2)

-- どの項目も、ちょうど1つの組に入る
#guard samples.all fun ws => (List.range 12).all fun k =>
  ((gather (k + 1) ws).toArray.qsort (· < ·)).toList == List.range ws.length

-- 組の重さの差は、いちばん重い項目の重さを超えない
#guard samples.all fun ws => (List.range 12).all fun k =>
  let loads := (List.range (k + 1)).map fun g => (((assign (k + 1) ws).zip ws).filter (·.1 == g + 1)).map (·.2) |>.sum
  loads.max?.getD 0 - loads.min?.getD 0 ≤ ws.max?.getD 0

end CmVerify.Backend.Native.Shard.Test
