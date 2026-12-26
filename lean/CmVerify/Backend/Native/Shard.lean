import CmVerify.Backend.Native.Proof

/-!
# 検証項目の組分け

CIの複数の機械で手分けできるように、検証項目を、かかる時間の見積もりが同じくらいの組に分ける。
分け方は、検証項目、登録、最適化レベルだけから決める（どの機械でも同じ分け方になり、組を合わせると全ての項目になる）。
-/

namespace CmVerify.Backend.Native

open CmVerify.Gen CmVerify.Report

/-- 検証する組 -/
structure Shard where
  /-- 組の番号（`1` から数える） -/
  index : Nat
  /-- 組の数 -/
  count : Nat
  deriving Repr, BEq, Inhabited

/-- 組の表記（`2/4` の形） -/
def Shard.label (s : Shard) : String := s!"{s.index}/{s.count}"

/-- `2/4` の形を読む（番号が範囲の外なら読まない） -/
def Shard.parse (s : String) : Option Shard :=
  match (s.splitOn "/").map String.toNat? with
  | [some index, some count] => if 1 ≤ index && index ≤ count then some { index, count } else none
  | _ => none

/-- 項目 `id` の実行の照合に使う、最適化レベル `opt` の既知の失敗の、検査の名前 -/
def knownCases (known : List Known) (id : String) (opt : Nat) : List String :=
  (known.filter fun k => k.item == id && k.opt.contains opt && k.method != some .proof && k.method != some .tool).map (·.case)

/--
まとまりを動かすときの、プログラムの数の見積もり（`known` は、既知の失敗に登録した検査の名前）。
登録した検査は、まとめて1つと数える（コンパイルできずに半分に分け直しても、リンクと実行をしないので、時間はあまり増えない）。
-/
def batchPrograms (known : List String) (b : Batch) : Nat :=
  let (alone, together) := b.cases.partition (·.alone)
  let (failing, rest) := together.partition (known.contains ·.name)
  alone.length + ([failing, rest].filter (!·.isEmpty)).length

/-- 定理のファイル1つの重さ（プログラム1つのコンパイルと実行を `1` とする） -/
def proofFileWeight : Nat := 8

/--
検証項目の、かかる時間の見積もり。

- `known` には、他の機械だけで使う登録も含める（機械によって分け方が変わらないようにするため）
- `0` にはしない（重さの無い項目が、1つの組に集まらないようにするため）
-/
def itemWeight (opts : List Nat) (known : List Known) (mutants : List Mutant) (item : Item) (batches : List Batch) : Nat :=
  let files := (item.proof.length + chunkSize - 1) / chunkSize
  let fixed := files * proofFileWeight + (mutants.filter (·.item == item.id)).length
  let perOpt := opts.map fun opt =>
    let names := knownCases known item.id opt
    fixed + (batches.map (batchPrograms names)).sum
  max 1 perOpt.sum

/--
重さの並びを `count` 個の組に分け、それぞれが入る組の番号（`1` から数える）を、同じ順に返す。
重いものから順に、その時点でいちばん軽い組へ入れる（同じ重さなら、並びの先のものと、番号の小さい組を先にする）。
-/
def assign (count : Nat) (weights : List Nat) : List Nat :=
  let order := weights.zipIdx.toArray.qsort fun (w, i) (v, j) => w > v || (w == v && i < j)
  -- ものの数を超えた分の組には、何も入らない
  let loads := Array.replicate (max 1 (min count weights.length)) 0
  let (_, out) := order.foldl (init := (loads, Array.replicate weights.length 1)) fun (loads, out) (w, i) =>
    let lightest := (List.range loads.size).foldl (fun best k => if loads[k]! < loads[best]! then k else best) 0
    (loads.modify lightest (· + w), out.set! i (lightest + 1))
  out.toList

end CmVerify.Backend.Native
