import CmVerify.Items.Cm.Op11.Constants
import CmVerify.Items.Cm.Op11.Examples
import CmVerify.Items.Cm.Op11.Random
import CmVerify.Items.Cm.Op11.Undecided
import CmVerify.Spec.Logic.Test

/-!
# CM-OP-11: `&&`、`||`、三項演算子の値

`&&`、`||`、三項演算子の式の値を確かめる。
意味論の定義は `CmVerify/Spec/Logic.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-11.md` にある。

- 全ての入力についての証明
  - 式を1つだけ返す関数（`bool`、整数の8つの型、`char`）
  - 式の値を、変数の初期化、代入、実引数、`if` の条件、`switch`、文形式の `match`、ラムダの中で使う関数
  - 被演算子、条件、枝が、関数の呼び出しである関数
- 実行の照合
  - 仮引数の値で計算する関数（値の配列をループで回す）
  - 定数だけの式（リテラル、`const`、グローバル変数の初期化子、ローカル変数）
  - 数でない値を選ぶ三項演算子（文字列、構造体、配列、ポインタ、enum）
  - チュートリアルの例
  - 疑似乱数で作る式
  - `bool` でない条件の三項演算子（`Op11/Undecided.lean`。拒否しても、受理して正しい枝を選んでもよい）

右側の被演算子と、選ばれない枝にある副作用の有無は、`CM-FLOW-06` で確かめる（ここでは、副作用のある被演算子を書かない）。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/--
実行の照合のまとまり。
定数だけの式は、`-O3` のコンパイルに時間がかかるので、経路ごとに分け、時間のかかるものから並べる（同時に動かす組の中で、かかる時間を揃える）。
-/
def batches (level : Level) (seed : Nat) : List Batch := [
  -- 定数だけの式
  { name := "const-local", cases := constCases Path.localVar boolConstInsts },
  { name := "const-local-const"
    cases := constCases Path.localConst (boolConstFew ++ typedConstInsts) ++ constCases Path.namedInit typedConstInsts },
  { name := "const-misc"
    cases := constCases Path.literalConst (boolConstFew ++ intConstInsts) ++ constCases Path.literalInit (boolConstFew ++ intConstInsts) ++
      constCases Path.globalNamed boolConstFew ++ boolConstFew.map sizeCase },
  { name := "const-named-local", cases := constCases Path.namedInit boolConstInsts },
  { name := "const-literal", cases := constCases Path.literal boolConstInsts },
  { name := "const-typed-local"
    cases := constCases Path.localVar typedConstInsts ++ constCases Path.literal intConstInsts ++ constCases Path.global intConstInsts },
  { name := "const-typed-named", cases := constCases Path.named typedConstInsts ++ constCases Path.globalNamed typedConstInsts },
  { name := "const-named", cases := constCases Path.named boolConstInsts },
  { name := "const-global", cases := constCases Path.global boolConstInsts },
  -- 数でない値を選ぶ三項演算子
  { name := "objects", cases := objectCases },
  -- 仮引数の値で計算する関数
  { name := "select", cases := loopCases selectShapes (!·.isFloat) level seed },
  { name := "compare", cases := loopCases compareShapes (fun _ => true) level seed },
  { name := "random", cases := randomCases level seed },
  { name := "logic", cases := loopCases (logicShapes ++ boolTernaryShapes) (fun _ => true) level seed },
  { name := "mixed", cases := loopCases mixedShapes (fun _ => true) level seed },
  { name := "use", cases := loopCases (useShapes ++ callShapes) (fun _ => true) level seed },
  { name := "float", cases := loopCases selectShapes (·.isFloat) level seed },
  { name := "place", cases := loopCases placeShapes (fun _ => true) level seed },
  { name := "branch", cases := loopCases branchShapes (fun _ => true) level seed },
  -- チュートリアルの例
  { name := "examples", cases := exampleCases },
  -- `bool` でない条件
  { name := "undecided", cases := undecidedCases ++ [boolCondition] } ]

/-- `quick` の検査の数（種によらない） -/
def quickCount : Nat := proofs.length + ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-11"
    minCases := 1177
    proof := proofs
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数（証明と実行の合計）と同じである
#guard item.minCases == quickCount
-- 検査の数は、種によらない
#guard [2, 3, 20261222].all fun seed =>
  ((batches .quick seed).map (·.cases.length)).foldl (· + ·) 0 == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0
-- 検査の名前は重ならない
#guard
  let names := proofs.map (·.name) ++ (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup ((batches .quick 1).flatMap (·.cases.map (·.name)))).length == ((batches .quick 1).flatMap (·.cases.map (·.name))).length &&
  names.length == quickCount

end CmVerify.Items.Cm.Op11
