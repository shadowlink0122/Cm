import CmVerify.Items.Cm.Op10.Cases
import CmVerify.Items.Cm.Op10.Places
import CmVerify.Items.Cm.Op10.Constants
import CmVerify.Items.Cm.Op10.Loops
import CmVerify.Items.Cm.Op10.Callers
import CmVerify.Items.Cm.Op10.Counters
import CmVerify.Items.Cm.Op10.Rejects
import CmVerify.Spec.Step.Test

/-!
# CM-OP-10 `++` と `--`（前置と後置、全ての数値型）

前置と後置の `++` と `--` について、演算の後に変数へ入っている値と、式としての値を、全ての数値の型で確かめる。
意味論は `CmVerify/Spec/Step.lean` にあり、`docs/design/cm_grammar.md` の `unary_expr` と `postfix_expr`、`docs/tutorials/ja/basics/operators.md` の「インクリメント/デクリメント」から書き起こしている。

- 演算1つだけの関数（`CmVerify/Items/Cm/Op10/Cases.lean`）
  - 整数の型10種（`isize` と `usize` を含む）と浮動小数の型4種の、前置と後置、2つの向き、3種類の値（文の後の変数の値、式の値、式の後の変数の値）
  - 整数の型の関数は、全ての入力についての証明と、実行の照合の両方で確かめる
  - 浮動小数の型の関数は、実行の照合で確かめる（浮動小数のIRは、証明の仕組みが扱えない）
- 対象の置き場所（`CmVerify/Items/Cm/Op10/Places.lean`）
  - ローカル変数、仮引数、グローバル変数、構造体のフィールド、配列の要素、ポインタ越し
  - 幅の狭い整数への演算が、前後に置いた値を書き換えないこと
- 定数だけで決まる演算（`CmVerify/Items/Cm/Op10/Constants.lean`）
  - リテラルで初期化した変数
- `for` の更新式（`CmVerify/Items/Cm/Op10/Loops.lean`）
  - `i++`、`++i`、`i--`、`--i`
- 関数の呼び出しをまたぐ対象（`CmVerify/Items/Cm/Op10/Callers.lean`）
  - 仮引数、ポインタの仮引数、メソッドの中の `self` のフィールド
- 他の関数が値を入れたグローバル変数（`CmVerify/Items/Cm/Op10/Counters.lean`）
  - 演算を行う関数の中で、対象への書き込みが `++` か `--` だけになる形
- コンパイラが拒否する演算（`CmVerify/Items/Cm/Op10/Rejects.lean`）
  - `const` の変数

検査は、型ごとに1つのプログラムにまとめる（整数の型と浮動小数の型は、別のまとまりになる）。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec

/-- 置き場所ごとの検査を作る浮動小数の型（`float` と `double`） -/
def placeFloats : List FTy := [.double, .float]

/-- 型 `t` の検査 -/
def casesOf (t : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  let places := match t with
    | .int _ => placeCases t
    | .flt ft => if placeFloats.contains ft then placeCases t else []
  loopCases t level seed ++ litCases t ++ forCases t ++ places

/-- 型ごとのまとまりと、呼び出しをまたぐ対象、他の関数が値を入れたグローバル変数、前後に置いた値、コンパイラが拒否する演算のまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  ((NumTy.ints ++ NumTy.floats).map fun t => ({ name := t.name, cases := casesOf t level seed } : Batch)) ++
  [ { name := "caller", cases := callerCases },
    { name := "counter", cases := counterCases },
    { name := "neighbor", cases := neighborCases },
    { name := "reject", cases := rejectCases } ]

/--
件数の下限は、証明する関数120個と、実行で照合する検査803個の合計である。

- 証明: 整数の型10種 × 前置と後置 × 2つの向き × 3種類の値
- 実行（整数の型ごとに52個、10種で520個）
  - 演算1つだけの関数12個、リテラルで初期化した変数12個、`for` の更新式8個、置き場所ごとの検査20個
- 実行（浮動小数の型で168個）
  - `double` と `float` は52個ずつ、`udouble` と `ufloat` は置き場所ごとの検査を除いた32個ずつ
- 実行（その他）: 呼び出しをまたぐ対象18個、他の関数が値を入れたグローバル変数80個、前後に置いた値10個、コンパイラが拒否する演算7個
-/
def item : Item :=
  { id := "CM-OP-10"
    minCases := 923
    proof := proofs
    exec := batches }

-- 件数の下限は、検査の数と同じである
#guard proofs.length + ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == 923
#guard ((batches .quick 1).filter fun b => FTy.all.any (·.name == b.name)).map (·.cases.length) == [52, 52, 32, 32]

end CmVerify.Items.Cm.Op10
