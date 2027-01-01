import CmVerify.Items.Cm.Syn01.Types
import CmVerify.Items.Cm.Syn01.Matches
import CmVerify.Items.Cm.Syn01.Decls

/-!
# CM-SYN-01: 構文の別の書き方

文法（`docs/bnf/common/`）が許す書き方のうち、ほかの項目の検査が使っていないものを、1つずつ動かす。
期待値は、同じ意味のふつうの書き方の結果である。

- `Types.lean`: 型の別の書き方（`*T`、`[T]`、`[T; N]`、`(T)`、`typeof(式)`）
- `Matches.lean`: かっこで包まない `match` の対象、負の数の範囲、`switch` と `match` の前の属性
- `Decls.lean`: 宣言の別の書き方（`var`、関数の前の語、属性、ポート、モジュール、演算子の戻り値の型など）
-/

namespace CmVerify.Items.Cm.Syn01

/-- `size` 件ずつのまとまりに分ける -/
def grouped (name : String) (size : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * size)).take size }

/-- 名前の2番目の語で分けた、予約語の検査（同じ名前を、変数と関数の両方に使うため） -/
def wordBatches : List Batch := ["variable", "global", "function", "field"].map fun k =>
  { name := s!"word-{k}", cases := wordCases.filter fun c => c.name.startsWith s!"word_{k}_" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  grouped "prefix" 20 prefixCases ++ grouped "slice" 20 sliceCases ++ grouped "array" 20 arrayCases ++ grouped "plain" 20 plainCases ++ grouped "group" 20 groupCases ++
  grouped "subject" 20 subjectCases ++ grouped "bound" 20 boundCases ++ grouped "range" 20 rangeCases ++ grouped "attribute" 20 attributeCases ++
  grouped "var" 20 varCases ++ grouped "modifier" 20 modifierCases ++ grouped "marked" 20 attributeCases2 ++ grouped "port" 20 portCases ++ grouped "namespace" 1 scopeCases ++
  grouped "enum" 20 enumCases ++ grouped "literal" 20 literalCases ++ grouped "module" 20 moduleCases ++ grouped "extern" 20 externCases ++ wordBatches ++
  grouped "operator" 1 operatorCases ++ grouped "reject" 20 rejectCases

def item : Item := { id := "CM-SYN-01", minCases := 436, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length
-- 書いた検査が、全てまとまりに入っている
#guard all.length == (typeCases ++ matchCases ++ declCases).length

end CmVerify.Items.Cm.Syn01
