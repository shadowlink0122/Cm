import CmVerify.Gen.Compose

/-!
# 拒否の診断が、プログラムのどの行を指すかの検査

行の番号は、生成したプログラムから求める。
コンパイラに渡すファイルの名前は、検査の名前で終わる（1件だけのプログラムになるため）。
-/

namespace CmVerify.Gen.Lines

def programLines (c : ExecCase) : List String := (compose [c]).splitOn "\n"

/-- 条件に合う最初の行の番号（1から数える。無ければ 0） -/
def lineOf (c : ExecCase) (p : String → Bool) : Nat :=
  match (programLines c).findIdx? p with
  | some i => i + 1
  | none => 0

/-- 2つのプログラムの、最初に違う行の番号 -/
def firstChange (a b : ExecCase) : Nat :=
  (((programLines a).zip (programLines b)).takeWhile fun (x, y) => x == y).length + 1

def contains (s part : String) : Bool := (s.splitOn part).length > 1

/-- 位置の付いた診断（コード生成の内部の検査やリンクで止まったときは、プログラムの位置が付かない） -/
def refusedAnywhere : List String := ["error", ".cm:"]

/-- 拒否の診断が `line` 行を指すことを確かめる検査にする -/
def pointing (name : String) (c : ExecCase) (line : Nat) : ExecCase :=
  { c with name, expect := [], ending := .reject ["error", s!"{name}.cm:{line}:"] }

end CmVerify.Gen.Lines
