import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Flow08.Blocks
import CmVerify.Items.Cm.Flow08.Forms

/-!
# CM-FLOW-08 `defer` の実行の順序

`defer` に書いた文を、宣言したブロックから抜けるときに、登録の逆順で実行することを確かめる。

| 検査 | 内容 | ファイル |
|---|---|---|
| `example_*` | チュートリアルと仕様書の例 | `Forms.lean` |
| `<ブロック>_<抜け方>` | ブロックの種類と、ブロックから抜ける方法 | `Blocks.lean` |
| `in_<外側>_<内側>_<抜け方>` | 2段のブロックの、内側から抜ける方法 | `Blocks.lean` |
| `function_*`、`many_*` | 関数の本体の `defer` と、`defer` の数 | `Blocks.lean` |
| `attempt_*` | `?` による早期の `return` | `Blocks.lean` |
| `form_*`、`owner_*` | `defer` に書く文と、`defer` を書く関数の種類 | `Forms.lean` |
| `value_*` | 戻り値の型 | `Forms.lean` |
| `drop_*` | デストラクタとの順序 | `Forms.lean` |
| `refused_*`、`accepted_*` | `defer` が参照する変数の `move` | `Forms.lean` |
| `random_*` | 疑似乱数で作った関数 | このファイル |
-/

namespace CmVerify.Items.Cm.Flow08

open CmVerify.Gen
open CmVerify.Gen.Flow

/-- 疑似乱数で作る関数（`quick` では、いつも同じ関数を使う） -/
def randoms (level : Level) (seed : Nat) : List Prog :=
  let g : Grammar := { defers := true, early := true, loops := true, switches := true, arms := true, attempts := true, musts := true }
  match level with
  | .quick => programs g "random" 20261230 40
  | .full => programs g "random" (20261230 + seed) 300

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- 小さい言語で書いた検査 -/
def scenes : List (String × Nat × List Prog) :=
  [("blocks", 20, blockProgs), ("nested", 22, nestedProgs), ("functions", 12, functionProgs ++ manyProgs), ("attempts", 20, attemptProgs)]

def batches (level : Level) (seed : Nat) : List Batch :=
  [{ name := "examples", cases := exampleCases }] ++ scenes.flatMap (fun (name, n, ps) => grouped name n (ps.filterMap (·.toCase))) ++
  [{ name := "forms", cases := formCases }, { name := "owners", cases := ownerCases }, { name := "values", cases := valueCases }, { name := "drops", cases := dropCases },
    { name := "moves", cases := moveCases }] ++
  grouped "random" 20 ((randoms level seed).filterMap (·.toCase))

def item : Item :=
  { id := "CM-FLOW-08"
    minCases := 344
    exec := batches }

-- 小さい言語で書いた検査は、全て評価できる
#guard (scenes.flatMap (·.2.2)).all fun p => p.toCase.isSome
-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow08
