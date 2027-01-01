import CmVerify.Items.Cm.Flow02Unroll.Motion
import CmVerify.Str

/-!
# CM-FLOW-02: ループの最適化

定数の回数のループを展開しても（`--funroll-loops`）、ループの中で変わらない計算を外へ移しても、書いたとおりに動くことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/loop-rules.md` にある。

- 回数（`Counts.lean`）
- 本体の書き方と、回数が定数に決まらないループ（`Bodies.lean`）
- ループの外へ移してよい計算（`Motion.lean`）
-/

namespace CmVerify.Items.Cm.Flow02Unroll

open CmVerify.Gen

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (flags : List String) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n, flags }

def batches (level : Level) (seed : Nat) : List Batch :=
  let unroll := ["--funroll-loops"]
  grouped "unroll-count" 120 unroll (countCases ++ wrapCases) ++ grouped "unroll-random" 120 unroll (randomLoops level seed) ++ grouped "unroll-write" 120 unroll writeCases ++
    grouped "unroll-body" 60 unroll (bodyCases ++ asmCases) ++ grouped "unroll-vary" 60 unroll varyCases ++
    limits.flatMap (fun n => grouped s!"unroll-limit-{n}" 10 [s!"--funroll-loops={n}"] (limitCases n)) ++ grouped "motion" 60 [] (zeroCases ++ changeCases ++ asmMotionCases)

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "CM-FLOW-02", minCases := 528, exec := batches }

/--
検査の一覧の形を確かめる。

- 件数が `count` である
- 検査とまとまりの名前が重ならない
- 期待する行があり、制御文字を含まず、`#` で始まらない
-/
def wellFormed (bs : List Batch) (count : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => !c.expect.isEmpty && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

#guard wellFormed (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Flow02Unroll
