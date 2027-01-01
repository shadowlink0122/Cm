import CmVerify.Items.Cm.Op16.Places
import CmVerify.Items.Cm.Op16.Floats
import CmVerify.Items.Cm.Op16.Kinds
import CmVerify.Items.Cm.Op16.Chars
import CmVerify.Items.Cm.Op16.Chains
import CmVerify.Items.Cm.Op16.Hosts
import CmVerify.Items.Cm.Op16.Sizes
import CmVerify.Items.Cm.Op16.Proofs
import CmVerify.Spec.Constant.Test

/-!
# CM-OP-16: コンパイル時の定数評価と実行時の計算の一致

定数だけで決まる式を、コンパイル時に評価される場所（グローバル変数の初期化子、`const` の初期化子、配列の大きさ）と、実行時に計算する場所に書いて、値が同じになることを確かめる。
意味論の定義は `CmVerify/Spec/Constant.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-16.md` にある。

- 全ての入力についての証明
  - 同じ式を仮引数で計算する関数（実行時の計算が、全ての引数の値で、意味論の値と同じになる）
  - リテラルだけの式を返す関数と、関数の中の `const` を返す関数（戻り値が、同じ式の意味論の値と同じになる）
- 実行の照合
  - 同じ式を、10通りの場所と書き方で書く（グローバルの `const`、グローバル変数、配列の要素、構造体のフィールド、関数の中の `const`、ローカル変数、仮引数で計算する関数）
  - `const` を何段か経由する式
  - 文字リテラルを書いた式
  - 整数と浮動小数の間の暗黙の変換
  - 配列の大きさに書いた式（ローカル変数、構造体のフィールド、仮引数、グローバルの宣言、関数の戻り値の型）
  - コンパイラ自身の割り算で計算すると止まる、最小値を `-1` で割る式（`Op16/Hosts.lean`）

演算そのものの値（整数、浮動小数、比較、論理演算、変換）は、それぞれの検証項目で確かめる（ここでは、同じ定義を使って、書く場所による違いが無いことを確かめる）。
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec

/-- 演算ごとの式のまとまり -/
def opsPart : List Group := opGroups

/-- 演算ごとの式の他の、式のまとまり -/
def restPart : List Group := convGroups ++ nestGroups ++ sizedGroups ++ floatGroups ++ kindGroups

/-- 1つの経路の検査を、プログラムにどう分けるか -/
inductive Split where
  /-- 演算ごとの式だけ -/
  | ops
  /-- 演算ごとの式の他 -/
  | rest
  /-- 全ての式 -/
  | whole
  deriving Repr, BEq, Inhabited

/-- 経路と分け方から、まとまりを作る -/
def routeBatch (r : Route) (sp : Split) : Batch :=
  match sp with
  | .ops => { name := s!"{r.tag}-ops", cases := casesOf r opsPart }
  | .rest => { name := s!"{r.tag}-rest", cases := casesOf r restPart }
  | .whole => { name := r.tag, cases := casesOf r (opsPart ++ restPart) }

/--
経路ごとのまとまりの並び（プログラムのコンパイルと実行に時間のかかるものから並べる）。

- まとまりは、並べた順に、同時に動かす数ずつの組にして動かすので、かかる時間の近いものを隣に置く
- トップレベルの宣言が多い経路は、2つのプログラムに分ける（`-O3` のコンパイルの時間が、宣言の数に比例するより速く増える）
- 関数の中に書く経路は、1つのプログラムにする（プログラムを動かす回数を減らす。作ったばかりの実行ファイルは、動かし始めるまでに時間がかかる）
-/
def routePlan : List (Route × Split) := [
  ({ place := .gfield }, .rest), ({ place := .gelem }, .rest), ({ place := .gelem }, .ops),
  ({ place := .gfield }, .ops), ({ place := .localVar }, .whole), ({ place := .lconst }, .whole),
  ({ place := .param }, .rest), ({ place := .param }, .ops), ({ place := .gconst }, .rest),
  ({ place := .gvar }, .rest), ({ place := .gconst }, .ops), ({ place := .gvar }, .ops),
  ({ place := .localVar, literal := true }, .whole), ({ place := .gconst, literal := true }, .rest),
  ({ place := .gvar, literal := true }, .rest), ({ place := .gconst, literal := true }, .ops),
  ({ place := .gvar, literal := true }, .ops) ]

/-- 経路ごとのまとまり -/
def routeBatches : List Batch := routePlan.map fun (r, sp) => routeBatch r sp

/--
1つの検査だけのまとまりにする検査。
今のコンパイラがコンパイルできない形と、結果がプログラムの他の部分によって変わる形を含むので、他の検査と同じプログラムにしない。
-/
def singleCases : List ExecCase := sizeTypedCases ++ sizeReturnCases ++ sizeGlobalExprCases ++ kindSingleCases

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  routeBatches ++
  [ { name := "chain", cases := chainCases true ++ chainCases false ++ charCases },
    { name := "size", cases := sizeGroupCases ++ sizeTutorialCases ++ sizeGlobalCases } ] ++
  (singleCases ++ hostCases).map fun c => { name := s!"single-{c.name}", cases := [c] }

/-- 仮引数で計算する関数の証明にするまとまり -/
def paramGroups : List Group := nestGroups ++ opGroups ++ convGroups ++ sizedGroups

/-- 定数を返す関数の証明にするまとまり -/
def constGroups : List Group := nestGroups

/-- 証明の対象 -/
def proofs : List ProofCase :=
  paramProofs paramGroups ++ constProofs "lit" literalProof constGroups ++ constProofs "con" localConstProof constGroups

/-- `quick` の検査の数（証明と実行の合計） -/
def quickCount : Nat := proofs.length + ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-16"
    minCases := 2182
    proof := proofs
    exec := batches }

-- 検査の数の下限は、`quick` の検査の数と同じにする（検査が減ったら、下限も直す）
#guard item.minCases == quickCount
-- 全ての経路の、全ての式のまとまりが、ちょうど1回ずつ検査になる
#guard Route.all.all fun r =>
  let mine := (routePlan.filter (·.1 == r)).map (·.2)
  mine == [.whole] || mine == [.rest, .ops] || mine == [.ops, .rest]
#guard (routeBatches.map (·.cases.length)).foldl (· + ·) 0 ==
  ((Route.all.map fun r => (casesOf r (opsPart ++ restPart)).length).foldl (· + ·) 0)
-- コンパイラ自身の割り算で計算する場所に書く式には、その割り算が未定義の動作になる式が無い
#guard (Route.all.filter (·.hostEvaluated)).all fun r =>
  ((opsPart ++ restPart).filter r.takes).all fun g => g.entries.all fun e => !hostDivisionTrap [] e.expr
-- その式を含むまとまりは、他の経路にはある（6つのまとまりで、22式）
#guard (((opsPart ++ restPart).filter fun g => g.entries.any fun e => hostDivisionTrap [] e.expr).map
  fun g => (g.name, (g.entries.filter fun e => hostDivisionTrap [] e.expr).length)) ==
  [("divmod_long_wrap", 2), ("wrap_div_long", 3), ("wrap_keep_long", 6), ("divmod_isize_wrap", 2), ("wrap_div_isize", 3), ("wrap_keep_isize", 6)]
-- 連鎖の宣言にも無い（連鎖は、グローバルの `const` と、関数の中の `const` に書く）
#guard chains.all fun c => (List.range c.decls.length).all fun i =>
  match c.decls[i]? with
  | some d => !hostDivisionTrap (Constant.envOf (c.decls.take i)) d.init
  | none => true
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 987654321].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0
-- 検査の名前は重ならない
#guard
  let names := proofs.map (·.name) ++ (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length && names.length == quickCount
-- まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
-- 生成するCmの名前に、`__` は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c =>
  (c.decls ++ c.body).all fun s => (s.splitOn "__").length == 1
#guard proofs.all fun c => (c.decls ++ [c.call]).all fun s => (s.splitOn "__").length == 1
-- 検査の出力に、`#` で始まる行は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- 同じ関数の中で、同じ名前の変数を2回宣言しない（1つのまとまりの検査は、1つのプログラムになる）
#guard (batches .quick 1).all fun b => b.cases.all fun c =>
  let declared := c.body.filterMap fun s =>
    match (s.splitOn " = ").head? with
    | some lhs => if (s.splitOn " = ").length > 1 then (lhs.splitOn " ").getLast? else none
    | none => none
  (dedup declared).length == declared.length

end CmVerify.Items.Cm.Op16
