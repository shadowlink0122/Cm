import CmVerify.Items.Nat.Panic01.Random
import CmVerify.Str

/-!
# NAT-PANIC-01: 異常終了の終了コードと出力先

実行時エラーで止まるプログラムの、文面、出力先、終了コードと、止まる前の出力が、全てのバックエンドに共通の規則のとおりであることを確かめる。
規則は `CmVerify/Spec/Stop.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/nat-panic-01.md` にある。

方法は、実行の照合だけである。

- 止まる原因の一覧と、終了コードの値（`Kinds.lean`）
- 止まる式を書く場所（`Places.lean`）
- `--sanitize=undefined` を付けたプログラム（`Sanitize.lean`）
- 文面の全体、取り込み方、グローバル変数の初期化子など（`Programs.lean`）
- 擬似乱数のプログラム（`Random.lean`）
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen

/-- 検査を `n` 個ずつのプログラムにまとめる（子プロセスで動かす検査のために、補助のCのソースを付ける） -/
def grouped (name : String) (n : Nat) (flags : List String) (cs : List ExecCase) : List Batch := (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n, flags, cSources := [Child.source] }

/-- `panic` を `std::core` から取り込む検査（`std::debug` のものと、1つのプログラムに入れられない） -/
def fromCore (c : ExecCase) : Bool := c.imports.contains "std::core::panic"

/-- 全ての検査 -/
def batches (level : Level) (seed : Nat) : List Batch :=
  let single := kindCases ++ codeCases ++ importCases ++ valueCases ++ [operatorCase] ++ globalCases kinds ++ endCases
  let shared := mergedCases kinds ++ messageCases ++ unusedCases ++ passCases
  let both := boundsKinds ++ nullKinds
  [{ name := "single", cases := single }, { name := "single-checked", cases := checkedCodes, flags := undefinedFlag }] ++
  kinds.flatMap (fun k => grouped s!"place-{k.tag}" 40 [] (placeCases k)) ++ grouped "shared" 50 [] (shared.filter (!fromCore ·)) ++ grouped "shared-core" 50 [] (shared.filter fromCore) ++ grouped "random" 30 [] (randomCases level seed) ++
  grouped "checked" 60 undefinedFlag (checkedCases (checkedKinds.filter (·.tag != "core")) ++ zeroCases) ++ grouped "checked-core" 60 undefinedFlag (checkedCases (checkedKinds.filter (·.tag == "core"))) ++
  grouped "null" 35 undefinedFlag nullCases ++ grouped "guard" 60 undefinedFlag guardCases ++ grouped "random-checked" 30 undefinedFlag (randomChecked level seed) ++
  grouped "bounds" 60 ["--sanitize=bounds"] (boundsKinds.map fun k => k.child s!"bounds_{k.tag}") ++ grouped "both" 60 ["--sanitize=bounds,undefined"] (both.map fun k => k.child s!"both_{k.tag}")

/-- 検証項目（`minCases` は、`quick` の全ての検査の数） -/
def item : Item := { id := "NAT-PANIC-01", minCases := 798, exec := batches }

/--
検査の一覧の形を確かめる。

- 件数が `count` である
- 検査とまとまりの名前が重ならない
- 生成するソースの名前が、連続したアンダースコアを含まない
- 期待する行が、制御文字を含まず、`#` で始まらない
-/
def wellFormed (bs : List Batch) (count : Nat) : Bool :=
  let cs := bs.flatMap fun (b : Batch) => b.cases
  cs.length == count && (dedup (cs.map (·.name))).length == cs.length && (dedup (bs.map (·.name))).length == bs.length &&
    cs.all fun c => (c.decls ++ c.body).all (fun l => !Str.hasSub l "__") && c.expect.all fun l => !l.text.startsWith "#" && l.text.toList.all fun ch => ch.toNat ≥ 32 && ch.toNat != 127

#guard wellFormed (batches .quick 1) item.minCases

end CmVerify.Items.Nat.Panic01
