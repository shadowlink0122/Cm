import CmVerify.Items.Nat.Loop01.Endless
import CmVerify.Items.Nat.Loop01.Random
import CmVerify.Str

/-!
# NAT-LOOP-01: 止まらないが正しいプログラムの受理

止まらないループを持つプログラムを、どの最適化レベルでも受理し、書かれたとおりに動くことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-loop-01.md` にある。

方法は、実行の照合だけである（受理したプログラムが、止まらずに動き続けることも確かめるため）。

- 止まらないループと、ループの中からプロセスを終わらせるプログラム（`Endless.lean`）
- 止まらないループに似た、必ず終わるループ（`Ends.lean`、`Random.lean`）
-/

namespace CmVerify.Items.Nat.Loop01

open CmVerify.Gen

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/--
全ての検査。

止まらないプログラムは、1個ごとに1秒待つので、並べて動かせるように、小さなまとまりに分ける。
-/
def batches (level : Level) (seed : Nat) : List Batch :=
  grouped "idle" 4 (loops ++ bodies ++ places) ++ grouped "event" 5 events ++ grouped "ends" 40 (skipped ++ finite) ++ grouped "random" 30 (randomCases level seed)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-LOOP-01", minCases := 145, exec := batches }

/--
検査の一覧の形を確かめる。

- 件数が `count` である
- 検査とまとまりの名前が重ならない
- 生成するソースの名前が、連続したアンダースコアを含まない
- 期待する行があり、制御文字を含まず、`#` で始まらない
-/
def wellFormed (bs : List Batch) (count : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => (c.decls ++ c.body).all (fun l => !Str.hasSub l "__") && !c.expect.isEmpty && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

#guard wellFormed (batches .quick 1) item.minCases

end CmVerify.Items.Nat.Loop01
