import CmVerify.Items.Cm.Mem12.Default
import CmVerify.Items.Cm.Mem12.Undecided
import CmVerify.Items.Cm.Mem12.Private

/-!
# CM-MEM-12: 構造体のメンバの修飾子（`default` と `private`）

検査の中身は、3つのファイルに分けた。

- `Default.lean`: `default` のメンバの、名前を省いた読み書き（文書に書かれている `w = 値` と `型 x = w` の形）
- `Undecided.lean`: 文書が形を決めていない、`default` のメンバの使い方
- `Private.lean`: `private` のメンバを使える範囲と、修飾子の書き方の誤り
-/

namespace CmVerify.Items.Cm.Mem12

/-- 検査を、`size` 件ずつのまとまりに分ける -/
def split (name : String) (size : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * size)).take size }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  split "write" 12 writeCases ++ split "read" 12 readCases ++ split "convert" 12 convertCases ++ split "place" 12 placeCases ++
  split "nested" 4 nestedCases ++ split "generic" 6 genericCases ++ split "whole" 6 wholeCases ++ split "undecided" 12 undecidedCases ++
  split "private-reject" 12 privateRejects ++ split "private-accept" 15 (privateAccepts ++ [privateDefaultCase]) ++ split "default-reject" 12 defaultRejects

def item : Item := { id := "CM-MEM-12", minCases := 391, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Mem12
