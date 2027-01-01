import Std.Data.HashMap

/-!
# 検証の結果

検証項目、組み合わせ（関数と最適化レベル）、方法ごとに1行の結果を持つ。
-/

namespace CmVerify.Report

/-- 検証の方法 -/
inductive Method where
  /-- 全ての入力についての証明 -/
  | proof
  /-- 実行して期待値と照合する -/
  | exec
  /-- `cm` や外部の道具を動かして、出力の形を調べる -/
  | tool
  deriving Repr, BEq, Inhabited

def Method.label : Method → String
  | .proof => "証明"
  | .exec => "実行"
  | .tool => "検査"

/-- 結果 -/
inductive Outcome where
  | pass
  | fail
  /-- 実施しなかった（理由を必ず添える） -/
  | notRun
  deriving Repr, BEq, Inhabited

/-- 1つの組み合わせの結果 -/
structure Row where
  item : String
  /-- 組み合わせの名前（証明の対象の関数の名前、検査の名前） -/
  case : String
  opt : Nat
  method : Method
  outcome : Outcome
  /-- 根拠（定理の名前、照合した件数）、または失敗と未実施の理由 -/
  detail : String
  /-- 照合した件数（実行の場合） -/
  count : Nat := 0
  /-- 動かさないまま失敗にしたかどうか（登録したとおりの失敗かどうかが分からないので、既知の失敗として扱わない） -/
  untried : Bool := false
  deriving Repr, Inhabited

/-- 同じ組み合わせの結果を1行にまとめる（失敗 > 未実施 > 成功の順に優先する） -/
def merge (a b : Row) : Row :=
  let rank := fun (o : Outcome) => match o with
    | .fail => 2
    | .notRun => 1
    | .pass => 0
  let outcome := if rank a.outcome ≥ rank b.outcome then a.outcome else b.outcome
  let detail := if a.outcome == outcome && b.outcome == outcome then s!"{a.detail}; {b.detail}"
    else if a.outcome == outcome then a.detail else b.detail
  { a with outcome, detail, count := a.count + b.count, untried := a.untried || b.untried }

/-- 組み合わせごとにまとめる（組み合わせが初めて出た順に並べる） -/
def mergeRows (rows : List Row) : List Row := Id.run do
  let mut places : Std.HashMap (String × String × Nat × String) Nat := {}
  let mut out : Array Row := #[]
  for r in rows do
    let key := (r.item, r.case, r.opt, r.method.label)
    match places[key]? with
    | some i => out := out.modify i (merge · r)
    | none =>
      places := places.insert key out.size
      out := out.push r
  return out.toList

end CmVerify.Report
