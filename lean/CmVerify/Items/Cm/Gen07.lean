import CmVerify.Items.Cm.Gen07.Values
import CmVerify.Items.Cm.Gen07.Lists
import CmVerify.Items.Cm.Gen07.Exprs
import CmVerify.Items.Cm.Gen07.Places
import CmVerify.Items.Cm.Gen07.Functions
import CmVerify.Items.Cm.Gen07.Hiding
import CmVerify.Items.Cm.Gen07.Rejects
import CmVerify.Items.Cm.Gen07.Random
import CmVerify.Items.Cm.Gen07.Proofs
import CmVerify.Str

/-!
# CM-GEN-07: `macro` の定数と関数

定数マクロが宣言の型の定数として働き、関数マクロが通常の関数として働くことを確かめる。
意味論の定義は `CmVerify/Spec/Macro.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-gen-07.md` にある。

- 全ての入力についての証明（`Proofs.lean`）
- 実行の照合
  - 定数マクロの値（`Values.lean`）、配列とスライスのマクロ（`Lists.lean`）、マクロを使う式（`Exprs.lean`）
  - マクロを使う場所（`Places.lean`）と、関数マクロ（`Functions.lean`）
  - 同じ名前の変数（`Hiding.lean`）
  - コンパイラが拒否する形（`Rejects.lean`）
  - 疑似乱数で作るマクロの連なり（`Random.lean`）
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen

/-- 並びを、`n` 個ずつのまとまりに分ける -/
def chunk (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 1つずつ別のプログラムにする -/
def alone (cs : List ExecCase) : List Batch := cs.map fun c => { name := s!"one-{c.name.replace "_" "-"}", cases := [c] }

/-- 実行の照合のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  chunk "value" 40 valueCases ++ chunk "list" 40 listCases ++ chunk "expr" 30 exprCases ++ chunk "at" 40 placeCases ++ chunk "fn" 40 functionCases ++ chunk "hide" 40 hidingCases ++
  [{ name := "rejects", cases := rejectCases }] ++ alone acceptCases ++ chunk "random" 20 (Random.cases level seed)

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 件数の下限は、証明する関数と、実行で照合する検査の合計である（内訳は、検証項目の文書にある） -/
def item : Item := { id := "CM-GEN-07", minCases := 1614, proof := proofs, exec := batches }

-- 件数の下限は、検査の数と同じである
#guard item.minCases == proofs.length + allCases.length
-- 検査の名前は、重ならない
#guard
  let names := proofs.map (·.name) ++ allCases.map (·.name)
  (dedup names).length == names.length
-- 予約されている `__` を含む名前は使わない（組み込みの書き方の `__sizeof__` を除く）
#guard allCases.all fun c => (c.decls ++ c.body).all fun l => !Str.hasSub (l.replace "__sizeof__" "") "__"
-- 1つのプログラムに並べる検査は、同じ名前の宣言を持たない（同じ文字列の宣言は、1つにまとめられる。拒否の検査は、いつも1つずつ動かす）
#guard ((batches .quick 1).filter (·.name != "rejects")).all fun b =>
  let names := (dedup (b.cases.flatMap (·.decls))).filterMap fun d => (d.splitOn " = ").head?
  (dedup names).length == names.length

end CmVerify.Items.Cm.Gen07
