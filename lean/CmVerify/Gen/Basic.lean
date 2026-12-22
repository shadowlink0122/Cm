/-!
# 生成で共通に使う小さな定義

検査の量、種から作る疑似乱数、重複の除去を置く。
-/

namespace CmVerify.Gen

/-- 検査の量 -/
inductive Level where
  /-- PRで回す少量 -/
  | quick
  /-- 定期実行で回す全量 -/
  | full
  deriving Repr, BEq, Inhabited

/-- 64ビットの線形合同法 -/
def lcgNext (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

/-- 種から `n` 個の疑似乱数を作る -/
def randoms (seed n : Nat) : List Nat :=
  (List.range n).foldl (fun (acc, s) _ => let s' := lcgNext s; (acc ++ [s' / 2 ^ 16], s')) ([], seed + 1) |>.1

/-- 重複を除く（最初に出たものを残す） -/
def dedup [BEq α] (xs : List α) : List α :=
  xs.foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []

/-- 生成したプログラムの先頭の注釈 -/
def banner : String := "// cmverify が生成したプログラム（手で直さない）"

end CmVerify.Gen
